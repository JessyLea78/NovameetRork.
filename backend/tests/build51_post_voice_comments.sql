-- Transactional tests for build51_post_voice_comments.sql, isolated local Supabase schema only.
BEGIN;
DO $test$
DECLARE
  owner_id uuid := gen_random_uuid();
  commenter_id uuid := gen_random_uuid();
  stranger_id uuid := gen_random_uuid();
  public_post uuid;
  private_post uuid;
  comment_id uuid;
  audio_path text;
  private_audio_path text;
  n integer;
BEGIN
  INSERT INTO auth.users(id, aud, role, email, email_confirmed_at) VALUES
    (owner_id, 'authenticated', 'authenticated', owner_id || '@b51voice.test', now()),
    (commenter_id, 'authenticated', 'authenticated', commenter_id || '@b51voice.test', now()),
    (stranger_id, 'authenticated', 'authenticated', stranger_id || '@b51voice.test', now());
  UPDATE public.private_profiles SET notify_comments = true WHERE id = owner_id;
  INSERT INTO public.posts(user_id, kind, caption, visibility, comments_policy)
  VALUES (owner_id, 'photo', 'voice comment test', 'public', 'everyone') RETURNING id INTO public_post;
  INSERT INTO public.posts(user_id, kind, caption, visibility, comments_policy)
  VALUES (owner_id, 'photo', 'private voice comment test', 'private', 'everyone') RETURNING id INTO private_post;
  audio_path := commenter_id::text || '/comment-audio/' || gen_random_uuid()::text || '.m4a';
  private_audio_path := owner_id::text || '/comment-audio/' || gen_random_uuid()::text || '.m4a';
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('private-media', audio_path), ('private-media', private_audio_path);

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', commenter_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  -- Audio-only comment must be accepted without fabricated placeholder text.
  INSERT INTO public.comments(post_id, user_id, body, media_path, media_bucket, media_duration)
  VALUES (public_post, commenter_id, '', audio_path, 'private-media', 2.4)
  RETURNING id INTO comment_id;
  -- Text-only comments remain valid, and empty text without audio is rejected.
  INSERT INTO public.comments(post_id, user_id, body)
  VALUES (public_post, commenter_id, 'Commentaire texte');
  BEGIN
    INSERT INTO public.comments(post_id, user_id, body)
    VALUES (public_post, commenter_id, '   ');
    RAISE EXCEPTION 'empty text comment without audio should be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  RESET ROLE;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = owner_id AND kind = 'comment' AND post_id = public_post AND actor_id = commenter_id
     AND body = '';
  IF n <> 1 THEN RAISE EXCEPTION 'voice comment did not trigger exactly one standard comment notification; got %', n; END IF;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', commenter_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  IF NOT public.can_read_post_comment_audio(audio_path) THEN
    RAISE EXCEPTION 'visible public-post comment audio was not readable';
  END IF;
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='private-media' AND name=audio_path;
  IF n<>1 THEN RAISE EXCEPTION 'Storage RLS blocks eligible post-comment audio'; END IF;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  INSERT INTO public.comments(post_id, user_id, body, media_path, media_bucket, media_duration)
  VALUES (private_post, owner_id, '🎤 note privée', private_audio_path, 'private-media', 1.5);

  PERFORM set_config('request.jwt.claims', json_build_object('sub', commenter_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  BEGIN
    INSERT INTO public.comments(post_id, user_id, body, media_path, media_bucket, media_duration)
    VALUES (public_post, commenter_id, '', commenter_id || '/comment-audio/no-duration.m4a', 'private-media', NULL);
    RAISE EXCEPTION 'voice comment with NULL duration should be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.comments(post_id, user_id, body, media_path, media_bucket, media_duration)
    VALUES (public_post, commenter_id, '🎤 mauvais chemin', owner_id || '/comment-audio/forbidden.m4a', 'private-media', 2.4);
    RAISE EXCEPTION 'comment audio path for another owner should be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', stranger_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  IF public.can_read_post_comment_audio(private_audio_path) THEN
    RAISE EXCEPTION 'unrelated account can read voice comment media on a private post';
  END IF;
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='private-media' AND name=audio_path;
  IF n<>1 THEN RAISE EXCEPTION 'eligible viewer cannot read post audio through Storage RLS'; END IF;
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='private-media' AND name=private_audio_path;
  IF n<>0 THEN RAISE EXCEPTION 'unrelated viewer reads private-post audio through Storage RLS'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  IF NOT public.can_read_post_comment_audio(private_audio_path) THEN
    RAISE EXCEPTION 'post owner cannot read a comment voice file';
  END IF;
  IF NOT public.can_delete_post_comment_audio(audio_path) THEN
    RAISE EXCEPTION 'post owner lacks narrowly-scoped voice-comment cleanup permission';
  END IF;
  DELETE FROM storage.objects WHERE bucket_id='private-media' AND name=audio_path;
  GET DIAGNOSTICS n=ROW_COUNT;
  IF n<>1 THEN RAISE EXCEPTION 'post owner could not remove the private comment audio object'; END IF;
  DELETE FROM public.comments WHERE id=comment_id;
END;
$test$;
ROLLBACK;
