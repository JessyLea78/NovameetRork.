-- Vérification de la migration 51 EN PRODUCTION (à lancer après application).
-- 100 % lecture seule : toutes les écritures éventuelles sont dans des transactions
-- terminées par ROLLBACK, et l'action OWNER testée vise un identifiant inexistant.
-- Sortie : une ligne PASS/ECHEC par contrôle, à copier telle quelle.
--
-- À exécuter dans le SQL editor Supabase (ou psql), en tant que propriétaire de la base.

-- 1) Inventaire : toute fonction du périmètre doit avoir pg_temp EN DERNIER
do $inv$
declare
  -- La liste fait foi : 35 fonctions attendues.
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
  r record; cfg text; total int := 0; mauvaises text := ''; manquantes text := '';
begin
  for r in select p.oid, p.proname, p.proconfig from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.proname = any (perimetre)
  loop
    total := total + 1;
    cfg := coalesce(array_to_string(r.proconfig, ','), '');
    if cfg !~* 'search_path=[^,]*,\s*pg_temp\s*$' then
      mauvaises := mauvaises || ' ' || r.proname;
    end if;
  end loop;
  select string_agg(nom, ' ' order by nom) into manquantes
    from unnest(perimetre) as nom
   where not exists (select 1 from pg_proc p
                      where p.pronamespace = 'public'::regnamespace and p.proname = nom);
  raise notice 'V1. inventaire 35 fonctions : % presente(s), non durcies : %, absentes : % -> %',
    total, coalesce(nullif(mauvaises,''), 'aucune'), coalesce(manquantes, 'aucune'),
    case when total = 35 and mauvaises = '' then 'PASS' else 'ECHEC' end;
end $inv$;

-- 2) Un compte NON-OWNER ne peut pas usurper OWNER avec des tables temporaires
begin;
create temp table _v51_roles(user_id uuid, role text, founder_number int);
insert into _v51_roles
  select (select u.id from auth.users u
           where not exists (select 1 from public.app_roles a
                              where a.user_id = u.id and a.role = 'owner')
           limit 1), 'owner', 1;
select set_config('request.jwt.claim.sub', (select user_id::text from _v51_roles limit 1), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims',
  json_build_object('sub', (select user_id from _v51_roles limit 1), 'role', 'authenticated')::text, true);

create temp table app_roles(user_id uuid, role text, founder_number int);
insert into app_roles select user_id, role, founder_number from _v51_roles;

set local role authenticated;

do $att$
begin
  begin
    perform public.assert_owner();
    raise notice 'V2. assert_owner refuse un intrus                : ECHEC (accepte)';
  exception when others then
    raise notice 'V2. assert_owner refuse un intrus                : % (%)',
      case when sqlerrm = 'forbidden' then 'PASS' else 'ECHEC' end, sqlerrm;
  end;

  begin
    if public.is_owner(auth.uid()) then
      raise notice 'V3. is_owner(compte non-owner) = false           : ECHEC (true)';
    else
      raise notice 'V3. is_owner(compte non-owner) = false           : PASS';
    end if;
  exception when others then
    raise notice 'V3. is_owner(compte non-owner) = false           : ECHEC (%)', sqlerrm;
  end;

  -- Action administrative réelle : identifiant de parrainage inexistant,
  -- donc aucune ligne ne peut être modifiée, même si le blocage échouait.
  if not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
                  and proname = 'set_referral_status') then
    raise notice 'V4. action OWNER refusee a un non-owner           : INFO (set_referral_status absent)';
  else
    begin
      perform public.set_referral_status('00000000-0000-0000-0000-0000000000ff', 'validated', 'verification 51');
      raise notice 'V4. action OWNER refusee a un non-owner           : ECHEC (acceptee)';
    exception when others then
      raise notice 'V4. action OWNER refusee a un non-owner           : % (%)',
        case when sqlerrm = 'forbidden' then 'PASS' else 'ECHEC' end, sqlerrm;
    end;
  end if;
end $att$;

rollback;

-- 3) Le OWNER garde tous ses accès (toujours en transaction annulée)
begin;
select set_config('request.jwt.claim.sub',
  (select user_id::text from public.app_roles where role = 'owner' order by founder_number limit 1), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims',
  json_build_object('sub', (select user_id from public.app_roles where role = 'owner' order by founder_number limit 1),
                    'role', 'authenticated')::text, true);
set local role authenticated;

do $own$
begin
  begin
    perform public.assert_owner();
    raise notice 'V5. OWNER : assert_owner accepte                  : PASS';
  exception when others then
    raise notice 'V5. OWNER : assert_owner accepte                  : ECHEC (%)', sqlerrm;
  end;

  begin
    if public.is_owner(auth.uid()) then
      raise notice 'V6. OWNER : is_owner = true                       : PASS';
    else
      raise notice 'V6. OWNER : is_owner = true                       : ECHEC (false)';
    end if;
  exception when others then
    raise notice 'V6. OWNER : is_owner = true                       : ECHEC (%)', sqlerrm;
  end;

  begin
    if not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
                    and proname = 'set_referral_status') then
      raise notice 'V7. OWNER : action administrative toujours possible: INFO (set_referral_status absent)';
    else
      perform public.set_referral_status('00000000-0000-0000-0000-0000000000ff', 'pending', 'verification 51 OWNER');
      raise notice 'V7. OWNER : action administrative toujours possible: PASS';
    end if;
  exception when others then
    raise notice 'V7. OWNER : action administrative toujours possible: ECHEC (%)', sqlerrm;
  end;
end $own$;

rollback;

-- 4) Les garde-fous restent exécutables par authenticated (policies RLS intactes)
do $acl$
begin
  raise notice 'V8. authenticated garde EXECUTE sur is_owner       : %',
    case when has_function_privilege('authenticated', 'public.is_owner(uuid)', 'EXECUTE')
          then 'PASS' else 'ECHEC (RLS cassee)' end;
  raise notice 'V9. is_owner est toujours SECURITY DEFINER         : %',
    case when exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
                       and proname = 'is_owner' and prosecdef)
          then 'PASS' else 'ECHEC' end;
  raise notice 'V10. migration 50 non appliquee (inchangee)        : %',
    case when not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
                           and proname in ('founder_referral_board','owner_referral_overview','referral_signup_confirmed'))
          then 'PASS (absente, comme prevu)' else 'INFO (presente)' end;
end $acl$;
