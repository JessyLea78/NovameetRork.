-- 2026-12-15 — OWNER admin center reads: founders list and recent moderation reports.
-- Additive and reversible. Both reads require OWNER + aal2 (assert_owner()).
-- Note: app_roles is readable by every signed-in user (migration 16) and reports is
-- readable only by its reporter, so these two SECURITY DEFINER functions are the
-- owner-only paths used by the admin screen. No row is modified or deleted here.
BEGIN;

CREATE OR REPLACE FUNCTION public.owner_founders() RETURNS TABLE(
  user_id uuid, role text, founder_number integer, granted_at timestamptz,
  username text, display_name text, avatar_url text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
    SELECT r.user_id, r.role, r.founder_number, r.granted_at,
           p.username, p.display_name, p.avatar_url
    FROM app_roles r
    LEFT JOIN profiles p ON p.id = r.user_id
    ORDER BY r.founder_number;
END $$;

CREATE OR REPLACE FUNCTION public.owner_recent_reports(p_limit integer DEFAULT 30)
RETURNS TABLE(
  id uuid, created_at timestamptz, reason text, reporter_id uuid,
  reporter_username text, reporter_display_name text,
  target_user_id uuid, target_username text,
  target_post_id uuid, target_comment_id uuid)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
    SELECT rep.id, rep.created_at, rep.reason, rep.reporter_id,
           rp.username, rp.display_name,
           rep.target_user_id, tp.username,
           rep.target_post_id, rep.target_comment_id
    FROM reports rep
    LEFT JOIN profiles rp ON rp.id = rep.reporter_id
    LEFT JOIN profiles tp ON tp.id = rep.target_user_id
    ORDER BY rep.created_at DESC
    LIMIT greatest(1, least(coalesce(p_limit, 30), 100));
END $$;

REVOKE ALL ON FUNCTION public.owner_founders(), public.owner_recent_reports(integer)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_founders(), public.owner_recent_reports(integer)
  TO authenticated;

COMMIT;

-- ROLLBACK (manual):
-- DROP FUNCTION IF EXISTS public.owner_recent_reports(integer);
-- DROP FUNCTION IF EXISTS public.owner_founders();
