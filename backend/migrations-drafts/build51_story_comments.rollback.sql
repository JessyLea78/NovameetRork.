-- Guarded rollback for build51_story_comments.sql.
-- Does not discard comments, notification destinations, or referenced audio.
-- For remote databases this is never an authorization to execute; obtain explicit approval first.
BEGIN;
DO $safe_rollback$
BEGIN
  IF to_regclass('public.story_comments') IS NULL
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                     WHERE table_schema='public' AND table_name='notifications'
                       AND column_name='story_comment_id') THEN
    RAISE EXCEPTION 'Build 51 Story comments are not installed; refusing an unpaired rollback';
  END IF;
  IF EXISTS (SELECT 1 FROM public.story_comments) THEN
    RAISE EXCEPTION 'Story comments exist; export/retain them before rollback';
  END IF;
  IF EXISTS (SELECT 1 FROM public.notifications
              WHERE story_id IS NOT NULL OR story_comment_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Story comment notification destinations exist; retain/export them before rollback';
  END IF;
  IF to_regprocedure('public.can_view_story_discussion(uuid)') IS NULL
     OR to_regprocedure('public.can_read_story_comment_audio(text)') IS NULL
     OR to_regprocedure('public.notify_story_comment()') IS NULL THEN
    RAISE EXCEPTION 'partial Story comment function set; inspect schema before rollback';
  END IF;
END;
$safe_rollback$;

DROP TRIGGER IF EXISTS story_comments_notify ON public.story_comments;
DROP FUNCTION IF EXISTS public.notify_story_comment();
DROP POLICY IF EXISTS "private Story comment audio read" ON storage.objects;
DROP FUNCTION IF EXISTS public.can_read_story_comment_audio(text);
DROP POLICY IF EXISTS story_comments_delete_own ON public.story_comments;
DROP POLICY IF EXISTS story_comments_insert_visible ON public.story_comments;
DROP POLICY IF EXISTS story_comments_read_visible ON public.story_comments;
DROP FUNCTION IF EXISTS public.can_view_story_discussion(uuid);
REVOKE INSERT (story_id, user_id, body, media_path, media_bucket, media_duration)
  ON public.story_comments FROM authenticated;
ALTER TABLE public.notifications DROP COLUMN story_comment_id;
ALTER TABLE public.notifications DROP COLUMN story_id;
DROP TABLE public.story_comments;
COMMIT;
