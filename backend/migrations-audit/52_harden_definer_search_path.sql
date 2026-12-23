-- 52 : durcissement `search_path` de TOUTES les autres fonctions SECURITY DEFINER de `public`.
--
-- SUITE DE LA 51
-- La migration 51 a durci les 35 fonctions qui s'appuient sur les contrôles OWNER.
-- L'audit du reste du backend a trouvé 87 autres fonctions SECURITY DEFINER encore en
-- `search_path=public` (sans `pg_temp` en dernier) : `pg_temp` y était donc recherché
-- en PREMIER, ce qui permet à un compte authentifié de masquer une table réelle par une
-- table temporaire du même nom. 66 d'entre elles lisent ou écrivent des tables sans les
-- qualifier, dont des fonctions qui décident d'un droit d'accès (`are_friends`,
-- `can_view_content`, `is_blocked_between`, `channel_owner_of`, `can_invite_to_game`,
-- `acting_uid`, `badge_of`, `game_board`…).
--
-- PRINCIPE (identique à la 51)
-- Aucun corps de fonction n'est réécrit : seul le `search_path` change
-- (`public, pg_temp` — pg_temp explicitement EN DERNIER). Signatures, corps, valeurs de
-- retour, messages, droits (ACL), propriétaires et volatilité restent identiques.
--
-- PÉRIMÈTRE (sélection dans le catalogue, pas une liste figée)
--   * toutes les fonctions SECURITY DEFINER de `public`
--   * SAUF les 35 du périmètre de la 51 (jamais touchées ici)
--   * SAUF celles déjà durcies (pg_temp déjà présent — par exemple la 50)
--   * et si une seule fonction hors périmètre a un `search_path` non standard (ni absent,
--     ni `public`…), la migration s'ARRÊTE sans rien appliquer : on ne durcit jamais à moitié.
-- La sélection par catalogue est volontaire : elle s'adapte exactement à ce qui existe
-- réellement en production (aucune fonction inventée, aucune fonction absente exigée).
--
-- Vérification embarquée : refuse de valider s'il reste, hors périmètre 51, une fonction
-- SECURITY DEFINER sans `pg_temp` en dernier — ou si une fonction de la 51 a été modifiée.
-- Rollback : 52_harden_definer_search_path.rollback.sql
begin;

do $maj$
declare
  -- Périmètre de la 51 : ne jamais modifier ces 35 fonctions ici.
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
  r record;
  n int := 0;            -- durcies par cette exécution
  deja int := 0;         -- déjà en public, pg_temp (50, ou 52 déjà passée)
  exotiques text := '';  -- search_path non standard : on s'arrête pour inspection
  nb_exotiques int := 0;
begin
  -- 0) Aucune fonction hors périmètre ne doit avoir un `search_path` non standard :
  --    on préfère ne rien appliquer plutôt que de durcir à moitié.
  select count(*), string_agg(p.proname || ' (' || array_to_string(p.proconfig, ',') || ')', ', ' order by p.proname)
    into nb_exotiques, exotiques
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.prosecdef
     and not (p.proname = any (scope51))
     and p.proconfig is not null
     and array_to_string(p.proconfig, ',') not like 'search_path=public%'
     and array_to_string(p.proconfig, ',') !~* 'pg_temp';

  if nb_exotiques > 0 then
    raise exception '52 : % fonction(s) hors périmètre 51 ont un search_path non standard : % — migration interrompue, rien n''est appliqué. Vérifier avant de relancer.',
      nb_exotiques, exotiques;
  end if;

  for r in
    select p.oid::regprocedure as signature, p.proname, p.proconfig
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.prosecdef
       and not (p.proname = any (scope51))
     order by p.proname
  loop
    -- Déjà durcie : on n'y touche pas (idempotence, et respect de la 50).
    if r.proconfig is not null and array_to_string(r.proconfig, ',') ~* 'pg_temp' then
      deja := deja + 1;
      continue;
    end if;

    -- `search_path` absent (hérité de l'appelant) ou `public[, …]` : on durcit.
    execute format('alter function %s set search_path to %L, %L', r.signature, 'public', 'pg_temp');
    n := n + 1;
  end loop;

  if n = 0 and deja = 0 then
    raise exception '52 : aucune fonction SECURITY DEFINER trouvée hors périmètre 51 — état de la base inattendu, rien n''est appliqué';
  end if;

  raise notice '52 : % fonction(s) durcie(s), % déjà conforme(s), 0 search_path non standard',
    n, deja;
end $maj$;

-- =====================================================================
-- Vérification embarquée : échoue (donc annule tout) si un durcissement manque
-- =====================================================================
do $verif$
declare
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
  r record; cfg text;
  restantes text := ''; nb_restantes int := 0;
  durcies int := 0;
begin
  -- 1) Le périmètre 51 doit rester intact (pg_temp en dernier), sans quoi on annule.
  for r in
    select p.oid::regprocedure as signature, p.proname from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = any (scope51)
  loop
    select array_to_string(p.proconfig, ',') into cfg from pg_proc p where p.oid = r.signature::oid;
    if cfg is null or cfg !~* 'search_path=[^,]*,\s*pg_temp\s*$' then
      raise exception '52 : la fonction du périmètre 51 % n''est pas durcie (proconfig=%) — migration annulée',
        r.signature, coalesce(cfg, 'aucun');
    end if;
    durcies := durcies + 1;
  end loop;

  select count(distinct p.proname) into durcies
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname = any (scope51)
     and array_to_string(p.proconfig, ',') ~* 'search_path=[^,]*,\s*pg_temp\s*$';
  if durcies <> 35 then
    raise exception '52 : % nom(s) du périmètre 51 durci(s) sur 35 — migration annulée (appliquer la 51 d''abord)', durcies;
  end if;

  -- 2) Il ne doit plus rester de fonction SECURITY DEFINER hors 51 sans pg_temp en dernier.
  for r in
    select p.oid::regprocedure as signature, p.proname, p.proconfig from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.prosecdef
       and not (p.proname = any (scope51))
  loop
    cfg := coalesce(array_to_string(r.proconfig, ','), '');
    if cfg !~* 'search_path=[^,]*,\s*pg_temp\s*$' then
      nb_restantes := nb_restantes + 1;
      restantes := restantes || ' ' || r.proname || '(' || coalesce(cfg, 'aucun') || ')';
    end if;
  end loop;

  if nb_restantes > 0 then
    raise exception '52 : % fonction(s) SECURITY DEFINER encore non durcie(s) hors périmètre 51 : % — migration annulée',
      nb_restantes, restantes;
  end if;

  raise notice '52 : vérification OK — périmètre 51 intact (% fonctions), plus aucune fonction SECURITY DEFINER hors 51 sans pg_temp en dernier',
    durcies;
end $verif$;

commit;
