-- Transactional Build 52 regression for proposed migration 56 and the real posts.photo_tags text[] type.
-- Run only in an isolated local schema with the normal Supabase migrations installed.
-- All fixture rows are rolled back. Requires Postgres/auth.users; not a production script.
BEGIN;
DO $test$
DECLARE
  actor_id uuid := gen_random_uuid();
  selected_id uuid := gen_random_uuid();
  similar_id uuid := gen_random_uuid();
  v_post_id uuid;
  v_photo_post_id uuid;
  selected_name text := 'b51a' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
  missing_name text := 'b51missing' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8);
  similar_name text;
  n integer;
BEGIN
  similar_name := selected_name || '2';
  INSERT INTO auth.users(id, aud, role, email, email_confirmed_at) VALUES
    (actor_id, 'authenticated', 'authenticated', actor_id || '@build51.test', now()),
    (selected_id, 'authenticated', 'authenticated', selected_id || '@build51.test', now()),
    (similar_id, 'authenticated', 'authenticated', similar_id || '@build51.test', now());

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', actor_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  UPDATE public.profiles SET username = 'b51owner' || substr(replace(actor_id::text, '-', ''), 1, 6) WHERE id = actor_id;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', selected_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  UPDATE public.profiles SET username = selected_name WHERE id = selected_id;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', similar_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  UPDATE public.profiles SET username = similar_name WHERE id = similar_id;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', actor_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  INSERT INTO public.posts(user_id, kind, caption, visibility, hashtags, tagged_usernames, tagged_profile_ids)
  VALUES (
    actor_id, 'text',
    '@' || selected_name || ' @' || similar_name || ' @' || missing_name || ' @' || selected_name,
    'public', '{}', ARRAY[selected_name, similar_name, missing_name], ARRAY[selected_id]
  ) RETURNING id INTO v_post_id;

  IF NOT has_column_privilege('authenticated','public.posts','photo_tags','INSERT')
     OR NOT has_column_privilege('authenticated','public.posts','photo_tags','UPDATE')
     OR NOT has_column_privilege('authenticated','public.posts','tagged_profile_ids','INSERT')
     OR NOT has_column_privilege('authenticated','public.posts','tagged_profile_ids','UPDATE') THEN
    RAISE EXCEPTION 'authenticated column grants do not match the iOS contract';
  END IF;
  SELECT count(*) INTO n FROM public.mentions m WHERE m.post_id = v_post_id;
  IF n <> 1 THEN RAISE EXCEPTION 'expected exactly one relation for an explicitly selected profile; got %', n; END IF;
  SELECT count(*) INTO n FROM public.mentions WHERE public.mentions.post_id = v_post_id AND mentioned_user_id = selected_id;
  IF n <> 1 THEN RAISE EXCEPTION 'selected profile was not linked exactly once'; END IF;
  SELECT count(*) INTO n FROM public.mentions WHERE public.mentions.post_id = v_post_id AND mentioned_user_id = similar_id;
  IF n <> 0 THEN RAISE EXCEPTION 'similar but unselected profile was linked'; END IF;

  INSERT INTO public.posts(user_id, kind, caption, visibility, hashtags, tagged_usernames, tagged_profile_ids, photo_tags)
  VALUES (actor_id, 'photo', 'photo-only position tag', 'public', '{}', '{}', ARRAY[selected_id],
          ARRAY['legacy-kept', jsonb_build_object('profile_id', selected_id, 'x', 0.25, 'y', 0.75)::text])
  RETURNING id INTO v_photo_post_id;
  SELECT count(*) INTO n FROM public.mentions WHERE post_id = v_photo_post_id AND mentioned_user_id = selected_id;
  IF n <> 1 THEN RAISE EXCEPTION 'photo-position tag was not linked to selected profile'; END IF;
  UPDATE public.posts
     SET photo_tags=ARRAY['legacy-kept', jsonb_build_object('profile_id',selected_id,'x',0.85,'y',0.2)::text]
   WHERE id=v_photo_post_id;
  IF (SELECT (photo_tags[2]::jsonb->>'x')::numeric FROM public.posts WHERE id=v_photo_post_id)<>0.85
     OR (SELECT photo_tags[1] FROM public.posts WHERE id=v_photo_post_id)<>'legacy-kept' THEN
    RAISE EXCEPTION 'owner could not reposition a published photo tag';
  END IF;
  UPDATE public.posts SET photo_tags=ARRAY['legacy-kept']::text[], tagged_profile_ids='{}'::uuid[] WHERE id=v_photo_post_id;
  IF (SELECT photo_tags FROM public.posts WHERE id=v_photo_post_id)<>ARRAY['legacy-kept']::text[] THEN
    RAISE EXCEPTION 'removing a positioned tag rewrote an opaque historical text[] entry';
  END IF;
  SELECT count(*) INTO n FROM public.mentions WHERE post_id=v_photo_post_id AND mentioned_user_id=selected_id;
  IF n<>0 THEN RAISE EXCEPTION 'removing a published photo tag did not remove its active mention relation'; END IF;
  BEGIN
    INSERT INTO public.posts(user_id, kind, caption, visibility, tagged_profile_ids, photo_tags)
    VALUES (actor_id, 'video', 'invalid video tag', 'public', ARRAY[selected_id],
            ARRAY[jsonb_build_object('profile_id', selected_id, 'x', 0.5, 'y', 0.5)::text]);
    RAISE EXCEPTION 'video post must not accept direct photo-position tags';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    INSERT INTO public.posts(user_id, kind, caption, visibility, tagged_profile_ids, photo_tags)
    VALUES (actor_id, 'photo', 'missing coordinate', 'public', ARRAY[selected_id],
            ARRAY[jsonb_build_object('profile_id', selected_id, 'x', 0.5)::text]);
    RAISE EXCEPTION 'photo tag with a missing coordinate must be rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    INSERT INTO public.posts(user_id, kind, caption, visibility, tagged_profile_ids, photo_tags)
    VALUES (actor_id, 'photo', 'unselected profile', 'public', ARRAY[selected_id],
            ARRAY[jsonb_build_object('profile_id', similar_id, 'x', 0.5, 'y', 0.5)::text]);
    RAISE EXCEPTION 'photo tag for an unselected profile must be rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    INSERT INTO public.posts(user_id, kind, caption, visibility, tagged_profile_ids)
    VALUES (actor_id, 'text', 'duplicate selected UUID', 'public', ARRAY[selected_id,selected_id]);
    RAISE EXCEPTION 'duplicate selected profile UUIDs must be rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    INSERT INTO public.posts(user_id, kind, caption, visibility, tagged_profile_ids)
    VALUES (actor_id, 'text', 'self selected UUID', 'public', ARRAY[actor_id]);
    RAISE EXCEPTION 'self profile UUID must not be accepted as a mention target';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    INSERT INTO public.posts(user_id, kind, caption, visibility, tagged_profile_ids)
    VALUES (actor_id, 'text', 'nonexistent selected UUID', 'public', ARRAY[gen_random_uuid()]);
    RAISE EXCEPTION 'UUID without a real profile must be rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', selected_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = selected_id AND kind = 'mention' AND public.notifications.post_id = v_post_id;
  IF n <> 1 THEN RAISE EXCEPTION 'expected one deduplicated notification for selected account; got %', n; END IF;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = selected_id AND kind = 'mention' AND public.notifications.post_id = v_photo_post_id;
  IF n <> 1 THEN RAISE EXCEPTION 'photo tag did not trigger selected account notification'; END IF;
END;
$test$;
ROLLBACK;
