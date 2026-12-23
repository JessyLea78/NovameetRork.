-- Isolated transactional regression test for build51_story_conversation_replies.sql.
-- Exercises legacy-table RLS, owner backfill/fill, one canonical Story-linked DM, audio payload,
-- and rejection of a forged Story link to an unrelated direct conversation. Always rolls back.
BEGIN;
DO $test$
DECLARE
  owner_id uuid := gen_random_uuid();
  replier_id uuid := gen_random_uuid();
  stranger_id uuid := gen_random_uuid();
  v_story_id uuid;
  draft_story_id uuid;
  legacy_only_story_id uuid;
  v_conversation_id uuid;
  unrelated_conversation_id uuid;
  reply_id uuid;
  n integer;
BEGIN
  INSERT INTO auth.users(id, aud, role, email, email_confirmed_at) VALUES
    (owner_id, 'authenticated', 'authenticated', owner_id || '@build51.test', now()),
    (replier_id, 'authenticated', 'authenticated', replier_id || '@build51.test', now()),
    (stranger_id, 'authenticated', 'authenticated', stranger_id || '@build51.test', now());
  INSERT INTO public.stories(user_id, kind, visibility, media_url)
  VALUES (owner_id, 'photo', 'public', 'https://example.test/story.jpg') RETURNING id INTO v_story_id;
  INSERT INTO public.stories(user_id, kind, visibility, media_url)
  VALUES (owner_id, 'photo', 'public', 'https://example.test/draft-story.jpg') RETURNING id INTO draft_story_id;
  INSERT INTO public.stories(user_id, kind, visibility, media_url)
  VALUES (owner_id, 'photo', 'public', 'https://example.test/legacy-only-story.jpg') RETURNING id INTO legacy_only_story_id;

  INSERT INTO public.conversations(kind, created_by) VALUES ('direct', owner_id) RETURNING id INTO v_conversation_id;
  INSERT INTO public.conversation_members(conversation_id, user_id, role) VALUES
    (v_conversation_id, owner_id, 'owner'), (v_conversation_id, replier_id, 'member');
  INSERT INTO public.conversations(kind, created_by) VALUES ('direct', replier_id) RETURNING id INTO unrelated_conversation_id;
  INSERT INTO public.conversation_members(conversation_id, user_id, role) VALUES
    (unrelated_conversation_id, replier_id, 'owner'), (unrelated_conversation_id, stranger_id, 'member');

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', replier_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  INSERT INTO public.story_replies(story_id, user_id, body)
  VALUES (v_story_id, replier_id, 'ancienne réponse');
  INSERT INTO public.story_replies(story_id, user_id, body)
  VALUES (legacy_only_story_id, replier_id, 'réponse historique sans message lié');
  INSERT INTO public.story_reply_drafts(user_id, story_id, body)
  VALUES (replier_id, v_story_id, 'brouillon supprimé à l’envoi');
  INSERT INTO public.story_reply_drafts(user_id, story_id, body)
  VALUES (replier_id, draft_story_id, 'brouillon privé indépendant');
  BEGIN
    INSERT INTO public.story_reply_drafts(user_id, story_id, body, audio_path, audio_duration)
    VALUES (replier_id, draft_story_id, '', stranger_id || '/story-drafts/forbidden.m4a', 2.0);
    RAISE EXCEPTION 'another account audio path should be rejected';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  SELECT r.id INTO reply_id FROM public.story_replies r WHERE r.story_id = v_story_id LIMIT 1;
  IF reply_id IS NULL THEN RAISE EXCEPTION 'reply author could not read their legacy row'; END IF;

  INSERT INTO public.messages(conversation_id, sender_id, body, story_id)
  VALUES (v_conversation_id, replier_id, 'nouvelle réponse', v_story_id);
  INSERT INTO public.messages(conversation_id, sender_id, body, media_path, media_bucket, media_kind, media_duration, story_id)
  VALUES (v_conversation_id, replier_id, '🎤 Message vocal',
          replier_id || '/dm/' || v_conversation_id || '/reply.m4a', 'private-media', 'audio', 3.2, v_story_id);

  BEGIN
    INSERT INTO public.messages(conversation_id, sender_id, body, story_id)
    VALUES (unrelated_conversation_id, replier_id, 'lien forgé', v_story_id);
    RAISE EXCEPTION 'unrelated conversation Story link should be rejected';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  RESET ROLE;
  UPDATE public.stories SET expires_at = now() - interval '1 minute' WHERE id IN (v_story_id, legacy_only_story_id);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', replier_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  SELECT count(*) INTO n FROM public.stories WHERE id = v_story_id;
  IF n <> 1 THEN RAISE EXCEPTION 'linked conversation participant cannot read expired Story preview'; END IF;
  SELECT count(*) INTO n FROM public.stories WHERE id = legacy_only_story_id;
  IF n <> 1 THEN RAISE EXCEPTION 'legacy reply DM participants cannot read its expired Story preview'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', stranger_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  SELECT count(*) INTO n FROM public.stories WHERE id = v_story_id;
  IF n <> 0 THEN RAISE EXCEPTION 'unrelated account can read expired Story preview'; END IF;
  SELECT count(*) INTO n FROM public.stories WHERE id = legacy_only_story_id;
  IF n <> 0 THEN RAISE EXCEPTION 'unrelated account can read legacy-linked expired Story preview'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  SELECT count(*) INTO n FROM public.story_replies WHERE id = reply_id AND story_owner_id = owner_id;
  IF n <> 1 THEN RAISE EXCEPTION 'Story owner cannot read legacy replies after expiry'; END IF;
  SELECT count(*) INTO n FROM public.story_reply_drafts WHERE user_id = replier_id;
  IF n <> 0 THEN RAISE EXCEPTION 'Story owner can read someone else’s private reply draft'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', stranger_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  SELECT count(*) INTO n FROM public.story_reply_drafts WHERE user_id = replier_id;
  IF n <> 0 THEN RAISE EXCEPTION 'unrelated account can read private reply drafts'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', replier_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  SELECT count(*) INTO n FROM public.story_reply_drafts WHERE user_id = replier_id AND story_id = draft_story_id;
  IF n <> 1 THEN RAISE EXCEPTION 'draft owner cannot read their cross-device draft'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  SELECT count(*) INTO n FROM public.messages m WHERE m.conversation_id = v_conversation_id AND m.story_id = v_story_id;
  IF n <> 2 THEN RAISE EXCEPTION 'expected exactly one text and one audio canonical conversation message; got %', n; END IF;

  -- Fixture seeded this row under audited migration-46 schema before Build 51 was applied.
  -- The migration must backfill the owner and preserve its content and visibility.
  PERFORM set_config('request.jwt.claims',json_build_object('sub','51000000-0000-4000-8000-000000000012','role','authenticated')::text,true);
  SELECT count(*) INTO n FROM public.story_replies
   WHERE id='53000000-0000-4000-8000-000000000011'
     AND body='pre-Build-51 legacy reply'
     AND story_owner_id='51000000-0000-4000-8000-000000000011';
  IF n<>1 THEN RAISE EXCEPTION 'Build 51 did not preserve/backfill the legacy Story reply'; END IF;
END;
$test$;
ROLLBACK;
