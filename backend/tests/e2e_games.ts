// NovaGames end-to-end backend test against the live Supabase project, with the two demo accounts
// (App Review account + Yuki, who already share a conversation so they may invite each other).
// It calls the same RPCs as the iOS app and checks that the server validates every move.
//
// Keys and Yuki's password are read from files in the CURRENT directory (anon.key, service.key,
// yuki.pw); run it from a scratch folder outside the project. The service key is used only to
// remove the test matches and notifications at the end.
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_games.ts . && bun e2e_games.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(URL_, SERVICE, opts);
const anon = createClient(URL_, ANON, opts);

const results: { name: string; ok: boolean; detail?: string }[] = [];
const check = (name: string, ok: boolean, detail?: unknown) =>
  results.push({ name, ok, detail: ok ? undefined : typeof detail === "string" ? detail : JSON.stringify(detail) });

async function signIn(email: string, password: string) {
  const c = createClient(URL_, ANON, opts);
  const { data, error } = await c.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return { c, id: data.user!.id };
}

const host = await signIn("review.demo@novameet.app", "Nova-0b61ae8b-Review7");
const guest = await signIn("yuki.demo@novameet.app", readFileSync("yuki.pw", "utf8").trim());
const created: string[] = [];
const started = new Date().toISOString();

async function invite(game: string) {
  const { data, error } = await host.c.rpc("create_game_invite", { guest: guest.id, game_kind: game }).single<any>();
  if (error) throw new Error(`invite ${game}: ${error.message}`);
  created.push(data.id);
  return data;
}
const play = (who: { c: SupabaseClient }, id: string, move: object) =>
  who.c.rpc("play_game_move", { target: id, move }).single<any>();

try {
  // --- Tic-tac-toe: invite, accept, turn order, invalid moves, host win.
  const t = await invite("tictactoe");
  check("ttt invite is pending", t.status === "invited", t);
  const again = await invite("tictactoe");
  check("ttt duplicate invite returns the same match", again.id === t.id, again);
  created.pop();
  const acc = await guest.c.rpc("respond_game_invite", { target: t.id, accept: true }).single<any>();
  check("ttt accepted, host starts", acc.data?.status === "active" && acc.data?.turn_id === host.id, acc);
  let r = await play(guest, t.id, { cell: 0 });
  check("ttt guest cannot play out of turn", !!r.error && /not your turn/.test(r.error.message), r);
  await play(host, t.id, { cell: 0 });
  r = await play(guest, t.id, { cell: 0 });
  check("ttt occupied cell refused", !!r.error && /invalid move/.test(r.error.message), r);
  await play(guest, t.id, { cell: 3 });
  await play(host, t.id, { cell: 1 });
  await play(guest, t.id, { cell: 4 });
  r = await play(host, t.id, { cell: 2 });
  check("ttt host wins with top row", r.data?.status === "finished" && r.data?.winner_id === host.id && r.data?.end_reason === "win", r);
  r = await play(guest, t.id, { cell: 8 });
  check("ttt no move after the end", !!r.error && /match is over/.test(r.error.message), r);

  // --- RLS: an anonymous client sees no match.
  const { data: leak } = await anon.from("game_matches").select("id").eq("id", t.id);
  check("anonymous cannot read matches", (leak ?? []).length === 0, leak);

  // --- Connect four: vertical win for the guest.
  const c4 = await invite("connect4");
  await guest.c.rpc("respond_game_invite", { target: c4.id, accept: true });
  for (const [who, col] of [[host, 0], [guest, 3], [host, 0], [guest, 3], [host, 1], [guest, 3], [host, 6]] as const) {
    const m = await play(who, c4.id, { col });
    if (m.error) check(`c4 move col ${col}`, false, m.error.message);
  }
  r = await play(guest, c4.id, { col: 3 });
  check("c4 guest wins with 4 in column 3", r.data?.status === "finished" && r.data?.winner_id === guest.id, r);
  const board: number[] = r.data?.state?.board ?? [];
  check("c4 pieces stacked from the bottom", board[5 * 7 + 3] === 2 && board[2 * 7 + 3] === 2 && board[1 * 7 + 3] === 0, board);

  // --- Rock-paper-scissors: hidden picks, first to 3.
  const rps = await invite("rps");
  await guest.c.rpc("respond_game_invite", { target: rps.id, accept: true });
  await play(host, rps.id, { pick: "rock" });
  const { data: peek } = await guest.c.from("game_rps_picks").select("*");
  check("rps picks are hidden from players", (peek ?? []).length === 0, peek);
  const mid = await guest.c.from("game_matches").select("state").eq("id", rps.id).single<any>();
  check("rps round not revealed before both picks", (mid.data?.state?.history ?? []).length === 0, mid.data);
  r = await play(host, rps.id, { pick: "paper" });
  check("rps cannot pick twice", !!r.error, r);
  r = await play(guest, rps.id, { pick: "scissors" });
  check("rps round 1 revealed, host wins it", r.data?.state?.history?.[0]?.w === "host" && r.data?.state?.host_score === 1, r.data?.state);
  for (let i = 0; i < 2; i++) {
    await play(host, rps.id, { pick: "paper" });
    r = await play(guest, rps.id, { pick: "rock" });
  }
  check("rps host wins 3-0", r.data?.status === "finished" && r.data?.winner_id === host.id, r.data);

  // --- Abandon: leaving an active match gives the win to the other player.
  const ab = await invite("tictactoe");
  await guest.c.rpc("respond_game_invite", { target: ab.id, accept: true });
  const left = await guest.c.rpc("leave_game", { target: ab.id }).single<any>();
  const after = await host.c.from("game_matches").select("status, winner_id, end_reason").eq("id", ab.id).single<any>();
  check("abandon ends the match for the other player", after.data?.status === "finished" && after.data?.winner_id === host.id && after.data?.end_reason === "abandon", { left, after: after.data });

  // --- Decline.
  const dec = await invite("connect4");
  const d = await guest.c.rpc("respond_game_invite", { target: dec.id, accept: false }).single<any>();
  check("guest can decline", d.data?.status === "declined", d);

  // --- Timeout claim is refused before 90 s.
  const to = await invite("tictactoe");
  await guest.c.rpc("respond_game_invite", { target: to.id, accept: true });
  const claim = await guest.c.rpc("claim_game_timeout", { target: to.id });
  const still = await host.c.from("game_matches").select("status").eq("id", to.id).single<any>();
  check("timeout cannot be claimed early", still.data?.status === "active", { claim: claim.error?.message ?? claim.data, still: still.data });
  await host.c.rpc("leave_game", { target: to.id });

  // --- Scores: capped, best kept, leaderboard readable.
  const before = await host.c.from("game_scores").select("best").eq("user_id", host.id).eq("game", "snake").maybeSingle<any>();
  const s1 = await host.c.rpc("submit_game_score", { game_kind: "snake", score: 999999 });
  check("absurd score refused or capped", !!s1.error || Number(s1.data) <= 2000, s1);
  const s2 = await host.c.rpc("submit_game_score", { game_kind: "snake", score: 1 });
  const bestNow = await guest.c.from("game_scores").select("best").eq("user_id", host.id).eq("game", "snake").maybeSingle<any>();
  check("lower score keeps the best, visible to friends", (bestNow.data?.best ?? 0) >= Math.max(before.data?.best ?? 0, 1), { s2, bestNow: bestNow.data });
} catch (e) {
  check("unexpected error", false, String(e));
} finally {
  // Cleanup: test matches and the invite notifications they created.
  if (created.length) await admin.from("game_matches").delete().in("id", created);
  await admin.from("notifications").delete().eq("actor_id", host.id).eq("kind", "invite").gte("created_at", started);
}

for (const r of results) console.log(`${r.ok ? "PASS" : "FAIL"}  ${r.name}${r.detail ? "  — " + r.detail : ""}`);
const failed = results.filter((r) => !r.ok).length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
