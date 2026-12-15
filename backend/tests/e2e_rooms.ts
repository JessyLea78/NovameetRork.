// NovaGames rooms (2 to 4 players) end-to-end test against the live Supabase project.
// Uses the two real demo accounts (App Review account + Yuki) and, for 3- and 4-player games,
// two temporary accounts created with the service key and deleted at the end.
// It calls the same `games` edge function as the iOS app and checks server-side validation,
// turn order, hidden data, leaving, timeouts, blocking and 10 games played back to back.
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_rooms.ts . && cp <project>/backend/functions/games/rules.ts . && bun e2e_rooms.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";
import { checkersMoves } from "./rules.ts";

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

// Plays any turn-based game to the end with simple legal moves; returns the final room.
async function playOut(roomId: string, maxSteps = 2500) {
  let { room, players } = await must(host, { action: "ping", room_id: roomId }).then(() => loadAs(host, roomId));
  for (let step = 0; step < maxSteps && room.status === "active"; step++) {
    const who = bySeat(players, room.turn_seat);
    const st = room.state;
    let mv: any;
    if (room.game === "ludo") mv = st.rolled ? { type: "pick", token: st.movable[0] } : { type: "roll" };
    else if (room.game === "snakes_ladders") mv = { type: "roll" };
    else if (room.game === "checkers") {
      const legal = checkersMoves(st.board, st.side);
      mv = { path: legal[Math.floor(Math.random() * legal.length)].path };
    } else if (room.game === "memory") {
      const openIdx = new Set(st.open.map((o: any) => o.i));
      // Remember every symbol seen so pairs get found (like a careful player).
      if (st.mismatch) { seen[st.mismatch.a.i] = st.mismatch.a.s; seen[st.mismatch.b.i] = st.mismatch.b.s; }
      for (const o of st.open) seen[o.i] = o.s;
      const free = [...Array(st.count).keys()].filter((i) => !st.matched[i] && !openIdx.has(i));
      let pick = free[0];
      if (st.open.length === 1) {
        const mate = free.find((i) => seen[i] === st.open[0].s);
        pick = mate ?? free.find((i) => seen[i] === undefined) ?? free[0];
      } else {
        const known = free.find((i) => seen[i] && free.some((j) => j !== i && seen[j] === seen[i]));
        pick = known ?? free.find((i) => seen[i] === undefined) ?? free[0];
      }
      mv = { card: pick };
    }
    const d = await must(who, { action: "move", room_id: roomId, move: mv });
    room = d.room; players = d.players;
    if (step % 100 === 99) console.log(`     ${room.game}: ${step + 1} moves`);
  }
  return { room, players };
}
const seen: Record<number, string> = {};
async function loadAs(u: U, roomId: string) {
  const { data: room } = await u.c.from("game_rooms").select("*").eq("id", roomId).single();
  const { data: players } = await u.c.from("game_room_players").select("*").eq("room_id", roomId);
  return { room, players: players ?? [] };
}

try {
  // ---------------------------------------------------------------- lobby & invitations
  console.log("Lobby");
  let d = await newRoom("ludo", [yuki, p3]);
  check("room created as lobby, host joined, guests invited",
    d.room.status === "lobby" && d.players.length === 3 && d.players.filter((p) => p.status === "invited").length === 2, d);
  const notif = await admin.from("notifications").select("id").eq("user_id", yuki.id).eq("actor_id", host.id).eq("kind", "invite")
    .gte("created_at", new Date(Date.now() - 60_000).toISOString());
  check("invitee gets an in-app notification", (notif.data ?? []).length > 0, notif);
  const { data: leak } = await anon.from("game_rooms").select("id").eq("id", d.room.id);
  check("anonymous cannot read rooms", (leak ?? []).length === 0, leak);
  const { data: outsider } = await p4.c.from("game_rooms").select("id").eq("id", d.room.id);
  check("non-member cannot read the room", (outsider ?? []).length === 0, outsider);
  const { data: sec } = await yuki.c.from("game_room_secrets").select("*");
  check("secrets table unreadable for players", (sec ?? []).length === 0, sec);
  let r = await call(yuki, { action: "start", room_id: d.room.id });
  check("only the host can start", r.error === "only the host can start", r);
  r = await call(host, { action: "start", room_id: d.room.id });
  check("cannot start alone", r.error === "at least 2 players must join", r);
  await must(yuki, { action: "respond", room_id: d.room.id, accept: true });
  d = await must(p3, { action: "respond", room_id: d.room.id, accept: false });
  check("everyone answered: auto-start with 2 players", d.room.status === "active" && d.room.state.order.length === 2, d.room);
  check("2-player Ludo uses opposite colours", JSON.stringify(d.room.state.colors) === "[0,2]", d.room.state);
  await must(host, { action: "leave", room_id: d.room.id });
  d = await loadAs(yuki, d.room.id);
  check("leaving a 2-player game ends it, the other wins", d.room.status === "finished" && d.room.winner_id === yuki.id && d.room.end_reason === "abandon", d.room);

  d = await newRoom("memory", [yuki]);
  await must(host, { action: "leave", room_id: d.room.id });
  r = await call(yuki, { action: "respond", room_id: d.room.id, accept: true });
  check("host cancelling the lobby closes the invitation", !!r.error, r);

  r = await call(host, { action: "create", game: "checkers", invitees: [yuki.id, p3.id] });
  check("checkers refuses more than 2 players", !!r.error, r);
  r = await call(p3, { action: "create", game: "ludo", invitees: [p4.id] });
  check("cannot invite someone who does not follow you / never wrote", !!r.error && /invite not allowed/.test(r.error), r);

  // ---------------------------------------------------------------- Ludo, 4 players
  console.log("Ludo 4 players");
  d = await openRoom("ludo", [yuki, p3, p4]);
  check("4-player Ludo started", d.room.status === "active" && d.room.state.order.length === 4, d.room);
  const notTurn = bySeat(d.players, (d.room.turn_seat + 1) % 4);
  r = await call(notTurn, { action: "move", room_id: d.room.id, move: { type: "roll" } });
  check("Ludo: out-of-turn roll refused", r.error === "not your turn", r);
  r = await call(bySeat(d.players, d.room.turn_seat), { action: "move", room_id: d.room.id, move: { type: "pick", token: 0 } });
  check("Ludo: picking a token before rolling refused", r.error === "illegal move", r);
  // A full 4-player Ludo game takes ~600 server moves; play 160 real moves (all 4 seats take turns,
  // tokens leave home, captures happen), then players leave one by one: the last one wins.
  const seatsSeen = new Set<number>();
  let f = await (async () => {
    let cur = await loadAs(host, d.room.id);
    for (let i = 0; i < 160 && cur.room.status === "active"; i++) {
      seatsSeen.add(cur.room.turn_seat);
      const st = cur.room.state;
      const mv = st.rolled ? { type: "pick", token: st.movable[0] } : { type: "roll" };
      cur = await must(bySeat(cur.players, cur.room.turn_seat), { action: "move", room_id: d.room.id, move: mv });
    }
    return cur;
  })();
  const out = f.room.state.tokens.flat().filter((v: number) => v >= 0).length;
  check("Ludo 4p: 160 moves, every seat played, tokens on the board", seatsSeen.size === 4 && out > 0 && f.room.status === "active", { seats: [...seatsSeen], out });
  for (const u of [p4, p3]) await must(u, { action: "leave", room_id: d.room.id });
  f = await loadAs(host, d.room.id);
  check("Ludo continues with 2 after two players leave", f.room.status === "active" && f.room.state.order.includes(f.room.turn_seat) &&
    [host.id, yuki.id].includes(bySeat(f.players, f.room.turn_seat).id), f.room);
  await must(yuki, { action: "leave", room_id: d.room.id });
  f = await loadAs(host, d.room.id);
  check("Ludo: last player standing wins", f.room.status === "finished" && f.room.winner_id === host.id && f.room.end_reason === "abandon", f.room);

  // ---------------------------------------------------------------- Snakes & Ladders, 4 players, leave + timeout
  console.log("Snakes & Ladders 4 players");
  d = await openRoom("snakes_ladders", [yuki, p3, p4]);
  await must(p4, { action: "leave", room_id: d.room.id });
  d = await loadAs(host, d.room.id);
  check("one player leaves a 4-player game: it continues with 3", d.room.status === "active" &&
    d.players.filter((p: any) => p.status === "joined").length === 3, d);
  // Make the current player look silent for 2 minutes, then another player claims the timeout.
  await admin.from("game_rooms").update({ last_move_at: new Date(Date.now() - 120_000).toISOString() }).eq("id", d.room.id);
  const slow = bySeat(d.players, d.room.turn_seat);
  const claimer = everyone.find((u) => u !== slow && u !== p4)!;
  const before = await loadAs(host, d.room.id);
  r = await call(slow, { action: "timeout", room_id: d.room.id });
  check("the silent player cannot claim against himself", r.error === "it is your turn", r);
  await admin.from("game_rooms").update({ last_move_at: new Date(Date.now() - 120_000).toISOString() }).eq("id", before.room.id);
  const t = await must(claimer, { action: "timeout", room_id: d.room.id });
  check("timeout removes the silent player and passes the turn",
    t.players.find((p) => p.user_id === slow.id)?.status === "left" && t.room.turn_seat !== before.room.turn_seat, t.room);
  f = await playOut(d.room.id);
  check("Snakes & Ladders finished, winner on 100", f.room.status === "finished" &&
    f.room.state.positions[f.room.state.order.indexOf(f.room.winner_seat)] === 100, f.room.state);

  // ---------------------------------------------------------------- Checkers, 2 real accounts
  console.log("Checkers");
  d = await openRoom("checkers", [yuki]);
  r = await call(host, { action: "move", room_id: d.room.id, move: { path: [40, 32] } }); // straight forward: never legal
  check("Checkers: illegal path refused", r.error === "illegal move", r);
  f = await playOut(d.room.id, 600);
  check("Checkers played to the end (win or 50-move draw)", f.room.status === "finished" && ["win", "draw"].includes(f.room.end_reason), f.room.end_reason);

  // ---------------------------------------------------------------- Memory, 3 players
  console.log("Memory 3 players");
  d = await openRoom("memory", [yuki, p3]);
  check("Memory deck is hidden from players", !JSON.stringify(d.room.state).includes("deck") && Object.keys(d.room.state.matched).length === 0, d.room.state);
  for (const k of Object.keys(seen)) delete seen[+k];
  f = await playOut(d.room.id, 400);
  const pairs = Object.values(f.room.state.pairs as Record<string, number>).reduce((a, b) => a + b, 0);
  check("Memory finished with all 8 pairs found", f.room.status === "finished" && pairs === 8, f.room.state.pairs);

  // ---------------------------------------------------------------- Quiz, 4 players
  console.log("Quiz 4 players (about 45 s)");
  d = await openRoom("quiz", [yuki, p3, p4]);
  check("Quiz question has 4 answers, no correct answer exposed", d.room.state.question.answers.length === 4 && d.room.state.reveal === null, d.room.state);
  let room = d.room;
  for (let q = 0; q < 10 && room.status === "active"; q++) {
    const answers = room.state.question.answers;
    for (const [k, u] of everyone.entries()) await must(u, { action: "move", room_id: room.id, move: { choice: answers[k] } });
    room = (await loadAs(host, room.id)).room;
    if (q === 0) {
      check("Quiz: all answered -> reveal with exactly one right answer", room.state.phase === "reveal" && answers.includes(room.state.reveal.correct), room.state);
      const gained = Object.values(room.state.reveal.gained as Record<string, number>).filter((v) => v > 0).length;
      check("Quiz: exactly one of the 4 different answers scored", gained === 1, room.state.reveal);
      r = await call(yuki, { action: "move", room_id: room.id, move: { choice: answers[0] } });
      check("Quiz: no answer during the reveal", !!r.error, r);
    }
    await sleep(3100);
    room = (await must(yuki, { action: "tick", room_id: room.id })).room;
  }
  check("Quiz finished after 10 questions", room.status === "finished", { status: room.status, index: room.state.index });

  // ---------------------------------------------------------------- 2048 race & Snake arena
  console.log("2048 & Snake races");
  d = await openRoom("2048", [yuki, p3]);
  await must(host, { action: "move", room_id: d.room.id, move: { score: 1200 } });
  r = await call(yuki, { action: "move", room_id: d.room.id, move: { score: 9_999_999 } });
  check("2048: impossible score refused", r.error === "invalid score", r);
  await must(yuki, { action: "move", room_id: d.room.id, move: { score: 2400, done: true } });
  await must(p3, { action: "move", room_id: d.room.id, move: { score: 300, done: true } });
  d = await must(host, { action: "move", room_id: d.room.id, move: { score: 1500, done: true } });
  check("2048 race: highest score wins when everyone is done", d.room.status === "finished" && d.room.winner_id === yuki.id, d.room);

  d = await openRoom("snake", [yuki, p3, p4]);
  r = await call(yuki, { action: "move", room_id: d.room.id, move: { score: 5000 } });
  check("Snake race: impossible score refused", r.error === "invalid score", r);
  await must(yuki, { action: "move", room_id: d.room.id, move: { score: 9, done: true } });
  await must(p3, { action: "move", room_id: d.room.id, move: { score: 2, done: true } });
  await must(p4, { action: "move", room_id: d.room.id, move: { score: 1, done: true } });
  d = await must(host, { action: "move", room_id: d.room.id, move: { score: 4, done: true } });
  check("Snake race: best score wins when everyone is done", d.room.status === "finished" && d.room.winner_id === yuki.id, d.room);

  // ---------------------------------------------------------------- blocking
  console.log("Blocking");
  d = await openRoom("snakes_ladders", [yuki, p3, p4]);
  await admin.from("blocks").insert({ blocker_id: p3.id, blocked_id: p4.id });
  d = await loadAs(host, d.room.id);
  check("block: blocked player leaves, game continues with 3", d.room.status === "active" &&
    d.players.find((p: any) => p.user_id === p4.id)?.status === "left", d.players);
  await admin.from("blocks").delete().eq("blocker_id", p3.id).eq("blocked_id", p4.id);
  await must(host, { action: "leave", room_id: d.room.id });

  // ---------------------------------------------------------------- 10 games in a row (rematches)
  console.log("10 games back to back with the 2 real accounts");
  const games = ["snakes_ladders", "memory", "checkers", "checkers", "snakes_ladders", "memory", "snakes_ladders", "checkers", "memory", "snakes_ladders"];
  let finished = 0;
  for (const g of games) {
    for (const k of Object.keys(seen)) delete seen[+k];
    const room = await openRoom(g, [yuki]);
    const end = await playOut(room.room.id, 3000);
    if (end.room.status === "finished") finished++;
    else console.log("   not finished:", g, end.room.status);
  }
  check("10 games in a row all reach a result", finished === 10, finished);
} catch (e) {
  check("no unexpected error", false, String(e));
} finally {
  if (rooms.length) {
    await admin.from("game_rooms").delete().in("id", rooms);
  }
  await admin.from("notifications").delete().eq("actor_id", host.id).eq("kind", "invite")
    .gte("created_at", new Date(Date.now() - 30 * 60_000).toISOString()).like("body", "%partie de%");
  for (const u of temps) await admin.auth.admin.deleteUser(u.id);
}

const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
for (const f of failed) console.log("FAIL:", f.name, f.detail ?? "");
process.exit(failed.length ? 1 : 0);
