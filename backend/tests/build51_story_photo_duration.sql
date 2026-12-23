-- Requires build51_story_photo_duration.sql applied to an isolated local database.
-- Tests the new photo-only field (manual 0 through 15), and confirms legacy video duration
-- constraints remain exactly 1..60 with no mutation of duration_seconds.
BEGIN;
DO $test$
DECLARE
  actor_id uuid := gen_random_uuid();
  bad_photo uuid := gen_random_uuid();
  video_photo_duration uuid := gen_random_uuid();
  bad_video_display uuid := gen_random_uuid();
  before_video_duration double precision;
  after_video_duration double precision;
BEGIN
  INSERT INTO auth.users(id, aud, role, email, email_confirmed_at)
  VALUES (actor_id, 'authenticated', 'authenticated', actor_id || '@build51.test', now());
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', actor_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);

  INSERT INTO public.stories(user_id, kind, visibility, media_url, duration_seconds, photo_display_seconds)
  VALUES (actor_id, 'photo', 'public', 'https://example.test/manual.jpg', NULL, 0),
         (actor_id, 'photo', 'public', 'https://example.test/15.jpg', NULL, 15),
         (actor_id, 'photo', 'public', 'https://example.test/legacy-null.jpg', NULL, NULL),
         (actor_id, 'video', 'public', 'https://example.test/1.mp4', 1, NULL),
         (actor_id, 'video', 'public', 'https://example.test/60.mp4', 60, NULL);
  BEGIN
    INSERT INTO public.stories(id, user_id, kind, visibility, media_url, duration_seconds, photo_display_seconds)
    VALUES (bad_photo, actor_id, 'photo', 'public', 'https://example.test/16.jpg', NULL, 16);
    RAISE EXCEPTION 'photo_display_seconds 16 should have failed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.stories(id, user_id, kind, visibility, media_url, duration_seconds, photo_display_seconds)
    VALUES (video_photo_duration, actor_id, 'photo', 'public', 'https://example.test/legacy-duration.jpg', 60, 0);
  EXCEPTION WHEN check_violation THEN
    RAISE EXCEPTION 'photo display timing must not alter the legacy duration_seconds check';
  END;
  SELECT duration_seconds INTO before_video_duration FROM public.stories
    WHERE media_url='https://example.test/legacy-duration.jpg';
  BEGIN
    INSERT INTO public.stories(id, user_id, kind, visibility, media_url, duration_seconds, photo_display_seconds)
    VALUES (bad_video_display, actor_id, 'video', 'public', 'https://example.test/video-photo-display.mp4', 10, 5);
    RAISE EXCEPTION 'photo_display_seconds must be rejected on videos';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.stories(user_id, kind, visibility, media_url, duration_seconds, photo_display_seconds)
    VALUES (actor_id, 'video', 'public', 'https://example.test/0.mp4', 0, NULL);
    RAISE EXCEPTION 'legacy video duration_seconds 0 should have failed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.stories(user_id, kind, visibility, media_url, duration_seconds, photo_display_seconds)
    VALUES (actor_id, 'video', 'public', 'https://example.test/61.mp4', 61, NULL);
    RAISE EXCEPTION 'legacy video duration_seconds 61 should have failed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  UPDATE public.stories SET photo_display_seconds=15 WHERE media_url='https://example.test/legacy-duration.jpg';
  SELECT duration_seconds INTO after_video_duration FROM public.stories
    WHERE media_url='https://example.test/legacy-duration.jpg';
  IF before_video_duration IS DISTINCT FROM after_video_duration OR after_video_duration<>60 THEN
    RAISE EXCEPTION 'photo display update changed a pre-existing duration_seconds value';
  END IF;
END;
$test$;
ROLLBACK;
