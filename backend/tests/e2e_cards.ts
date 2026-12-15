// Card games end-to-end test against the live Supabase project: « 8 américain » (crazy_eights) and Nova Color
// (novacolor) online with 2 to 4 players: private hands, server-validated moves, wild colors, +2/+4 effects,
// round ends, target score, rematch in the same room, leaving on your turn.
// Uses the two demo accounts plus two temporary accounts (rooms-e2e-*) deleted at the end. Only the rooms created
// by this run are deleted (ids kept in `rooms`).
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_cards.ts . && \
//      cp <project>/backend/functions/games/{rules,cards}.ts . && bun e2e_cards.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";
import { canPlay, type CardGame, deckFor, isWild } from "./cards.ts";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(URL_, SERVICE, opts);

const results: { name: string; ok: boolean; detail?: string }[] = [];
const check = (name: string, ok: boolean, detail?: unknown) => {
  results.push({ name, ok, detail: ok ? undefined : typeof detail === "string" ? detail : JSON.stringify(detail)?.slice(0, 500) });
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
  if (r.error) throw new Error(`${body.action} ${JSON.stringify(body.move ?? "")} by ${u.name}: ${r.error}`);
  return r.data as { room: any; players: any[] };
}

const host = await signIn("review.demo@novameet.app", "Nova-0b61ae8b-Review7", "demo");
const yuki = await signIn("yuki.demo@novameet.app", readFileSync("yuki.pw", "utf8").trim(), "yuki");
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
const userAt = (players: any[], seat: number) => everyone.find((u) => u.id === players.find((p) => p.seat === seat)?.user_id)!;
const seatOf = (players: any[], u: U) => players.find((p) => p.user_id === u.id)!.seat as number;
const rooms: string[] = [];

async function newRoom(game: string, guests: U[], settings?: unknown) {
  await admin.from("game_rooms").update({ created_at: new Date(Date.now() - 3_600_000).toISOString() })
    .eq("host_id", host.id).in("status", ["finished", "canceled"]);
  const d = await must(host, { action: "create", game, invitees: guests.map((g) => g.id), settings });
  rooms.push(d.room.id);
  return d;
}
async function openRoom(game: string, guests: U[], settings?: unknown) {
  const d = await newRoom(game, guests, settings);
  let last = d;
  for (const g of guests) last = await must(g, { action: "respond", room_id: d.room.id, accept: true });
  await sleep(250); // post-save private rows
  return last;
}
/** Test housekeeping: moves the current phase's deadline into the past, then ticks. */
async function fastForward(id: string, field: string, by: U = host) {
  const { data: room } = await admin.from("game_rooms").select("state, version").eq("id", id).single();
  const st = room!.state;
  const past = new Date(Date.now() - 10_000).toISOString();
  if (field === "reveal.until") st.reveal.until = past; else st[field] = past;
  await admin.from("game_rooms").update({ state: st, version: room!.version + 1 }).eq("id", id).eq("version", room!.version);
  const d = await must(by, { action: "tick", room_id: id });
  await sleep(250);
  return d;
}
async function myPrivate(u: U, id: string) {
  const { data } = await u.c.from("game_room_private").select("user_id, data").eq("room_id", id);
  return data ?? [];
}
/** Every card in play: hands + pile + discard, must equal the full deck. */
async function conserved(game: CardGame, id: string) {
  const { data: privs } = await admin.from("game_room_private").select("data").eq("room_id", id);
  const { data: room } = await admin.from("game_room_secrets").select("data").eq("room_id", id).single();
  const { data: r } = await admin.from("game_rooms").select("state").eq("id", id).single();
  const key = `${r!.state.nonce}:${r!.state.hand_no}`;
  const all = [...(privs ?? []).filter((p) => p.data.key === key).flatMap((p) => p.data.hand), ...room!.data.pile, ...room!.data.discard];
  return all.length === deckFor(game).length && [...all].sort().join() === [...deckFor(game)].sort().join();
}

/** Plays a match out with legal moves taken from each player's own private hand. */
async function playOut(game: CardGame, id: string, d: any, colors: string[]) {
  let rounds = 0, moves = 0, wild = 0, effects = 0, draws = 0, ok = true, conservedOk = true;
  for (let step = 0; step < 3000 && d.room.status === "active"; step++) {
    const st = d.room.state;
    if (st.phase === "round_end") {
      rounds++;
      if (!st.revealed || !st.round_result) ok = false;
      d = await fastForward(id, "until");
      continue;
    }
    if (step % 25 === 0 && !(await conserved(game, id))) conservedOk = false;
    const u = userAt(d.players, d.room.turn_seat);
    const [row] = await myPrivate(u, id);
    const hand: string[] = row?.data?.hand ?? [];
    const playable = hand.filter((c) => canPlay(game, c, st.top, st.color));
    let mv: any;
    if (playable.length) {
      const card = playable.find((c) => !isWild(game, c)) ?? playable[0];
      mv = { type: "play", card };
      if (isWild(game, card)) { mv.color = colors[step % colors.length]; wild++; }
      if (game === "novacolor" && /^(.D|W4|.S|.R)$/.test(card)) effects++;
    } else mv = st.drawn || st.pile_count === 0 ? { type: "pass" } : { type: "draw" };
    if (mv.type === "draw") draws++;
    const res = await call(u, { action: "move", room_id: id, move: mv });
    if (res.error === "hand not ready, try again") { await sleep(300); continue; }
    if (res.error === "pile is empty") { const r2 = await call(u, { action: "move", room_id: id, move: { type: "pass" } }); if (r2.error) throw new Error(r2.error); d = r2.data; continue; }
    if (res.error) throw new Error(`${game} move ${JSON.stringify(mv)} on ${st.top}/${st.color}: ${res.error}`);
    if (mv.type === "play" && mv.color && res.data.room.state.phase === "play" && res.data.room.state.color !== mv.color) ok = false;
    d = res.data;
    moves++;
    await sleep(40);
  }
  return { d, rounds, moves, wild, effects, draws, ok, conservedOk };
}

let d: any, r: any, st: any;
try {
  // ================================================================ 8 américain, 2 players
  console.log("8 américain (2 players)");
  d = await openRoom("crazy_eights", [yuki], { target: 100 });
  const cid = d.room.id;
  st = d.room.state;
  check("crazy eights: 7 cards each, 37 in the pile, a non-8 on the table",
    Object.values(st.counts).every((n: any) => n === 7) && st.pile_count === 37 && !st.top.startsWith("8"), st);
  check("hands are not in the public state", !("hands" in st) && st.revealed === null, st);
  const privY = await myPrivate(yuki, cid);
  check("each player sees only their own hand", privY.length === 1 && privY[0].data.hand.length === 7, privY);
  const notTurn = [host, yuki].find((u) => seatOf(d.players, u) !== d.room.turn_seat)!;
  r = await call(notTurn, { action: "move", room_id: cid, move: { type: "draw" } });
  check("moves out of turn refused", r.error === "not your turn", r);
  const turnU = userAt(d.players, d.room.turn_seat);
  const [trow] = await myPrivate(turnU, cid);
  const missing = deckFor("crazy_eights").find((c) => !trow.data.hand.includes(c))!;
  r = await call(turnU, { action: "move", room_id: cid, move: { type: "play", card: missing } });
  check("card not in hand refused", r.error === "card not in your hand", r);
  r = await call(turnU, { action: "move", room_id: cid, move: { type: "play", card: "ZZ" } });
  check("invalid card refused", r.error === "invalid card", r);
  const bad = (trow.data.hand as string[]).find((c) => !canPlay("crazy_eights", c, st.top, st.color));
  if (bad) {
    r = await call(turnU, { action: "move", room_id: cid, move: { type: "play", card: bad } });
    check("card that does not match refused", r.error === "illegal move", r);
  }
  const eight = (trow.data.hand as string[]).find((c) => c.startsWith("8"));
  if (eight) {
    r = await call(turnU, { action: "move", room_id: cid, move: { type: "play", card: eight } });
    check("an 8 without a chosen suit refused", r.error === "choose a color", r);
  }
  r = await call(turnU, { action: "move", room_id: cid, move: { type: "pass" } });
  check("passing before drawing refused", r.error === "draw first", r);
  check("deck conserved after the deal (52 cards)", await conserved("crazy_eights", cid), null);
  const c8 = await playOut("crazy_eights", cid, d, ["S", "H", "D", "C"]);
  d = c8.d;
  check("crazy eights match reaches the 100-point target", d.room.status === "finished" && Math.max(...Object.values(d.room.state.scores) as number[]) >= 100, { s: d.room.state.scores, st: d.room.status });
  check("chosen suit applied, hands revealed at each round end", c8.ok, null);
  check("no card lost or duplicated during the match", c8.conservedOk, null);
  console.log(`     ${c8.rounds + 1} hands, ${c8.moves} moves, ${c8.wild} eights, ${c8.draws} draws`);
  const winner = d.players.find((p: any) => p.user_id === d.room.winner_id);
  check("winner recorded with their score", !!winner && winner.score >= 100, d.players);

  // Rematch in the same room.
  await must(yuki, { action: "rematch", room_id: cid, accept: true });
  d = await must(host, { action: "rematch", room_id: cid, accept: true });
  await sleep(300);
  check("crazy eights rematch: same room, fresh scores and hands", d.room.status === "active" && d.room.id === cid &&
    Object.keys(d.room.state.scores).length === 0 && d.room.state.hand_no === 1, d.room.state);
  const [hrow] = await myPrivate(host, cid);
  check("new hand is for the new match", hrow?.data?.key === `${d.room.state.nonce}:1`, hrow?.data);

  // ================================================================ Nova Color, 4 players
  console.log("Nova Color (4 players)");
  d = await openRoom("novacolor", [yuki, p3, p4], { target: 100 });
  const nid = d.room.id;
  st = d.room.state;
  check("nova color: 7 cards each, 79 in the pile, a number card on the table",
    Object.values(st.counts).every((n: any) => n === 7) && st.pile_count === 79 && /^[CPMA][0-9]$/.test(st.top), st);
  check("deck conserved after the deal (108 cards)", await conserved("novacolor", nid), null);
  const priv4 = await myPrivate(p4, nid);
  check("each player sees only their own hand (4 players)", priv4.length === 1 && priv4[0].data.hand.length === 7, priv4);

  // Forces a known situation to check the +2 / reverse / skip effects precisely.
  {
    const order: number[] = st.order;
    const t0 = d.room.turn_seat as number;
    const u0 = userAt(d.players, t0);
    const nextSeat = order[(order.indexOf(t0) + 1) % order.length];
    const uNext = userAt(d.players, nextSeat);
    const key = `${st.nonce}:${st.hand_no}`;
    const sec = (await admin.from("game_room_secrets").select("data").eq("room_id", nid).single()).data!.data;
    const [r0] = await myPrivate(u0, nid);
    const color = st.color as string;
    const hand0: string[] = r0.data.hand;
    // Swap a card from the pile into u0's hand so they hold a +2 of the active color (keeps the deck intact).
    const want = color + "D";
    const pi = sec.pile.indexOf(want);
    if (!hand0.includes(want) && pi >= 0) {
      sec.pile[pi] = hand0[0];
      hand0[0] = want;
      await admin.from("game_room_secrets").update({ data: sec }).eq("room_id", nid);
      await admin.from("game_room_private").update({ data: { ...r0.data, key, hand: hand0 } }).eq("room_id", nid).eq("user_id", u0.id);
    }
    const beforeNext = st.counts[nextSeat];
    d = await must(u0, { action: "move", room_id: nid, move: { type: "play", card: want } });
    const after = d.room.state;
    check("+2: the next player draws 2 and is skipped",
      after.counts[nextSeat] === beforeNext + 2 && d.room.turn_seat === order[(order.indexOf(t0) + 2) % order.length] && after.last.victim === nextSeat, { after, t0, nextSeat });
    const [rn] = await myPrivate(uNext, nid);
    check("the victim's private hand really has 2 more cards", rn.data.hand.length === beforeNext + 2, rn.data);
    check("deck conserved after a +2", await conserved("novacolor", nid), null);
  }
  const nc = await playOut("novacolor", nid, d, ["C", "P", "M", "A"]);
  d = nc.d;
  check("nova color match reaches the 100-point target", d.room.status === "finished" && Math.max(...Object.values(d.room.state.scores) as number[]) >= 100, { s: d.room.state.scores, st: d.room.status });
  check("chosen color applied, hands revealed at each round end", nc.ok, null);
  check("no card lost or duplicated during the match", nc.conservedOk, null);
  console.log(`     ${nc.rounds + 1} hands, ${nc.moves} moves, ${nc.wild} wilds, ${nc.effects} action cards, ${nc.draws} draws`);

  // Rematch with 3 players (p4 refuses), then someone leaves during their turn.
  await must(yuki, { action: "rematch", room_id: nid, accept: true });
  await must(p3, { action: "rematch", room_id: nid, accept: true });
  await must(p4, { action: "rematch", room_id: nid, accept: false });
  d = await must(host, { action: "rematch", room_id: nid, accept: true });
  await sleep(300);
  check("nova color rematch with 3 players, 21 cards dealt", d.room.status === "active" && Object.keys(d.room.state.counts).length === 3 && d.room.state.pile_count === 86, d.room.state);
  const quitter = userAt(d.players, d.room.turn_seat);
  d = await must(quitter, { action: "leave", room_id: nid });
  check("player leaves on their turn: the game continues with the next one", d.room.status === "active" && d.room.turn_seat !== seatOf(d.players, quitter), d.room);
  const rest = d.players.filter((p: any) => p.status === "joined").map((p: any) => everyone.find((u) => u.id === p.user_id)!);
  d = await must(rest[0], { action: "leave", room_id: nid });
  check("down to 1 player: the last one wins by forfeit", d.room.status === "finished" && d.room.end_reason === "abandon", d.room);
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
