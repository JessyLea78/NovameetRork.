-- Integration regression for the Storage-first client flow + server-side global retraction RPC.
BEGIN;
DO $test$
DECLARE
  owner_id uuid := gen_random_uuid();
  sender_id uuid := gen_random_uuid();
  stranger_id uuid := gen_random_uuid();
  conversation_id uuid;
  story_id uuid;
  message_id uuid;
  audio_path text;
  video_path text;
  thumb_path text;
  shared_post uuid;
  photo_message uuid;
  photo_time timestamptz;
  row_count integer;
  m public.messages%ROWTYPE;
BEGIN
  INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
    (owner_id,'authenticated','authenticated',owner_id||'@retract.test',now()),
    (sender_id,'authenticated','authenticated',sender_id||'@retract.test',now()),
    (stranger_id,'authenticated','authenticated',stranger_id||'@retract.test',now());
  INSERT INTO public.stories(user_id,kind,visibility,media_url)
    VALUES(owner_id,'photo','public','https://example.test/story.jpg') RETURNING id INTO story_id;
  INSERT INTO public.conversations(kind,created_by) VALUES('direct',sender_id) RETURNING id INTO conversation_id;
  INSERT INTO public.conversation_members(conversation_id,user_id,role) VALUES
    (conversation_id,sender_id,'owner'),(conversation_id,owner_id,'member');
  INSERT INTO public.posts(user_id,kind,caption,visibility)
    VALUES(owner_id,'photo','shared retraction test','public') RETURNING id INTO shared_post;
  audio_path := sender_id::text||'/dm/'||conversation_id::text||'/'||gen_random_uuid()::text||'.m4a';
  INSERT INTO storage.objects(bucket_id,name) VALUES('private-media',audio_path);
  UPDATE public.conversations SET last_message_at=now() WHERE id=conversation_id;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims',json_build_object('sub',sender_id,'role','authenticated')::text,true);
  INSERT INTO public.messages(conversation_id,sender_id,body,media_path,media_bucket,media_kind,media_duration,story_id,created_at)
    VALUES(conversation_id,sender_id,'🎤 Message vocal',audio_path,'private-media','audio',2.0,story_id,now())
    RETURNING id INTO message_id;
  DELETE FROM storage.objects WHERE bucket_id='private-media' AND name=audio_path;
  GET DIAGNOSTICS row_count=ROW_COUNT;
  IF row_count<>1 THEN RAISE EXCEPTION 'audio object was not deleted by its owning account (rows %, uid %, path %, visible %)', row_count, auth.uid(), audio_path, (SELECT count(*) FROM storage.objects WHERE name=audio_path); END IF;
  PERFORM public.retract_message(message_id);
  PERFORM public.retract_message(message_id); -- idempotent retry after a network response loss
  SELECT * INTO m FROM public.messages WHERE id=message_id;
  IF m.retracted_at IS NULL OR m.body<>'' OR m.media_path IS NOT NULL OR m.media_bucket IS NOT NULL
     OR m.media_kind IS NOT NULL OR m.media_duration IS NOT NULL OR m.story_id IS NULL THEN
    RAISE EXCEPTION 'retraction did not preserve Story context while clearing audio/content: %',row_to_json(m);
  END IF;
  BEGIN
    PERFORM set_config('request.jwt.claims',json_build_object('sub',owner_id,'role','authenticated')::text,true);
    PERFORM public.retract_message(message_id);
    RAISE EXCEPTION 'recipient was allowed to retract another account message';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('request.jwt.claims',json_build_object('sub',stranger_id,'role','authenticated')::text,true);
  SELECT count(*) INTO row_count FROM public.messages WHERE id=message_id;
  IF row_count<>0 THEN RAISE EXCEPTION 'unrelated account can read a private conversation history'; END IF;

  -- General deletion also clears non-Story photo/video metadata, private thumbnail objects,
  -- shared-post references and the final conversation preview.
  PERFORM set_config('request.jwt.claims',json_build_object('sub',sender_id,'role','authenticated')::text,true);
  video_path := sender_id::text||'/dm/'||conversation_id::text||'/'||gen_random_uuid()::text||'.mp4';
  thumb_path := sender_id::text||'/dm/'||conversation_id::text||'/'||gen_random_uuid()::text||'.jpg';
  RESET ROLE;
  INSERT INTO storage.objects(bucket_id,name) VALUES('private-media',video_path),('private-media',thumb_path);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims',json_build_object('sub',sender_id,'role','authenticated')::text,true);
  photo_time := clock_timestamp();
  UPDATE public.conversations SET last_message_at=photo_time WHERE id=conversation_id;
  INSERT INTO public.messages(conversation_id,sender_id,body,media_url,media_path,media_bucket,media_kind,media_thumb_path,media_duration,shared_post_id,created_at)
    VALUES(conversation_id,sender_id,'Vidéo partagée','https://example.test/video.mp4',video_path,'private-media','video',thumb_path,12.5,shared_post,photo_time)
    RETURNING id INTO photo_message;
  -- Simulate partial Storage success: the video is gone but its thumbnail remains.
  -- The RPC must leave the DB row intact, allowing a retry after the second object is removed.
  DELETE FROM storage.objects WHERE bucket_id='private-media' AND name=video_path;
  BEGIN
    PERFORM public.retract_message(photo_message);
    RAISE EXCEPTION 'RPC should not redact while a thumbnail object remains';
  EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
  END;
  SELECT * INTO m FROM public.messages WHERE id=photo_message;
  IF m.retracted_at IS NOT NULL OR m.media_path IS NULL OR m.media_thumb_path IS NULL THEN
    RAISE EXCEPTION 'partial Storage cleanup made the message non-retryable';
  END IF;
  DELETE FROM storage.objects WHERE bucket_id='private-media' AND name=thumb_path;
  GET DIAGNOSTICS row_count=ROW_COUNT;
  IF row_count<>1 THEN RAISE EXCEPTION 'video thumbnail object was not removed'; END IF;
  PERFORM public.retract_message(photo_message);
  SELECT * INTO m FROM public.messages WHERE id=photo_message;
  IF m.retracted_at IS NULL OR m.body<>'' OR m.media_url IS NOT NULL OR m.media_path IS NOT NULL
     OR m.media_bucket IS NOT NULL OR m.media_kind IS NOT NULL OR m.media_thumb_path IS NOT NULL
     OR m.media_duration IS NOT NULL OR m.shared_post_id IS NOT NULL THEN
    RAISE EXCEPTION 'general retraction left media/share metadata behind: %',row_to_json(m);
  END IF;
  RESET ROLE;
  SELECT count(*) INTO row_count FROM storage.objects WHERE name=audio_path;
  IF row_count<>0 THEN RAISE EXCEPTION 'deleted private audio object remains in Storage'; END IF;
  SELECT last_message_preview INTO STRICT audio_path FROM public.conversations WHERE id=conversation_id;
  IF audio_path<>'Message supprimé' THEN RAISE EXCEPTION 'conversation preview was not refreshed after retraction'; END IF;
END;
$test$;
ROLLBACK;
