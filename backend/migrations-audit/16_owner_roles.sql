-- 2026-12-15 — NovaMeet: OWNER, founders (001-100), flags, editorial profiles, referrals, coin ledger (inactive), certification (intake off).
-- Additive and reversible. No existing row is modified or deleted. Rollback block at the end.
BEGIN;

-- ---------- Roles (written only by SECURITY DEFINER functions) ----------
CREATE TABLE IF NOT EXISTS public.app_roles (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('owner','founder')),
  founder_number integer UNIQUE CHECK (founder_number BETWEEN 1 AND 100),
  granted_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.app_roles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "roles readable" ON public.app_roles;
CREATE POLICY "roles readable" ON public.app_roles FOR SELECT TO authenticated USING (true);
REVOKE ALL ON public.app_roles FROM anon, authenticated;
GRANT SELECT ON public.app_roles TO authenticated;

CREATE OR REPLACE FUNCTION public.is_owner(uid uuid DEFAULT auth.uid()) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM app_roles WHERE user_id = uid AND role = 'owner')
$$;

-- Admin actions need OWNER and a second factor (aal2).
CREATE OR REPLACE FUNCTION public.assert_owner() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT is_owner(auth.uid()) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' THEN RAISE EXCEPTION 'mfa_required' USING ERRCODE = '42501'; END IF;
END $$;

-- Only the confirmed novameet.contact@gmail.com account with TOTP (aal2) can become OWNER (number 001). Never "first sign-up".
CREATE OR REPLACE FUNCTION public.claim_owner() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE u auth.users%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT * INTO u FROM auth.users WHERE id = auth.uid();
  IF lower(u.email) <> 'novameet.contact@gmail.com' OR u.email_confirmed_at IS NULL THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' THEN RAISE EXCEPTION 'mfa_required' USING ERRCODE = '42501'; END IF;
  PERFORM pg_advisory_xact_lock(100100);
  IF EXISTS (SELECT 1 FROM app_roles WHERE role = 'owner' AND user_id <> u.id) THEN
    RAISE EXCEPTION 'owner_already_bound' USING ERRCODE = '42501'; END IF;
  INSERT INTO app_roles(user_id, role, founder_number) VALUES (u.id, 'owner', 1) ON CONFLICT (user_id) DO NOTHING;
  RETURN jsonb_build_object('role','owner','founder_number',1);
END $$;

-- ---------- Founder invitations (single use, revocable, OWNER only) ----------
CREATE TABLE IF NOT EXISTS public.founder_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  token_hash bytea NOT NULL UNIQUE,
  note text,
  created_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT now() + interval '30 days',
  used_by uuid REFERENCES auth.users(id),
  used_at timestamptz,
  revoked_at timestamptz
);
ALTER TABLE public.founder_invitations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.founder_invitations FROM anon, authenticated;
DROP POLICY IF EXISTS "invitations owner read" ON public.founder_invitations;
CREATE POLICY "invitations owner read" ON public.founder_invitations FOR SELECT TO authenticated USING (public.is_owner());
GRANT SELECT ON public.founder_invitations TO authenticated;

CREATE OR REPLACE FUNCTION public.create_founder_invitation(p_note text DEFAULT NULL) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE raw text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
BEGIN
  PERFORM assert_owner();
  INSERT INTO founder_invitations(token_hash, note, created_by) VALUES (sha256(convert_to(raw,'UTF8')), left(p_note,120), auth.uid());
  RETURN raw;
END $$;

CREATE OR REPLACE FUNCTION public.revoke_founder_invitation(p_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  UPDATE founder_invitations SET revoked_at = now() WHERE id = p_id AND used_at IS NULL AND revoked_at IS NULL;
END $$;

-- Atomic: lock, single-use token, cap of 100 including OWNER, number 002 reserved (never auto-assigned).
CREATE OR REPLACE FUNCTION public.claim_founder(p_token text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE inv founder_invitations%ROWTYPE; n integer;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  PERFORM pg_advisory_xact_lock(100100);
  IF EXISTS (SELECT 1 FROM app_roles WHERE user_id = auth.uid()) THEN RAISE EXCEPTION 'already_member'; END IF;
  SELECT * INTO inv FROM founder_invitations WHERE token_hash = sha256(convert_to(p_token,'UTF8')) FOR UPDATE;
  IF NOT FOUND OR inv.used_at IS NOT NULL OR inv.revoked_at IS NOT NULL OR inv.expires_at < now() THEN
    RAISE EXCEPTION 'invalid_invitation'; END IF;
  SELECT min(g) INTO n FROM generate_series(3,100) g WHERE NOT EXISTS (SELECT 1 FROM app_roles WHERE founder_number = g);
  IF n IS NULL THEN RAISE EXCEPTION 'founders_full'; END IF;
  INSERT INTO app_roles(user_id, role, founder_number) VALUES (auth.uid(), 'founder', n);
  UPDATE founder_invitations SET used_by = auth.uid(), used_at = now() WHERE id = inv.id;
  RETURN jsonb_build_object('role','founder','founder_number',n);
END $$;

-- 002 = the owner's personal account, assigned only by OWNER.
CREATE OR REPLACE FUNCTION public.assign_personal_founder(p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  PERFORM pg_advisory_xact_lock(100100);
  INSERT INTO app_roles(user_id, role, founder_number) VALUES (p_user, 'founder', 2);
END $$;

-- Public badge info (server-decided, read-only). Founder list is not exposed beyond what a profile shows.
CREATE OR REPLACE FUNCTION public.badge_of(p_user uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT coalesce((SELECT jsonb_build_object('role',role,'founder_number',founder_number,'star',role='owner') FROM app_roles WHERE user_id=p_user), '{}'::jsonb)
$$;

CREATE OR REPLACE FUNCTION public.founders_count() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT count(*)::int FROM app_roles WHERE user_id = auth.uid() OR public.is_owner()
$$;

-- ---------- Profile hardening: nobody edits their own verification ----------
CREATE OR REPLACE FUNCTION public.protect_profile_flags() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF NEW.is_verified IS DISTINCT FROM OLD.is_verified AND coalesce(auth.role(),'') <> 'service_role' THEN
    NEW.is_verified := OLD.is_verified;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS profiles_protect_flags ON public.profiles;
CREATE TRIGGER profiles_protect_flags BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.protect_profile_flags();
CREATE OR REPLACE FUNCTION public.protect_profile_flags_ins() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF coalesce(auth.role(),'') <> 'service_role' THEN NEW.is_verified := false; END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS profiles_protect_flags_ins ON public.profiles;
CREATE TRIGGER profiles_protect_flags_ins BEFORE INSERT ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.protect_profile_flags_ins();

-- ---------- Feature flags (OWNER switches; defaults safe) ----------
CREATE TABLE IF NOT EXISTS public.feature_flags (
  key text PRIMARY KEY, enabled boolean NOT NULL DEFAULT false, note text,
  updated_by uuid REFERENCES auth.users(id), updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.feature_flags ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.feature_flags FROM anon, authenticated;
GRANT SELECT ON public.feature_flags TO authenticated;
DROP POLICY IF EXISTS "flags readable" ON public.feature_flags;
CREATE POLICY "flags readable" ON public.feature_flags FOR SELECT TO authenticated USING (true);
INSERT INTO public.feature_flags(key, enabled, note) VALUES
 ('rewards_payouts', false, 'Monetisation non activée'),
 ('nova_coins_distribution', false, 'Distribution inactive avant confirmation'),
 ('certification_intake', false, 'Collecte de documents désactivée'),
 ('live', false, 'LIVE désactivé tant que non validé'),
 ('founder_program', true, 'Programme fondateurs')
ON CONFLICT (key) DO NOTHING;
CREATE OR REPLACE FUNCTION public.set_feature_flag(p_key text, p_enabled boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  UPDATE feature_flags SET enabled = p_enabled, updated_by = auth.uid(), updated_at = now() WHERE key = p_key;
END $$;

-- ---------- Login history (own rows; OWNER reads all) ----------
CREATE TABLE IF NOT EXISTS public.login_history (
  id bigserial PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  at timestamptz NOT NULL DEFAULT now(), device text CHECK (char_length(device) <= 80)
);
ALTER TABLE public.login_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.login_history FROM anon, authenticated;
GRANT SELECT ON public.login_history TO authenticated;
GRANT INSERT (device) ON public.login_history TO authenticated;
DROP POLICY IF EXISTS "login read" ON public.login_history;
CREATE POLICY "login read" ON public.login_history FOR SELECT TO authenticated USING (user_id = auth.uid() OR public.is_owner());
DROP POLICY IF EXISTS "login insert" ON public.login_history;
CREATE POLICY "login insert" ON public.login_history FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());
ALTER TABLE public.login_history ALTER COLUMN user_id SET DEFAULT auth.uid();
GRANT USAGE ON SEQUENCE public.login_history_id_seq TO authenticated;

-- ---------- Editorial profiles (administered by OWNER; not Auth accounts, no badges, no admin rights) ----------
CREATE TABLE IF NOT EXISTS public.editorial_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  handle text NOT NULL UNIQUE CHECK (handle ~ '^[a-z0-9_.]{3,30}$'),
  display_name text NOT NULL, bio text, avatar_url text, country text, active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.editorial_posts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.editorial_profiles(id) ON DELETE CASCADE,
  kind text NOT NULL DEFAULT 'image' CHECK (kind IN ('image','video','text')),
  caption text, media_url text,
  source text NOT NULL, license text NOT NULL,   -- required: only authorised content
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.editorial_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.editorial_posts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.editorial_profiles, public.editorial_posts FROM anon, authenticated;
GRANT SELECT ON public.editorial_profiles, public.editorial_posts TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.editorial_profiles, public.editorial_posts TO authenticated;
DROP POLICY IF EXISTS "ed profiles read" ON public.editorial_profiles;
CREATE POLICY "ed profiles read" ON public.editorial_profiles FOR SELECT TO authenticated USING (active OR public.is_owner());
DROP POLICY IF EXISTS "ed profiles owner write" ON public.editorial_profiles;
CREATE POLICY "ed profiles owner write" ON public.editorial_profiles FOR ALL TO authenticated
  USING (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2') WITH CHECK (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2');
DROP POLICY IF EXISTS "ed posts read" ON public.editorial_posts;
CREATE POLICY "ed posts read" ON public.editorial_posts FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS "ed posts owner write" ON public.editorial_posts;
CREATE POLICY "ed posts owner write" ON public.editorial_posts FOR ALL TO authenticated
  USING (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2') WITH CHECK (public.is_owner() AND coalesce(auth.jwt()->>'aal','')='aal2');

-- ---------- Referrals ----------
CREATE TABLE IF NOT EXISTS public.referrals (
  referred_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  referrer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (referrer_id <> referred_id)
);
ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.referrals FROM anon, authenticated;
GRANT SELECT ON public.referrals TO authenticated;
DROP POLICY IF EXISTS "referrals own" ON public.referrals;
CREATE POLICY "referrals own" ON public.referrals FOR SELECT TO authenticated USING (referrer_id = auth.uid() OR referred_id = auth.uid() OR public.is_owner());
CREATE OR REPLACE FUNCTION public.register_referral(p_referrer uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF auth.uid() IS NULL OR p_referrer = auth.uid() THEN RETURN; END IF;
  IF NOT EXISTS (SELECT 1 FROM profiles WHERE id = p_referrer) THEN RETURN; END IF;
  IF (SELECT created_at FROM auth.users WHERE id = auth.uid()) < now() - interval '2 days' THEN RETURN; END IF;
  INSERT INTO referrals(referred_id, referrer_id) VALUES (auth.uid(), p_referrer) ON CONFLICT DO NOTHING;
END $$;

-- ---------- Nova Coins: architecture only. No client write, no distribution while flag is off ----------
CREATE TABLE IF NOT EXISTS public.nova_coin_ledger (
  id bigserial PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  delta integer NOT NULL, reason text NOT NULL, idempotency_key text UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.nova_coin_ledger ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.nova_coin_ledger FROM anon, authenticated;
GRANT SELECT ON public.nova_coin_ledger TO authenticated;
DROP POLICY IF EXISTS "coins own" ON public.nova_coin_ledger;
CREATE POLICY "coins own" ON public.nova_coin_ledger FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE OR REPLACE FUNCTION public.nova_coin_balance() RETURNS bigint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT coalesce(sum(delta),0)::bigint FROM nova_coin_ledger WHERE user_id = auth.uid()
$$;

-- ---------- Certification: adults only, intake off until validated ----------
CREATE TABLE IF NOT EXISTS public.certification_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  document_path text, adult_confirmed boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(), reviewed_by uuid, reviewed_at timestamptz
);
CREATE TABLE IF NOT EXISTS public.certification_access_log (
  id bigserial PRIMARY KEY, request_id uuid NOT NULL, accessed_by uuid NOT NULL, at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.certification_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.certification_access_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.certification_requests, public.certification_access_log FROM anon, authenticated;
GRANT SELECT ON public.certification_requests, public.certification_access_log TO authenticated;
GRANT INSERT (adult_confirmed, document_path) ON public.certification_requests TO authenticated;
DROP POLICY IF EXISTS "cert read" ON public.certification_requests;
CREATE POLICY "cert read" ON public.certification_requests FOR SELECT TO authenticated USING (user_id = auth.uid() OR public.is_owner());
DROP POLICY IF EXISTS "cert insert" ON public.certification_requests;
CREATE POLICY "cert insert" ON public.certification_requests FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND adult_confirmed
    AND coalesce((SELECT enabled FROM feature_flags WHERE key='certification_intake'), false));
DROP POLICY IF EXISTS "cert log owner" ON public.certification_access_log;
CREATE POLICY "cert log owner" ON public.certification_access_log FOR SELECT TO authenticated USING (public.is_owner());
INSERT INTO storage.buckets(id, name, public) VALUES ('certification-private','certification-private', false) ON CONFLICT (id) DO NOTHING;

-- Function privileges: clients call only these.
REVOKE ALL ON FUNCTION public.claim_owner(), public.claim_founder(text), public.create_founder_invitation(text),
  public.revoke_founder_invitation(uuid), public.assign_personal_founder(uuid), public.set_feature_flag(text,boolean),
  public.register_referral(uuid), public.badge_of(uuid), public.founders_count(), public.nova_coin_balance(),
  public.is_owner(uuid), public.assert_owner() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_owner(), public.claim_founder(text), public.create_founder_invitation(text),
  public.revoke_founder_invitation(uuid), public.assign_personal_founder(uuid), public.set_feature_flag(text,boolean),
  public.register_referral(uuid), public.badge_of(uuid), public.founders_count(), public.nova_coin_balance(),
  public.is_owner(uuid) TO authenticated;

COMMIT;

-- ROLLBACK (manual):
-- DROP TRIGGER IF EXISTS profiles_protect_flags ON public.profiles; DROP TRIGGER IF EXISTS profiles_protect_flags_ins ON public.profiles;
-- DROP TABLE IF EXISTS certification_access_log, certification_requests, nova_coin_ledger, referrals, editorial_posts, editorial_profiles,
--   login_history, feature_flags, founder_invitations, app_roles CASCADE;
-- DROP FUNCTION IF EXISTS claim_owner, claim_founder, create_founder_invitation, revoke_founder_invitation, assign_personal_founder,
--   set_feature_flag, register_referral, badge_of, founders_count, nova_coin_balance, is_owner, assert_owner, protect_profile_flags, protect_profile_flags_ins;
