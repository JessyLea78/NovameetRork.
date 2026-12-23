-- UNNUMBERED BUILD 51 MIGRATION DRAFT — NOT APPLIED.
-- Review against the official production schema before sequencing or use.
-- Only new/updated photo-story rows are constrained to 0..15 seconds (0 means manual).
-- NOT VALID intentionally preserves any legacy rows outside the new range without rewriting
-- data; PostgreSQL still enforces this CHECK on every new or updated row. Non-photo remains 1..60.

BEGIN;
DO $preflight$
DECLARE definition text;
BEGIN
  IF to_regclass('public.stories') IS NULL THEN
    RAISE EXCEPTION 'public.stories is missing';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO definition
    FROM pg_constraint
   WHERE conrelid='public.stories'::regclass AND conname='stories_music_check' AND contype='c';
  IF definition IS NULL THEN
    RAISE EXCEPTION 'stories_music_check is missing; audit the baseline before applying';
  END IF;
  IF NOT (lower(definition) LIKE '%duration_seconds%'
      AND lower(definition) LIKE '%music_url%'
      AND lower(definition) LIKE '%music_path%'
      AND lower(definition) LIKE '%clip_start%'
      AND lower(definition) LIKE '%music_volume%') THEN
    RAISE EXCEPTION 'stories_music_check differs from the expected social baseline; audit before replacing';
  END IF;
  IF position('duration_seconds >= (0)::double precision' IN lower(definition)) > 0 THEN
    RAISE EXCEPTION 'Build 51 photo-duration check already appears installed; audit before reapplying';
  END IF;
END;
$preflight$;
ALTER TABLE public.stories DROP CONSTRAINT stories_music_check;
ALTER TABLE public.stories ADD CONSTRAINT stories_music_check CHECK (
  (music_url IS NULL OR music_url ~ '^https://')
  AND (music_path IS NULL OR split_part(music_path, '/', 1) = user_id::text)
  AND (music_title IS NULL OR char_length(music_title) <= 80)
  AND music_start >= 0
  AND music_volume BETWEEN 0 AND 1
  AND original_volume BETWEEN 0 AND 1
  AND (
    duration_seconds IS NULL
    OR (kind = 'photo' AND duration_seconds BETWEEN 0 AND 15)
    OR (kind <> 'photo' AND duration_seconds BETWEEN 1 AND 60)
  )
  AND (clip_start IS NULL OR clip_start >= 0)
) NOT VALID;
COMMIT;
