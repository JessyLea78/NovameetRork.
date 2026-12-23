-- Rollback for unnumbered build51_post_voice_comments.sql.
-- Refuses destructive cleanup while any comment still references uploaded audio.
BEGIN;
DO $safe_drop$
BEGIN
  IF EXISTS (SELECT 1 FROM public.comments WHERE media_path IS NOT NULL) THEN
    RAISE EXCEPTION 'voice comments still reference media; export/clean them before rollback';
  END IF;
END;
$safe_drop$;
DROP POLICY IF EXISTS "private post comment audio delete" ON storage.objects;
DROP FUNCTION IF EXISTS public.can_delete_post_comment_audio(text);
DROP POLICY IF EXISTS "private post comment audio read" ON storage.objects;
DROP FUNCTION IF EXISTS public.can_read_post_comment_audio(text);
REVOKE INSERT (media_path, media_bucket, media_duration) ON public.comments FROM authenticated;
ALTER TABLE public.comments
  DROP CONSTRAINT IF EXISTS comments_voice_media_owner_check,
  DROP CONSTRAINT IF EXISTS comments_voice_media_shape_check,
  DROP COLUMN IF EXISTS media_path,
  DROP COLUMN IF EXISTS media_bucket,
  DROP COLUMN IF EXISTS media_duration;
COMMIT;
