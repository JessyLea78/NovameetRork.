-- Rollback de la migration 50 : retire uniquement ce qu'elle a créé.
begin;
drop function if exists public.owner_referral_overview();
drop function if exists public.founder_referral_board();
drop function if exists public.referral_signup_confirmed(uuid);
drop index if exists public.referrals_referrer_created_idx;
commit;
