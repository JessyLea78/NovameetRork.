-- PROPOSED DATA-GUARDED ROLLBACK for 57_story_conversation_replies.
-- Never run against production without a separate reviewed recovery plan.
-- Does not delete story_replies rows or messages; the additive table is retained if it was
-- created by the up migration. Story context on messages and owner denormalization are removed.
BEGIN;

DO $safe_drop$
BEGIN
  IF EXISTS (SELECT 1 FROM public.story_reply_drafts) THEN
    RAISE EXCEPTION 'story_reply_drafts contains user data; export/retain it before rollback';
  END IF;
  IF EXISTS (SELECT 1 FROM public.messages WHERE story_id IS NOT NULL) THEN
    RAISE EXCEPTION 'messages contain Story context; retain story_id or export it before rollback';
  END IF;
END;
$safe_drop$;
DROP POLICY IF EXISTS "story reply drafts own read" ON public.story_reply_drafts;
DROP POLICY IF EXISTS "story reply drafts own insert" ON public.story_reply_drafts;
DROP POLICY IF EXISTS "story reply drafts own update" ON public.story_reply_drafts;
DROP POLICY IF EXISTS "story reply drafts own delete" ON public.story_reply_drafts;
DROP TABLE IF EXISTS public.story_reply_drafts;

DROP POLICY IF EXISTS "story linked DM participants read" ON public.stories;
DROP FUNCTION IF EXISTS public.can_read_linked_story_dm_context(uuid, uuid);

DROP TRIGGER IF EXISTS messages_story_context_guard ON public.messages;
DROP FUNCTION IF EXISTS public.guard_message_story_context();
REVOKE INSERT (story_id) ON public.messages FROM authenticated;
ALTER TABLE public.messages DROP COLUMN IF EXISTS story_id;

DROP POLICY IF EXISTS "story replies read" ON public.story_replies;
CREATE POLICY "story replies read" ON public.story_replies
  FOR SELECT TO authenticated
  USING (
    user_id = (SELECT public.acting_uid())
    OR EXISTS (SELECT 1 FROM public.stories s
                WHERE s.id = story_replies.story_id
                  AND s.user_id = (SELECT public.acting_uid()))
  );

DROP POLICY IF EXISTS "story replies insert" ON public.story_replies;
CREATE POLICY "story replies insert" ON public.story_replies
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = (SELECT public.acting_uid())
    AND EXISTS (SELECT 1 FROM public.stories s
                 WHERE s.id = story_replies.story_id AND s.expires_at > now())
  );

DROP TRIGGER IF EXISTS story_reply_owner_fill ON public.story_replies;
DROP FUNCTION IF EXISTS public.fill_story_reply_owner();
DROP INDEX IF EXISTS public.story_replies_owner_sender_time_idx;
ALTER TABLE public.story_replies DROP COLUMN IF EXISTS story_owner_id;
COMMIT;
