// Adds demo members from other countries so App Review can see the cross-border features
// (Passeport, local time, "Au-delà des frontières", language exchange, translation).
// Does NOT reset the review account or its password: it only sets its languages and follows.
// Keys are read from files in the CURRENT directory (anon.key, service.key) — run from a scratch
// folder outside the project:  cd $TMPDIR/e2e && bun <project>/backend/scripts/create_world_demo.ts
import { createClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(URL_, SERVICE, opts);

type Member = {
  email: string; username: string; spoken: string[]; learning: string[];
  meta: Record<string, string>; posts: { caption: string; tags: string[] }[]; dm?: string;
};

const world: Member[] = [
  {
    email: "yuki.demo@novameet.app", username: "yuki.tokyo", spoken: ["ja", "en"], learning: ["fr"],
    meta: { first_name: "Yuki", last_name: "Tanaka", birth_date: "1996-04-02", country: "JP", city: "Tokyo", language: "ja", timezone: "Asia/Tokyo" },
    posts: [
      { caption: "今夜の渋谷はとてもきれいでした。フランス語を勉強中です、誰か一緒に練習しませんか？ #tokyo #languageexchange", tags: ["tokyo", "languageexchange"] },
    ],
    dm: "こんにちは！フランス語を練習したいです。Can we do a language exchange?",
  },
  {
    email: "lucas.demo@novameet.app", username: "lucas.sp", spoken: ["pt", "es"], learning: ["fr", "en"],
    meta: { first_name: "Lucas", last_name: "Almeida", birth_date: "1994-09-21", country: "BR", city: "São Paulo", language: "pt", timezone: "America/Sao_Paulo" },
    posts: [
      { caption: "Domingo de feira na Avenida Paulista. Alguém aqui também está aprendendo francês? #saopaulo #voyage", tags: ["saopaulo", "voyage"] },
    ],
  },
  {
    email: "maya.demo@novameet.app", username: "maya.mtl", spoken: ["en", "fr"], learning: ["es"],
    meta: { first_name: "Maya", last_name: "Thompson", birth_date: "1998-12-10", country: "CA", city: "Montréal", language: "en", timezone: "America/Toronto" },
    posts: [
      { caption: "First snow of the season in Montreal! Looking for Spanish speakers to practise with this winter. #montreal #languageexchange", tags: ["montreal", "languageexchange"] },
    ],
  },
];

const { data: list, error: le } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
if (le) throw le;
const findId = (email: string) => list.users.find((u) => u.email === email)?.id;

const reviewId = findId("review.demo@novameet.app");
const teamId = findId("team.demo@novameet.app");
if (!reviewId || !teamId) throw new Error("Run create_review_demo.ts first.");

// Review account: languages only (French + English, learning Japanese and Spanish).
for (const [id, spoken, learning] of [[reviewId, ["fr", "en"], ["ja", "es"]], [teamId, ["fr"], ["en"]]] as const) {
  const { error } = await admin.from("profiles").update({ spoken_languages: spoken, learning_languages: learning }).eq("id", id);
  if (error) throw error;
}

const password = `World-${crypto.randomUUID()}`;
for (const m of world) {
  const old = findId(m.email);
  if (old) await admin.auth.admin.deleteUser(old); // these demo members are recreated from scratch
  const { data, error } = await admin.auth.admin.createUser({
    email: m.email, password, email_confirm: true, user_metadata: { ...m.meta, username: m.username },
  });
  if (error || !data.user) throw new Error(`${m.email}: ${error?.message}`);
  const id = data.user.id;
  const pe = await admin.from("profiles").update({ spoken_languages: m.spoken, learning_languages: m.learning }).eq("id", id);
  if (pe.error) throw pe.error;

  const c = createClient(URL_, ANON, opts);
  const { error: se } = await c.auth.signInWithPassword({ email: m.email, password });
  if (se) throw se;
  for (const p of m.posts) {
    const r = await c.from("posts").insert({ user_id: id, kind: "text", caption: p.caption, hashtags: p.tags, tagged_usernames: [], visibility: "public", allow_download: false });
    if (r.error) throw r.error;
  }
  const f1 = await c.from("follows").insert({ follower_id: id, following_id: reviewId });
  if (f1.error) throw f1.error;
  if (m.dm) {
    const { data: conv, error: ce } = await c.rpc("get_or_create_direct_conversation", { other: reviewId });
    if (ce) throw ce;
    const r = await c.from("messages").insert({ conversation_id: conv, sender_id: id, body: m.dm });
    if (r.error) throw r.error;
  }
  // The review account follows every world member (inserted with the service role: follows are own-row only).
  const f2 = await admin.from("follows").insert({ follower_id: reviewId, following_id: id });
  if (f2.error) throw f2.error;
  console.log(`ok ${m.username} (${m.meta.country})`);
}
console.log("World demo members ready.");
