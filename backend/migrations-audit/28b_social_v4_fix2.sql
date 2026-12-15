-- 2026-12-15 — Social V4 fix 2: allow collab notification kinds.
-- Rollback: restore previous notifications_kind_check (see 28 rollback note).
BEGIN;
ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_kind_check;
ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check
  CHECK (kind = ANY (ARRAY['follow','like','comment','mention','message','story','live','invite','call','world','match','founder_welcome','live_cohost','collab_invite','collab_response']));
COMMIT;
