// Migration 36 : visibilité « Amis proches » des posts + collaborateurs acceptés lisibles
// par les spectateurs autorisés. Copie minimale (tables/fonctions live recréées dans setup).
// Lancer : (cd backend/tests && bun test rls_social_finish.test.ts)
import { afterAll, beforeAll, expect, test } from "bun:test";
import { createTestDatabase } from "./rls-harness";

const A = "11111111-1111-1111-1111-111111111111"; // auteur
const B = "22222222-2222-2222-2222-222222222222"; // ami proche
const C = "33333333-3333-3333-3333-333333333333"; // étranger
const D = "44444444-4444-4444-4444-444444444444"; // co-auteur accepté
const E = "55555555-5555-5555-5555-555555555555"; // co-auteur en attente
const P_CLOSE = "10000000-0000-0000-0000-000000000001";
const P_PUBLIC = "10000000-0000-0000-0000-000000000002";

const setup = `
create table public.profiles (id uuid primary key, is_private boolean not null default false);
create table public.follows (follower_id uuid not null, following_id uuid not null);
create table public.close_friends (owner_id uuid not null, friend_id uuid not null);
create table public.posts (
  id uuid primary key, user_id uuid not null, visibility text not null default 'public',
  constraint posts_visibility_check check (visibility in ('public','friends','private')));
create table public.post_collaborators (
  post_id uuid not null, user_id uuid not null, status text not null default 'pending', invited_by uuid not null);
create or replace function public.acting_uid() returns uuid language sql stable as $$ select auth.uid() $$;
create or replace function public.are_friends(a uuid, b uuid) returns boolean language sql stable security definer as
  $$ select exists(select 1 from public.follows where follower_id=a and following_id=b)
        and exists(select 1 from public.follows where follower_id=b and following_id=a) $$;
create or replace function public.is_blocked_between(a uuid, b uuid) returns boolean language sql stable security definer as $$ select false $$;
create or replace function public.is_post_author(p uuid, u uuid) returns boolean language sql stable security definer as
  $$ select exists(select 1 from public.posts where id=p and user_id=u) $$;
create or replace function public.is_accepted_collaborator(p uuid, u uuid) returns boolean language sql stable security definer as
  $$ select exists(select 1 from public.post_collaborators where post_id=p and user_id=u and status='accepted') $$;
create or replace function public.can_view_content(owner uuid, vis text) returns boolean language sql stable security definer as $f$
  select case
    when public.acting_uid() is null then false
    when owner = public.acting_uid() then true
    when vis = 'private' then false
    when public.is_blocked_between(owner, public.acting_uid()) then false
    when vis = 'public' and not coalesce((select is_private from public.profiles where id = owner), false) then true
    else public.are_friends(owner, public.acting_uid())
  end;
$f$;
alter table public.profiles enable row level security;
alter table public.follows enable row level security;
alter table public.close_friends enable row level security;
alter table public.posts enable row level security;
alter table public.post_collaborators enable row level security;
grant all on all tables in schema public to anon, authenticated, service_role;
create policy "posts readable" on public.posts for select using (public.can_view_content(user_id, visibility));
create policy "posts readable accepted collaborator" on public.posts for select using (public.is_accepted_collaborator(id, public.acting_uid()));
create policy "posts insert own" on public.posts for insert with check (public.acting_uid() = user_id);
create policy "collab readable parties" on public.post_collaborators for select
  using (user_id = public.acting_uid() or public.is_post_author(post_id, public.acting_uid()));
`;

const db = await createTestDatabase({
  auth: "supabase",
  setup,
  migrationsDir: new URL("../migrations-audit", import.meta.url).pathname,
  only: ["36_close_friends_posts_collab_read.sql"],
});

beforeAll(async () => {
  for (const id of [A, B, C, D, E]) await db.admin(`insert into auth.users (id) values ('${id}')`);
  await db.admin(`insert into public.profiles (id) values ('${A}'),('${B}'),('${C}'),('${D}'),('${E}')`);
  await db.admin(`insert into public.follows values ('${A}','${B}'),('${B}','${A}')`);
  await db.admin(`insert into public.close_friends values ('${A}','${B}')`);
  await db.admin(`insert into public.posts (id,user_id,visibility) values ('${P_CLOSE}','${A}','close_friends'), ('${P_PUBLIC}','${A}','public')`);
  await db.admin(`insert into public.post_collaborators values ('${P_PUBLIC}','${D}','accepted','${A}'), ('${P_PUBLIC}','${E}','pending','${A}')`);
});

afterAll(() => db.close());

test("ami proche : lit la publication close_friends, l'étranger et l'anonyme non", async () => {
  expect(await db.as({ userId: B }, (q) => q("select id from public.posts where id = '" + P_CLOSE + "'"))).toHaveLength(1);
  expect(await db.as({ userId: C }, (q) => q("select id from public.posts where id = '" + P_CLOSE + "'"))).toEqual([]);
  expect(await db.as("anon", (q) => q("select id from public.posts"))).toEqual([]);
});

test("une valeur de visibilité invalide est refusée", async () => {
  const insert = db.as({ userId: A }, (q) =>
    q("insert into public.posts (id,user_id,visibility) values ('10000000-0000-0000-0000-000000000099','" + A + "','everyone')"));
  await expect(insert).rejects.toThrow(/check constraint/);
});

test("l'auteur peut publier en close_friends", async () => {
  const rows = await db.as({ userId: A }, (q) =>
    q("insert into public.posts (id,user_id,visibility) values ('10000000-0000-0000-0000-000000000098','" + A + "','close_friends') returning visibility"));
  expect(rows).toEqual([{ visibility: "close_friends" }]);
});

test("spectateur : voit le co-auteur accepté, pas celui en attente", async () => {
  const rows = await db.as({ userId: C }, (q) =>
    q("select user_id, status from public.post_collaborators order by status"));
  expect(rows).toEqual([{ user_id: D, status: "accepted" }]);
});
