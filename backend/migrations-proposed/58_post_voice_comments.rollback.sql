-- PROPOSED DATA-GUARDED ROLLBACK for 58_post_voice_comments.
-- Never run against production without a separate reviewed recovery plan.
-- Refuses destructive cleanup while any comment still references uploaded audio.
BEGIN;
DO $safe_drop$
BEGIN
  IF EXISTS (SELECT 1 FROM public.comments WHERE media_path IS NOT NULL) THEN
    RAISE EXCEPTION 'voice comments still reference media; export/clean them before rollback';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.comments'::regclass
                 AND conname='comments_voice_content_check') THEN
    RAISE EXCEPTION 'Build 51 audio-or-text content constraint is missing; refusing an unpaired rollback';
  END IF;
END;
$safe_drop$;
DROP POLICY IF EXISTS "private post comment audio delete" ON storage.objects;
DROP FUNCTION IF EXISTS public.can_delete_post_comment_audio(text);
DROP POLICY IF EXISTS "private post comment audio read" ON storage.objects;
DROP FUNCTION IF EXISTS public.can_read_post_comment_audio(text);
REVOKE INSERT (media_path, media_bucket, media_duration) ON public.comments FROM authenticated;
ALTER TABLE public.comments
  DROP CONSTRAINT comments_voice_content_check,
  DROP CONSTRAINT comments_voice_media_owner_check,
  DROP CONSTRAINT comments_voice_media_shape_check,
  DROP COLUMN media_path,
  DROP COLUMN media_bucket,
  DROP COLUMN media_duration;
COMMIT;
