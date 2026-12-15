// Migration 39 : notifications collaboration (insertion directe post_collaborators,
// transition vers pending, RPC invite_collaborator sans doublon) et channel_posts.
// Copie minimale des tables live lues/écrites par la migration. Lancer :
// (cd backend/tests && bun test rls_notifications39.test.ts)
import { afterAll, beforeAll, expect, test } from "bun:test";
import { createTestDatabase } from "./rls-harness";

const A = "11111111-1111-1111-1111-111111111111"; // auteur / propriétaire de chaîne
const B = "22222222-2222-2222-2222-222222222222"; // invité / membre
const C = "33333333-3333-3333-3333-3333-3333-3333"; // membre ayant coupé notify_channels
const D = "44444444-4444-4444-4444-444444444444"; // non-membre
const POST = "10000000-0000-0000-0000-000000000001";
const POST2 = "10000000-0000-0000-0000-000000000002";
const CHAN = "20000000-0000-0000-0000-000000000001";

const setup = `
create table public.profiles (id uuid primary key);
create table public.posts (id uuid primary key, user_id uuid not null);
create table public.private_profiles (
  id uuid primary key, notify_channels boolean not null default true);
create table public.post_collaborators (
  post_id uuid not null, user_id uuid not null, status text not null default 'pending',
  invited_by uuid not null, created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (post_id, user_id));
create table public.channels (id uuid primary key, owner_id uuid not null, title text not null);
create table public.channel_members (
  channel_id uuid not null, user_id uuid not null, role text not null default 'member',
  primary key (channel_id, user_id));
create table public.channel_posts (
  id uuid primary key default gen_random_uuid(), channel_id uuid not null,
  author_id uuid not null, body text not null, created_at timestamptz not null default now());
create table public.notifications (
  id uuid primary key default gen_random_uuid(), user_id uuid not null, actor_id uuid,
  kind text not null, post_id uuid, conversation_id uuid, channel_id uuid,
  body text not null default '', read boolean not null default false,
  created_at timestamptz not null default now(),
  constraint notifications_kind_check check (kind = any (array[
    'follow','like','comment','mention','message','story','live','invite','call',
    'world','match','founder_welcome','live_cohost','collab_invite','collab_response'])));
create or replace function public.acting_uid() returns uuid language sql stable as $$ select auth.uid() $$;
create or replace function public.is_blocked_between(a uuid, b uuid) returns boolean
  language sql stable security definer as $$ select false $$;
alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.private_profiles enable row level security;
alter table public.post_collaborators enable row level security;
alter table public.channels enable row level security;
alter table public.channel_members enable row level security;
alter table public.channel_posts enable row level security;
alter table public.notifications enable row level security;
grant all on all tables in schema public to anon, authenticated, service_role;
create policy "collab insert" on public.post_collaborators for insert to authenticated with check (true);
create policy "collab update" on public.post_collaborators for update to authenticated using (true) with check (true);
create policy "notif read" on public.notifications for select to authenticated using (true);
`;

const db = await createTestDatabase({
  auth: "supabase",
  setup,
  migrationsDir: new URL("../migrations-audit", import.meta.url).pathname,
  only: ["39_notifications_collab_channels.sql"],
});

beforeAll(async () => {
  for (const id of [A, B, C, D]) await db.admin(`insert into auth.users (id) values ('${id}')`);
  await db.admin(`insert into public.profiles values ('${A}'),('${B}'),('${C}'),('${D}')`);
  await db.admin(`insert into public.private_profiles (id, notify_channels) values ('${A}',true),('${B}',true),('${C}',false),('${D}',true)`);
  await db.admin(`insert into public.posts values ('${POST}','${A}'),('${POST2}','${A}')`);
  await db.admin(`insert into public.channels values ('${CHAN}','${A}','Chaîne test')`);
  await db.admin(`insert into public.channel_members values ('${CHAN}','${A}','owner'),('${CHAN}','${B}','member'),('${CHAN}','${C}','member')`);
});

afterAll(() => db.close());

const notifs = (sql: string) => db.admin(`select user_id, actor_id, kind, post_id, channel_id, body from public.notifications ${sql} order by created_at, user_id`);

test("collaboration : insertion directe pending notifie l'invité, accepted non", async () => {
  await db.admin(`insert into public.post_collaborators (post_id,user_id,status,invited_by) values ('${POST}','${B}','pending','${A}')`);
  await db.admin(`insert into public.post_collaborators (post_id,user_id,status,invited_by) values ('${POST2}','${B}','accepted','${A}')`);
  const rows = await notifs(`where kind='collab_invite'`);
  expect(rows).toHaveLength(1);
  expect(rows[0]).toMatchObject({ user_id: B, actor_id: A, kind: "collab_invite", post_id: POST, body: "collaboration_invite" });
});

test("collaboration : retour en pending notifie, pending->pending non (anti-doublon)", async () => {
  await db.admin(`update public.post_collaborators set status='declined' where post_id='${POST}' and user_id='${B}'`);
  await db.admin(`update public.post_collaborators set status='pending', updated_at=now() where post_id='${POST}' and user_id='${B}'`);
  await db.admin(`update public.post_collaborators set status='pending', updated_at=now() where post_id='${POST}' and user_id='${B}'`);
  expect(await notifs(`where kind='collab_invite'`)).toHaveLength(2);
});

test("collaboration : le RPC invite_collaborator produit exactement une notification", async () => {
  // db.as rejoue puis annule : appel RPC et lecture dans la même transaction.
  const rows = await db.as({ userId: A }, async (q) => {
    await q(`select public.invite_collaborator('${POST2}','${D}')`);
    return q(`select user_id, actor_id, kind, post_id from public.notifications where kind='collab_invite' and user_id='${D}'`);
  });
  expect(rows).toHaveLength(1);
  expect(rows[0]).toMatchObject({ user_id: D, actor_id: A, post_id: POST2 });
});

test("chaîne : publication notifie les autres membres qui acceptent, jamais l'auteur ni les non-membres", async () => {
  await db.admin(`insert into public.channel_posts (channel_id,author_id,body) values ('${CHAN}','${A}','Bonjour la chaîne')`);
  const rows = await notifs(`where kind='channel_post'`);
  expect(rows).toHaveLength(1); // B uniquement : C a notify_channels=false, A est l'auteur, D non-membre
  expect(rows[0]).toMatchObject({ user_id: B, actor_id: A, channel_id: CHAN, body: "Bonjour la chaîne" });
});
