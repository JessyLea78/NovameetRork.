-- Réplique minimale du schéma Supabase nécessaire pour rejouer les migrations OWNER
-- en local (aucune donnée de production, aucun accès distant).
do $$
begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema if not exists auth;
create table auth.users (id uuid primary key, email text, email_confirmed_at timestamptz,
  last_sign_in_at timestamptz, created_at timestamptz default now());
-- Identites OAuth : meme forme que la production (GoTrue).
create table if not exists auth.identities (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  provider text not null,
  provider_id text,
  identity_data jsonb default '{}'::jsonb,
  last_sign_in_at timestamptz,
  created_at timestamptz default now());

create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create or replace function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;
create or replace function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon') $$;

create table app_roles (user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null, founder_number int, created_at timestamptz default now());
create table profiles (id uuid primary key, is_editorial boolean default false, is_verified boolean default false,
  managed_by uuid, show_last_seen boolean default true, show_online_status boolean default true);
create table feature_flags (key text primary key, enabled boolean default false, enabled_at timestamptz);
create table certification_requests (id uuid primary key default gen_random_uuid(), user_id uuid not null,
  status text default 'pending', adult_confirmed boolean default false, created_at timestamptz default now());
create table editorial_profiles (id uuid primary key default gen_random_uuid(), handle text);
create table editorial_posts (id uuid primary key default gen_random_uuid(), body text);

create or replace function public.is_owner(p uuid default auth.uid()) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from app_roles where user_id = p and role = 'owner') $$;

alter table editorial_profiles enable row level security;
alter table editorial_posts enable row level security;
grant usage on schema public, auth to anon, authenticated;
grant select on app_roles to authenticated;

-- Stubs complémentaires (réplica locale) : événements et référents
create table if not exists notifications (id uuid primary key default gen_random_uuid(),
  user_id uuid, actor_id uuid, kind text, body text, read boolean default false,
  created_at timestamptz default now());
-- Table identique à la production (migration 16 + 20) : clé primaire = referred_id,
-- aucune colonne `id`. Un test local ne doit jamais valider du code qui dépend
-- d'une colonne absente en production.
create table if not exists referrals (
  referred_id uuid primary key references auth.users(id) on delete cascade,
  referrer_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending','validated','rejected')),
  status_reason text check (char_length(status_reason) <= 300),
  validated_at timestamptz, reviewed_by uuid, reviewed_at timestamptz,
  check (referrer_id <> referred_id));
create table if not exists posts (id uuid primary key default gen_random_uuid(), user_id uuid,
  kind text default 'photo', caption text, view_count int default 0, like_count int default 0,
  comment_count int default 0, created_at timestamptz default now());
create table if not exists likes (post_id uuid, user_id uuid, created_at timestamptz default now());
create table if not exists comments (post_id uuid, user_id uuid, created_at timestamptz default now());
create table if not exists follows (follower_id uuid, following_id uuid, created_at timestamptz default now());
create table if not exists post_view_days (post_id uuid, day date default current_date, views int default 0);
create table if not exists profile_visits (profile_id uuid, day date default current_date);
create table if not exists post_shares (post_id uuid, day date default current_date);
alter table profiles add column if not exists username text;
alter table profiles add column if not exists display_name text;
alter table profiles add column if not exists avatar_url text;
