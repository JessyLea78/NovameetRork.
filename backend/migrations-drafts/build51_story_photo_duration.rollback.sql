-- Rollback for build51_story_photo_duration.sql; restores migrations-audit/14_social_2026.sql.
-- A persisted manual duration of 0 prevents the old check from validating; inspect and
-- convert those rows to NULL or a positive duration before applying this rollback.
BEGIN;
DO $safe_rollback$
DECLARE definition text;
BEGIN
  IF to_regclass('public.stories') IS NULL THEN
    RAISE EXCEPTION 'public.stories is missing; refusing an unpaired rollback';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO definition
    FROM pg_constraint
   WHERE conrelid='public.stories'::regclass AND conname='stories_music_check' AND contype='c';
  IF definition IS NULL OR position('duration_seconds >= (0)::double precision' IN lower(definition)) = 0 THEN
    RAISE EXCEPTION 'Build 51 story duration constraint is not installed; refusing to replace an unknown check';
  END IF;
  IF EXISTS (SELECT 1 FROM public.stories WHERE kind='photo' AND duration_seconds=0) THEN
    RAISE EXCEPTION 'photo Stories have manual duration 0; convert those rows to NULL or a positive duration before rollback';
  END IF;
END;
$safe_rollback$;
ALTER TABLE public.stories DROP CONSTRAINT stories_music_check;
ALTER TABLE public.stories ADD CONSTRAINT stories_music_check CHECK (
  (music_url IS NULL OR music_url ~ '^https://')
  AND (music_path IS NULL OR split_part(music_path, '/', 1) = user_id::text)
  AND (music_title IS NULL OR char_length(music_title) <= 80)
  AND music_start >= 0
  AND music_volume BETWEEN 0 AND 1
  AND original_volume BETWEEN 0 AND 1
  AND (duration_seconds IS NULL OR duration_seconds BETWEEN 1 AND 60)
  AND (clip_start IS NULL OR clip_start >= 0)
);
COMMIT;
