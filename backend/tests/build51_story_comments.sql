-- Transactional RLS/audio/notification regression test; requires the isolated Build 51 fixture.
BEGIN;
DO $test$
DECLARE
  owner_id uuid := gen_random_uuid();
  author_id uuid := gen_random_uuid();
  stranger_id uuid := gen_random_uuid();
  public_story uuid;
  private_story uuid;
  text_comment uuid;
  voice_comment uuid;
  audio_path text;
  private_audio_path text;
  n integer;
BEGIN
  INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
    (owner_id,'authenticated','authenticated',owner_id||'@story-comments.test',now()),
    (author_id,'authenticated','authenticated',author_id||'@story-comments.test',now()),
    (stranger_id,'authenticated','authenticated',stranger_id||'@story-comments.test',now());
  INSERT INTO public.stories(user_id,kind,visibility,media_url)
    VALUES(owner_id,'photo','public','https://example.test/s.jpg') RETURNING id INTO public_story;
  INSERT INTO public.stories(user_id,kind,visibility,media_url)
    VALUES(owner_id,'photo','friends','https://example.test/private.jpg') RETURNING id INTO private_story;

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims',json_build_object('sub',author_id,'role','authenticated')::text,true);
  INSERT INTO public.story_comments(story_id,user_id,body)
    VALUES(public_story,author_id,'Commentaire texte') RETURNING id INTO text_comment;
  audio_path := author_id::text||'/comment-audio/'||gen_random_uuid()::text||'.m4a';
  INSERT INTO public.story_comments(story_id,user_id,body,media_path,media_bucket,media_duration)
    VALUES(public_story,author_id,'🎤 Commentaire vocal',audio_path,'private-media',2.5) RETURNING id INTO voice_comment;
  IF NOT public.can_read_story_comment_audio(audio_path) THEN
    RAISE EXCEPTION 'comment author cannot read their own private audio';
  END IF;
  BEGIN
    INSERT INTO public.story_comments(story_id,user_id,body,media_path,media_bucket,media_duration)
      VALUES(public_story,author_id,'missing duration',author_id||'/comment-audio/no-duration.m4a','private-media',NULL);
    RAISE EXCEPTION 'Story voice comment with NULL duration should be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.story_comments(story_id,user_id,body,media_path,media_bucket,media_duration)
      VALUES(public_story,author_id,'forbidden',owner_id||'/comment-audio/foreign.m4a','private-media',2);
    RAISE EXCEPTION 'foreign audio owner path should be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  PERFORM set_config('request.jwt.claims',json_build_object('sub',owner_id,'role','authenticated')::text,true);
  IF NOT public.can_read_story_comment_audio(audio_path) THEN
    RAISE EXCEPTION 'Story owner cannot read a visible Story voice comment';
  END IF;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id=owner_id AND kind='story_comment' AND story_id=public_story AND story_comment_id=voice_comment;
  IF n<>1 THEN RAISE EXCEPTION 'voice Story comment did not create exact in-app notification'; END IF;
  SELECT count(*) INTO n FROM public.story_comments WHERE story_id=public_story;
  IF n<>2 THEN RAISE EXCEPTION 'Story owner cannot read comments on own Story'; END IF;
  private_audio_path := owner_id::text||'/comment-audio/'||gen_random_uuid()::text||'.m4a';
  INSERT INTO public.story_comments(story_id,user_id,body,media_path,media_bucket,media_duration)
    VALUES(private_story,owner_id,'🎤 Commentaire privé',private_audio_path,'private-media',2);

  PERFORM set_config('request.jwt.claims',json_build_object('sub',stranger_id,'role','authenticated')::text,true);
  SELECT count(*) INTO n FROM public.story_comments WHERE story_id=public_story;
  IF n<>2 THEN RAISE EXCEPTION 'public Story comments should be visible to eligible viewers'; END IF;
  IF NOT public.can_read_story_comment_audio(audio_path) THEN
    RAISE EXCEPTION 'eligible viewer cannot read audio attached to a public Story comment';
  END IF;
  IF public.can_read_story_comment_audio(private_audio_path) THEN
    RAISE EXCEPTION 'unrelated viewer read voice audio from a friends-only Story comment';
  END IF;
  BEGIN
    INSERT INTO public.story_comments(story_id,user_id,body) VALUES(private_story,stranger_id,'private comment');
    RAISE EXCEPTION 'viewer without friendship cannot comment on friends-only Story';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  PERFORM set_config('request.jwt.claims',json_build_object('sub',author_id,'role','authenticated')::text,true);
  DELETE FROM public.story_comments WHERE id=text_comment AND user_id=author_id;
  SELECT count(*) INTO n FROM public.story_comments WHERE id=text_comment;
  IF n<>0 THEN RAISE EXCEPTION 'comment author could not delete own comment'; END IF;
  DELETE FROM public.story_comments WHERE id=voice_comment AND user_id=author_id;
  SELECT count(*) INTO n FROM public.notifications WHERE story_comment_id=voice_comment;
  IF n<>0 THEN RAISE EXCEPTION 'notification retained a deleted comment foreign key'; END IF;
END;
$test$;
ROLLBACK;
