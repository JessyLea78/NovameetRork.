-- 50 : tableau de parrainage des fondateurs (option A : aucun traçage de clics).
--
-- Chaque fondateur voit son lien personnel et SES cinq compteurs réels :
--   attribués (comptes liés à son lien), confirmés (inscription réellement validée),
--   en attente, validés, refusés.
--
-- « Inscription confirmée » : e-mail confirmé (`email_confirmed_at` non nul), OU
-- connexion Apple/Google réellement effectuée (identité `apple`/`google` dans
-- `auth.identities` ET `last_sign_in_at` non nul). La simple existence d'une
-- identité ne suffit pas : GoTrue en crée une à l'invitation, avant acceptation.
-- Un compte invité jamais accepté, créé mais jamais connecté, ou resté non
-- confirmé n'est donc jamais compté.
-- Le OWNER conserve une vue globale de tous les fondateurs. Un non-fondateur
-- n'obtient rien (`founder_required`) ; un fondateur ne lit jamais les chiffres
-- d'un autre. Aucun GRANT sur `referrals` : tout passe par ces fonctions.
--
-- Strictement additif : aucune migration antérieure n'est modifiée, aucune
-- donnée existante n'est supprimée ni réécrite.
-- Rollback : 50_founder_referral_board.rollback.sql
begin;

-- Lecture du tableau par fondateur : un index évite un balayage complet.
create index if not exists referrals_referrer_created_idx
  on public.referrals (referrer_id, created_at desc);

-- =====================================================================
-- 0) Règle unique « inscription réellement confirmée » (utilisée par les 2 fonctions)
-- =====================================================================
-- SECURITY DEFINER : les clients n'ont aucun droit de lecture sur auth.users/identities.
-- EXECUTE révoqué pour tout le monde : cette fonction ne sert qu'à l'intérieur
-- des deux fonctions ci-dessous, jamais depuis l'application.
create or replace function public.referral_signup_confirmed(p_user uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce((
    select (u.email_confirmed_at is not null)
        or (u.last_sign_in_at is not null
            and exists (select 1 from auth.identities i
                         where i.user_id = u.id and i.provider in ('apple','google')))
    from auth.users u
    where u.id = p_user), false);
$$;

-- =====================================================================
-- 1) Tableau personnel du fondateur (et du OWNER pour lui-même)
-- =====================================================================
create or replace function public.founder_referral_board() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare
  me uuid := auth.uid();
  code text;
  res jsonb;
begin
  if me is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if not public.is_owner(me)
     and not exists (select 1 from app_roles where user_id = me and role = 'founder') then
    raise exception 'founder_required' using errcode = '42501';
  end if;

  select p.username into code from profiles p where p.id = me;

  select jsonb_build_object(
    'code', coalesce(code, ''),
    -- Comptes réellement liés à son lien (une ligne = un parrainage enregistré).
    'attributed', count(*),
    -- Parmi eux, les inscriptions réellement validées (e-mail confirmé, ou Apple/Google).
    'confirmed', count(*) filter (where public.referral_signup_confirmed(r.referred_id)),
    'pending', count(*) filter (where r.status = 'pending'),
    'validated', count(*) filter (where r.status = 'validated'),
    'rejected', count(*) filter (where r.status = 'rejected'),
    'last_at', max(r.created_at)
  ) into res
  from referrals r
  where r.referrer_id = me;

  return res;
end $$;

-- =====================================================================
-- 2) Vue globale OWNER : chaque fondateur et ses résultats
-- =====================================================================
create or replace function public.owner_referral_overview()
returns table(
  founder_number integer, user_id uuid, username text, display_name text,
  attributed integer, confirmed integer, pending integer, validated integer, rejected integer)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform assert_owner();
  return query
    select r.founder_number, r.user_id, p.username, p.display_name,
           count(v.referred_id)::int,
           count(v.referred_id) filter (where public.referral_signup_confirmed(v.referred_id))::int,
           count(v.referred_id) filter (where v.status = 'pending')::int,
           count(v.referred_id) filter (where v.status = 'validated')::int,
           count(v.referred_id) filter (where v.status = 'rejected')::int
    from app_roles r
    left join profiles p on p.id = r.user_id
    left join referrals v on v.referrer_id = r.user_id
    left join auth.users u on u.id = v.referred_id
    where r.role = 'founder'
    group by r.founder_number, r.user_id, p.username, p.display_name
    order by r.founder_number;
end $$;

-- =====================================================================
-- 3) Droits : aucun accès direct aux tables, rien pour anon
-- =====================================================================
-- La règle de confirmation n'est jamais appelable depuis l'application.
revoke all on function public.referral_signup_confirmed(uuid) from public, anon, authenticated;
revoke all on function public.founder_referral_board() from public, anon;
revoke all on function public.owner_referral_overview() from public, anon;
grant execute on function public.founder_referral_board() to authenticated;
grant execute on function public.owner_referral_overview() to authenticated;

-- =====================================================================
-- 4) Vérification embarquée : échoue (donc annule tout) si un garde-fou manque
-- =====================================================================
do $verif$
declare n int; corps text;
begin
  if not exists (select 1 from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
                  where ns.nspname = 'public' and c.relname = 'referrals') then
    raise exception '50 : table referrals absente';
  end if;

  foreach corps in array array['founder_referral_board()', 'owner_referral_overview()']
  loop
    select count(*) into n from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
     where ns.nspname = 'public' and p.proname || '()' = corps and p.prosecdef and p.proconfig is not null;
    if n = 0 then raise exception '50 : % doit être SECURITY DEFINER avec search_path', corps; end if;
  end loop;

  -- Un fondateur seul : le filtre doit porter sur auth.uid().
  select prosrc into corps from pg_proc where proname = 'founder_referral_board' limit 1;
  if corps not ilike '%where r.referrer_id = me%' then
    raise exception '50 : tableau sans filtre sur le fondateur appelant';
  end if;
  if corps not ilike '%founder_required%' then
    raise exception '50 : tableau accessible à un non-fondateur';
  end if;

  -- Vue globale : OWNER uniquement.
  select prosrc into corps from pg_proc where proname = 'owner_referral_overview' limit 1;
  if corps not ilike '%assert_owner()%' then
    raise exception '50 : vue globale sans contrôle OWNER';
  end if;

  -- Les colonnes utilisées doivent exister dans le schéma réel : ce SELECT est
  -- analysé par PostgreSQL à l'application de la migration (une colonne absente
  -- fait échouer tout le bloc, donc rien n'est appliqué).
  select count(v.referred_id) filter (where public.referral_signup_confirmed(v.referred_id)) into n
    from public.referrals v
   where v.status in ('pending','validated','rejected') and v.created_at is not null;

  -- La règle de confirmation doit être lisible sur le schéma auth réel.
  perform 1 from auth.users u
     left join auth.identities i on i.user_id = u.id
    where u.email_confirmed_at is not null or u.last_sign_in_at is not null or i.provider is not null
    limit 1;

  -- Elle doit rester réservée au serveur : aucun droit d'exécution pour les clients.
  if has_function_privilege('authenticated', 'public.referral_signup_confirmed(uuid)', 'EXECUTE')
     or has_function_privilege('anon', 'public.referral_signup_confirmed(uuid)', 'EXECUTE') then
    raise exception '50 : règle de confirmation exécutable par un client';
  end if;

  -- Et aucun compteur ne doit revenir à un simple test d'e-mail.
  select prosrc into corps from pg_proc where proname = 'founder_referral_board' limit 1;
  if corps not ilike '%referral_signup_confirmed%' then
    raise exception '50 : tableau sans la règle de confirmation Apple/Google';
  end if;

  -- `referrals` n'a pas de colonne `id` en production : la vue globale doit
  -- compter `referred_id`, sinon elle échouerait à la première lecture OWNER.
  if not exists (select 1 from pg_attribute
                  where attrelid = 'public.referrals'::regclass and attname = 'referred_id') then
    raise exception '50 : colonne referrals.referred_id absente';
  end if;
  select prosrc into corps from pg_proc where proname = 'owner_referral_overview' limit 1;
  if corps ~* 'count\(\s*v\.id\s*\)' then
    raise exception '50 : owner_referral_overview compte v.id (colonne inexistante en production)';
  end if;

  -- Aucun privilège direct sur referrals pour les clients.
  if has_table_privilege('authenticated', 'public.referrals', 'INSERT')
     or has_table_privilege('authenticated', 'public.referrals', 'UPDATE')
     or has_table_privilege('authenticated', 'public.referrals', 'DELETE') then
    raise exception '50 : accès en écriture direct sur referrals';
  end if;
end $verif$;

commit;
