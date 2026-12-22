-- Désactive l'attribution différée par intent sans desserrer les protections.
-- Les lignes public.referrals déjà créées restent intactes.
BEGIN;
DROP TRIGGER IF EXISTS novameet_attribute_referral_on_auth_signup ON auth.users;
DROP FUNCTION IF EXISTS public.attribute_referral_on_auth_user_insert();
DROP FUNCTION IF EXISTS public.claim_referral_intent(uuid);
DROP FUNCTION IF EXISTS public.start_referral_intent(text);
DROP TABLE IF EXISTS public.referral_intents;
-- Les RPC historiques de post-inscription restent révoqués : les réactiver
-- réintroduirait l'attribution par compte existant et à un pseudo choisi après coup.
NOTIFY pgrst, 'reload schema';
COMMIT;
