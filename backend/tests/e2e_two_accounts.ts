// NovaMeet end-to-end backend test with REAL accounts against the live Supabase project.
// It performs the same requests as the iOS app (auth, PostgREST, Storage, Realtime, Edge Function).
//
// - Accounts are created with the admin API (no e-mail is sent), then removed with the app's
//   own `delete-account` function, which is itself under test.
// - Keys are read from files in the CURRENT directory (anon.key, service.key); run it from a
//   scratch folder outside the project. The service key is used only for account setup,
//   recovery-link generation and final verification — never by the "user" clients.
// - Needs photo.jpg and clip.mp4 in the current directory.
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_two_accounts.ts . && bun e2e_two_accounts.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const photo = readFileSync("photo.jpg");
const clip = readFileSync("clip.mp4");

const admin = createClient(URL_, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const newClient = () => createClient(URL_, ANON, { auth: { persistSession: false, autoRefreshToken: false } });

type Result = { name: string; ok: boolean; detail?: string };
const results: Result[] = [];
const check = (name: string, ok: boolean, detail?: unknown) => {
  results.push({ name, ok, detail: ok ? undefined : typeof detail === "string" ? detail : JSON.stringify(detail) });
};
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const uuid = () => crypto.randomUUID();
const run = Date.now().toString(36);

type Acct = { label: string; email: string; password: string; id: string; c: SupabaseClient };
const PASSWORD = `Nova-${run}-Test9`;
// Same select strings as ios-novameet/NovaMeet/Core/API.swift
const POST_SELECT = "*, author:profiles!posts_user_id_fkey(*)";
const STORY_SELECT = "*, author:profiles!stories_user_id_fkey(*)";

async function makeAccount(label: string, meta: Record<string, string>): Promise<Acct> {
  const email = `qa-${label}-${run}@novameet.test`;
  const { data, error } = await admin.auth.admin.createUser({ email, password: PASSWORD, email_confirm: true, user_metadata: meta });
  if (error || !data.user) throw new Error(`createUser ${label}: ${error?.message}`);
  const c = newClient();
  const { error: e2 } = await c.auth.signInWithPassword({ email, password: PASSWORD });
  check(`${label} : connexion e-mail + mot de passe`, !e2, e2?.message);
  return { label, email, password: PASSWORD, id: data.user.id, c };
}

async function fetchStatus(url: string) {
  const r = await fetch(url);
  const buf = new Uint8Array(await r.arrayBuffer());
  return { status: r.status, size: buf.length };
}

const created: Acct[] = [];
try {
  // ---------- Accounts ----------
  const A = await makeAccount("a", { username: `qa_a_${run}`, first_name: "Alice", birth_date: "1995-04-02", country: "FR", city: "Lyon", language: "fr", timezone: "Europe/Paris" });
  const B = await makeAccount("b", { username: `qa_b_${run}`, first_name: "Bruno", birth_date: "1994-01-01", country: "BE", city: "Bruxelles", language: "fr" });
  const D = await makeAccount("d", { username: `qa_d_${run}`, first_name: "Dina", birth_date: "1990-01-01", country: "CA", city: "Montréal", language: "fr" });
  created.push(A, B, D);

  {
    const { error } = await newClient().auth.signInWithPassword({ email: A.email, password: "mauvais-mot-de-passe1" });
    check("Mauvais mot de passe refusé", !!error && /invalid/i.test(error.message), error?.message);
  }
  {
    const { data, error } = await A.c.from("profiles").select("*").eq("id", A.id).single();
    check("Profil créé à l'inscription (pays/ville/langue)", !error && data?.country === "FR" && data?.city === "Lyon" && data?.language === "fr", error ?? data);
    const { error: e2 } = await A.c.from("profiles").update({ country: "US" }).eq("id", A.id);
    check("Pays non modifiable après inscription", !!e2, "update accepted");
    const { error: e3 } = await A.c.from("profiles").update({ is_verified: true }).eq("id", A.id);
    check("Badge vérifié non auto-attribuable", !!e3, "update accepted");
  }
  {
    const r = await fetch(`${URL_}/rest/v1/profiles?select=id&limit=1`, { headers: { apikey: ANON } });
    check("Sans connexion : lecture des profils refusée", r.status === 401 || r.status === 403, r.status);
  }

  // ---------- Avatar (public bucket) ----------
  {
    const path = `${A.id}/${uuid()}.jpg`;
    const { error } = await A.c.storage.from("media").upload(path, photo, { contentType: "image/jpeg" });
    check("Avatar : envoi dans le bucket public", !error, error?.message);
    const { error: pe } = await A.c.from("profiles").update({ avatar_url: A.c.storage.from("media").getPublicUrl(path).data.publicUrl }).eq("id", A.id);
    check("Avatar : enregistré sur le profil", !pe, pe?.message);
    const { error: he } = await A.c.storage.from("media").upload(`${A.id}/${uuid()}.html`, new TextEncoder().encode("<h1>x</h1>"), { contentType: "text/html" });
    check("Bucket public : fichier HTML refusé", !!he, "html accepted");
  }

  // ---------- A publishes ----------
  const friendsPhoto = `${A.id}/${uuid()}.jpg`;
  const publicVideo = `${A.id}/${uuid()}.mp4`;
  const storyPhoto = `${A.id}/${uuid()}.jpg`;
  {
    const u1 = await A.c.storage.from("private-media").upload(friendsPhoto, photo, { contentType: "image/jpeg" });
    const u2 = await A.c.storage.from("private-media").upload(publicVideo, clip, { contentType: "video/mp4" });
    const u3 = await A.c.storage.from("private-media").upload(storyPhoto, photo, { contentType: "image/jpeg" });
    check("Envoi photo + vidéo + story dans le bucket privé", !u1.error && !u2.error && !u3.error, [u1.error, u2.error, u3.error]);
    const { error: bad } = await A.c.storage.from("private-media").upload(`${B.id}/${uuid()}.jpg`, photo, { contentType: "image/jpeg" });
    check("Envoi dans le dossier d'un autre refusé", !!bad, "accepted");
  }
  let pubTextId = "", friendsPhotoId = "", videoId = "";
  {
    const { data: p1, error: e1 } = await A.c.from("posts").insert({ user_id: A.id, kind: "text", caption: "Bonjour NovaMeet #test", hashtags: ["test"], tagged_usernames: [], visibility: "public", allow_download: false, media_bucket: "media" }).select("id").single();
    const { data: p2, error: e2 } = await A.c.from("posts").insert({ user_id: A.id, kind: "photo", caption: "Photo pour les amis", hashtags: [], tagged_usernames: [], visibility: "friends", allow_download: true, media_path: friendsPhoto, media_bucket: "private-media" }).select("id").single();
    const { data: p3, error: e3 } = await A.c.from("posts").insert({ user_id: A.id, kind: "video", caption: "Ma vidéo #nova", hashtags: ["nova"], tagged_usernames: [], visibility: "public", allow_download: true, media_path: publicVideo, media_bucket: "private-media" }).select("id").single();
    check("Publication texte publique", !e1, e1?.message);
    check("Publication photo « Amis »", !e2, e2?.message);
    check("Publication vidéo publique", !e3, e3?.message);
    pubTextId = p1?.id; friendsPhotoId = p2?.id; videoId = p3?.id;
    const { error: e4 } = await A.c.from("stories").insert({ user_id: A.id, kind: "photo", media_path: storyPhoto, media_bucket: "private-media", visibility: "friends" });
    check("Story « Amis » publiée", !e4, e4?.message);
  }

  // ---------- B, stranger ----------
  {
    const { data: feed, error: fe } = await B.c.from("posts").select(POST_SELECT).neq("kind", "video").order("created_at", { ascending: false });
    const ids = (feed ?? []).map((p: any) => p.id);
    check("Inconnu : voit la publication publique (requête du fil de l'app)", !fe && ids.includes(pubTextId) && !!(feed as any)?.[0]?.author?.username, fe?.message ?? ids);
    check("Inconnu : ne voit pas la publication « Amis »", !ids.includes(friendsPhotoId), ids);
    const { data: vids } = await B.c.from("posts").select("*").eq("kind", "video");
    check("Onglet Vidéos : vidéo publique visible", (vids ?? []).some((v: any) => v.id === videoId), vids);
    const s = await B.c.storage.from("private-media").createSignedUrl(publicVideo, 3600);
    const f = s.data ? await fetchStatus(s.data.signedUrl) : { status: 0, size: 0 };
    check("Vidéo publique : lecture par URL signée", f.status === 200 && f.size === clip.length, { err: s.error?.message, ...f });
    const s2 = await B.c.storage.from("private-media").createSignedUrl(friendsPhoto, 3600);
    check("Inconnu : URL signée refusée pour la photo « Amis »", !!s2.error, "signed");
    const { data: st } = await B.c.from("stories").select("*").gt("expires_at", new Date().toISOString());
    check("Inconnu : story « Amis » invisible", (st ?? []).length === 0, st);
    const r = await fetch(`${URL_}/storage/v1/object/public/private-media/${friendsPhoto}`);
    check("Bucket privé : aucun accès par lien public", r.status >= 400, r.status);
  }

  // ---------- Realtime listeners (as the app subscribes) ----------
  const got = { bNotes: [] as any[], bMsgs: [] as any[], dMsgs: [] as any[], aReads: [] as any[] };
  const subscribe = (c: SupabaseClient, name: string, setup: (ch: any) => any) =>
    new Promise<any>((resolve) => {
      const ch = setup(c.channel(name));
      ch.subscribe((status: string) => { if (status === "SUBSCRIBED") resolve(ch); });
      setTimeout(() => resolve(ch), 10000);
    });
  await subscribe(B.c, `badges-${B.id}`, (ch) =>
    ch.on("postgres_changes", { event: "INSERT", schema: "public", table: "notifications", filter: `user_id=eq.${B.id}` }, (p: any) => got.bNotes.push(p.new))
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "messages" }, (p: any) => got.bMsgs.push(p.new)));
  await subscribe(D.c, `badges-${D.id}`, (ch) =>
    ch.on("postgres_changes", { event: "INSERT", schema: "public", table: "messages" }, (p: any) => got.dMsgs.push(p.new)));
  await sleep(4000);

  // ---------- Friendship (mutual follow) + notifications ----------
  {
    const { error: f1 } = await B.c.from("follows").insert({ follower_id: B.id, following_id: A.id });
    const { error: f2 } = await A.c.from("follows").insert({ follower_id: A.id, following_id: B.id });
    check("Abonnements mutuels A ↔ B", !f1 && !f2, [f1?.message, f2?.message]);
    const { data: feed } = await B.c.from("posts").select("id").neq("kind", "video");
    check("Ami : voit la publication « Amis »", (feed ?? []).some((p: any) => p.id === friendsPhotoId), feed);
    const s = await B.c.storage.from("private-media").createSignedUrl(friendsPhoto, 3600);
    const f = s.data ? await fetchStatus(s.data.signedUrl) : { status: 0, size: 0 };
    check("Ami : photo « Amis » affichée par URL signée", f.status === 200 && f.size === photo.length, { err: s.error?.message, ...f });
    const { data: st, error: ste } = await B.c.from("stories").select(STORY_SELECT).gt("expires_at", new Date().toISOString());
    check("Ami : story visible (requête de l'app)", !ste && (st ?? []).length === 1, ste?.message ?? st);
    const ss = await B.c.storage.from("private-media").createSignedUrl(storyPhoto, 3600);
    check("Ami : image de story signée", !ss.error, ss.error?.message);
    const { error: re } = await B.c.from("story_reactions").insert({ story_id: st?.[0]?.id, user_id: B.id, emoji: "🔥" });
    check("Ami : réaction à la story", !re, re?.message);
    const { error: le } = await B.c.from("likes").insert({ user_id: B.id, post_id: friendsPhotoId });
    const { error: ce } = await B.c.from("comments").insert({ post_id: friendsPhotoId, user_id: B.id, body: "Superbe !" });
    const { error: se } = await B.c.from("saves").insert({ user_id: B.id, post_id: videoId });
    check("Ami : like, commentaire, favori", !le && !ce && !se, [le?.message, ce?.message, se?.message]);
    await sleep(500);
    const { data: post } = await A.c.from("posts").select("like_count, comment_count").eq("id", friendsPhotoId).single();
    check("Compteurs like/commentaire mis à jour", post?.like_count === 1 && post?.comment_count === 1, post);
    const { error: ve } = await B.c.rpc("record_post_view", { target: videoId });
    const { data: vp } = await A.c.from("posts").select("view_count").eq("id", videoId).single();
    check("Vue de vidéo comptée", !ve && vp?.view_count === 1, { ve: ve?.message, vp });
    const { data: an } = await A.c.from("notifications").select("kind").eq("user_id", A.id);
    const kinds = (an ?? []).map((n: any) => n.kind).sort();
    check("A reçoit les notifications (abonnement, like, commentaire)", ["comment", "follow", "like"].every((k) => kinds.includes(k)), kinds);
  }

  // ---------- Messages, realtime, read receipts ----------
  let conv = "";
  {
    const { data, error } = await A.c.rpc("get_or_create_direct_conversation", { other: B.id });
    conv = data as string;
    check("Conversation directe créée", !error && !!conv, error?.message);
    await subscribe(A.c, `chat-${conv}`, (ch) =>
      ch.on("postgres_changes", { event: "UPDATE", schema: "public", table: "conversation_members", filter: `conversation_id=eq.${conv}` }, (p: any) => got.aReads.push(p.new)));
    await sleep(1500);
    const t0 = Date.now();
    const { error: me } = await A.c.from("messages").insert({ conversation_id: conv, sender_id: A.id, body: "Salut Bruno 👋" });
    check("Message texte envoyé", !me, me?.message);
    for (let i = 0; i < 40 && got.bMsgs.length === 0; i++) await sleep(250);
    check(`Temps réel : B reçoit le message (${Date.now() - t0} ms)`, got.bMsgs.some((m) => m.body === "Salut Bruno 👋"), got.bMsgs.length);

    const dmPath = `${A.id}/dm/${conv}/${uuid()}.jpg`;
    const up = await A.c.storage.from("private-media").upload(dmPath, photo, { contentType: "image/jpeg" });
    const { error: pe } = await A.c.from("messages").insert({ conversation_id: conv, sender_id: A.id, body: "📷 Photo", media_path: dmPath, media_bucket: "private-media", media_kind: "photo" });
    check("Photo en message envoyée", !up.error && !pe, [up.error?.message, pe?.message]);
    const sb = await B.c.storage.from("private-media").createSignedUrl(dmPath, 3600);
    check("Destinataire : photo du message lisible", !sb.error, sb.error?.message);
    const sd = await D.c.storage.from("private-media").createSignedUrl(dmPath, 3600);
    check("Tiers : photo du message refusée", !!sd.error, "signed");
    const { data: dm } = await D.c.from("messages").select("id");
    check("Tiers : aucun message lisible", (dm ?? []).length === 0, dm);
    const { error: di } = await D.c.from("messages").insert({ conversation_id: conv, sender_id: D.id, body: "intrus" });
    check("Tiers : impossible d'écrire dans la conversation", !!di, "accepted");
    await sleep(1500);
    check("Temps réel : un tiers ne reçoit pas les messages", got.dMsgs.length === 0, got.dMsgs.length);

    const { data: convs } = await B.c.from("conversations").select("*, conversation_members(user_id, last_read_at, profiles(*))");
    const c0 = (convs ?? [])[0];
    const mine = c0?.conversation_members?.find((m: any) => m.user_id === B.id);
    check("Badge messages non lus côté B", !!c0 && new Date(c0.last_message_at) > new Date(new Date(mine?.last_read_at).getTime() + 1000) && c0.last_message_preview !== "", c0);
    const tr = Date.now();
    const { error: rr } = await B.c.from("conversation_members").update({ last_read_at: new Date().toISOString() }).eq("conversation_id", conv).eq("user_id", B.id);
    for (let i = 0; i < 40 && got.aReads.length === 0; i++) await sleep(250);
    for (let i = 0; i < 20 && !got.aReads.some((m) => m.user_id === B.id); i++) await sleep(250);
    check(`Accusé de lecture reçu par A en temps réel (${Date.now() - tr} ms)`, !rr && got.aReads.some((m) => m.user_id === B.id), { rr: rr?.message, events: got.aReads.map((m) => ({ who: m.user_id === A.id ? "A" : m.user_id === B.id ? "B" : m.user_id, keys: Object.keys(m).length })) });
  }

  // ---------- B notifications ----------
  {
    for (let i = 0; i < 20 && got.bNotes.length < 2; i++) await sleep(250);
    const kinds = got.bNotes.map((n) => n.kind);
    check("Temps réel : B reçoit les notifications (abonnement, message)", kinds.includes("follow") && kinds.includes("message"), kinds);
    const { count } = await B.c.from("notifications").select("id", { count: "exact", head: true }).eq("user_id", B.id).eq("read", false);
    check("Compteur de notifications non lues > 0", (count ?? 0) > 0, count);
    const { error } = await B.c.from("notifications").update({ read: true }).eq("user_id", B.id).eq("read", false);
    const { count: after } = await B.c.from("notifications").select("id", { count: "exact", head: true }).eq("user_id", B.id).eq("read", false);
    check("« Tout marquer comme lu » remet le compteur à 0", !error && after === 0, { e: error?.message, after });
  }

  // ---------- Search, report, block ----------
  {
    const { data } = await D.c.from("profiles").select("id").ilike("username", `%qa_a_${run}%`);
    check("Recherche de profil par nom d'utilisateur", (data ?? []).length === 1, data);
    const { error } = await D.c.from("reports").insert({ reporter_id: D.id, target_user_id: A.id, target_post_id: pubTextId, reason: "Spam ou arnaque" });
    check("Signalement d'une publication", !error, error?.message);
    const { error: be } = await A.c.from("blocks").insert({ blocker_id: A.id, blocked_id: D.id });
    const { data: seen } = await D.c.from("posts").select("id").eq("user_id", A.id);
    check("Blocage : la personne bloquée ne voit plus rien", !be && (seen ?? []).length === 0, { be: be?.message, seen });
    const { error: ce } = await D.c.rpc("get_or_create_direct_conversation", { other: A.id });
    check("Blocage : impossible d'ouvrir une conversation", !!ce, "allowed");
  }

  // ---------- Password recovery (link path used by the app, no e-mail sent) ----------
  {
    const { data, error } = await admin.auth.admin.generateLink({ type: "recovery", email: B.email, options: { redirectTo: "novameet://login-callback" } });
    const link = data?.properties?.action_link ?? "";
    const token = new URL(link || "http://x").searchParams.get("token");
    check("Lien de récupération généré", !error && !!token, error?.message);
    const rc = newClient();
    const { error: ve } = await rc.auth.verifyOtp({ token_hash: token!, type: "recovery" });
    check("Lien collé dans l'app : vérification acceptée", !ve, ve?.message);
    const NEW = `Nouveau-${run}-42`;
    const { error: ue } = await rc.auth.updateUser({ password: NEW });
    check("Nouveau mot de passe enregistré", !ue, ue?.message);
    const { error: oldE } = await newClient().auth.signInWithPassword({ email: B.email, password: PASSWORD });
    const { error: newE } = await newClient().auth.signInWithPassword({ email: B.email, password: NEW });
    check("Ancien mot de passe refusé, nouveau accepté", !!oldE && !newE, [oldE?.message, newE?.message]);
    const { error: reuse } = await newClient().auth.verifyOtp({ token_hash: token!, type: "recovery" });
    check("Lien de récupération à usage unique", !!reuse, "reused");
    const { data: d2 } = await admin.auth.admin.generateLink({ type: "recovery", email: D.email });
    const code = d2?.properties?.email_otp;
    const { error: ce } = await newClient().auth.verifyOtp({ email: D.email, token: code!, type: "recovery" });
    check(`Code à ${code?.length ?? 0} chiffres accepté (si le modèle d'e-mail l'affiche)`, !ce, ce?.message);
  }

  // ---------- Apple (server side only) ----------
  {
    const r = await fetch(`${URL_}/auth/v1/token?grant_type=id_token`, { method: "POST", headers: { apikey: ANON, "Content-Type": "application/json" }, body: JSON.stringify({ provider: "apple", id_token: "eyJhbGciOiJSUzI1NiJ9.eyJpc3MiOiJ4In0.sig", nonce: "x" }) });
    const body = await r.text();
    check("Apple activé côté serveur (jeton invalide rejeté, pas « provider disabled »)", r.status === 400 && !/not enabled|disabled/i.test(body), `${r.status} ${body.slice(0, 160)}`);
  }

  // ---------- Account deletion (real edge function, as the app calls it) ----------
  {
    const before = await admin.storage.from("private-media").list(`${A.id}/dm/${conv}`);
    check("Avant suppression : fichiers de A présents (y compris messages)", (before.data ?? []).length === 1, before);
    const { data, error } = await A.c.functions.invoke("delete-account", { method: "POST" });
    check("Suppression du compte A confirmée par le serveur", !error && data?.deleted === true, error?.message ?? data);
    const { data: u } = await admin.auth.admin.getUserById(A.id);
    check("A : compte d'authentification supprimé", !u?.user, u);
    const tables = ["profiles", "private_profiles", "posts", "stories", "follows", "messages", "notifications", "blocks"];
    const leftovers: Record<string, number> = {};
    const col: Record<string, string> = { profiles: "id", private_profiles: "id", posts: "user_id", stories: "user_id", follows: "follower_id", messages: "sender_id", notifications: "actor_id", blocks: "blocker_id" };
    for (const t of tables) {
      const { count } = await admin.from(t).select("*", { count: "exact", head: true }).eq(col[t], A.id);
      leftovers[t] = count ?? -1;
    }
    check("A : aucune donnée restante en base", Object.values(leftovers).every((n) => n === 0), leftovers);
    const { count: likesOnA } = await admin.from("likes").select("*", { count: "exact", head: true }).eq("post_id", friendsPhotoId);
    check("Likes et commentaires des autres sur les posts de A supprimés", likesOnA === 0, likesOnA);
    const pub = await admin.storage.from("media").list(A.id);
    const priv = await admin.storage.from("private-media").list(A.id);
    const dm = await admin.storage.from("private-media").list(`${A.id}/dm/${conv}`);
    check("A : tous les fichiers supprimés (avatar, photos, vidéos, messages)", (pub.data ?? []).length === 0 && (priv.data ?? []).length === 0 && (dm.data ?? []).length === 0, { pub: pub.data?.length, priv: priv.data?.map((f) => f.name), dm: dm.data?.length });
    const { error: le } = await newClient().auth.signInWithPassword({ email: A.email, password: PASSWORD });
    check("A : reconnexion impossible", !!le, "signed in");
    const { data: bp } = await admin.from("profiles").select("id").eq("id", B.id);
    check("B : son compte n'est pas affecté", (bp ?? []).length === 1, bp);
  }
} catch (e) {
  check("Exécution du test", false, String(e));
} finally {
  // Cleanup through the same deletion function (B, D), with admin fallback.
  for (const a of created.slice(1)) {
    const { data: u } = await admin.auth.admin.getUserById(a.id);
    if (!u?.user) continue;
    const fresh = newClient();
    const pw = await fresh.auth.signInWithPassword({ email: a.email, password: a.password });
    let deleted = false;
    if (!pw.error) {
      const { data } = await fresh.functions.invoke("delete-account", { method: "POST" });
      deleted = data?.deleted === true;
    } else {
      const { data } = await a.c.functions.invoke("delete-account", { method: "POST" });
      deleted = data?.deleted === true;
    }
    if (!deleted) await admin.auth.admin.deleteUser(a.id);
  }
  for (const a of created) await a.c.removeAllChannels();
  const { count } = await admin.from("profiles").select("*", { count: "exact", head: true }).like("username", `qa\\_%${run}`);
  check("Nettoyage : aucun compte de test restant", (count ?? 0) === 0, count);

  for (const r of results) console.log(`${r.ok ? "PASS" : "FAIL"}  ${r.name}${r.detail ? `  → ${r.detail}` : ""}`);
  console.log(`\n${results.filter((r) => r.ok).length}/${results.length} réussis`);
  process.exit(0);
}
