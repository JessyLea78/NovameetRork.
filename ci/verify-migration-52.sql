-- Vérification de la migration 52 EN PRODUCTION (à lancer après application).
-- 100 % lecture seule : aucun DDL, aucun DML, aucune écriture (même temporaire).
-- Sortie : une ligne PASS/ECHEC par contrôle, à copier telle quelle.
--
-- À exécuter dans le SQL editor Supabase (ou psql), en tant que propriétaire de la base.

-- 1) Aucune fonction SECURITY DEFINER ne doit rester sans pg_temp EN DERNIER (hors périmètre 51)
do $v1$
declare
  restantes text;
  nb int;
begin
  select count(*), string_agg(p.proname, ' ' order by p.proname)
    into nb, restantes
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.prosecdef
     and not (p.proname = any (array[
       'is_owner','assert_owner',
       'admin_reschedule_post','admin_review_certification','admin_suspend_user','admin_unsuspend_user',
       'owner_audit_log','owner_certification_requests','owner_founder_invitations','owner_founders',
       'owner_network_stats','owner_overview','owner_recent_reports','owner_revoke_session',
       'owner_scheduled_posts','owner_search_users','owner_sessions','owner_user_detail',
       'owner_2fa_recovery_consume','owner_2fa_recovery_generate','owner_2fa_recovery_status',
       'assign_personal_founder','create_editorial_profile','create_founder_invitation',
       'create_founder_invitation_for_user','revoke_founder_invitation','founders_count',
       'my_identities','profile_stats','guard_birth_date','review_birth_date_correction',
       'set_feature_flag','set_seasonal_theme','start_live','set_referral_status']))
     and not coalesce(array_to_string(p.proconfig, ',') ~* 'search_path=[^,]*,\s*pg_temp\s*$', false);

  if nb = 0 then
    raise notice 'V1. definer hors 51 durcies par la 52 : 0 restante -> PASS';
  else
    raise notice 'V1. definer hors 51 durcies par la 52 : % restante(s) (% ) -> ECHEC', nb, restantes;
  end if;
end $v1$;

-- 2) Le périmètre de la 51 est intact (35 noms distincts, tous durcis)
do $v2$
declare
  durcies int;
begin
  select count(distinct p.proname) into durcies
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname = any (array[
       'is_owner','assert_owner',
       'admin_reschedule_post','admin_review_certification','admin_suspend_user','admin_unsuspend_user',
       'owner_audit_log','owner_certification_requests','owner_founder_invitations','owner_founders',
       'owner_network_stats','owner_overview','owner_recent_reports','owner_revoke_session',
       'owner_scheduled_posts','owner_search_users','owner_sessions','owner_user_detail',
       'owner_2fa_recovery_consume','owner_2fa_recovery_generate','owner_2fa_recovery_status',
       'assign_personal_founder','create_editorial_profile','create_founder_invitation',
       'create_founder_invitation_for_user','revoke_founder_invitation','founders_count',
       'my_identities','profile_stats','guard_birth_date','review_birth_date_correction',
       'set_feature_flag','set_seasonal_theme','start_live','set_referral_status'])
     and array_to_string(p.proconfig, ',') ~* 'search_path=[^,]*,\s*pg_temp\s*$';

  if durcies = 35 then
    raise notice 'V2. perimetre 51 inchange : 35 / 35 durcies -> PASS';
  else
    raise notice 'V2. perimetre 51 inchange : % / 35 durcies -> ECHEC', durcies;
  end if;
end $v2$;

-- 3) Les trois fonctions du parrainage (migration 50) sont toujours en place et durcies
do $v3$
declare
  n int;
  total int;
begin
  select count(*), count(*) filter (where array_to_string(p.proconfig, ',') ~* 'pg_temp\s*$')
    into total, n
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('founder_referral_board','owner_referral_overview','referral_signup_confirmed');

  if total = 3 and n = 3 then
    raise notice 'V3. parrainage 50 : 3 / 3 fonctions presentes et durcies -> PASS';
  else
    raise notice 'V3. parrainage 50 : % presente(s), % durcie(s) sur 3 -> ECHEC', total, n;
  end if;
end $v3$;

-- 4) Aucune fonction ne conserve un search_path non standard (ni absent, ni public[, pg_temp])
do $v4$
declare
  nb int;
  noms text;
begin
  select count(*), string_agg(p.proname || ' (' || array_to_string(p.proconfig, ',') || ')', ', ')
    into nb, noms
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proconfig is not null
     and array_to_string(p.proconfig, ',') !~* '^search_path=(public|[^,]+, pg_temp)';

  if nb = 0 then
    raise notice 'V4. search_path non standard : aucun -> PASS';
  else
    raise notice 'V4. search_path non standard : % (%) -> ECHEC', nb, noms;
  end if;
end $v4$;

-- 5) Contrôle d'accès : is_owner reste SECURITY DEFINER et appelable par authenticated
do $v5$
declare
  definer boolean;
  auth_ok boolean;
  anon_ok boolean;
begin
  select p.prosecdef into definer
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname = 'is_owner'
   order by p.oid limit 1;

  auth_ok := has_function_privilege('authenticated', 'public.is_owner(uuid)', 'EXECUTE');
  anon_ok := has_function_privilege('anon', 'public.is_owner(uuid)', 'EXECUTE');

  if coalesce(definer, false) and auth_ok then
    raise notice 'V5. is_owner : SECURITY DEFINER=% , EXECUTE authenticated=% , EXECUTE anon=% -> PASS',
      definer, auth_ok, anon_ok;
  else
    raise notice 'V5. is_owner : SECURITY DEFINER=% , EXECUTE authenticated=% -> ECHEC', definer, auth_ok;
  end if;
end $v5$;

-- 6) Inventaire (lecture seule, pas un échec) : fonctions SECURITY DEFINER encore ouvertes à anon
do $v6$
declare
  nb int;
  noms text;
begin
  select count(*), string_agg(p.proname, ' ' order by p.proname)
    into nb, noms
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.prosecdef
     and has_function_privilege('anon', p.oid, 'EXECUTE');

  raise notice 'V6. definer avec EXECUTE anon : % (%) -> INFO', nb, coalesce(noms, 'aucune');
end $v6$;

-- 7) Aucune fonction du catalogue public n'a été supprimée par la 52 (compte global)
do $v7$
declare
  nb int;
begin
  select count(*) into nb
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace;

  raise notice 'V7. fonctions public au total : % (aucune suppression attendue) -> INFO', nb;
end $v7$;
