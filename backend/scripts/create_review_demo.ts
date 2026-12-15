// Creates (or resets) the App Review demo account and a companion account with sample content.
// Keys are read from files in the CURRENT directory (anon.key, service.key) — run from a scratch
// folder outside the project:  cd $TMPDIR/e2e && bun <project>/backend/scripts/create_review_demo.ts
// Prints the demo credentials once; they are never written to the project.
import { createClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const admin = createClient(URL_, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });

const accounts = [
  { email: "review.demo@novameet.app", username: "appreview", meta: { first_name: "Alex", last_name: "Review", birth_date: "1992-06-15", country: "FR", city: "Paris", language: "fr", timezone: "Europe/Paris" } },
  { email: "team.demo@novameet.app", username: "novateam", meta: { first_name: "Nova", last_name: "Team", birth_date: "1990-01-01", country: "FR", city: "Lyon", language: "fr", timezone: "Europe/Paris" } },
];

const password = `Nova-${crypto.randomUUID().slice(0, 8)}-Review7`;
const ids: string[] = [];

for (const a of accounts) {
  // Reset if it already exists.
  const { data: list } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
  const existing = list?.users.find((u) => u.email === a.email);
  if (existing) await admin.auth.admin.deleteUser(existing.id);
  const { data, error } = await admin.auth.admin.createUser({
    email: a.email, password, email_confirm: true, user_metadata: { ...a.meta, username: a.username },
  });
  if (error || !data.user) throw new Error(`${a.email}: ${error?.message}`);
  ids.push(data.user.id);
}

const signIn = async (email: string) => {
  const c = createClient(URL_, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error } = await c.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return c;
};
const demo = await signIn(accounts[0].email);
const team = await signIn(accounts[1].email);

const post = (c: typeof demo, uid: string, caption: string, tags: string[]) =>
  c.from("posts").insert({ user_id: uid, kind: "text", caption, hashtags: tags, tagged_usernames: [], visibility: "public", allow_download: false, media_bucket: "media" });

for (const r of [
  await post(team, ids[1], "Bienvenue sur NovaMeet ! Rencontrez des gens du monde entier. #bienvenue #novameet", ["bienvenue", "novameet"]),
  await post(team, ids[1], "Quel pays rêvez-vous de visiter cette année ? #voyage", ["voyage"]),
  await post(demo, ids[0], "Premier message depuis Paris ! #hello", ["hello"]),
  await demo.from("follows").insert({ follower_id: ids[0], following_id: ids[1] }),
  await team.from("follows").insert({ follower_id: ids[1], following_id: ids[0] }),
]) if (r.error) throw r.error;

console.log(`Demo account ready\n  e-mail: ${accounts[0].email}\n  password: ${password}`);
