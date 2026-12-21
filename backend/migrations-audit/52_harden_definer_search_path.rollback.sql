-- Rollback de la migration 52 : remet `search_path=public` sur les fonctions qu'elle a durcies.
-- Ne touche NI au périmètre de la 51 (35 fonctions), NI aux fonctions de la 50
-- (déjà durcies à leur création) : elles restent en `public, pg_temp`.
begin;
do $rb$
declare
  -- Périmètre 51 : jamais modifié par la 51/52.
  scope51 text[] := array[
    'is_owner','assert_owner',
    'admin_reschedule_post','admin_review_certification','admin_suspend_user','admin_unsuspend_user',
    'owner_audit_log','owner_certification_requests','owner_founder_invitations','owner_founders',
    'owner_network_stats','owner_overview','owner_recent_reports','owner_revoke_session',
    'owner_scheduled_posts','owner_search_users','owner_sessions','owner_user_detail',
    'owner_2fa_recovery_consume','owner_2fa_recovery_generate','owner_2fa_recovery_status',
    'assign_personal_founder','create_editorial_profile','create_founder_invitation',
    'create_founder_invitation_for_user','revoke_founder_invitation','founders_count',
    'my_identities','profile_stats',
    'guard_birth_date','review_birth_date_correction',
    'set_feature_flag','set_seasonal_theme','start_live',
    'set_referral_status'
  ];
  -- Fonctions créées durcies par la migration 50 : le rollback de la 52 ne les touche pas.
  scope50 text[] := array['founder_referral_board','owner_referral_overview','referral_signup_confirmed'];
  r record; n int := 0;
begin
  for r in
    select p.oid::regprocedure as signature, p.proname, p.proconfig from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.prosecdef
       and not (p.proname = any (scope51))
       and not (p.proname = any (scope50))
       and array_to_string(p.proconfig, ',') = 'search_path=public, pg_temp'
  loop
    execute format('alter function %s set search_path to %L', r.signature, 'public');
    n := n + 1;
  end loop;
  raise notice '52 rollback : % fonction(s) revenues à search_path=public (51 et 50 intactes)', n;
end $rb$;
commit;
