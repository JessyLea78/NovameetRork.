-- PROPOSED VERSIONED MIGRATION 57_story_conversation_replies: Build 52 compatibility/features.
-- Additive only; not yet applied to any Supabase project.
-- Target baseline is repository migrations through 55; verify against the exact
-- Primary project migration history and schema before any production application.
-- Local PostgreSQL 17 regression suite: ci/local-pg/test_build52_migrations.sh.
-- UNNUMBERED BUILD 51 MIGRATION DRAFT — NOT APPLIED.
-- Requires official schema review and local SQL/RLS testing before assigning a sequence.
-- No remote Supabase project is targeted by this draft.
--
-- New Story replies are stored as ONE canonical messages row, with story_id for a durable
-- chat preview and normal conversation realtime/push. Legacy story_replies stay readable in
-- their original table and are rendered into the same chat timeline; new replies are never
-- dual-written there. Voice media uses the existing private DM bucket and audio message path.

BEGIN;

-- This is a non-numbered first-apply draft, not an idempotent migration. Fail closed on
-- collisions so its rollback can never mistake pre-existing schema/data for its own objects.
DO $preflight$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'story_replies' AND column_name = 'story_owner_id') THEN
    RAISE EXCEPTION 'build51: story_replies.story_owner_id already exists; audit schema before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'messages' AND column_name = 'story_id') THEN
    RAISE EXCEPTION 'build51: messages.story_id already exists; audit schema before applying';
  END IF;
  IF to_regclass('public.story_reply_drafts') IS NOT NULL THEN
    RAISE EXCEPTION 'build51: story_reply_drafts already exists; audit schema before applying';
  END IF;
  IF to_regclass('public.story_replies') IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public'
                   AND table_name='story_replies' AND column_name IN ('story_id','user_id','body','created_at')
                   GROUP BY table_name HAVING count(*)=4) THEN
      RAISE EXCEPTION 'build51: existing story_replies columns differ from audited migration 46';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid='public.story_replies'::regclass AND relrowsecurity) THEN
      RAISE EXCEPTION 'build51: existing story_replies table has RLS disabled';
    END IF;
    IF (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='story_replies') <> 3
       OR NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='story_replies'
          AND policyname='story replies read' AND cmd='SELECT' AND 'authenticated'=ANY(roles)
          AND lower(coalesce(qual,'')) LIKE '%user_id%' AND lower(coalesce(qual,'')) LIKE '%stories%')
       OR NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='story_replies'
          AND policyname='story replies insert' AND cmd='INSERT' AND 'authenticated'=ANY(roles)
          AND lower(coalesce(with_check,'')) LIKE '%user_id%' AND lower(coalesce(with_check,'')) LIKE '%expires_at%')
       OR NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='story_replies'
          AND policyname='story replies delete' AND cmd='DELETE' AND 'authenticated'=ANY(roles)
          AND lower(coalesce(qual,'')) LIKE '%user_id%') THEN
      RAISE EXCEPTION 'build51: legacy story_replies RLS policy set differs from audited migration 46; inspect before replacement';
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='stories'
             AND policyname='story linked DM participants read') THEN
    RAISE EXCEPTION 'build51: story linked DM policy name already exists; inspect before replacement';
  END IF;
  IF to_regprocedure('public.fill_story_reply_owner()') IS NOT NULL
     OR to_regprocedure('public.can_read_linked_story_dm_context(uuid,uuid)') IS NOT NULL
     OR to_regprocedure('public.guard_message_story_context()') IS NOT NULL THEN
    RAISE EXCEPTION 'build51: Story reply helper function collision; audit before applying';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE NOT tgisinternal
             AND tgname IN ('story_reply_owner_fill','messages_story_context_guard')) THEN
    RAISE EXCEPTION 'build51: Story reply trigger collision; audit before applying';
  END IF;
  IF to_regclass('public.story_replies_owner_sender_time_idx') IS NOT NULL
     OR to_regclass('public.story_reply_drafts_updated_idx') IS NOT NULL THEN
    RAISE EXCEPTION 'build51: Story reply index collision; audit before applying';
  END IF;
END;
$preflight$;

-- Migration 46 may be absent in some environments. Create its additive table only if missing.
CREATE TABLE IF NOT EXISTS public.story_replies (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  story_id uuid NOT NULL REFERENCES public.stories(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (length(btrim(body)) BETWEEN 1 AND 500),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS story_replies_story_idx ON public.story_replies (story_id, created_at DESC);
CREATE INDEX IF NOT EXISTS story_replies_user_idx ON public.story_replies (user_id, created_at DESC);

-- Denormalize the Story owner so a conversation can retrieve legacy rows after expiry,
-- without joining through the Story SELECT policy (which intentionally hides expired stories
-- from non-owners). Backfill is additive; no old reply text/notification is rewritten.
ALTER TABLE public.story_replies
  ADD COLUMN story_owner_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE;
UPDATE public.story_replies r
   SET story_owner_id = s.user_id
  FROM public.stories s
 WHERE s.id = r.story_id AND r.story_owner_id IS DISTINCT FROM s.user_id;
DO $verify$
BEGIN
  IF EXISTS (SELECT 1 FROM public.story_replies WHERE story_owner_id IS NULL) THEN
    RAISE EXCEPTION 'build51: story_replies contains rows whose parent Story cannot be resolved';
  END IF;
END;
$verify$;
ALTER TABLE public.story_replies ALTER COLUMN story_owner_id SET NOT NULL;
CREATE FUNCTION public.fill_story_reply_owner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE owner_id uuid;
BEGIN
  SELECT s.user_id INTO owner_id
    FROM public.stories s WHERE s.id = NEW.story_id;
  IF owner_id IS NULL THEN
    RAISE EXCEPTION 'story_not_found';
  END IF;
  NEW.story_owner_id := owner_id;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.fill_story_reply_owner() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER story_reply_owner_fill
  BEFORE INSERT ON public.story_replies
  FOR EACH ROW EXECUTE FUNCTION public.fill_story_reply_owner();
CREATE INDEX IF NOT EXISTS story_replies_owner_sender_time_idx
  ON public.story_replies (story_owner_id, user_id, created_at, id);
DO $realtime$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'story_replies') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.story_replies;
  END IF;
END;
$realtime$;

-- Private server copy for cross-device text and voice drafts. Audio objects stay under the
-- owner's private-media/<uid>/story-drafts/ path; the existing storage policies keep reads owner-only.
CREATE TABLE public.story_reply_drafts (
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  story_id uuid NOT NULL REFERENCES public.stories(id) ON DELETE CASCADE,
  body text NOT NULL DEFAULT '' CHECK (char_length(body) <= 500),
  audio_path text CHECK (audio_path IS NULL OR split_part(audio_path, '/', 1) = user_id::text),
  audio_duration real CHECK (audio_duration IS NULL OR audio_duration BETWEEN 0.5 AND 60),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, story_id),
  CHECK (body <> '' OR audio_path IS NOT NULL),
  CHECK ((audio_path IS NULL) = (audio_duration IS NULL))
);
CREATE INDEX IF NOT EXISTS story_reply_drafts_updated_idx
  ON public.story_reply_drafts (user_id, updated_at DESC);
ALTER TABLE public.story_reply_drafts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.story_reply_drafts FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.story_reply_drafts TO authenticated;
GRANT UPDATE (body, audio_path, audio_duration, updated_at) ON public.story_reply_drafts TO authenticated;
DROP POLICY IF EXISTS "story reply drafts own read" ON public.story_reply_drafts;
CREATE POLICY "story reply drafts own read" ON public.story_reply_drafts
  FOR SELECT TO authenticated USING (user_id = (SELECT public.acting_uid()));
DROP POLICY IF EXISTS "story reply drafts own insert" ON public.story_reply_drafts;
CREATE POLICY "story reply drafts own insert" ON public.story_reply_drafts
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = (SELECT public.acting_uid())
    AND EXISTS (SELECT 1 FROM public.stories s
                 WHERE s.id = story_reply_drafts.story_id
                   AND s.user_id <> (SELECT public.acting_uid())
                   AND s.expires_at > now()
                   AND (
                     (s.visibility = 'close_friends' AND EXISTS (
                       SELECT 1 FROM public.close_friends cf
                        WHERE cf.owner_id = s.user_id AND cf.friend_id = (SELECT public.acting_uid())))
                     OR (s.visibility <> 'close_friends' AND public.can_view_content(s.user_id, s.visibility))
                   )
                   AND NOT public.is_blocked_between(s.user_id, (SELECT public.acting_uid())))
  );
DROP POLICY IF EXISTS "story reply drafts own update" ON public.story_reply_drafts;
CREATE POLICY "story reply drafts own update" ON public.story_reply_drafts
  FOR UPDATE TO authenticated
  USING (user_id = (SELECT public.acting_uid()))
  WITH CHECK (
    user_id = (SELECT public.acting_uid())
    AND EXISTS (SELECT 1 FROM public.stories s
                 WHERE s.id = story_reply_drafts.story_id
                   AND s.user_id <> (SELECT public.acting_uid())
                   AND s.expires_at > now()
                   AND (
                     (s.visibility = 'close_friends' AND EXISTS (
                       SELECT 1 FROM public.close_friends cf
                        WHERE cf.owner_id = s.user_id AND cf.friend_id = (SELECT public.acting_uid())))
                     OR (s.visibility <> 'close_friends' AND public.can_view_content(s.user_id, s.visibility))
                   )
                   AND NOT public.is_blocked_between(s.user_id, (SELECT public.acting_uid())))
  );
DROP POLICY IF EXISTS "story reply drafts own delete" ON public.story_reply_drafts;
CREATE POLICY "story reply drafts own delete" ON public.story_reply_drafts
  FOR DELETE TO authenticated USING (user_id = (SELECT public.acting_uid()));

ALTER TABLE public.story_replies ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.story_replies FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.story_replies TO authenticated;
DROP POLICY IF EXISTS "story replies read" ON public.story_replies;
CREATE POLICY "story replies read" ON public.story_replies
  FOR SELECT TO authenticated
  USING (user_id = (SELECT public.acting_uid()) OR story_owner_id = (SELECT public.acting_uid()));
DROP POLICY IF EXISTS "story replies insert" ON public.story_replies;
CREATE POLICY "story replies insert" ON public.story_replies
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = (SELECT public.acting_uid())
    AND story_owner_id <> (SELECT public.acting_uid())
    AND EXISTS (SELECT 1 FROM public.stories s
                 WHERE s.id = story_replies.story_id
                   AND s.user_id = story_replies.story_owner_id
                   AND s.expires_at > now()
                   AND (
                     (s.visibility = 'close_friends' AND EXISTS (
                       SELECT 1 FROM public.close_friends cf
                        WHERE cf.owner_id = s.user_id AND cf.friend_id = (SELECT public.acting_uid())))
                     OR (s.visibility <> 'close_friends' AND public.can_view_content(s.user_id, s.visibility))
                   )
                   AND NOT public.is_blocked_between(s.user_id, (SELECT public.acting_uid())))
  );
DROP POLICY IF EXISTS "story replies delete" ON public.story_replies;
CREATE POLICY "story replies delete" ON public.story_replies
  FOR DELETE TO authenticated USING (user_id = (SELECT public.acting_uid()));

ALTER TABLE public.messages
  ADD COLUMN story_id uuid REFERENCES public.stories(id) ON DELETE SET NULL;
GRANT INSERT (story_id) ON public.messages TO authenticated;

-- Keep the photo/author preview readable from either side of the exact direct conversation,
-- even after expiry. This does not make a Story discoverable elsewhere; only a validated
-- Story-linked message and its two existing participants grant this narrow access. The helper
-- is SECURITY DEFINER to avoid accidental RLS recursion through messages/membership tables.
CREATE FUNCTION public.can_read_linked_story_dm_context(p_story_id uuid, p_owner_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.messages m
      JOIN public.conversations c ON c.id = m.conversation_id AND c.kind = 'direct'
      JOIN public.conversation_members sender_member
        ON sender_member.conversation_id = c.id AND sender_member.user_id = m.sender_id
      JOIN public.conversation_members owner_member
        ON owner_member.conversation_id = c.id AND owner_member.user_id = p_owner_id
      JOIN public.conversation_members viewer_member
        ON viewer_member.conversation_id = c.id AND viewer_member.user_id = (SELECT public.acting_uid())
     WHERE m.story_id = p_story_id
       AND m.sender_id <> p_owner_id
       AND ((m.sender_id = (SELECT public.acting_uid()) AND p_owner_id = owner_member.user_id)
         OR (p_owner_id = (SELECT public.acting_uid()) AND m.sender_id = sender_member.user_id))
       AND NOT public.is_blocked_between(p_owner_id, (SELECT public.acting_uid()))
       AND (SELECT count(*) FROM public.conversation_members cm WHERE cm.conversation_id = c.id) = 2
  ) OR EXISTS (
    -- Migration-46 replies have no canonical message row. Let only the two users in their
    -- existing direct conversation view that specific expired Story preview in chat.
    SELECT 1
      FROM public.story_replies r
      JOIN public.conversations c ON c.kind = 'direct'
      JOIN public.conversation_members owner_member
        ON owner_member.conversation_id = c.id AND owner_member.user_id = p_owner_id
      JOIN public.conversation_members replier_member
        ON replier_member.conversation_id = c.id AND replier_member.user_id = r.user_id
     WHERE r.story_id = p_story_id
       AND r.story_owner_id = p_owner_id
       AND r.user_id <> p_owner_id
       AND ((r.user_id = (SELECT public.acting_uid())) OR p_owner_id = (SELECT public.acting_uid()))
       AND NOT public.is_blocked_between(p_owner_id, r.user_id)
       AND (SELECT count(*) FROM public.conversation_members cm WHERE cm.conversation_id = c.id) = 2
  );
$$;
REVOKE ALL ON FUNCTION public.can_read_linked_story_dm_context(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_read_linked_story_dm_context(uuid, uuid) TO authenticated;
DROP POLICY IF EXISTS "story linked DM participants read" ON public.stories;
CREATE POLICY "story linked DM participants read" ON public.stories
  FOR SELECT TO authenticated
  USING (public.can_read_linked_story_dm_context(id, user_id));

-- A message may carry Story context only when it is a direct message from a viewer to the
-- Story owner, while the Story remains replyable and visible to the sender. This closes the
-- opportunity for a caller to forge a Story preview in an unrelated/group conversation.
CREATE FUNCTION public.guard_message_story_context()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.story_id IS NULL THEN RETURN NEW; END IF;
  IF NEW.sender_id IS DISTINCT FROM public.acting_uid() THEN
    RAISE EXCEPTION 'story_reply_sender_mismatch' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1
      FROM public.stories s
      JOIN public.conversations c ON c.id = NEW.conversation_id AND c.kind = 'direct'
      JOIN public.conversation_members sender_member
        ON sender_member.conversation_id = c.id AND sender_member.user_id = NEW.sender_id
      JOIN public.conversation_members owner_member
        ON owner_member.conversation_id = c.id AND owner_member.user_id = s.user_id
     WHERE s.id = NEW.story_id
       AND s.user_id <> NEW.sender_id
       AND s.expires_at > now()
       AND (
         (s.visibility = 'close_friends' AND EXISTS (
           SELECT 1 FROM public.close_friends cf WHERE cf.owner_id = s.user_id AND cf.friend_id = NEW.sender_id))
         OR (s.visibility <> 'close_friends' AND public.can_view_content(s.user_id, s.visibility))
       )
       AND NOT public.is_blocked_between(s.user_id, NEW.sender_id)
       AND (SELECT count(*) FROM public.conversation_members cm WHERE cm.conversation_id = c.id) = 2
  ) THEN
    RAISE EXCEPTION 'invalid_story_reply_context' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.story_reply_drafts
   WHERE user_id = NEW.sender_id AND story_id = NEW.story_id;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_message_story_context() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER messages_story_context_guard
  BEFORE INSERT OR UPDATE OF story_id, conversation_id, sender_id ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.guard_message_story_context();

COMMIT;
