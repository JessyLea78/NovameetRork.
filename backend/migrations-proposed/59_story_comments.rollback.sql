-- PROPOSED DATA-GUARDED ROLLBACK for 59_story_comments.
-- Never run against production without a separate reviewed recovery plan.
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
              WHERE story_id IS NOT NULL OR story_comment_id IS NOT NULL OR kind='story_comment') THEN
    RAISE EXCEPTION 'Story comment notification destinations/events exist; retain/export them before rollback';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid='public.notifications'::regclass
                 AND c.conname='notifications_kind_check'
                 AND pg_get_constraintdef(c.oid) LIKE '%story_comment%') THEN
    RAISE EXCEPTION 'story_comment notification kind is not installed in the expected constraint';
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
DO $restore_kind$
DECLARE old_values text[]; restored_values text[]; definition text; array_match text[];
BEGIN
  SELECT pg_get_constraintdef(c.oid) INTO definition
    FROM pg_constraint c WHERE c.conrelid='public.notifications'::regclass
      AND c.conname='notifications_kind_check';
  array_match := regexp_match(definition, '''\{([^}]*)\}''::text\[\]');
  IF array_match IS NOT NULL THEN
    old_values := string_to_array(array_match[1], ',');
  ELSE
    SELECT ARRAY(SELECT DISTINCT captures[1]
                  FROM regexp_matches(definition, '''([^'']+)''', 'g') AS matches(captures)
                 ORDER BY captures[1]) INTO old_values;
  END IF;
  IF old_values IS NULL OR NOT ('story_comment'=ANY(old_values)) THEN
    RAISE EXCEPTION 'could not safely parse notifications_kind_check; refusing to remove Story kind';
  END IF;
  SELECT ARRAY(SELECT value FROM unnest(old_values) AS valueset(value)
                WHERE value<>'story_comment' ORDER BY value) INTO restored_values;
  ALTER TABLE public.notifications DROP CONSTRAINT notifications_kind_check;
  EXECUTE format('ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check CHECK (kind = ANY (%L::text[]))', restored_values);
END;
$restore_kind$;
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
