// NovaMeet calls + push backend test with REAL accounts against the live Supabase project.
// Covers start_call / update_call rules, RLS on calls / call_signals / push_tokens, realtime
// delivery of call rows, missed-call notifications, blocking, stale-call expiry, the `push`
// edge function and the Rork ICE (STUN/TURN) endpoint.
//
// Keys are read from files in the CURRENT directory (anon.key, service.key, toolkit.url, toolkit.key);
// run it from a scratch folder outside the project. The service key is used only for account setup,
// one back-dated row (stale-call test) and verification.
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_calls.ts . && bun e2e_calls.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const optional = (f: string) => { try { return readFileSync(f, "utf8").trim(); } catch { return ""; } };
const TOOLKIT_URL = (optional("toolkit.url") || "https://toolkit.rork.com").replace(/\/+$/, "");
const TOOLKIT_KEY = optional("toolkit.key");

const admin = createClient(URL_, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const newClient = () => createClient(URL_, ANON, { auth: { persistSession: false, autoRefreshToken: false } });

type Result = { name: string; ok: boolean; detail?: string };
const results: Result[] = [];
const check = (name: string, ok: boolean, detail?: unknown) => {
  results.push({ name, ok, detail: ok ? undefined : typeof detail === "string" ? detail : JSON.stringify(detail) });
};
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const run = Date.now().toString(36);
const PASSWORD = `Nova-${run}-Call9`;

type Acct = { label: string; id: string; c: SupabaseClient };
async function makeAccount(label: string, first: string): Promise<Acct> {
  const email = `qa-call-${label}-${run}@novameet.test`;
  const { data, error } = await admin.auth.admin.createUser({
    email, password: PASSWORD, email_confirm: true,
    user_metadata: { username: `qa_call_${label}_${run}`, first_name: first, birth_date: "1995-01-01", country: "FR", city: "Paris", language: "fr" },
  });
  if (error || !data.user) throw new Error(`createUser ${label}: ${error?.message}`);
  const c = newClient();
  const { error: e2 } = await c.auth.signInWithPassword({ email, password: PASSWORD });
  if (e2) throw new Error(`signIn ${label}: ${e2.message}`);
  return { label, id: data.user.id, c };
}

const startCall = (a: Acct, callee: string, kind = "audio") => a.c.rpc("start_call", { callee, call_kind: kind }).single<any>();
const updateCall = (a: Acct, id: string, action: string) => a.c.rpc("update_call", { target_call: id, action }).single<any>();

const created: Acct[] = [];
try {
  const A = await makeAccount("a", "Alice");
  const B = await makeAccount("b", "Bruno");
  const C = await makeAccount("c", "Chloé");
  created.push(A, B, C);

  // Relations: A <-> B follow each other; B follows C (so C may call B). Nobody follows C's target A.
  for (const [who, target] of [[A, B], [B, A], [B, C]] as const) {
    const { error } = await who.c.from("follows").insert({ follower_id: who.id, following_id: target.id });
    if (error) throw new Error(`follow: ${error.message}`);
  }

  // 1. Anti-harassment rule
  {
    const { error } = await startCall(C, A.id);
    check("Appel refusé si l'appelé ne suit pas l'appelant et ne lui a pas écrit", !!error && /must follow you/.test(error.message), error?.message);
    const { error: e2 } = await startCall(A, A.id);
    check("Appel vers soi-même refusé", !!error && !!e2, e2?.message);
  }

  // Realtime listeners (same filters as CallManager.swift)
  const bEvents: any[] = [];
  const aEvents: any[] = [];
  const bCh = B.c.channel(`calls-b-${run}`)
    .on("postgres_changes", { event: "INSERT", schema: "public", table: "calls", filter: `callee_id=eq.${B.id}` }, (p) => bEvents.push(p))
    .subscribe();
  const aCh = A.c.channel(`calls-a-${run}`)
    .on("postgres_changes", { event: "UPDATE", schema: "public", table: "calls", filter: `caller_id=eq.${A.id}` }, (p) => aEvents.push(p))
    .subscribe();
  for (let i = 0; i < 100 && (bCh.state !== "joined" || aCh.state !== "joined"); i++) await sleep(100);
  await sleep(3000);

  // 2. Happy path A -> B
  const { data: call1, error: s1 } = await startCall(A, B.id);
  check("A appelle B (sonnerie)", !s1 && call1?.status === "ringing" && call1?.callee_id === B.id, s1?.message ?? call1);
  for (let i = 0; i < 80 && bEvents.length === 0; i++) await sleep(100);
  check("B reçoit l'appel en temps réel", bEvents.some((e) => e.new?.id === call1?.id), bEvents.length);

  {
    const { data } = await C.c.from("calls").select("id").eq("id", call1.id);
    check("Un tiers ne voit pas l'appel", (data ?? []).length === 0, data);
    const { error } = await C.c.from("call_signals").insert({ call_id: call1.id, kind: "offer", payload: { sdp: "x" } });
    check("Un tiers ne peut pas injecter de signal", !!error, "insert accepted");
    const { error: ie } = await A.c.from("calls").insert({ conversation_id: call1.conversation_id, caller_id: A.id, callee_id: B.id, kind: "audio" });
    check("Écriture directe dans calls refusée", !!ie, "insert accepted");
    const { data: up } = await A.c.from("calls").update({ status: "accepted" }).eq("id", call1.id).select();
    const { data: still } = await admin.from("calls").select("status").eq("id", call1.id).single();
    check("Modification directe du statut impossible", (up ?? []).length === 0 && still?.status === "ringing", { up, still });
  }

  {
    const { error } = await A.c.from("call_signals").insert({ call_id: call1.id, kind: "offer", payload: { sdp: "v=0 offer" } });
    check("A envoie l'offre SDP", !error, error?.message);
    const { error: big } = await A.c.from("call_signals").insert({ call_id: call1.id, kind: "candidate", payload: { candidate: "x".repeat(25000) } });
    check("Signal de plus de 20 ko refusé", !!big, "accepted");
    const { error: spoof } = await A.c.from("call_signals").insert({ call_id: call1.id, sender_id: B.id, kind: "answer", payload: { sdp: "fake" } });
    const { data: spoofed } = await admin.from("call_signals").select("id").eq("call_id", call1.id).eq("sender_id", B.id);
    check("Impossible d'envoyer un signal au nom de l'autre", !!spoof || (spoofed ?? []).length === 0, spoofed);
    const { data: seenByB } = await B.c.from("call_signals").select("kind, sender_id").eq("call_id", call1.id);
    check("B lit l'offre", (seenByB ?? []).some((s) => s.kind === "offer" && s.sender_id === A.id), seenByB);
    const { data: seenByC } = await C.c.from("call_signals").select("id").eq("call_id", call1.id);
    check("Un tiers ne lit pas les signaux", (seenByC ?? []).length === 0, seenByC);
  }

  {
    const { error } = await startCall(A, B.id);
    check("Deuxième appel simultané refusé (déjà en appel)", !!error && /already in a call/.test(error.message), error?.message);
    const { data: busy, error: be } = await startCall(C, B.id);
    check("C appelle B pendant la sonnerie : « occupé »", !be && busy?.status === "busy", be?.message ?? busy);
    const { data: notAcc } = await updateCall(A, call1.id, "accept");
    check("L'appelant ne peut pas « accepter » à la place de l'appelé", notAcc?.status === "ringing", notAcc);
  }

  {
    const { data, error } = await updateCall(B, call1.id, "accept");
    check("B décroche", !error && data?.status === "accepted" && !!data?.answered_at, error?.message ?? data);
    const { error: se } = await B.c.from("call_signals").insert({ call_id: call1.id, kind: "answer", payload: { sdp: "v=0 answer" } });
    check("B envoie la réponse SDP", !se, se?.message);
    const { data: hb, error: he } = await updateCall(A, call1.id, "heartbeat");
    check("Heartbeat pendant l'appel", !he && !!hb?.heartbeat_at, he?.message ?? hb);
    await sleep(1200);
    const { data: ended, error: ee } = await updateCall(A, call1.id, "end");
    check("A raccroche : appel terminé avec durée", !ee && ended?.status === "ended" && !!ended?.ended_at, ee?.message ?? ended);
    const { count } = await admin.from("call_signals").select("*", { count: "exact", head: true }).eq("call_id", call1.id);
    check("Signaux supprimés en fin d'appel", count === 0, count);
    const { error: late } = await A.c.from("call_signals").insert({ call_id: call1.id, kind: "candidate", payload: { candidate: "x" } });
    check("Aucun signal accepté après la fin", !!late, "accepted");
    const { data: again } = await updateCall(B, call1.id, "accept");
    check("Transitions idempotentes après la fin", again?.status === "ended", again);
    for (let i = 0; i < 30 && !aEvents.some((e) => e.new?.status === "ended"); i++) await sleep(100);
    check("A reçoit les changements d'état en temps réel", aEvents.some((e) => e.new?.status === "accepted"), aEvents.map((e) => e.new?.status));
  }

  // 3. Decline, cancel (missed-call notification), unanswered limit
  {
    const { data: v } = await startCall(A, B.id, "video");
    check("Appel vidéo démarré", v?.kind === "video" && v?.status === "ringing", v);
    const { data: d } = await updateCall(B, v.id, "decline");
    check("B refuse l'appel", d?.status === "declined", d);

    const { data: c2 } = await startCall(A, B.id);
    const { data: cx } = await updateCall(A, c2.id, "cancel");
    check("A annule avant réponse", cx?.status === "canceled", cx);
    await sleep(300);
    const { data: notif } = await B.c.from("notifications").select("kind, body, conversation_id, actor_id").eq("kind", "call").eq("actor_id", A.id);
    check("B reçoit une notification « Appel vocal manqué »", (notif ?? []).some((n) => n.body === "Appel vocal manqué" && n.conversation_id === c2.conversation_id), notif);

    const { data: c3 } = await startCall(A, B.id);
    const { data: m } = await updateCall(A, c3.id, "missed");
    check("Sonnerie expirée : appel manqué", m?.status === "missed", m);
    const { error: lim } = await startCall(A, B.id);
    check("Limite : 3 appels sans réponse vers la même personne", !!lim && /unanswered/.test(lim.message), lim?.message);

    const { data: hist } = await A.c.from("calls").select("status").eq("conversation_id", c2.conversation_id);
    check("Historique des appels visible dans la conversation", (hist ?? []).length >= 4, hist);
  }

  // 4. Stale ringing call expires automatically (device vanished)
  {
    const { data: busyRow } = await admin.from("calls").select("conversation_id").eq("caller_id", C.id).limit(1).single();
    const { data: stale, error: se } = await admin.from("calls").insert({
      conversation_id: busyRow!.conversation_id, caller_id: C.id, callee_id: B.id, kind: "audio",
      created_at: new Date(Date.now() - 60_000).toISOString(),
    }).select().single();
    if (se) throw new Error(`stale insert: ${se.message}`);
    const { data: fresh, error: fe } = await startCall(C, B.id);
    const { data: after } = await admin.from("calls").select("status").eq("id", stale.id).single();
    check("Appel fantôme (> 45 s) expiré en « manqué » au prochain appel", !fe && fresh?.status === "ringing" && after?.status === "missed", fe?.message ?? { fresh: fresh?.status, after });
    await updateCall(C, fresh.id, "cancel");
  }

  // 5. Blocking ends the call and prevents new ones
  {
    const { data: b1, error } = await startCall(B, A.id);
    check("B appelle A", !error && b1?.status === "ringing", error?.message ?? b1);
    const { error: be } = await A.c.from("blocks").insert({ blocker_id: A.id, blocked_id: B.id });
    check("A bloque B", !be, be?.message);
    const { data: after } = await admin.from("calls").select("status").eq("id", b1.id).single();
    check("Le blocage coupe l'appel en cours", after?.status === "ended", after);
    const { error: again } = await startCall(B, A.id);
    check("Appel impossible après blocage", !!again && /unavailable/.test(again.message), again?.message);
    const { error: rev } = await startCall(A, B.id);
    check("Appel impossible dans l'autre sens non plus", !!rev, "accepted");
  }

  // 6. Push tokens
  {
    const hex = (n: number) => Array.from(crypto.getRandomValues(new Uint8Array(32)), (b) => b.toString(16).padStart(2, "0")).join("") + n.toString(16).padStart(2, "0");
    const t1 = hex(1);
    const { error } = await A.c.rpc("register_push_token", { push_token: t1, token_kind: "apns", env: "sandbox" });
    check("Enregistrement d'un jeton push", !error, error?.message);
    const { data: own } = await A.c.from("push_tokens").select("token");
    check("Chacun voit ses propres jetons", (own ?? []).length === 1, own);
    const { data: other } = await B.c.from("push_tokens").select("token").eq("user_id", A.id);
    check("Les jetons des autres sont invisibles", (other ?? []).length === 0, other);
    const { error: bad } = await A.c.rpc("register_push_token", { push_token: "not-a-token", token_kind: "apns", env: "sandbox" });
    check("Jeton invalide refusé", !!bad, "accepted");
    const { error: direct } = await A.c.from("push_tokens").insert({ token: hex(2), user_id: B.id, kind: "apns", environment: "sandbox" });
    check("Écriture directe de jeton refusée", !!direct, "accepted");
    for (let i = 3; i < 15; i++) await A.c.rpc("register_push_token", { push_token: hex(i), token_kind: "voip", env: "sandbox" });
    const { count } = await admin.from("push_tokens").select("*", { count: "exact", head: true }).eq("user_id", A.id);
    check("Au plus 10 jetons par compte", count === 10, count);
    const { error: de } = await A.c.from("push_tokens").delete().eq("user_id", A.id);
    const { count: left } = await admin.from("push_tokens").select("*", { count: "exact", head: true }).eq("user_id", A.id);
    check("Déconnexion : suppression de ses jetons", !de && left === 0, de?.message ?? left);
  }

  // 7. push edge function
  {
    const r = await fetch(`${URL_}/functions/v1/push`, { method: "POST", headers: { apikey: ANON, "content-type": "application/json" }, body: "{}" });
    check("Fonction push : refus sans session", r.status === 401, r.status);
    const conv = (await admin.from("calls").select("conversation_id").eq("caller_id", A.id).limit(1).single()).data!.conversation_id;
    const { data, error } = await C.c.functions.invoke("push", { body: { conversation_id: conv } });
    check("Fonction push : déployée, inactive tant que la clé APNs manque", !error && data?.configured === false, error?.message ?? data);
  }

  // 8. ICE servers (STUN + TURN) from the Rork toolkit, as fetched by the app for every call
  if (!TOOLKIT_KEY) {
    console.log("SKIP  Serveurs ICE : clé toolkit absente (injectée uniquement dans le build de l'app)");
  } else {
    const r = await fetch(`${TOOLKIT_URL}/v2/webrtc/ice-servers`, { headers: { Authorization: `Bearer ${TOOLKIT_KEY}` } });
    const body = r.ok ? await r.json() : await r.text();
    const urls: string[] = r.ok ? body.iceServers.flatMap((s: any) => (Array.isArray(s.urls) ? s.urls : [s.urls])) : [];
    check("Serveurs ICE disponibles (STUN + TURN avec identifiants)", r.ok && urls.some((u) => u.startsWith("stun:")) && urls.some((u) => u.startsWith("turn")) && body.iceServers.some((s: any) => s.username && s.credential), r.ok ? urls : body);
  }

  await bCh.unsubscribe();
  await aCh.unsubscribe();
} catch (e) {
  check("Exécution du test", false, String(e));
} finally {
  for (const a of created) {
    await a.c.removeAllChannels();
    await admin.auth.admin.deleteUser(a.id);
  }
  const ids = created.map((a) => a.id);
  if (ids.length) {
    const { count } = await admin.from("calls").select("*", { count: "exact", head: true }).or(`caller_id.in.(${ids.join(",")}),callee_id.in.(${ids.join(",")})`);
    check("Nettoyage : appels des comptes de test supprimés avec eux", (count ?? 0) === 0, count);
  }
  for (const r of results) console.log(`${r.ok ? "PASS" : "FAIL"}  ${r.name}${r.detail ? `  → ${r.detail}` : ""}`);
  console.log(`\n${results.filter((r) => r.ok).length}/${results.length} réussis`);
  process.exit(0);
}
