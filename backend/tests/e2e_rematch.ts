// NovaGames "Rejouer ensemble": rematch in the SAME room, end-to-end against the live Supabase project.
// Two real demo accounts (App Review + Yuki) plus two temporary accounts deleted at the end.
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_rematch.ts . && bun e2e_rematch.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(URL_, SERVICE, opts);
const anon = createClient(URL_, ANON, opts);

const results: { name: string; ok: boolean; detail?: string }[] = [];
const check = (name: string, ok: boolean, detail?: unknown) => {
  results.push({ name, ok, detail: ok ? undefined : typeof detail === "string" ? detail : JSON.stringify(detail)?.slice(0, 400) });
  console.log(ok ? "  ok  " : "  FAIL", name);
};
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

type U = { c: SupabaseClient; id: string; name: string };
async function signIn(email: string, password: string, name: string): Promise<U> {
  const c = createClient(URL_, ANON, opts);
  const { data, error } = await c.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return { c, id: data.user!.id, name };
}

async function call(u: U, body: Record<string, unknown>): Promise<{ data?: any; error?: string }> {
  const { data, error } = await u.c.functions.invoke("games", { body });
  if (error) {
    let msg = error.message;
    try { msg = (await (error as any).context.json()).error ?? msg; } catch { /* keep */ }
    return { error: msg };
  }
  return { data };
}
async function must(u: U, body: Record<string, unknown>) {
  const r = await call(u, body);
  if (r.error) throw new Error(`${body.action} by ${u.name}: ${r.error}`);
  return r.data as { room: any; players: any[] };
}

const host = await signIn("review.demo@novameet.app", "Nova-0b61ae8b-Review7", "demo");
const yuki = await signIn("yuki.demo@novameet.app", readFileSync("yuki.pw", "utf8").trim(), "yuki");

// Temporary 3rd and 4th players who follow the host (so the host may invite them).
const temps: U[] = [];
for (const n of [3, 4]) {
  const email = `rooms-e2e-${n}-${Date.now()}@novameet.app`;
  const password = `Tmp-${crypto.randomUUID()}`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { first_name: `Test${n}` } });
  if (error) throw error;
  await sleep(500);
  const { data: prof } = await admin.from("profiles").select("id").eq("id", data.user.id).maybeSingle();
  if (!prof) await admin.from("profiles").insert({ id: data.user.id, username: `rooms_e2e_${n}_${Date.now() % 100000}`, display_name: `Test ${n}` });
  await admin.from("follows").insert({ follower_id: data.user.id, following_id: host.id });
  temps.push(await signIn(email, password, `p${n}`));
}
const [p3, p4] = temps;
const everyone = [host, yuki, p3, p4];
const bySeat = (players: any[], seat: number) => everyone.find((u) => u.id === players.find((p) => p.seat === seat)?.user_id)!;
const rooms: string[] = [];

async function newRoom(game: string, guests: U[]) {
  // The server allows 20 new rooms per host per 10 minutes; this test creates more than that,
  // so rooms that are already over are moved out of the window (test housekeeping only).
  await admin.from("game_rooms").update({ created_at: new Date(Date.now() - 3_600_000).toISOString() })
    .eq("host_id", host.id).in("status", ["finished", "canceled"]);
  const d = await must(host, { action: "create", game, invitees: guests.map((g) => g.id) });
  rooms.push(d.room.id);
  return d;
}
async function openRoom(game: string, guests: U[]) {
  const d = await newRoom(game, guests);
  let last = d;
  for (const g of guests) last = await must(g, { action: "respond", room_id: d.room.id, accept: true });
  return last;
}


const loadAs = async (u: U, id: string) => {
  const [{ data: room }, { data: players }] = await Promise.all([
    u.c.from("game_rooms").select("*").eq("id", id).single(),
    u.c.from("game_room_players").select("*").eq("room_id", id).order("seat"),
  ]);
  return { room, players: players ?? [] } as { room: any; players: any[] };
};
const status = (d: any, u: U) => d.players.find((p: any) => p.user_id === u.id)?.status;

async function finishRace(id: string, us: U[]) {
  let d: any;
  for (const [i, u] of us.entries()) d = await must(u, { action: "move", room_id: id, move: { score: 10 + i, done: true } });
  return d as { room: any; players: any[] };
}
async function rollOut(id: string) {
  let d = await loadAs(host, id);
  for (let i = 0; i < 3000 && d.room.status === "active"; i++) {
    d = await must(bySeat(d.players, d.room.turn_seat), { action: "move", room_id: id, move: { type: "roll" } });
  }
  return d;
}

try {
  // ------------------------------------------------ everyone says yes -> same room restarts
  console.log("Rematch accepted by both (2048, 2 real accounts)");
  let d = await openRoom("2048", [yuki]);
  const id = d.room.id;
  d = await finishRace(id, [host, yuki]);
  check("round 1 finished", d.room.status === "finished" && d.room.winner_id === yuki.id, d.room);
  d = await must(host, { action: "rematch", room_id: id, accept: true });
  check("first yes: still finished, vote recorded", d.room.status === "finished" && d.room.state.rematch?.votes?.["0"] === "yes" && !!d.room.state.rematch.opened_at, d.room.state.rematch);
  let r = await call(host, { action: "rematch_start", room_id: id });
  check("rematch_start refused with only 1 ready", r.error === "at least 2 players must be ready", r);
  d = await must(yuki, { action: "rematch", room_id: id, accept: true });
  check("all yes: SAME room is active again", d.room.id === id && d.room.status === "active", d.room);
  check("fresh round: no winner, no end reason, round 2", d.room.winner_id === null && d.room.winner_seat === null && d.room.end_reason === null && d.room.state.round === 2, d.room);
  check("scores reset", Object.keys(d.room.state.scores).length === 0 && Object.keys(d.room.state.done).length === 0 && d.players.every((p: any) => p.score === 0), d);
  check("rematch votes cleared", d.room.state.rematch === undefined, d.room.state);
  r = await call(yuki, { action: "rematch", room_id: id, accept: true });
  check("late yes on a restarted room is harmless", !r.error && r.data.room.status === "active", r);

  d = await finishRace(id, [yuki, host]);
  check("round 2 finished in the same room", d.room.status === "finished" && d.room.winner_id === host.id, d.room);
  await must(yuki, { action: "rematch", room_id: id, accept: true });
  d = await must(host, { action: "rematch", room_id: id, accept: true });
  check("second rematch: round 3 in the same room", d.room.id === id && d.room.status === "active" && d.room.state.round === 3, d.room);
  await must(host, { action: "leave", room_id: id });

  // ------------------------------------------------ refusal with 3 players -> 2 continue
  console.log("One refuses among 3 (Snake race)");
  d = await openRoom("snake", [yuki, p3]);
  const id2 = d.room.id;
  await finishRace(id2, [host, yuki, p3]);
  d = await must(p3, { action: "rematch", room_id: id2, accept: false });
  check("refusal: player is out", status(d, p3) === "left" && d.room.status === "finished" && !d.room.state.rematch.closed, d);
  await must(host, { action: "rematch", room_id: id2, accept: true });
  d = await must(yuki, { action: "rematch", room_id: id2, accept: true });
  check("the 2 others restart without them", d.room.status === "active" && JSON.stringify(d.room.state.order) === JSON.stringify([0, 1]), d.room.state);
  r = await call(p3, { action: "rematch", room_id: id2, accept: true });
  check("player who refused cannot come back mid-game", !!r.error, r);
  await must(host, { action: "leave", room_id: id2 });

  // ------------------------------------------------ refusal with 2 players -> closed
  console.log("One refuses among 2");
  d = await openRoom("2048", [yuki]);
  const id3 = d.room.id;
  await finishRace(id3, [host, yuki]);
  await must(host, { action: "rematch", room_id: id3, accept: true });
  d = await must(yuki, { action: "rematch", room_id: id3, accept: false });
  check("rematch closed when fewer than 2 can play", d.room.status === "finished" && d.room.state.rematch.closed === true, d.room.state.rematch);
  r = await call(host, { action: "rematch", room_id: id3, accept: true });
  check("yes after closing is refused", r.error === "rematch closed", r);

  // ------------------------------------------------ silent player -> start without them after 30 s
  console.log("Silent player (rematch_start)");
  d = await openRoom("2048", [yuki, p3]);
  const id4 = d.room.id;
  await finishRace(id4, [host, yuki, p3]);
  await must(host, { action: "rematch", room_id: id4, accept: true });
  d = await must(yuki, { action: "rematch", room_id: id4, accept: true });
  check("2 ready, 1 silent: still waiting", d.room.status === "finished", d.room);
  r = await call(host, { action: "rematch_start", room_id: id4 });
  check("rematch_start before 30 s refused", r.error === "too early", r);
  r = await call(p3, { action: "rematch_start", room_id: id4 });
  check("rematch_start refused to a player who did not say yes", r.error === "say yes first", r);
  // Test housekeeping: move the vote opening 40 s into the past instead of waiting.
  const st = { ...d.room.state, rematch: { ...d.room.state.rematch, opened_at: new Date(Date.now() - 40_000).toISOString() } };
  await admin.from("game_rooms").update({ state: st, version: d.room.version + 1 }).eq("id", id4);
  d = await must(yuki, { action: "rematch_start", room_id: id4 });
  check("after 30 s the ready players start", d.room.status === "active" && d.room.state.order.length === 2 && status(d, p3) === "left", d);
  await must(host, { action: "leave", room_id: id4 });

  // ------------------------------------------------ someone leaves the end screen -> others start
  console.log("Leaving after the end");
  d = await openRoom("snake", [yuki, p3]);
  const id5 = d.room.id;
  await finishRace(id5, [host, yuki, p3]);
  await must(host, { action: "rematch", room_id: id5, accept: true });
  await must(yuki, { action: "rematch", room_id: id5, accept: true });
  d = await must(p3, { action: "leave", room_id: id5 });
  check("last undecided player leaves: the 2 ready ones restart", d.room.status === "active" && status(d, p3) === "left", d);
  await must(host, { action: "leave", room_id: id5 });

  // ------------------------------------------------ turn-based game and quiz
  console.log("Turn-based rematch (Snakes & Ladders) and Quiz");
  d = await openRoom("snakes_ladders", [yuki]);
  const id6 = d.room.id;
  d = await rollOut(id6);
  check("snakes & ladders round 1 finished", d.room.status === "finished", d.room.status);
  await must(yuki, { action: "rematch", room_id: id6, accept: true });
  d = await must(host, { action: "rematch", room_id: id6, accept: true });
  check("board reset: everyone back to 0, first player's turn", d.room.status === "active" && d.room.state.positions.every((x: number) => x === 0) && d.room.turn_seat === d.room.state.order[0], d.room.state);
  d = await rollOut(id6);
  check("round 2 also reaches a result", d.room.status === "finished", d.room.status);

  d = await openRoom("quiz", [yuki]);
  const id7 = d.room.id;
  const q1 = d.room.state.question.q;
  d = await must(host, { action: "leave", room_id: id7 });
  check("quiz ended by abandon", d.room.status === "finished" && d.room.end_reason === "abandon", d.room);
  r = await call(host, { action: "rematch", room_id: id7, accept: true });
  check("player who abandoned cannot ask a rematch", r.error === "you left this game", r);
  r = await call(yuki, { action: "rematch", room_id: id7, accept: true });
  check("alone after abandon: rematch closed", !!r.error || r.data.room.state.rematch?.closed === true, r);
  void q1;

  // ------------------------------------------------ outsiders
  r = await call(p4, { action: "rematch", room_id: id6, accept: true });
  check("outsider cannot vote", r.error === "not a player", r);
  r = await call(host, { action: "rematch", room_id: id, accept: true });
  check("rematch on a running room refused for someone who left", !!r.error, r);
} catch (e) {
  check("no unexpected error", false, String(e));
} finally {
  if (rooms.length) await admin.from("game_rooms").delete().in("id", rooms);
  await admin.from("notifications").delete().eq("actor_id", host.id).eq("kind", "invite")
    .gte("created_at", new Date(Date.now() - 30 * 60_000).toISOString()).like("body", "%partie de%");
  for (const u of temps) await admin.auth.admin.deleteUser(u.id);
}

const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
for (const f of failed) console.log("FAIL:", f.name, f.detail ?? "");
process.exit(failed.length ? 1 : 0);
