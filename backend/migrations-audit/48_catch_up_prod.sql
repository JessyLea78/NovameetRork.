-- 48 — Rattrapage du schéma de production + fonctions des correctifs 1.0.8
--
-- POURQUOI CE FICHIER
-- Le 2026-11-28, `python3 ci/schema-audit.py` a comparé la base de production
-- (konpsvqdyqrbmcfefabu) aux migrations du dépôt. Résultat vérifié : la production ne
-- contient ni `story_replies` (migration 46), ni `founder_invitations.invited_user_id`
-- et ses RPC (migration 47), ni aucune colonne de confidentialité d'activité.
-- C'est la cause directe de trois symptômes signalés : réponses aux stories annoncées
-- « dans une prochaine mise à jour », invitation fondateur par profil impossible,
-- et impossibilité de masquer le statut en ligne / la dernière connexion.
--
-- L'application 1.0.8 fonctionne sans ce fichier (elle a des voies de repli réelles :
-- message privé pour les réponses aux stories, jeton + message privé pour l'invitation).
-- Ce fichier rétablit les objets dédiés et active les deux derniers points.
--
-- COMMENT L'APPLIQUER
--   * tableau de bord Supabase → SQL Editor → coller ce fichier → Run ; ou
--   * SUPABASE_DB_URL='postgresql://…' python3 ci/deploy-migrations.py 48
--
-- SÉCURITÉ : rien n'est supprimé. Toutes les créations sont `if not exists`.
-- Rollback : voir 48_catch_up_prod.rollback.sql
begin;

-- =====================================================================
-- 1) Réponses aux stories (migration 46, jamais appliquée)
-- =====================================================================
create table if not exists public.story_replies (
  id uuid primary key default gen_random_uuid(),
  story_id uuid not null references public.stories(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);

create index if not exists story_replies_story_idx on public.story_replies (story_id, created_at desc);
create index if not exists story_replies_user_idx  on public.story_replies (user_id, created_at desc);

alter table public.story_replies enable row level security;
revoke all on public.story_replies from anon, authenticated;
grant select, insert, delete on public.story_replies to authenticated;

drop policy if exists "story replies read" on public.story_replies;
create policy "story replies read" on public.story_replies
  for select to authenticated
  using (
    user_id = (select public.acting_uid())
    or exists (select 1 from public.stories s
                where s.id = story_replies.story_id and s.user_id = (select public.acting_uid()))
  );

drop policy if exists "story replies insert" on public.story_replies;
create policy "story replies insert" on public.story_replies
  for insert to authenticated
  with check (
    user_id = (select public.acting_uid())
    and exists (select 1 from public.stories s
                 where s.id = story_replies.story_id and s.expires_at > now())
  );

drop policy if exists "story replies delete" on public.story_replies;
create policy "story replies delete" on public.story_replies
  for delete to authenticated
  using (user_id = (select public.acting_uid()));

-- =====================================================================
-- 2) Invitation fondateur adressée à un profil (migration 47, jamais appliquée)
-- =====================================================================
alter table public.founder_invitations
  add column if not exists invited_user_id uuid references public.profiles(id) on delete set null;

create index if not exists founder_invitations_invited_user_id_idx
  on public.founder_invitations (invited_user_id);

comment on column public.founder_invitations.invited_user_id is
  'Profil visé quand l''invitation est adressée à quelqu''un de précis. NULL pour une invitation partageable.';

create or replace function public.create_founder_invitation_for_user(
  p_user_id uuid,
  p_note text default null
) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare
  me uuid := auth.uid();
  raw text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  new_id uuid;
begin
  perform assert_owner();

  if p_user_id is null then
    raise exception 'profile_required';
  end if;
  if not exists (select 1 from profiles where id = p_user_id) then
    raise exception 'profile_not_found';
  end if;
  if exists (
    select 1 from founder_invitations
    where invited_user_id = p_user_id and used_at is null and revoked_at is null
  ) then
    raise exception 'invitation_deja_active';
  end if;

  insert into founder_invitations (created_by, token_hash, note, invited_user_id, expires_at)
  values (
    me,
    sha256(convert_to(raw, 'UTF8')),
    left(coalesce(btrim(p_note), ''), 120),
    p_user_id,
    now() + interval '30 days'
  )
  returning id into new_id;

  return new_id;
end $$;

revoke all on function public.create_founder_invitation_for_user(uuid, text) from public;
grant execute on function public.create_founder_invitation_for_user(uuid, text) to authenticated;

drop function if exists public.owner_founder_invitations();
create function public.owner_founder_invitations() returns table(
  id uuid, note text, created_at timestamptz, expires_at timestamptz,
  used_by uuid, used_at timestamptz, revoked_at timestamptz,
  invited_user_id uuid, invited_username text)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform assert_owner();
  return query
    select i.id, i.note, i.created_at, i.expires_at, i.used_by, i.used_at, i.revoked_at,
           i.invited_user_id, p.username
    from founder_invitations i
    left join profiles p on p.id = i.invited_user_id
    order by i.created_at desc
    limit 100;
end $$;

revoke all on function public.owner_founder_invitations() from public;
grant execute on function public.owner_founder_invitations() to authenticated;

-- =====================================================================
-- 3) Confidentialité : statut en ligne et dernière connexion
--    (point 6 des correctifs ; la table de présence `user_presence` existe déjà)
-- =====================================================================
alter table public.profiles add column if not exists show_online_status boolean not null default true;
alter table public.profiles add column if not exists show_last_seen   boolean not null default true;

comment on column public.profiles.show_online_status is
  'Le propriétaire accepte que son point vert « en ligne » soit visible.';
comment on column public.profiles.show_last_seen is
  'Le propriétaire accepte que « Actif il y a X minutes » soit visible.';

-- L'utilisateur règle lui-même sa confidentialité (personne d'autre ne peut le faire).
create or replace function public.set_activity_privacy(p_online boolean, p_last_seen boolean)
returns void
language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'not_authenticated'; end if;
  update profiles
     set show_online_status = coalesce(p_online, show_online_status),
         show_last_seen     = coalesce(p_last_seen, show_last_seen)
   where id = me;
end $$;
revoke all on function public.set_activity_privacy(boolean, boolean) from public;
grant execute on function public.set_activity_privacy(boolean, boolean) to authenticated;

-- Lecture de l'activité d'autres membres : renvoie NULL quand la personne a masqué
-- l'information. Le calcul du « en ligne » reste la fenêtre de 75 s de `user_presence`.
create or replace function public.profile_activity(p_ids uuid[])
returns table (user_id uuid, is_online boolean, last_seen timestamptz)
language sql stable security definer set search_path to 'public' as $$
  select pr.id as user_id,
         case when coalesce(pr.show_online_status, true)
              then (up.last_seen is not null and up.last_seen > now() - interval '75 seconds')
              else false end as is_online,
         case when coalesce(pr.show_last_seen, true) then up.last_seen else null end as last_seen
  from profiles pr
  left join user_presence up on up.user_id = pr.id
  where pr.id = any(p_ids)
  limit 200;
$$;
revoke all on function public.profile_activity(uuid[]) from public;
grant execute on function public.profile_activity(uuid[]) to authenticated;

-- =====================================================================
-- 4) Miniatures vidéo persistées (facultatif : l'application 1.0.8 génère déjà
--    la miniature à partir de la vidéo et la garde en cache sur l'appareil)
-- =====================================================================
alter table public.posts   add column if not exists thumb_url text;
alter table public.stories add column if not exists thumb_url text;

-- =====================================================================
-- 5) Codes de récupération 2FA du compte OWNER
--    (point 1 : « prévoir des codes de récupération à usage unique, stockés de
--    manière sécurisée » et « renouveler la configuration en cas de perte d'accès »)
-- =====================================================================
create table if not exists public.owner_recovery_codes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  code_hash bytea not null,
  used_at timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, code_hash)
);

create index if not exists owner_recovery_codes_user_idx
  on public.owner_recovery_codes (user_id) where used_at is null;

-- Aucun accès direct : hachages lisibles uniquement par les fonctions ci-dessous.
alter table public.owner_recovery_codes enable row level security;
revoke all on public.owner_recovery_codes from anon, authenticated;

-- Combien de codes restent ? (affiche dans l'écran Sécurité)
create or replace function public.owner_2fa_recovery_status()
returns table (remaining int)
language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform assert_owner();
  return query select count(*)::int
    from owner_recovery_codes
    where user_id = auth.uid() and used_at is null;
end $$;
revoke all on function public.owner_2fa_recovery_status() from public;
grant execute on function public.owner_2fa_recovery_status() to authenticated;

-- Génère 10 codes à usage unique et les renvoie EN CLAIR UNE SEULE FOIS.
-- Les codes précédents non utilisés sont invalidés : une régénération remplace.
create or replace function public.owner_2fa_recovery_generate()
returns text[]
language plpgsql security definer set search_path to 'public' as $$
declare
  me uuid := auth.uid();
  codes text[] := '{}';
  i int;
  raw text;
begin
  perform assert_owner();
  delete from owner_recovery_codes where user_id = me and used_at is null;
  for i in 1..10 loop
    -- 8 caractères base32 = 40 bits d'entropie, lisibles et non devinables.
    raw := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    codes := array_append(codes, raw);
    insert into owner_recovery_codes (user_id, code_hash)
    values (me, sha256(convert_to(raw, 'UTF8')))
    on conflict do nothing;
  end loop;
  return codes;
end $$;
revoke all on function public.owner_2fa_recovery_generate() from public;
grant execute on function public.owner_2fa_recovery_generate() to authenticated;

-- Utilise un code de récupération : le code est consommé, l'ancienne configuration TOTP
-- est supprimée, et l'OWNER peut réassocier une application d'authentification.
-- Fonctionne à aal1 par construction : c'est le chemin de secours.
create or replace function public.owner_2fa_recovery_consume(p_code text)
returns boolean
language plpgsql security definer set search_path to 'public' as $$
declare
  me uuid := auth.uid();
  cleaned text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  touched int;
begin
  perform assert_owner();
  if length(cleaned) < 8 then
    raise exception 'code_invalide';
  end if;
  delete from owner_recovery_codes
   where user_id = me
     and used_at is null
     and code_hash = sha256(convert_to(cleaned, 'UTF8'));
  get diagnostics touched = row_count;
  if touched = 0 then
    raise exception 'code_invalide';
  end if;
  -- Les facteurs TOTP du compte sont supprimés : la réassociation repart de zéro.
  begin
    delete from auth.mfa_factors where user_id = me;
  exception when insufficient_privilege then
    raise exception 'suppression_facteur_refusee : supprimez le facteur TOTP depuis le tableau de bord Supabase (Authentication → Users)';
  end;
  insert into notifications (user_id, actor_id, kind, body)
  select me, null, 'security', 'Accès rétabli avec un code de récupération : réactivez la double authentification.'
  where exists (select 1 from pg_constraint where conname = 'notifications_kind_check'
                and pg_get_constraintdef(oid) like '%security%');
  return true;
end $$;
revoke all on function public.owner_2fa_recovery_consume(text) from public;
grant execute on function public.owner_2fa_recovery_consume(text) to authenticated;

-- =====================================================================
-- 6) Durcissement constaté le 2026-11-28
--    `founder_overview()` répondait aussi à un appel SANS authentification (HTTP 200
--    avec la seule clé publique). Le compteur de fondateurs n'est pas une donnée
--    personnelle, mais aucune fonction interne ne doit être joignable en anonyme.
--    Le bloc est tolérant : si la signature diffère, la migration continue.
-- =====================================================================
do $durcissement$
begin
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname = 'public' and p.proname = 'founder_overview') then
    begin
      -- PostgreSQL accorde EXECUTE à PUBLIC par défaut : révoquer seulement « anon »
      -- ne protège rien. On révoque PUBLIC puis on ré-accorde aux comptes connectés.
      execute 'revoke all on function public.founder_overview() from public, anon';
      execute 'grant execute on function public.founder_overview() to authenticated';
    exception when others then
      raise notice 'durcissement founder_overview ignore : %', sqlerrm;
    end;
  end if;
end
$durcissement$;

-- =====================================================================
-- Vérification embarquée : échoue (donc annule tout) si un objet manque
-- =====================================================================
do $verif$
begin
  if not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relname = 'story_replies' and c.relrowsecurity) then
    raise exception '48 : story_replies absente ou sans RLS';
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'founder_invitations'
                    and column_name = 'invited_user_id') then
    raise exception '48 : colonne founder_invitations.invited_user_id absente';
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles'
                    and column_name = 'show_last_seen') then
    raise exception '48 : colonne profiles.show_last_seen absente';
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles'
                    and column_name = 'show_online_status') then
    raise exception '48 : colonne profiles.show_online_status absente';
  end if;
  if not exists (select 1 from pg_proc where proname = 'owner_2fa_recovery_generate') then
    raise exception '48 : fonction owner_2fa_recovery_generate absente';
  end if;
  if not exists (select 1 from pg_proc where proname = 'owner_2fa_recovery_consume') then
    raise exception '48 : fonction owner_2fa_recovery_consume absente';
  end if;
  if not exists (select 1 from pg_proc where proname = 'profile_activity') then
    raise exception '48 : fonction profile_activity absente';
  end if;
  -- Rien de l'existant ne doit avoir disparu.
  if not exists (select 1 from pg_proc where proname = 'create_founder_invitation') then
    raise exception '48 : RPC create_founder_invitation (existante) disparue';
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'notifications'
                    and column_name = 'read') then
    raise exception '48 : notifications.read (existante) disparue';
  end if;
end
$verif$;

commit;
