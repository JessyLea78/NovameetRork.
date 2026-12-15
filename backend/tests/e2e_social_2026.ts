// NovaMeet Premium 2026 social features, end-to-end against the live Supabase project.
// Uses ONLY three temporary accounts (qa-*), all deleted at the end with their files. No real data is touched.
// A = author, B = mutual friend of A, C = stranger (later blocked by A).
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_social_2026.ts . && bun e2e_social_2026.ts
// Needs anon.key, service.key and sound.m4a (any short AAC/m4a file) in the working folder.
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(URL_, SERVICE, opts);

const results: { name: string; ok: boolean; detail?: string }[] = [];
const check = (name: string, ok: boolean, detail?: unknown) => {
  results.push({ name, ok, detail: ok ? undefined : typeof detail === "string" ? detail : JSON.stringify(detail)?.slice(0, 400) });
  console.log(ok ? "  ok  " : "  FAIL", name, ok ? "" : detail ?? "");
};
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

type U = { c: SupabaseClient; id: string; name: string };
const users: U[] = [];
const files: string[] = [];

async function makeUser(tag: string): Promise<U> {
  const stamp = Date.now() % 1_000_000;
  const email = `qa-social-${tag}-${stamp}@novameet.app`;
  const password = `Tmp-${crypto.randomUUID()}`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { first_name: `QA${tag}` } });
  if (error) throw error;
  await sleep(500);
  const { data: prof } = await admin.from("profiles").select("id").eq("id", data.user.id).maybeSingle();
  if (!prof) await admin.from("profiles").insert({ id: data.user.id, username: `qa_social_${tag}_${stamp}`, display_name: `QA ${tag}` });
  const c = createClient(URL_, ANON, opts);
  const { error: e2 } = await c.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  const u = { c, id: data.user.id, name: tag };
  users.push(u);
  return u;
}

try {
  const A = await makeUser("a");
  const B = await makeUser("b");
  const C = await makeUser("c");
  await admin.from("follows").insert([
    { follower_id: A.id, following_id: B.id },
    { follower_id: B.id, following_id: A.id },
  ]);

  // ---------- Posts: audience, profile display, framing ----------
  const mk = async (vis: string, show = true) => {
    const { data, error } = await A.c.from("posts").insert({
      user_id: A.id, kind: "text", caption: `qa ${vis}`, visibility: vis, show_on_profile: show, media_fit: "fit",
    }).select("id, show_on_profile, media_fit").single();
    if (error) throw error;
    return data;
  };
  const pub = await mk("public", false);
  const fri = await mk("friends");
  const priv = await mk("private");
  check("post: show_on_profile=false stored", pub.show_on_profile === false && pub.media_fit === "fit", pub);
  const seen = async (u: U, id: string) => ((await u.c.from("posts").select("id").eq("id", id)).data ?? []).length === 1;
  check("public post visible to stranger", await seen(C, pub.id));
  check("friends post visible to friend", await seen(B, fri.id));
  check("friends post hidden from stranger", !(await seen(C, fri.id)));
  check("private post hidden from friend", !(await seen(B, priv.id)));
  check("private post visible to its author", await seen(A, priv.id));
  const upd = await A.c.from("posts").update({ show_on_profile: true }).eq("id", pub.id).select("show_on_profile").single();
  check("author can toggle show_on_profile later", upd.data?.show_on_profile === true, upd.error);
  const hijack = await C.c.from("posts").update({ show_on_profile: false }).eq("id", pub.id).select("id");
  check("stranger cannot toggle someone else's post", (hijack.data ?? []).length === 0);
  const badVis = await A.c.from("posts").update({ visibility: "public" }).eq("id", priv.id).select("id");
  check("private post cannot be made public by column update (no grant)", !!badVis.error || (badVis.data ?? []).length === 0, badVis);

  // ---------- Comments ----------
  const c1 = await B.c.from("comments").insert({ post_id: fri.id, user_id: B.id, body: "Super !" }).select("id").single();
  check("friend comments a friends post", !c1.error, c1.error);
  const r1 = await A.c.from("comments").insert({ post_id: fri.id, user_id: A.id, body: "Merci", parent_id: c1.data!.id }).select("id, parent_id").single();
  check("reply attached to parent", r1.data?.parent_id === c1.data!.id, r1.error);
  const r2 = await B.c.from("comments").insert({ post_id: fri.id, user_id: B.id, body: "Re", parent_id: r1.data!.id }).select("parent_id").single();
  check("reply to a reply flattened to root", r2.data?.parent_id === c1.data!.id, r2);
  const strangerComment = await C.c.from("comments").insert({ post_id: fri.id, user_id: C.id, body: "x" });
  check("stranger cannot comment a friends-only post", !!strangerComment.error);
  const privComment = await B.c.from("comments").insert({ post_id: priv.id, user_id: B.id, body: "x" });
  check("friend cannot comment a private post", !!privComment.error);
  await A.c.from("comment_likes").insert({ comment_id: c1.data!.id, user_id: A.id });
  await sleep(300);
  const liked = await B.c.from("comments").select("like_count").eq("id", c1.data!.id).single();
  check("comment like counted", liked.data?.like_count === 1, liked);
  const fakeLike = await A.c.from("comment_likes").insert({ comment_id: c1.data!.id, user_id: B.id });
  check("cannot like on behalf of someone else", !!fakeLike.error);
  const edit = await B.c.from("comments").update({ body: "Super !!" }).eq("id", c1.data!.id).select("body, edited_at").single();
  check("own comment edit sets edited_at", edit.data?.body === "Super !!" && !!edit.data?.edited_at, edit);
  const foreignEdit = await A.c.from("comments").update({ body: "hack" }).eq("id", c1.data!.id).select("id");
  check("cannot edit someone else's comment", (foreignEdit.data ?? []).length === 0);
  const report = await A.c.from("reports").insert({ reporter_id: A.id, target_user_id: B.id, target_post_id: fri.id, target_comment_id: c1.data!.id, reason: "qa test" });
  check("comment can be reported", !report.error, report.error);
  const del = await A.c.from("comments").delete().eq("id", r1.data!.id).select("id");
  check("author deletes own reply", (del.data ?? []).length === 1, del.error);

  // ---------- Favourites (saves) ----------
  const sv = await B.c.from("saves").insert({ post_id: fri.id, user_id: B.id });
  check("friend saves a post", !sv.error, sv.error);
  const svPriv = await B.c.from("saves").insert({ post_id: priv.id, user_id: B.id });
  check("cannot save an invisible private post", !!svPriv.error);
  const othersSaves = await A.c.from("saves").select("post_id").eq("user_id", B.id);
  check("favourites are visible only to their owner", (othersSaves.data ?? []).length === 0);

  // ---------- Sharing a post in a conversation ----------
  const conv = await A.c.rpc("get_or_create_direct_conversation", { other: B.id });
  check("direct conversation", !conv.error && !!conv.data, conv.error);
  const share = await A.c.from("messages").insert({ conversation_id: conv.data, sender_id: A.id, body: "", shared_post_id: pub.id }).select("id").single();
  check("post shared into conversation", !share.error, share.error);
  const shareSeen = await B.c.from("messages").select("shared_post_id").eq("id", share.data?.id ?? "").single();
  check("recipient sees shared_post_id", shareSeen.data?.shared_post_id === pub.id, shareSeen);

  // ---------- Presence ----------
  await B.c.rpc("presence_ping", { online: true });
  const on1 = await A.c.rpc("online_among", { ids: [B.id, C.id] });
  check("friend online visible", (on1.data ?? []).includes(B.id), on1);
  await C.c.rpc("presence_ping", { online: true });
  const on2 = await A.c.rpc("online_among", { ids: [C.id] });
  check("stranger presence never exposed", (on2.data ?? []).length === 0, on2);
  await admin.from("private_profiles").update({ hide_presence: true }).eq("id", B.id);
  await B.c.rpc("presence_ping", { online: true });
  const on3 = await A.c.rpc("online_among", { ids: [B.id] });
  check("hide_presence hides status", (on3.data ?? []).length === 0, on3);
  await admin.from("private_profiles").update({ hide_presence: false }).eq("id", B.id);
  await B.c.rpc("presence_ping", { online: true });
  await B.c.rpc("presence_ping", { online: false });
  const on4 = await A.c.rpc("online_among", { ids: [B.id] });
  check("going offline removes the dot", (on4.data ?? []).length === 0, on4);
  const raw = await A.c.from("user_presence").select("*");
  check("presence table not readable directly (no history)", !!raw.error || (raw.data ?? []).length === 0, raw);

  // ---------- Typing channel ----------
  const topic = `typing:${conv.data}`;
  const subscribe = (u: U) => new Promise<{ ch: any; status: string }>(async (resolve) => {
    await u.c.realtime.setAuth();
    const ch = u.c.channel(topic, { config: { private: true, broadcast: { self: false } } });
    const t = setTimeout(() => resolve({ ch, status: "TIMEOUT" }), 8000);
    ch.subscribe((s: string) => { if (s !== "CLOSED") { clearTimeout(t); resolve({ ch, status: s }); } });
  });
  const got: string[] = [];
  const bSub = await subscribe(B);
  bSub.ch.on("broadcast", { event: "typing" }, (m: any) => got.push(JSON.stringify(m.payload)));
  const aSub = await subscribe(A);
  check("members join the private typing channel", bSub.status === "SUBSCRIBED" && aSub.status === "SUBSCRIBED", [bSub.status, aSub.status]);
  await aSub.ch.send({ type: "broadcast", event: "typing", payload: { u: A.id, on: true } });
  await sleep(1500);
  check("typing event delivered without text", got.length > 0 && !got[0].includes("body"), got);
  const cSub = await subscribe(C);
  check("non-member cannot join typing channel", cSub.status !== "SUBSCRIBED", cSub.status);
  for (const s of [aSub, bSub, cSub]) await s.ch.unsubscribe();

  // ---------- Personal sounds & story music ----------
  const m4a = readFileSync("sound.m4a");
  const soundPath = `${A.id}/sounds/qa-${Date.now()}.m4a`;
  const up = await A.c.storage.from("private-media").upload(soundPath, m4a, { contentType: "audio/mp4" });
  check("audio/mp4 upload to own sounds folder", !up.error, up.error);
  files.push(soundPath);
  const foreignUp = await C.c.storage.from("private-media").upload(`${A.id}/sounds/evil.m4a`, m4a, { contentType: "audio/mp4" });
  check("cannot upload into someone else's folder", !!foreignUp.error);
  const snd = await A.c.from("user_sounds").insert({ user_id: A.id, title: "Ma voix", path: soundPath, duration: 3, source: "recording" }).select("id").single();
  check("user_sounds row created", !snd.error, snd.error);
  const peek = await B.c.from("user_sounds").select("id");
  check("personal sounds are private", (peek.data ?? []).length === 0);
  const beforeStory = await B.c.storage.from("private-media").createSignedUrl(soundPath, 60);
  check("friend cannot read a sound not used in a story", !!beforeStory.error, beforeStory.data);
  const story = await A.c.from("stories").insert({
    user_id: A.id, kind: "photo", visibility: "friends", media_url: "https://example.com/qa.jpg",
    music_path: soundPath, music_title: "Ma voix", music_start: 0, music_volume: 0.8, original_volume: 0.5, duration_seconds: 10,
  }).select("id").single();
  check("story with personal music + 10 s duration", !story.error, story.error);
  const friendUrl = await B.c.storage.from("private-media").createSignedUrl(soundPath, 60);
  check("friend can play the story music", !!friendUrl.data?.signedUrl, friendUrl.error);
  const strangerUrl = await C.c.storage.from("private-media").createSignedUrl(soundPath, 60);
  check("stranger cannot play friends-only story music", !!strangerUrl.error, strangerUrl.data);
  const badDur = await A.c.from("stories").insert({ user_id: A.id, kind: "photo", visibility: "friends", media_url: "https://example.com/qa.jpg", duration_seconds: 90 });
  check("story duration above 60 s refused", !!badDur.error);

  // ---------- Blocking ----------
  await A.c.from("blocks").insert({ blocker_id: A.id, blocked_id: C.id });
  check("blocked user no longer sees public post", !(await seen(C, pub.id)));
  const blockedComment = await C.c.from("comments").insert({ post_id: pub.id, user_id: C.id, body: "x" });
  check("blocked user cannot comment", !!blockedComment.error);

  // ---------- Public share preview ----------
  const preview = async (id: string) => (await fetch(`${URL_}/functions/v1/share-preview?id=${id}`, { headers: { apikey: ANON, Authorization: `Bearer ${ANON}` } })).json();
  const pv = await preview(pub.id);
  check("share-preview: public post returns content", pv.status === "public" && pv.caption === "qa public" && !!pv.author, pv);
  check("share-preview: friends post restricted", (await preview(fri.id)).status === "restricted");
  check("share-preview: private post restricted", (await preview(priv.id)).status === "restricted");
  await A.c.from("posts").delete().eq("id", fri.id);
  check("share-preview: deleted post unavailable", (await preview(fri.id)).status === "unavailable");
  check("share-preview: garbage id unavailable", (await preview("nope")).status === "unavailable");
} catch (e) {
  check("unexpected error", false, String(e));
} finally {
  if (files.length) await admin.storage.from("private-media").remove(files);
  for (const u of users) {
    const { error } = await admin.auth.admin.deleteUser(u.id);
    if (error) console.log("cleanup failed for", u.name, error.message);
  }
  const left = await admin.from("profiles").select("id").in("id", users.map((u) => u.id));
  console.log(`cleanup: ${users.length} temp accounts deleted, ${(left.data ?? []).length} profiles left`);
}

const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
for (const f of failed) console.log("FAIL", f.name, f.detail ?? "");
process.exit(failed.length ? 1 : 0);
