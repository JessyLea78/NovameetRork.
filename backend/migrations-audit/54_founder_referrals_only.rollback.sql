-- Rollback complet de la migration 54 : retire uniquement son intent/trigger/rate-limit
-- et rétablit les fonctions, search_path et ACL pré-54 (migrations 16, 20 et 50).
-- Les lignes public.referrals ne sont ni supprimées ni réécrites.
-- ATTENTION : ce rollback restaure aussi register_referral_by_username(text) de la
-- migration 20, qui autorise l'attribution post-inscription pendant 2 jours. C'est
-- l'ancien comportement exact, moins strict que 54; ne l'exécuter qu'en connaissance
-- de cause. Le rollback ne modifie pas la migration 53 ni aucune donnée utilisateur.
BEGIN;

DROP TRIGGER IF EXISTS novameet_attribute_referral_on_auth_signup_v54 ON auth.users;
DROP FUNCTION IF EXISTS public.attribute_referral_on_auth_user_insert();
DROP FUNCTION IF EXISTS public.claim_referral_intent(uuid);
DROP FUNCTION IF EXISTS public.start_referral_intent(text);
DROP TABLE IF EXISTS public.referral_intent_rate_limits;
DROP TABLE IF EXISTS public.referral_intents;

-- Migration 20: restaurer exactement l'ancienne RPC par pseudo.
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
  RETURN jsonb_build_object('ok', true, 'reason', 'pending');
END $$;

-- Migration 20: restaurer l'ancien RPC de statistiques, accessible à tout compte
-- authentifié (il ne donne que les lignes dont auth.uid() est le referrer).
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

-- Migration 50: restaurer le tableau fondateur pré-54 (OWNER ou founder) et son
-- search_path configuré public, pg_temp. referral_signup_confirmed() reste en place.
CREATE OR REPLACE FUNCTION public.founder_referral_board() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  me uuid := auth.uid();
  code text;
  res jsonb;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.app_roles a
                  WHERE a.user_id = me AND a.role IN ('owner','founder')) THEN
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

-- Restore the pre-54 ACLs explicitly, including the legacy UUID RPC from migration 16.
REVOKE ALL ON FUNCTION public.register_referral(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.register_referral(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.register_referral_by_username(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.register_referral_by_username(text) TO authenticated;
REVOKE ALL ON FUNCTION public.referral_stats() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.referral_stats() TO authenticated;
REVOKE ALL ON FUNCTION public.founder_referral_board() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.founder_referral_board() TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
