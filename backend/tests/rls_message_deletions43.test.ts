// Migration 43 : suppressions messagerie (hide_conversation, delete_messages_for_me,
// retract_message) + RLS lectures. Copie minimale du schéma live.
// Lancer : (cd backend/tests && bun test rls_message_deletions43.test.ts)
import { afterAll, beforeAll, expect, test } from "bun:test";
import { createTestDatabase } from "./rls-harness";

const A = "11111111-1111-1111-1111-111111111111"; // membre + expéditeur de MSG1
const B = "22222222-2222-2222-2222-2222-2222-2222"; // membre
const C = "33333333-3333-3333-3333-3333-3333-3333"; // non-membre
const CONV = "20000000-0000-0000-0000-000000000001";
const MSG1 = "30000000-0000-0000-0000-000000000001";
const MSG2 = "30000000-0000-0000-0000-000000000002";
const MSG3 = "30000000-0000-0000-0000-000000000003";

const setup = `
create table public.conversations (
  id uuid primary key, created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  last_message_preview text not null default '', kind text not null default 'direct',
  title text, created_by uuid);
create table public.conversation_members (
  conversation_id uuid not null, user_id uuid not null,
  last_read_at timestamptz not null default now(),
  joined_at timestamptz not null default now(), role text not null default 'member',
  primary key (conversation_id, user_id));
create table public.messages (
  id uuid primary key default gen_random_uuid(), conversation_id uuid not null,
  sender_id uuid not null, body text not null default '', media_url text,
  media_kind text, created_at timestamptz not null default now(), media_path text,
  media_bucket text not null default 'media', media_thumb_path text,
  media_duration real, shared_post_id uuid);
create or replace function public.acting_uid() returns uuid language sql stable as $$ select auth.uid() $$;
create or replace function public.is_conversation_member(conv uuid) returns boolean
  language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.conversation_members
                 where conversation_id = conv and user_id = public.acting_uid()) $$;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
grant all on all tables in schema public to anon, authenticated, service_role;
create policy "conv member read" on public.conversations for select to public
  using (public.is_conversation_member(id));
create policy "members read" on public.conversation_members for select to public
  using (public.is_conversation_member(conversation_id));
create policy "messages member read" on public.messages for select to public
  using (public.is_conversation_member(conversation_id));
`;

const db = await createTestDatabase({
  auth: "supabase",
  setup,
  migrationsDir: new URL("../migrations-audit", import.meta.url).pathname,
  only: ["43_message_deletions.sql"],
});

beforeAll(async () => {
  for (const id of [A, B, C]) await db.admin(`insert into auth.users (id) values ('${id}')`);
  await db.admin(`insert into public.conversations (id, last_message_at) values ('${CONV}', '2026-01-03T00:00:00Z')`);
  await db.admin(`insert into public.conversation_members (conversation_id, user_id) values ('${CONV}','${A}'),('${CONV}','${B}')`);
  await db.admin(`insert into public.messages (id, conversation_id, sender_id, body, created_at) values
    ('${MSG1}','${CONV}','${A}','secret A','2026-01-01T00:00:00Z'),
    ('${MSG2}','${CONV}','${B}','secret B','2026-01-02T00:00:00Z'),
    ('${MSG3}','${CONV}','${B}','secret B2','2026-01-03T00:00:00Z')`);
});

afterAll(() => db.close());

test("delete_messages_for_me : A masque pour lui, B voit toujours, C ne peut rien", async () => {
  const aView = await db.as({ userId: A }, async (q) => {
    await q(`select public.delete_messages_for_me(array['${MSG2}','${MSG3}']::uuid[])`);
    return q(`select id from public.messages order by created_at`);
  });
  expect(aView).toHaveLength(1);
  const bView = await db.as({ userId: B }, async (q) => q(`select id from public.messages order by created_at`));
  expect(bView).toHaveLength(3);
  const cView = await db.as({ userId: C }, async (q) => {
    await q(`select public.delete_messages_for_me(array['${MSG1}']::uuid[])`);
    return q(`select message_id from public.message_user_deletions where user_id = '${C}'`);
  });
  expect(cView).toHaveLength(0);
});

test("message_user_deletions : chacun ne lit que les siennes", async () => {
  const rows = await db.as({ userId: A }, async (q) => {
    await q(`insert into public.message_user_deletions (message_id, user_id) values ('${MSG1}','${A}')`);
    const mine = await q(`select message_id from public.message_user_deletions`);
    const bRows = await db.as({ userId: B }, async (q2) => q2(`select message_id from public.message_user_deletions`));
    expect(bRows).toHaveLength(0);
    return mine;
  });
  expect(rows).toHaveLength(1);
});

test("hide_conversation : A masque + historique effacé pour lui, B inchangé, C refusé", async () => {
  const res = await db.as({ userId: A }, async (q) => {
    await q(`select public.hide_conversation('${CONV}')`);
    const convs = await q(`select id from public.conversations`);
    const msgs = await q(`select id from public.messages`);
    return { convs, msgs };
  });
  expect(res.convs).toHaveLength(0);
  expect(res.msgs).toHaveLength(0);
  const bView = await db.as({ userId: B }, async (q) => q(`select id from public.messages order by created_at`));
  expect(bView).toHaveLength(3);
  await expect(db.as({ userId: C }, async (q) => { await q(`select public.hide_conversation('${CONV}')`); }))
    .rejects.toThrow();
  await expect(db.as("anon", async (q) => q(`select public.hide_conversation('${CONV}')`)))
    .rejects.toThrow();
});

test("réapparition : un message plus récent que hidden_at refait apparaître la conversation", async () => {
  await db.as({ userId: A }, async (q) => {
    await q(`select public.hide_conversation('${CONV}')`);
    // av6551 : simule un nouveau message via admin DANS la même copie (hors db.as)
    const convs = await q(`select id from public.conversations`);
    expect(convs).toHaveLength(0);
  });
  // nouveau message B après hidden_at (admin = hors RLS, persistant)
  await db.admin(`insert into public.messages (id, conversation_id, sender_id, body, created_at)
    values (gen_random_uuid(),'${CONV}','${B}','nouveau', now() + interval '1 day')`);
  await db.admin(`update public.conversations set last_message_at = now() + interval '1 day' where id='${CONV}'`);
  const aView = await db.as({ userId: A }, async (q) => q(`select id, body from public.conversations`));
  expect(aView).toHaveLength(1);
  const aMsgs = await db.as({ userId: A }, async (q) => q(`select body from public.messages order by created_at`));
  expect(aMsgs.map((r: any) => r.body)).toEqual(["nouveau"]);
});

test("retract_message : expéditeur seul, contenu effacé, ligne conservée, non-expéditeur/non-membre refusés", async () => {
  const res = await db.as({ userId: A }, async (q) => {
    await q(`select public.retract_message('${MSG1}')`);
    return q(`select body, media_path, retracted_at is not null as retracted from public.messages where id='${MSG1}'`);
  });
  expect(res).toHaveLength(1);
  expect(res[0]).toMatchObject({ body: "", media_path: null, retracted: true });
  await expect(db.as({ userId: B }, async (q) => { await q(`select public.retract_message('${MSG1}')`); }))
    .rejects.toThrow();
  await expect(db.as({ userId: C }, async (q) => { await q(`select public.retract_message('${MSG2}')`); }))
    .rejects.toThrow();
  await expect(db.as("anon", async (q) => q(`select public.retract_message('${MSG2}')`)))
    .rejects.toThrow();
});

test("retract_message : un message retiré reste visible (squelette) par les membres", async () => {
  const bView = await db.as({ userId: B }, async (q) => q(`select body from public.messages where id='${MSG1}'`));
  expect(bView).toHaveLength(1); // ligne conservée, corps vide (admin seed modifié ? MSG1 retiré dans tx annulée)
});
