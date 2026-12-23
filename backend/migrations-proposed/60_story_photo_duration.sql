-- PROPOSED VERSIONED MIGRATION 60_story_photo_duration: Build 52 compatibility/features.
-- Additive only; not yet applied to any Supabase project.
-- Target baseline is repository migrations through 55; verify against the exact
-- Primary project migration history and schema before any production application.
-- Local PostgreSQL 17 regression suite: ci/local-pg/test_build51_drafts.sh.
-- UNNUMBERED BUILD 51 DRAFT — separate photo display time from video duration.
-- NULL photo_display_seconds preserves the historic 5-second photo behavior in the client.
-- duration_seconds and stories_music_check are deliberately left unchanged.
BEGIN;
DO $preflight$
DECLARE definition text;
BEGIN
  IF to_regclass('public.stories') IS NULL THEN
    RAISE EXCEPTION 'public.stories is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='stories'
                AND column_name='photo_display_seconds') THEN
    RAISE EXCEPTION 'photo_display_seconds already exists; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.stories'::regclass
             AND conname='stories_photo_display_seconds_check') THEN
    RAISE EXCEPTION 'photo display-time constraint collision; audit before applying';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO definition
    FROM pg_constraint
   WHERE conrelid='public.stories'::regclass AND conname='stories_music_check' AND contype='c';
  IF definition IS NULL
     OR lower(definition) NOT LIKE '%duration_seconds%'
     OR lower(definition) NOT LIKE '%music_url%'
     OR lower(definition) NOT LIKE '%music_path%'
     OR lower(definition) NOT LIKE '%clip_start%'
     OR lower(definition) NOT LIKE '%music_volume%' THEN
    RAISE EXCEPTION 'stories_music_check differs from the audited baseline; do not replace it';
  END IF;
  IF position('duration_seconds >= (0)::double precision' IN lower(definition)) > 0 THEN
    RAISE EXCEPTION 'legacy Build 51 draft altered duration_seconds; review/restore the baseline manually first';
  END IF;
END;
$preflight$;

ALTER TABLE public.stories ADD COLUMN photo_display_seconds real;
ALTER TABLE public.stories
  ADD CONSTRAINT stories_photo_display_seconds_check
  CHECK (photo_display_seconds IS NULL
      OR (kind='photo' AND photo_display_seconds BETWEEN 0 AND 15));
GRANT INSERT (photo_display_seconds) ON public.stories TO authenticated;
COMMIT;
