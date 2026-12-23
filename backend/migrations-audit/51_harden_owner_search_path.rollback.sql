-- Rollback de la migration 51 : remet `search_path=public` exactement comme avant.
-- Les corps, signatures et droits n'ont jamais été modifiés par la 51.
-- Périmètre identique à la migration : 35 fonctions.
begin;
do $rb$
declare
  perimetre text[] := array[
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
  attendu constant int := 35;
  manquantes text;
  nb_manquantes int;
  r record; n int := 0;
begin
  select count(*), string_agg(nom, ', ' order by nom)
    into nb_manquantes, manquantes
    from unnest(perimetre) as nom
   where not exists (select 1 from pg_proc p
                      where p.pronamespace = 'public'::regnamespace and p.proname = nom);

  if nb_manquantes > 0 then
    raise exception '51 rollback : % fonction(s) du périmètre absente(s) sur % : % — rollback interrompu',
      nb_manquantes, attendu, manquantes;
  end if;

  for r in
    select p.oid::regprocedure as signature
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname = any (perimetre)
  loop
    execute format('alter function %s set search_path to %L', r.signature, 'public');
    n := n + 1;
  end loop;

  if n <> attendu then
    raise exception '51 rollback : % fonction(s) restaurée(s) sur % attendues — rollback interrompu', n, attendu;
  end if;

  raise notice '51 rollback : % fonctions revenues à search_path=public', n;
end $rb$;
commit;
