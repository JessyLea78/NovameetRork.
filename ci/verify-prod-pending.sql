-- État des migrations NovaMeet EN PRODUCTION — 100 % lecture seule.
-- À coller dans Supabase → SQL Editor (projet konpsvqdyqrbmcfefabu).
-- Aucun DDL, aucun DML, aucune écriture : uniquement des SELECT sur le catalogue.
--
-- Chaque ligne : <migration> | <objet> | PRESENT / ABSENT
-- Rien n'est modifié ; ce script peut être relancé autant de fois que nécessaire.

-- 1) Objets des migrations encore en attente (43, 44, 49, 50, 52) et de la 51.
with attendu(migration, type, nom) as (values
  -- 43 — suppressions de messages
  ('43','table','message_user_deletions'),
  ('43','fn','hide_conversation'),
  ('43','fn','delete_messages_for_me'),
  ('43','fn','retract_message'),
  -- 44 — invitations en direct
  ('44','table','live_invitations'),
  ('44','fn','invite_to_live'),
  ('44','fn','respond_live_invitation'),
  ('44','fn','cancel_live_invitation'),
  -- 49 — invitations fondateur adressées + Nova Reward
  ('49','col','founder_invitations.viewed_at'),
  ('49','col','founder_invitations.refused_at'),
  ('49','col','founder_invitations.refused_reason'),
  ('49','col','founder_invitations.short_code'),
  ('49','fn','my_founder_invitations'),
  ('49','fn','accept_founder_invitation'),
  ('49','fn','refuse_founder_invitation'),
  ('49','fn','create_founder_invitation_share'),
  ('49','fn','claim_founder_code'),
  ('49','fn','founder_reward'),
  ('49','fn','owner_founders_reward'),
  -- 50 — tableau de parrainage
  ('50','fn','founder_referral_board'),
  ('50','fn','owner_referral_overview'),
  ('50','fn','referral_signup_confirmed'),
  -- 51 — durcissement OWNER (déjà appliquée d'après le propriétaire)
  ('51','fn','is_owner'),
  ('51','fn','assert_owner')
)
select a.migration,
       a.type,
       a.nom,
       case a.type
         when 'table' then case when to_regclass('public.' || a.nom) is null then 'ABSENT' else 'PRESENT' end
         when 'fn'    then case when exists (select 1 from pg_proc p
                                             join pg_namespace n on n.oid = p.pronamespace
                                            where n.nspname = 'public' and p.proname = a.nom)
                                then 'PRESENT' else 'ABSENT' end
         when 'col'   then case when exists (select 1 from pg_attribute at
                                             join pg_class c on c.oid = at.attrelid
                                             join pg_namespace n on n.oid = c.relnamespace
                                            where n.nspname = 'public'
                                              and c.relname = split_part(a.nom, '.', 1)
                                              and at.attname = split_part(a.nom, '.', 2)
                                              and at.attnum > 0 and not at.attisdropped)
                                then 'PRESENT' else 'ABSENT' end
       end as etat
  from attendu a
 order by a.migration, a.type, a.nom;

-- 2) Migration 51 : les 35 fonctions du périmètre doivent avoir pg_temp EN DERNIER.
with perimetre(nom) as (values
  ('is_owner'),('assert_owner'),('admin_reschedule_post'),('admin_review_certification'),
  ('admin_suspend_user'),('admin_unsuspend_user'),('owner_audit_log'),('owner_certification_requests'),
  ('owner_founder_invitations'),('owner_founders'),('owner_network_stats'),('owner_overview'),
  ('owner_recent_reports'),('owner_revoke_session'),('owner_scheduled_posts'),('owner_search_users'),
  ('owner_sessions'),('owner_user_detail'),('owner_2fa_recovery_consume'),('owner_2fa_recovery_generate'),
  ('owner_2fa_recovery_status'),('assign_personal_founder'),('create_editorial_profile'),
  ('create_founder_invitation'),('create_founder_invitation_for_user'),('revoke_founder_invitation'),
  ('founders_count'),('my_identities'),('profile_stats'),('guard_birth_date'),
  ('review_birth_date_correction'),('set_feature_flag'),('set_seasonal_theme'),('start_live'),
  ('set_referral_status'))
select '51' as migration,
       count(p.oid) filter (where array_to_string(p.proconfig, ',') ~* 'search_path=[^,]*,\s*pg_temp\s*$') as durcies,
       count(*) as attendues,
       case when count(p.oid) filter (where array_to_string(p.proconfig, ',') ~* 'search_path=[^,]*,\s*pg_temp\s*$') = 35
             and count(distinct pe.nom) = 35
            then 'PASS' else 'ECHEC' end as verdict
  from perimetre pe
  left join pg_proc p on p.proname = pe.nom
                     and p.pronamespace = 'public'::regnamespace;

-- 3) Migration 52 : plus aucune fonction SECURITY DEFINER hors périmètre 51 sans pg_temp en dernier.
select '52' as migration,
       count(*) as restantes_sans_pg_temp,
       case when count(*) = 0 then 'PASS' else 'ECHEC' end as verdict
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
 where p.prosecdef
   and p.proname not in ('is_owner','assert_owner','admin_reschedule_post','admin_review_certification',
     'admin_suspend_user','admin_unsuspend_user','owner_audit_log','owner_certification_requests',
     'owner_founder_invitations','owner_founders','owner_network_stats','owner_overview',
     'owner_recent_reports','owner_revoke_session','owner_scheduled_posts','owner_search_users',
     'owner_sessions','owner_user_detail','owner_2fa_recovery_consume','owner_2fa_recovery_generate',
     'owner_2fa_recovery_status','assign_personal_founder','create_editorial_profile',
     'create_founder_invitation','create_founder_invitation_for_user','revoke_founder_invitation',
     'founders_count','my_identities','profile_stats','guard_birth_date',
     'review_birth_date_correction','set_feature_flag','set_seasonal_theme','start_live',
     'set_referral_status')
   and not coalesce(array_to_string(p.proconfig, ',') ~* 'search_path=[^,]*,\s*pg_temp\s*$', false);

-- 4) Volumétrie (lecture seule) : confirme qu'aucune donnée n'a bougé.
-- Volumetrie : uniquement les tables reellement presentes (aucune erreur si une table manque).
do $$
declare
  t text; n bigint; ligne text := '';
begin
  foreach t in array array['referrals','app_roles','profiles','founder_invitations','notifications'] loop
    if to_regclass('public.' || t) is null then
      ligne := ligne || t || '=ABSENTE  ';
    else
      execute format('select count(*) from public.%I', t) into n;
      ligne := ligne || t || '=' || n || '  ';
    end if;
  end loop;
  raise notice 'VOLUMETRIE (lecture seule) : %', ligne;
end $$;
