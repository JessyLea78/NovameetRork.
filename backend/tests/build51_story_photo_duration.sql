-- Requires build51_story_photo_duration.sql applied to an isolated local database.
-- Validates photo 0/15 and unchanged non-photo 1..60 enforcement; all data is rolled back.
BEGIN;
DO $test$
DECLARE
  actor_id uuid := gen_random_uuid();
  bad_photo uuid := gen_random_uuid();
  bad_video uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, aud, role, email, email_confirmed_at)
  VALUES (actor_id, 'authenticated', 'authenticated', actor_id || '@build51.test', now());
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', actor_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);

  INSERT INTO public.stories(user_id, kind, visibility, media_url, duration_seconds)
  VALUES (actor_id, 'photo', 'public', 'https://example.test/manual.jpg', 0),
         (actor_id, 'photo', 'public', 'https://example.test/15.jpg', 15),
         (actor_id, 'video', 'public', 'https://example.test/1.mp4', 1),
         (actor_id, 'video', 'public', 'https://example.test/60.mp4', 60);

  BEGIN
    INSERT INTO public.stories(id, user_id, kind, visibility, media_url, duration_seconds)
    VALUES (bad_photo, actor_id, 'photo', 'public', 'https://example.test/16.jpg', 16);
    RAISE EXCEPTION 'photo duration 16 should have failed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.stories(id, user_id, kind, visibility, media_url, duration_seconds)
    VALUES (bad_video, actor_id, 'video', 'public', 'https://example.test/0.mp4', 0);
    RAISE EXCEPTION 'video duration 0 should have failed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END;
$test$;
ROLLBACK;
