-- 51 : durcissement `search_path` des contrôles OWNER et de toutes les fonctions qui en dépendent.
--
-- PROBLÈME (démontré, pas théorique)
-- `pg_temp` est recherché EN PREMIER par PostgreSQL dès qu'il n'est pas explicitement
-- placé dans `search_path`. Une fonction SECURITY DEFINER qui lit une table sans la
-- qualifier peut donc lire une table temporaire créée par l'appelant.
-- `public.is_owner()` lisait `app_roles` sans schéma et `public.assert_owner()`
-- appelait `is_owner()` sans schéma : un compte authentifié quelconque pouvait créer
-- `create temp table app_roles(...)` et se faire passer pour OWNER dans TOUTES les
-- fonctions qui s'appuient sur ce contrôle.
--
-- CORRECTION
-- Aucune logique métier n'est réécrite : on ne change QUE le `search_path` des
-- fonctions concernées (`public, pg_temp` — pg_temp explicitement EN DERNIER).
-- Les corps, les signatures, les valeurs de retour, les messages d'erreur, les
-- droits (ACL) et les commentaires restent identiques. Une fonction dont l'état
-- antérieur n'est pas `search_path=public` n'est PAS modifiée : la migration
-- s'arrête (rien n'est appliqué) pour inspection.
--
-- PÉRIMÈTRE : 35 fonctions.
--   * 2 garde-fous ......... is_owner, assert_owner
--   * 33 fonctions qui s'appuient sur eux :
--       - administration (16) : admin_reschedule_post, admin_review_certification,
--           admin_suspend_user, admin_unsuspend_user, owner_audit_log,
--           owner_certification_requests, owner_founder_invitations, owner_founders,
--           owner_network_stats, owner_overview, owner_recent_reports,
--           owner_revoke_session, owner_scheduled_posts, owner_search_users,
--           owner_sessions, owner_user_detail
--       - récupération 2FA (3) : owner_2fa_recovery_consume,
--           owner_2fa_recovery_generate, owner_2fa_recovery_status
--       - fondateurs / rôles (8) : assign_personal_founder, create_editorial_profile,
--           create_founder_invitation, create_founder_invitation_for_user,
--           revoke_founder_invitation, founders_count, my_identities, profile_stats
--       - comptes (2) : guard_birth_date, review_birth_date_correction
--       - réglages / lives (3) : set_feature_flag, set_seasonal_theme, start_live
--       - parrainage (1) : set_referral_status
--
-- GARDE-FOUS DE LA MIGRATION
--   1. les 35 fonctions doivent exister, sinon la migration s'arrête (rien n'est appliqué) ;
--   2. aucune fonction ne doit avoir un `search_path` autre que `public` (ou déjà durci) ;
--   3. après application, les 35 doivent être en `public, pg_temp`, sinon tout est annulé.
--
-- Rollback : 51_harden_owner_search_path.rollback.sql (remet `search_path=public`).
begin;

do $maj$
declare
  -- Les 35 fonctions du périmètre (cette liste fait foi : 35 noms, aucun doublon).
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
  r record;
  n int := 0;           -- fonctions effectivement durcies par cette exécution
  conformes int := 0;   -- fonctions déjà en `public, pg_temp`
  vus int := 0;         -- noms distincts couverts (contrôle final)
begin
  -- 1) Les 35 doivent exister. Une seule absence arrête tout, sans rien appliquer.
  select count(*), string_agg(nom, ', ' order by nom)
    into nb_manquantes, manquantes
    from unnest(perimetre) as nom
   where not exists (select 1
                       from pg_proc p
                      where p.pronamespace = 'public'::regnamespace
                        and p.proname = nom);

  if nb_manquantes > 0 then
    raise exception '51 : % fonction(s) du périmètre absente(s) sur % : % — migration interrompue, rien n''est appliqué',
      nb_manquantes, attendu, manquantes;
  end if;

  -- 2) Application : seul le search_path change (corps, signature, droits et ACL inchangés).
  for r in
    select p.oid::regprocedure as signature, p.proname, p.proconfig
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname = any (perimetre)
     order by p.proname
  loop
    -- Précondition : état antérieur connu. `public, pg_temp` est accepté (rejouable).
    if r.proconfig is null
       or array_to_string(r.proconfig, ',') not in ('search_path=public', 'search_path=public, pg_temp') then
      raise exception '51 : état inattendu pour % (proconfig=%) — migration interrompue, rien n''est appliqué',
        r.signature, coalesce(array_to_string(r.proconfig, ','), 'aucun');
    end if;

    if array_to_string(r.proconfig, ',') = 'search_path=public' then
      execute format('alter function %s set search_path to %L, %L', r.signature, 'public', 'pg_temp');
      n := n + 1;
    else
      conformes := conformes + 1;
    end if;
  end loop;

  -- 3) Le compte doit tomber juste : les 35 NOMS distincts doivent être couverts
  --    (comptage par nom : une éventuelle surcharge ne fausse pas le total).
  select count(distinct p.proname) into vus
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname = any (perimetre)
     and array_to_string(p.proconfig, ',') in ('search_path=public', 'search_path=public, pg_temp');

  if vus <> attendu then
    raise exception '51 : % fonction(s) distincte(s) traitée(s) sur % attendues — migration interrompue, rien n''est appliqué',
      vus, attendu;
  end if;

  raise notice '51 : % fonction(s) durcie(s) (pg_temp en dernier), % déjà conforme(s) — total % noms sur %',
    n, conformes, vus, attendu;
end $maj$;

-- =====================================================================
-- Vérification embarquée : échoue (donc annule tout) si un durcissement manque
-- =====================================================================
do $verif$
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
  r record; cfg text; durcies int := 0;
begin
  for r in
    select p.oid::regprocedure as signature, p.proname
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname = any (perimetre)
  loop
    select array_to_string(p.proconfig, ',') into cfg from pg_proc p
     where p.oid = r.signature::oid;
    if cfg is null or cfg !~* 'search_path=[^,]*,\s*pg_temp\s*$' then
      raise exception '51 : % n''a pas pg_temp en dernier (proconfig=%)', r.signature, coalesce(cfg, 'aucun');
    end if;
    durcies := durcies + 1;
  end loop;

  -- Les 35 NOMS doivent toutes être présentes et durcies.
  select count(distinct p.proname) into durcies
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname = any (perimetre)
     and array_to_string(p.proconfig, ',') ~* 'search_path=[^,]*,\s*pg_temp\s*$';
  if durcies <> attendu then
    raise exception '51 : % fonction(s) du périmètre vérifiée(s), % attendue(s) — migration annulée',
      durcies, attendu;
  end if;

  -- Les garde-fous doivent rester SECURITY DEFINER et appelables par authenticated
  -- (les policies RLS s'appuient dessus) : rien d'autre n'a été modifié.
  if not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
                  and proname = 'is_owner' and prosecdef) then
    raise exception '51 : is_owner n''est plus SECURITY DEFINER';
  end if;
  if not has_function_privilege('authenticated', 'public.is_owner(uuid)', 'EXECUTE') then
    raise exception '51 : authenticated a perdu EXECUTE sur is_owner (RLS cassée)';
  end if;

  raise notice '51 : vérification OK — % fonctions en search_path=public, pg_temp', durcies;
end $verif$;

commit;
