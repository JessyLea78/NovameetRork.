-- 54 : parrainage personnel réservé aux fondateurs et lié à une création réelle de compte.
-- Aucun clic ni téléchargement n'entre dans les compteurs. Un intent temporaire est
-- créé côté serveur juste avant une création de compte; il est consommé seulement par
-- un auth.users réellement créé. La création d'intents est limitée par sous-réseau.
-- Pour une installation App Store, iOS ne transmet pas le lien : il faut le rouvrir après
-- installation; aucun rapprochement probabiliste n'est utilisé.
-- Migration additive : les referrals et comptes existants ne sont ni supprimés ni modifiés.
-- Rollback de l'intent : 54_founder_referrals_only.rollback.sql
BEGIN;

CREATE TABLE IF NOT EXISTS public.referral_intents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referrer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  claimed_by uuid REFERENCES auth.users(id) ON DELETE CASCADE,
  claimed_at timestamptz,
  CHECK (expires_at > created_at),
  CHECK ((claimed_by IS NULL) = (claimed_at IS NULL))
);
CREATE INDEX IF NOT EXISTS referral_intents_expiry_idx
  ON public.referral_intents (expires_at);
ALTER TABLE public.referral_intents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.referral_intents FROM PUBLIC, anon, authenticated;

-- Anonymous link opens need an abuse bound too. Store only a masked client subnet
-- and a short-lived counter (24h cleanup), never the full address or referral code.
-- Rate limiting trusts only the edge-provided cf-connecting-ip (not caller-controlled XFF).
CREATE TABLE IF NOT EXISTS public.referral_intent_rate_limits (
  client_subnet inet NOT NULL,
  referrer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  bucket_start timestamptz NOT NULL,
  request_count integer NOT NULL CHECK (request_count > 0),
  PRIMARY KEY (client_subnet, referrer_id, bucket_start)
);
CREATE INDEX IF NOT EXISTS referral_intent_rate_limits_bucket_idx
  ON public.referral_intent_rate_limits (bucket_start);
ALTER TABLE public.referral_intent_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.referral_intent_rate_limits FROM PUBLIC, anon, authenticated;

-- Called just before signup/OAuth for a previously staged /r/<username>. The UUID
-- binds the selected founder on the server; callers cannot change referrer_id at redemption.
CREATE OR REPLACE FUNCTION public.start_referral_intent(p_username text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  ref uuid;
  intent_id uuid;
  started_at timestamptz := clock_timestamp();
  v_username text := lower(ltrim(btrim(coalesce(p_username, '')), '@'));
  request_headers jsonb;
  client_ip inet;
  v_client_subnet inet;
  bucket timestamptz;
  attempt_count integer;
BEGIN
  IF v_username !~ '^[a-z0-9_.]{3,30}$' THEN
    RAISE EXCEPTION 'invalid_referrer' USING ERRCODE = '22023';
  END IF;

  SELECT p.id INTO ref
  FROM public.profiles p
  JOIN public.app_roles a ON a.user_id = p.id AND a.role = 'founder'
  WHERE lower(p.username) = v_username
  LIMIT 1;
  IF ref IS NULL THEN RAISE EXCEPTION 'invalid_referrer' USING ERRCODE = '22023'; END IF;
  IF auth.uid() IS NOT NULL AND auth.uid() = ref THEN
    RAISE EXCEPTION 'own_referral' USING ERRCODE = '22023';
  END IF;

  -- Use the edge client address (masked to /24 or /64) for a 12-per-10-minute
  -- per-founder limit. If request context is missing/invalid, fail closed instead
  -- of creating unbounded anonymous rows. The Supabase edge must supply this header.
  request_headers := coalesce(
    nullif(current_setting('request.headers', true), '')::jsonb,
    '{}'::jsonb
  );
  BEGIN
    client_ip := nullif(btrim(request_headers ->> 'cf-connecting-ip'), '')::inet;
  EXCEPTION WHEN invalid_text_representation THEN
    RAISE EXCEPTION 'intent_rate_limit_unavailable' USING ERRCODE = '42501';
  END;
  IF client_ip IS NULL THEN
    RAISE EXCEPTION 'intent_rate_limit_unavailable' USING ERRCODE = '42501';
  END IF;
  v_client_subnet := network(set_masklen(client_ip, CASE family(client_ip) WHEN 4 THEN 24 ELSE 64 END));
  bucket := to_timestamp(floor(extract(epoch FROM started_at) / 600) * 600);

  INSERT INTO public.referral_intent_rate_limits(client_subnet, referrer_id, bucket_start, request_count)
  VALUES (v_client_subnet, ref, bucket, 1)
  ON CONFLICT (client_subnet, referrer_id, bucket_start)
  DO UPDATE SET request_count = public.referral_intent_rate_limits.request_count + 1
  RETURNING request_count INTO attempt_count;
  IF attempt_count > 12 THEN
    RAISE EXCEPTION 'too_many_intent_requests' USING ERRCODE = 'P0001';
  END IF;

  -- Bounded cleanup avoids a full-table delete on every link open.
  DELETE FROM public.referral_intents
  WHERE id IN (
    SELECT id FROM public.referral_intents
    WHERE expires_at <= started_at
    ORDER BY expires_at
    LIMIT 100
  );
  DELETE FROM public.referral_intent_rate_limits
  WHERE bucket_start < started_at - interval '24 hours';

  INSERT INTO public.referral_intents(referrer_id, created_at, expires_at)
  VALUES (ref, started_at, started_at + interval '7 days')
  RETURNING id INTO intent_id;
  RETURN jsonb_build_object('intent_id', intent_id);
END $$;

-- Redeem after authentication (including Apple/Google). An account must have
-- been created strictly after the server-issued intent; existing accounts cannot
-- be attached later. The primary key referrals.referred_id makes the operation
-- at-most-once per account, and the locked intent makes each intent single-use.
CREATE OR REPLACE FUNCTION public.claim_referral_intent(p_intent uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  me uuid := auth.uid();
  intent public.referral_intents%ROWTYPE;
  account_created timestamptz;
  inserted integer;
BEGIN
  IF me IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'not_signed_in'); END IF;
  IF p_intent IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'invalid_intent'); END IF;

  SELECT * INTO intent FROM public.referral_intents WHERE id = p_intent FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'invalid_intent'); END IF;

  IF intent.claimed_by = me AND EXISTS (
    SELECT 1 FROM public.referrals r WHERE r.referred_id = me AND r.referrer_id = intent.referrer_id
  ) THEN
    RETURN jsonb_build_object('ok', true, 'reason', 'already_claimed');
  END IF;
  IF intent.claimed_by IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'intent_already_used');
  END IF;
  IF intent.expires_at <= clock_timestamp() THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'intent_expired');
  END IF;
  -- Consume this one-use intent on the first authenticated account that presents it,
  -- even if that account is too old or already attributed. It cannot be replayed for another user.
  UPDATE public.referral_intents SET claimed_by = me, claimed_at = clock_timestamp()
  WHERE id = p_intent;
  IF me = intent.referrer_id THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'own_code');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_roles a WHERE a.user_id = intent.referrer_id AND a.role = 'founder') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'referrer_not_founder');
  END IF;

  SELECT u.created_at INTO account_created FROM auth.users u WHERE u.id = me;
  IF account_created IS NULL OR account_created <= intent.created_at THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'account_precedes_intent');
  END IF;
  IF EXISTS (SELECT 1 FROM public.referrals r WHERE r.referred_id = me) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'already_registered');
  END IF;

  INSERT INTO public.referrals(referred_id, referrer_id)
  VALUES (me, intent.referrer_id)
  ON CONFLICT (referred_id) DO NOTHING;
  GET DIAGNOSTICS inserted = ROW_COUNT;
  IF inserted <> 1 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'already_registered');
  END IF;

  RETURN jsonb_build_object('ok', true, 'reason', 'registered');
END $$;

-- Email/password sign-up includes the server-issued intent UUID in user metadata.
-- This trigger attributes the account in the same transaction as auth.users creation,
-- even when e-mail confirmation is required and no app session exists yet.
CREATE OR REPLACE FUNCTION public.attribute_referral_on_auth_user_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  raw_intent text;
  intent_id uuid;
  intent public.referral_intents%ROWTYPE;
BEGIN
  raw_intent := NEW.raw_user_meta_data ->> 'novameet_referral_intent';
  IF raw_intent IS NULL OR NEW.created_at IS NULL THEN RETURN NEW; END IF;
  BEGIN
    intent_id := raw_intent::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN NEW;
  END;

  SELECT * INTO intent FROM public.referral_intents
  WHERE id = intent_id AND claimed_by IS NULL FOR UPDATE;
  IF NOT FOUND OR intent.expires_at <= clock_timestamp() THEN RETURN NEW; END IF;

  -- A signup can consume an intent only once, including when the account is not
  -- eligible or already attributed; the token cannot be replayed for another user.
  UPDATE public.referral_intents SET claimed_by = NEW.id, claimed_at = clock_timestamp()
  WHERE id = intent_id;
  IF intent.created_at >= NEW.created_at OR intent.referrer_id = NEW.id THEN RETURN NEW; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_roles a WHERE a.user_id = intent.referrer_id AND a.role = 'founder') THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.referrals(referred_id, referrer_id)
  VALUES (NEW.id, intent.referrer_id)
  ON CONFLICT (referred_id) DO NOTHING;
  RETURN NEW;
END $$;

CREATE TRIGGER novameet_attribute_referral_on_auth_signup_v54
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.attribute_referral_on_auth_user_insert();

-- Post-signup registration by username was unsafe: it let any recently-created
-- account choose an arbitrary user after the fact. Keep a compatibility response,
-- but the only write paths are the signup trigger and the intent redemption RPC.
CREATE OR REPLACE FUNCTION public.register_referral_by_username(p_username text) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT jsonb_build_object('ok', false, 'reason', 'signup_intent_required')
$$;
REVOKE ALL ON FUNCTION public.register_referral(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.register_referral_by_username(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.start_referral_intent(text), public.claim_referral_intent(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.register_referral_by_username(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.start_referral_intent(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_referral_intent(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.attribute_referral_on_auth_user_insert() FROM PUBLIC, anon, authenticated;

-- Personal stats are founder-only. OWNER has the separate global owner_referral_overview RPC.
CREATE OR REPLACE FUNCTION public.referral_stats() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_roles a WHERE a.user_id = auth.uid() AND a.role = 'founder') THEN
    RAISE EXCEPTION 'founder_required' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_build_object(
    'total', count(*),
    'pending', count(*) FILTER (WHERE r.status = 'pending'),
    'validated', count(*) FILTER (WHERE r.status = 'validated'),
    'rejected', count(*) FILTER (WHERE r.status = 'rejected'),
    'history', coalesce((SELECT jsonb_agg(h) FROM (
        SELECT r.referred_id, p.username, p.display_name, p.avatar_url,
               r.created_at, r.status, r.status_reason
        FROM public.referrals r LEFT JOIN public.profiles p ON p.id = r.referred_id
        WHERE r.referrer_id = auth.uid()
        ORDER BY r.created_at DESC LIMIT 100) h), '[]'::jsonb)
  ) INTO res FROM public.referrals r WHERE r.referrer_id = auth.uid();
  RETURN res;
END $$;

-- OWNER does not get a personal default referral. Its personal board RPC is
-- founder-only; owner_referral_overview remains the sole global view.
CREATE OR REPLACE FUNCTION public.founder_referral_board() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  me uuid := auth.uid();
  code text;
  res jsonb;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_roles a WHERE a.user_id = me AND a.role = 'founder') THEN
    RAISE EXCEPTION 'founder_required' USING ERRCODE = '42501';
  END IF;
  SELECT p.username INTO code FROM public.profiles p WHERE p.id = me;
  SELECT jsonb_build_object(
    'code', coalesce(code, ''),
    'attributed', count(*),
    'confirmed', count(*) FILTER (WHERE public.referral_signup_confirmed(r.referred_id)),
    'pending', count(*) FILTER (WHERE r.status = 'pending'),
    'validated', count(*) FILTER (WHERE r.status = 'validated'),
    'rejected', count(*) FILTER (WHERE r.status = 'rejected'),
    'last_at', max(r.created_at)
  ) INTO res FROM public.referrals r WHERE r.referrer_id = me;
  RETURN res;
END $$;

REVOKE ALL ON FUNCTION public.referral_stats(), public.founder_referral_board(),
  public.owner_referral_overview() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.referral_stats(), public.founder_referral_board(),
  public.owner_referral_overview() TO authenticated;

-- Supabase/PostgREST must refresh its schema cache for the new intent RPCs,
-- trigger support functions, and updated function signatures to become visible.
NOTIFY pgrst, 'reload schema';
COMMIT;
