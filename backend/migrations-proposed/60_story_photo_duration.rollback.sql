-- PROPOSED DATA-GUARDED ROLLBACK for 60_story_photo_duration.
-- Never run against production without a separate reviewed recovery plan.
-- This removes only the new photo_display_seconds field; legacy duration_seconds is untouched.
BEGIN;
DO $safe_rollback$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public'
                 AND table_name='stories' AND column_name='photo_display_seconds')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.stories'::regclass
                    AND conname='stories_photo_display_seconds_check') THEN
    RAISE EXCEPTION 'Build 51 photo display-time field is incomplete or absent; refusing unpaired rollback';
  END IF;
  IF EXISTS (SELECT 1 FROM public.stories WHERE photo_display_seconds IS NOT NULL) THEN
    RAISE EXCEPTION 'Stories contain persisted photo_display_seconds; export/retain values before rollback';
  END IF;
END;
$safe_rollback$;
REVOKE INSERT (photo_display_seconds) ON public.stories FROM authenticated;
ALTER TABLE public.stories
  DROP CONSTRAINT stories_photo_display_seconds_check,
  DROP COLUMN photo_display_seconds;
COMMIT;
