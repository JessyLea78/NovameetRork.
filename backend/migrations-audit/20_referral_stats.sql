-- 2026-12-15 — NovaMeet: referral status (pending/validated/rejected), read RPC, registration by username.
-- Additive and reversible. Existing referrals stay 'pending' (never validated retroactively).
-- Anti-fraud already enforced by register_referral (migration 16): real profile, never self,
-- account created less than 2 days ago, one referral per referred account (PK + ON CONFLICT DO NOTHING).
-- Rollback: DROP FUNCTION referral_stats(), register_referral_by_username(text), set_referral_status(uuid,text,text);
-- ALTER TABLE referrals DROP COLUMN status, status_reason, validated_at, reviewed_by, reviewed_at;
BEGIN;

ALTER TABLE public.referrals
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','validated','rejected')),
  ADD COLUMN IF NOT EXISTS status_reason text CHECK (char_length(status_reason) <= 300),
  ADD COLUMN IF NOT EXISTS validated_at timestamptz,
  ADD COLUMN IF NOT EXISTS reviewed_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS reviewed_at timestamptz;

-- Registration by username (the public referral code). Same anti-fraud rules as register_referral(uuid),
-- but returns a machine-readable reason so the app can explain in French. Never accepts one's own code.
CREATE OR REPLACE FUNCTION public.register_referral_by_username(p_username text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE ref uuid; created timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'not_signed_in'); END IF;
  SELECT id INTO ref FROM profiles WHERE username = lower(ltrim(btrim(coalesce(p_username, '')), '@'));
  IF ref IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'not_found'); END IF;
  IF ref = auth.uid() THEN RETURN jsonb_build_object('ok', false, 'reason', 'own_code'); END IF;
  SELECT created_at INTO created FROM auth.users WHERE id = auth.uid();
  IF created IS NULL OR created < now() - interval '2 days' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'account_too_old');
  END IF;
  INSERT INTO referrals(referred_id, referrer_id) VALUES (auth.uid(), ref)
  ON CONFLICT (referred_id) DO NOTHING;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'already_registered'); END IF;
  -- FOUND is set by the SELECTs above too; re-check the row we just inserted/kept:
  RETURN jsonb_build_object('ok', true, 'reason', 'pending');
END $$;

-- Own referral counters + history (only the referrer's own rows; RLS on referrals already allows this read,
-- this RPC only shapes it and joins the referred profile's public name).
CREATE OR REPLACE FUNCTION public.referral_stats() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  SELECT jsonb_build_object(
    'total', count(*),
    'pending', count(*) FILTER (WHERE r.status = 'pending'),
    'validated', count(*) FILTER (WHERE r.status = 'validated'),
    'rejected', count(*) FILTER (WHERE r.status = 'rejected'),
    'history', coalesce((SELECT jsonb_agg(h) FROM (
        SELECT r.referred_id, p.username, p.display_name, p.avatar_url,
               r.created_at, r.status, r.status_reason
        FROM referrals r LEFT JOIN profiles p ON p.id = r.referred_id
        WHERE r.referrer_id = auth.uid()
        ORDER BY r.created_at DESC LIMIT 100) h), '[]'::jsonb)
  ) INTO res FROM referrals r WHERE r.referrer_id = auth.uid();
  RETURN res;
END $$;

-- Manual validation by OWNER only (aal2, like every admin action). No automatic validation.
CREATE OR REPLACE FUNCTION public.set_referral_status(p_referred uuid, p_status text, p_reason text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  PERFORM assert_owner();
  IF p_status NOT IN ('pending','validated','rejected') THEN RAISE EXCEPTION 'invalid_status'; END IF;
  UPDATE referrals SET status = p_status,
    status_reason = left(p_reason, 300),
    validated_at = CASE WHEN p_status = 'validated' THEN now() ELSE validated_at END,
    reviewed_by = auth.uid(), reviewed_at = now()
  WHERE referred_id = p_referred;
END $$;

REVOKE ALL ON FUNCTION public.register_referral_by_username(text), public.referral_stats(),
  public.set_referral_status(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_referral_by_username(text), public.referral_stats(),
  public.set_referral_status(uuid,text,text) TO authenticated;

COMMIT;

-- ROLLBACK (manual):
-- DROP FUNCTION IF EXISTS public.set_referral_status(uuid,text,text), public.referral_stats(), public.register_referral_by_username(text);
-- ALTER TABLE public.referrals DROP COLUMN IF EXISTS status, DROP COLUMN IF EXISTS status_reason,
--   DROP COLUMN IF EXISTS validated_at, DROP COLUMN IF EXISTS reviewed_by, DROP COLUMN IF EXISTS reviewed_at;
