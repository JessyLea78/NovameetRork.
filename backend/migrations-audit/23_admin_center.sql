-- 2026-12-15 — NovaMeet OWNER admin center: overview, user search & suspension, founder invitations
-- list, certification review, own sessions/audit log, editorial calendar rescheduling.
-- Additive and reversible. Every RPC calls assert_owner() (OWNER + aal2 TOTP session).
-- No existing policy is altered: suspension enforcement is added as RESTRICTIVE INSERT policies.
BEGIN;

-- ---------- Suspensions (additive table) ----------
CREATE TABLE IF NOT EXISTS public.user_suspensions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  reason text CHECK (reason IS NULL OR char_length(reason) <= 500),
  suspended_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  lifted_at timestamptz,
  lifted_by uuid REFERENCES auth.users(id)
);
CREATE INDEX IF NOT EXISTS user_suspensions_user_active_idx
  ON public.user_suspensions(user_id) WHERE lifted_at IS NULL;
ALTER TABLE public.user_suspensions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_suspensions FROM anon, authenticated;
GRANT SELECT ON public.user_suspensions TO authenticated;
DROP POLICY IF EXISTS "suspensions owner read" ON public.user_suspensions;
CREATE POLICY "suspensions owner read" ON public.user_suspensions FOR SELECT TO authenticated
  USING (public.is_owner());

CREATE OR REPLACE FUNCTION public.is_suspended(uid uuid DEFAULT auth.uid()) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT uid IS NOT NULL AND EXISTS (
    SELECT 1 FROM user_suspensions WHERE user_id = uid AND lifted_at IS NULL)
$$;

CREATE OR REPLACE FUNCTION public.admin_suspend_user(p_user uuid, p_reason text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  IF p_user IS NULL OR p_user = auth.uid() THEN RAISE EXCEPTION 'cannot_suspend_self' USING ERRCODE='42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user) THEN RAISE EXCEPTION 'user_not_found'; END IF;
  IF EXISTS (SELECT 1 FROM app_roles WHERE user_id = p_user AND role = 'owner') THEN
    RAISE EXCEPTION 'cannot_suspend_owner' USING ERRCODE='42501'; END IF;
  IF EXISTS (SELECT 1 FROM profiles WHERE id = p_user AND is_editorial) THEN
    RAISE EXCEPTION 'cannot_suspend_editorial' USING ERRCODE='42501'; END IF;
  IF EXISTS (SELECT 1 FROM user_suspensions WHERE user_id = p_user AND lifted_at IS NULL) THEN RETURN; END IF;
  INSERT INTO user_suspensions(user_id, reason, suspended_by) VALUES (p_user, left(p_reason, 500), auth.uid());
END $$;

CREATE OR REPLACE FUNCTION public.admin_unsuspend_user(p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  UPDATE user_suspensions SET lifted_at = now(), lifted_by = auth.uid()
   WHERE user_id = p_user AND lifted_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_suspended'; END IF;
END $$;

-- Suspended accounts cannot create content. RESTRICTIVE = added on top of existing policies, never replaces them.
DROP POLICY IF EXISTS "suspended no post insert" ON public.posts;
CREATE POLICY "suspended no post insert" ON public.posts AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (NOT public.is_suspended((SELECT public.acting_uid())));
DROP POLICY IF EXISTS "suspended no comment insert" ON public.comments;
CREATE POLICY "suspended no comment insert" ON public.comments AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (NOT public.is_suspended((SELECT public.acting_uid())));
DROP POLICY IF EXISTS "suspended no message insert" ON public.messages;
CREATE POLICY "suspended no message insert" ON public.messages AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (NOT public.is_suspended((SELECT public.acting_uid())));

-- ---------- Overview ----------
CREATE OR REPLACE FUNCTION public.owner_overview() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE res jsonb;
BEGIN
  PERFORM assert_owner();
  SELECT jsonb_build_object(
    'total_users', (SELECT count(*) FROM profiles WHERE NOT coalesce(is_editorial, false)),
    'new_24h', (SELECT count(*) FROM profiles WHERE NOT coalesce(is_editorial, false) AND created_at >= now() - interval '24 hours'),
    'new_7d', (SELECT count(*) FROM profiles WHERE NOT coalesce(is_editorial, false) AND created_at >= now() - interval '7 days'),
    'posts', (SELECT count(*) FROM posts),
    'founders', (SELECT count(*) FROM app_roles),
    'places_left', 100 - (SELECT count(*) FROM app_roles),
    'reports', (SELECT count(*) FROM reports),
    'suspended', (SELECT count(*) FROM user_suspensions WHERE lifted_at IS NULL),
    'pending_certifications', (SELECT count(*) FROM certification_requests WHERE status = 'pending'),
    'scheduled_posts', (SELECT count(*) FROM posts WHERE publish_at > now())
  ) INTO res;
  RETURN res;
END $$;

-- ---------- Users ----------
CREATE OR REPLACE FUNCTION public.owner_search_users(p_query text DEFAULT '', p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid, username text, display_name text, avatar_url text, created_at timestamptz,
  is_verified boolean, is_editorial boolean, app_role text, founder_number integer,
  posts_count bigint, reports_count bigint, suspended boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
  SELECT p.id, p.username, p.display_name, p.avatar_url, p.created_at, p.is_verified, p.is_editorial,
    r.role, r.founder_number,
    (SELECT count(*) FROM posts WHERE user_id = p.id),
    (SELECT count(*) FROM reports WHERE target_user_id = p.id),
    EXISTS (SELECT 1 FROM user_suspensions s WHERE s.user_id = p.id AND s.lifted_at IS NULL)
  FROM profiles p
  LEFT JOIN app_roles r ON r.user_id = p.id
  WHERE coalesce(p_query, '') = '' OR p.username ILIKE '%' || p_query || '%'
  ORDER BY p.created_at DESC
  LIMIT 30 OFFSET greatest(0, coalesce(p_offset, 0));
END $$;

CREATE OR REPLACE FUNCTION public.owner_user_detail(p_user uuid)
RETURNS TABLE(id uuid, username text, display_name text, avatar_url text, created_at timestamptz,
  is_verified boolean, is_editorial boolean, app_role text, founder_number integer,
  posts_count bigint, reports_count bigint, suspended boolean, suspension_reason text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
  SELECT p.id, p.username, p.display_name, p.avatar_url, p.created_at, p.is_verified, p.is_editorial,
    r.role, r.founder_number,
    (SELECT count(*) FROM posts WHERE user_id = p.id),
    (SELECT count(*) FROM reports WHERE target_user_id = p.id),
    EXISTS (SELECT 1 FROM user_suspensions s WHERE s.user_id = p.id AND s.lifted_at IS NULL),
    (SELECT s.reason FROM user_suspensions s WHERE s.user_id = p.id AND s.lifted_at IS NULL ORDER BY s.created_at DESC LIMIT 1)
  FROM profiles p
  LEFT JOIN app_roles r ON r.user_id = p.id
  WHERE p.id = p_user;
END $$;

-- ---------- Founder invitations (list; token itself is never returned) ----------
CREATE OR REPLACE FUNCTION public.owner_founder_invitations() RETURNS TABLE(
  id uuid, note text, created_at timestamptz, expires_at timestamptz,
  used_by uuid, used_at timestamptz, revoked_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
    SELECT i.id, i.note, i.created_at, i.expires_at, i.used_by, i.used_at, i.revoked_at
    FROM founder_invitations i ORDER BY i.created_at DESC LIMIT 100;
END $$;

-- ---------- Certifications review ----------
CREATE OR REPLACE FUNCTION public.owner_certification_requests() RETURNS TABLE(
  id uuid, user_id uuid, username text, display_name text, status text,
  adult_confirmed boolean, has_document boolean, created_at timestamptz,
  reviewed_by uuid, reviewed_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
    SELECT c.id, c.user_id, p.username, p.display_name, c.status, c.adult_confirmed,
           c.document_path IS NOT NULL, c.created_at, c.reviewed_by, c.reviewed_at
    FROM certification_requests c
    LEFT JOIN profiles p ON p.id = c.user_id
    ORDER BY c.created_at DESC LIMIT 100;
END $$;

CREATE OR REPLACE FUNCTION public.admin_review_certification(p_id uuid, p_action text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE req certification_requests%ROWTYPE; me uuid := auth.uid();
BEGIN
  PERFORM assert_owner();
  IF p_action NOT IN ('approve','reject','revoke') THEN RAISE EXCEPTION 'invalid_action'; END IF;
  SELECT * INTO req FROM certification_requests WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'certification_not_found'; END IF;
  IF p_action = 'approve' AND req.status <> 'pending' THEN RAISE EXCEPTION 'certification_not_pending'; END IF;
  IF p_action = 'reject' AND req.status <> 'pending' THEN RAISE EXCEPTION 'certification_not_pending'; END IF;
  IF p_action = 'revoke' AND req.status <> 'approved' THEN RAISE EXCEPTION 'certification_not_approved'; END IF;
  UPDATE certification_requests
     SET status = CASE WHEN p_action = 'approve' THEN 'approved' ELSE 'rejected' END,
         reviewed_by = me, reviewed_at = now()
   WHERE id = p_id;
  -- Bypass protect_profile_flags like migration 18 (service_role claim), only for the verified flag.
  PERFORM set_config('request.jwt.claim.role', 'service_role', true);
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);
  IF p_action = 'approve' THEN
    UPDATE profiles SET is_verified = true WHERE id = req.user_id;
  ELSIF p_action = 'revoke' THEN
    UPDATE profiles SET is_verified = false WHERE id = req.user_id;
  END IF;
END $$;

-- ---------- OWNER account security: own sessions and audit log ----------
CREATE OR REPLACE FUNCTION public.owner_sessions() RETURNS TABLE(
  id uuid, created_at timestamptz, updated_at timestamptz,
  user_agent text, ip text, aal text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
    SELECT s.id, s.created_at, s.updated_at, s.user_agent, s.ip::text, s.aal::text
    FROM auth.sessions s
    WHERE s.user_id = auth.uid()
    ORDER BY s.updated_at DESC NULLS LAST, s.created_at DESC
    LIMIT 50;
END $$;

CREATE OR REPLACE FUNCTION public.owner_revoke_session(p_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  DELETE FROM auth.sessions WHERE id = p_id AND user_id = auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'session_not_found'; END IF;
END $$;

CREATE OR REPLACE FUNCTION public.owner_audit_log() RETURNS TABLE(
  id uuid, created_at timestamptz, ip_address text, action text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
    SELECT e.id, e.created_at, e.ip_address::text,
           coalesce(e.payload::jsonb ->> 'action',
                    e.payload::jsonb -> 'payload' ->> 'action',
                    e.payload::jsonb ->> 'type', 'Événement')
    FROM auth.audit_log_entries e
    WHERE e.payload::jsonb ->> 'actor_id' = auth.uid()::text
       OR (e.payload::jsonb -> 'payload')::jsonb ->> 'user_id' = auth.uid()::text
    ORDER BY e.created_at DESC
    LIMIT 50;
END $$;

-- ---------- Editorial calendar ----------
CREATE OR REPLACE FUNCTION public.owner_scheduled_posts(p_profile uuid DEFAULT NULL) RETURNS TABLE(
  id uuid, user_id uuid, username text, display_name text, kind text,
  caption text, publish_at timestamptz, created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  RETURN QUERY
    SELECT po.id, po.user_id, p.username, p.display_name, po.kind,
           left(coalesce(po.caption, ''), 120), po.publish_at, po.created_at
    FROM posts po
    JOIN profiles p ON p.id = po.user_id
    WHERE po.publish_at > now()
      AND (p.id = auth.uid() OR (p.is_editorial AND p.managed_by = auth.uid()))
      AND (p_profile IS NULL OR p.id = p_profile)
    ORDER BY po.publish_at ASC
    LIMIT 200;
END $$;

CREATE OR REPLACE FUNCTION public.admin_reschedule_post(p_post uuid, p_publish_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  IF p_publish_at IS NULL THEN RAISE EXCEPTION 'invalid_date'; END IF;
  UPDATE posts SET publish_at = p_publish_at
   WHERE id = p_post
     AND (user_id = auth.uid()
          OR EXISTS (SELECT 1 FROM profiles p WHERE p.id = posts.user_id AND p.is_editorial AND p.managed_by = auth.uid()));
  IF NOT FOUND THEN RAISE EXCEPTION 'post_not_found_or_not_official'; END IF;
END $$;

-- ---------- Privileges ----------
REVOKE ALL ON FUNCTION
  public.is_suspended(uuid),
  public.admin_suspend_user(uuid,text), public.admin_unsuspend_user(uuid),
  public.owner_overview(), public.owner_search_users(text,integer), public.owner_user_detail(uuid),
  public.owner_founder_invitations(),
  public.owner_certification_requests(), public.admin_review_certification(uuid,text),
  public.owner_sessions(), public.owner_revoke_session(uuid), public.owner_audit_log(),
  public.owner_scheduled_posts(uuid), public.admin_reschedule_post(uuid,timestamptz)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
  public.is_suspended(uuid),
  public.admin_suspend_user(uuid,text), public.admin_unsuspend_user(uuid),
  public.owner_overview(), public.owner_search_users(text,integer), public.owner_user_detail(uuid),
  public.owner_founder_invitations(),
  public.owner_certification_requests(), public.admin_review_certification(uuid,text),
  public.owner_sessions(), public.owner_revoke_session(uuid), public.owner_audit_log(),
  public.owner_scheduled_posts(uuid), public.admin_reschedule_post(uuid,timestamptz)
  TO authenticated;

COMMIT;

-- ROLLBACK (manual):
-- DROP POLICY IF EXISTS "suspended no post insert" ON public.posts;
-- DROP POLICY IF EXISTS "suspended no comment insert" ON public.comments;
-- DROP POLICY IF EXISTS "suspended no message insert" ON public.messages;
-- DROP FUNCTION IF EXISTS public.admin_reschedule_post(uuid,timestamptz), public.owner_scheduled_posts(uuid),
--   public.owner_audit_log(), public.owner_revoke_session(uuid), public.owner_sessions(),
--   public.admin_review_certification(uuid,text), public.owner_certification_requests(),
--   public.owner_founder_invitations(), public.owner_user_detail(uuid), public.owner_search_users(text,integer),
--   public.owner_overview(), public.admin_unsuspend_user(uuid), public.admin_suspend_user(uuid,text), public.is_suspended(uuid);
-- DROP TABLE IF EXISTS public.user_suspensions;
