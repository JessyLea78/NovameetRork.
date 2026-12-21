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
-- antérieur n'est pas exactement `search_path=public` n'est PAS modifiée :
-- la migration s'arrête (rien n'est appliqué) pour inspection.
--
-- PÉRIMÈTRE : 34 fonctions — les 2 garde-fous (`is_owner`, `assert_owner`) et les
-- 32 fonctions qui les appellent (administration, fondateurs, parrainage, lives,
-- récupération 2FA, réglages). Inventaire complet en tête de ce fichier.
--
-- Vérification embarquée : refuse de valider si une seule fonction du périmètre
-- n'a pas `pg_temp` en dernier.
-- Rollback : 51_harden_owner_search_path.rollback.sql (remet `search_path=public`).
begin;

-- =====================================================================
-- Inventaire appliqué (34 fonctions)
--   * garde-fous ......... is_owner, assert_owner
--   * administration ..... admin_reschedule_post, admin_review_certification,
--                          admin_suspend_user, admin_unsuspend_user,
--                          owner_audit_log, owner_certification_requests,
--                          owner_founder_invitations, owner_founders,
--                          owner_network_stats, owner_overview,
--                          owner_recent_reports, owner_revoke_session,
--                          owner_scheduled_posts, owner_search_users,
--                          owner_sessions, owner_user_detail,
--                          owner_2fa_recovery_consume, owner_2fa_recovery_generate,
--                          owner_2fa_recovery_status
--   * fondateurs / rôles . assign_personal_founder, create_editorial_profile,
--                          create_founder_invitation,
--                          create_founder_invitation_for_user,
--                          revoke_founder_invitation, founders_count,
--                          my_identities, profile_stats
--   * comptes ............ guard_birth_date, review_birth_date_correction
--   * réglages / lives ... set_feature_flag, set_seasonal_theme, start_live
--   * parrainage ......... set_referral_status
-- =====================================================================
do $maj$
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
  r record;
  n int := 0;
begin
  for r in
    select p.oid::regprocedure as signature, p.proname, p.proconfig
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname = any (perimetre)
     order by p.proname
  loop
    -- Précondition : état antérieur connu, sinon on n'applique rien du tout.
    -- `search_path=public, pg_temp` est accepté pour rendre la migration rejouable.
    if r.proconfig is null
       or array_to_string(r.proconfig, ',') not in ('search_path=public', 'search_path=public, pg_temp') then
      raise exception '51 : état inattendu pour % (proconfig=%) — migration interrompue, rien n''est appliqué',
        r.signature, coalesce(array_to_string(r.proconfig, ','), 'aucun');
    end if;

    if array_to_string(r.proconfig, ',') = 'search_path=public' then
      -- Seul le search_path change : corps, signature, droits et ACL inchangés.
      execute format('alter function %s set search_path to %L, %L', r.signature, 'public', 'pg_temp');
      n := n + 1;
    end if;
  end loop;

  if not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'is_owner')
     or not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'assert_owner') then
    raise exception '51 : is_owner ou assert_owner absent — migration interrompue';
  end if;

  raise notice '51 : % fonction(s) durcie(s) (pg_temp en dernier), % déjà conforme(s)',
    n, (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any (perimetre))- n;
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

  if durcies = 0 then raise exception '51 : aucune fonction trouvée pour le périmètre'; end if;

  -- Les garde-fous doivent rester SECURITY DEFINER et appelables par authenticated
  -- (les policies RLS s'appuient dessus) : rien d'autre n'a été modifié.
  if not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
                  and proname = 'is_owner' and prosecdef) then
    raise exception '51 : is_owner n''est plus SECURITY DEFINER';
  end if;
  if not has_function_privilege('authenticated', 'public.is_owner(uuid)', 'EXECUTE') then
    raise exception '51 : authenticated a perdu EXECUTE sur is_owner (RLS cassée)';
  end if;
end $verif$;

commit;
