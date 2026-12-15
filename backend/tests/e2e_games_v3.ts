// NovaGames v3 end-to-end test against the live Supabase project: Quiz settings, Pendu, Petit Bac and
// Dominos online (2 to 4 players), private hands, rematch with new settings, leaving, 10 games in a row.
// Uses the two demo accounts plus two temporary accounts (rooms-e2e-*) deleted at the end. Only the
// rooms created by this run are deleted (ids kept in `rooms`), never by date.
// Timed phases are fast-forwarded by moving their deadlines into the past with the service key.
//
// Run: cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_games_v3.ts . && \
//      cp <project>/backend/functions/games/{rules,party_rules,words_fr}.ts . && bun e2e_games_v3.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync } from "node:fs";
import { hangmanWord, hasMove, pbNormalize, placeTile, type Tile } from "./party_rules.ts";
import { WORDS } from "./words_fr.ts";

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
async function secrets(id: string) {
  const { data } = await admin.from("game_room_secrets").select("data").eq("room_id", id).single();
  return data!.data;
}

try {
  // ================================================================ Quiz settings
  console.log("Quiz settings");
  let d = await newRoom("quiz", [yuki], { category: "geo", count: 5, difficulty: "hard" });
  check("quiz settings stored as chosen", d.room.settings.category === "geo" && d.room.settings.count === 5 && d.room.settings.difficulty === "hard", d.room.settings);
  d = await must(yuki, { action: "respond", room_id: d.room.id, accept: true });
  let qid = d.room.id;
  check("quiz: 5 questions, Géographie label", d.room.state.total === 5 && d.room.state.question.c === "Géographie", d.room.state);
  const sec = await secrets(qid);
  check("all 5 questions from the chosen category", sec.questions.every((q: any) => q.c === "geo"), sec.questions.map((q: any) => q.c));
  check("hard questions first (filled only if needed)", sec.questions.filter((q: any) => q.d === 3).length === 5 || d.room.state.filled === true, sec.questions.map((q: any) => q.d));
  const { data: peek } = await yuki.c.from("game_room_secrets").select("data").eq("room_id", qid);
  check("players cannot read the quiz answers", (peek ?? []).length === 0, peek);
  const bad = await newRoom("quiz", [yuki], { category: "nope", count: 7, difficulty: "insane" });
  check("invalid settings fall back to defaults", bad.room.settings.category === "mix" && bad.room.settings.count === 10 && bad.room.settings.difficulty === "mix", bad.room.settings);
  await must(host, { action: "leave", room_id: bad.room.id });
  const firstQs = sec.questions.map((q: any) => q.q);
  for (let i = 0; i < 5; i++) {
    const s = await secrets(qid);
    await must(host, { action: "move", room_id: qid, move: { choice: s.questions[i].a[0] } });
    d = await must(yuki, { action: "move", room_id: qid, move: { choice: "x" } });
    if (i === 0) check("both answered: reveal right away", d.room.state.phase === "reveal" && d.room.state.reveal.gained[seatOf(d.players, host)] >= 100, d.room.state);
    d = await fastForward(qid, "reveal.until");
  }
  check("5-question quiz finished, host wins", d.room.status === "finished" && d.room.winner_id === host.id, d.room);
  let r = await call(yuki, { action: "settings", room_id: qid, settings: { count: 15 } });
  check("only the host changes the settings", r.error === "only the host can change the settings", r);
  await must(yuki, { action: "rematch", room_id: qid, accept: true });
  d = await must(host, { action: "settings", room_id: qid, settings: { category: "mix", count: 15, difficulty: "easy" } });
  check("settings changed after the end keep the ready votes", d.room.settings.count === 15 && d.room.state.rematch?.votes?.[String(seatOf(d.players, yuki))] === "yes", d.room);
  d = await must(host, { action: "rematch", room_id: qid, accept: true });
  check("rematch uses the new settings (15 questions)", d.room.status === "active" && d.room.state.total === 15, d.room.state);
  const s2 = await secrets(qid);
  check("no question repeated from the previous game", s2.questions.every((q: any) => !firstQs.includes(q.q)), null);
  check("easy difficulty respected", s2.questions.filter((q: any) => q.d === 1).length >= 15 || d.room.state.filled === true, s2.questions.map((q: any) => q.d));
  r = await call(host, { action: "settings", room_id: qid, settings: { count: 5 } });
  check("settings locked while the game runs", r.error === "game is running", r);
  await must(yuki, { action: "leave", room_id: qid });

  // ================================================================ Pendu, 3 players
  console.log("Pendu (3 players)");
  d = await openRoom("hangman", [yuki, p3], { category: "pays", difficulty: "easy", rounds: 3 });
  const hid = d.room.id;
  let st = d.room.state;
  check("pendu running, 3 rounds, play phase", d.room.status === "active" && st.rounds === 3 && st.phase === "play" && st.category === "Pays", st);
  let hs = await secrets(hid);
  check("same secret word for everyone, from the chosen category", hs.words.length === 3 && hs.words.every((w: any) => w.category === "pays"), hs.words);
  check("public shape hides the letters", !/[A-Z]/.test(st.shape) && st.shape.length === hs.words[0].word.length, st.shape);
  let mine = await myPrivate(yuki, hid);
  check("each player reads only their own private row", mine.length === 1 && mine[0].user_id === yuki.id, mine);
  const { data: peekH } = await yuki.c.from("game_room_secrets").select("data").eq("room_id", hid);
  check("word not readable by players", (peekH ?? []).length === 0, peekH);
  const word0: string = hs.words[0].word;
  const letters0 = [...new Set([...word0].filter((c) => /[A-Z]/.test(c)))];
  const wrong = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("").filter((c) => !word0.includes(c));
  r = await call(host, { action: "move", room_id: hid, move: { type: "guess", letter: "1" } });
  check("invalid letter refused", r.error === "invalid letter", r);
  await must(host, { action: "move", room_id: hid, move: { type: "guess", letter: letters0[0] } });
  r = await call(host, { action: "move", room_id: hid, move: { type: "guess", letter: letters0[0] } });
  check("same letter twice refused", r.error === "letter already played", r);
  for (const l of letters0.slice(1)) d = await must(host, { action: "move", room_id: hid, move: { type: "guess", letter: l } });
  const hSeat = seatOf(d.players, host);
  check("host found the word first: 10 + 12 + 3 points", d.room.state.players[hSeat].solved && d.room.state.scores[hSeat] === 25 && d.room.state.first === hSeat, d.room.state);
  await sleep(200);
  mine = await myPrivate(host, hid);
  check("host's private mask fully revealed", mine[0].data.mask === word0, mine[0]?.data);
  for (const l of wrong.slice(0, 6)) d = await must(yuki, { action: "move", room_id: hid, move: { type: "guess", letter: l } });
  check("6 errors: yuki is out for this round", d.room.state.players[seatOf(d.players, yuki)].done && !d.room.state.players[seatOf(d.players, yuki)].solved, d.room.state);
  r = await call(yuki, { action: "move", room_id: hid, move: { type: "guess", letter: wrong[7] } });
  check("no more guesses after 6 errors", r.error === "round over for you", r);
  check("public state never contains the word before the reveal", !JSON.stringify(d.room.state).includes(word0), null);
  d = await must(p3, { action: "leave", room_id: hid });
  check("a player leaves: the others were done, word revealed", d.room.status === "active" && d.room.state.phase === "reveal" && hangmanWord(d.room.state.reveal.word) === word0, d.room.state);
  d = await fastForward(hid, "reveal.until");
  check("next round starts for the 2 remaining players", d.room.state.round_index === 1 && d.room.state.phase === "play" && Object.keys(d.room.state.players).length === 2, d.room.state);
  mine = await myPrivate(yuki, hid);
  check("private rows reset for the new round", mine[0].data.round === 1 && mine[0].data.guessed.length === 0, mine[0]?.data);
  d = await fastForward(hid, "deadline");
  check("time up: word revealed", d.room.state.phase === "reveal", d.room.state.phase);
  d = await fastForward(hid, "reveal.until");
  hs = await secrets(hid);
  const word2: string = hs.words[2].word;
  for (const l of [...new Set([...word2].filter((c) => /[A-Z]/.test(c)))]) d = await must(yuki, { action: "move", room_id: hid, move: { type: "guess", letter: l } });
  for (const l of "ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("").filter((c) => !word2.includes(c)).slice(0, 6)) d = await must(host, { action: "move", room_id: hid, move: { type: "guess", letter: l } });
  d = await fastForward(hid, "reveal.until");
  // Host 25 (round 1), Yuki 25 (round 3, first to find): equal scores end in a draw.
  check("pendu finished after 3 rounds, equal scores = draw", d.room.status === "finished" && d.room.winner_id === null && d.room.end_reason === "draw", { s: d.room.state.scores, st: d.room.status, r: d.room.end_reason });
  const { error: capErr } = await host.c.rpc("submit_game_score", { p_game: "hangman", p_score: 2001 });
  check("solo leaderboard: impossible Pendu score refused", !!capErr, capErr);

  // ================================================================ Petit Bac, 2 players
  console.log("Petit Bac (2 players)");
  d = await openRoom("petitbac", [yuki], { duration: 60, rounds: 3, categories: ["pays", "animaux", "prenoms", "villes", "metiers"] });
  const pid = d.room.id;
  st = d.room.state;
  check("petit bac: same letter and 5 categories for everyone", st.phase === "write" && /^[A-Z]$/.test(st.letter) && st.categories.length === 5, st);
  const L = st.letter as string;
  const pick = (cat: string, n = 0) => (WORDS[cat] ?? []).filter((w) => pbNormalize(w)[0] === L.toLowerCase())[n] ?? "";
  const hostAns = { pays: pick("pays"), animaux: pick("animaux"), prenoms: pick("prenoms"), villes: "Zzzz", metiers: `${L}ruc inventé` };
  const yukiAns = { pays: pick("pays"), animaux: pick("animaux", 1), prenoms: "", villes: pick("villes"), metiers: "" };
  d = await must(host, { action: "move", room_id: pid, move: { type: "submit", answers: hostAns, stop: true } });
  check("answers stay private while writing", d.room.state.answers === null && d.room.state.submitted.length === 1, d.room.state);
  r = await call(host, { action: "move", room_id: pid, move: { type: "submit", answers: hostAns } });
  check("only one grid per round", r.error === "already sent", r);
  d = await must(yuki, { action: "move", room_id: pid, move: { type: "submit", answers: yukiAns } });
  st = d.room.state;
  const hS = seatOf(d.players, host), yS = seatOf(d.players, yuki);
  check("everyone sent: review with public answers", st.phase === "review" && st.answers[hS].pays === hostAns.pays, st);
  check("statuses: dictionary ok, wrong letter bad, unknown doubt, empty",
    st.status[hS].pays === (hostAns.pays ? "ok" : "empty") && st.status[hS].villes === "bad" && st.status[hS].metiers === "doubt" && st.status[yS].prenoms === "empty", st.status);
  r = await call(host, { action: "move", room_id: pid, move: { type: "vote", seat: hS, cat: "metiers", accept: true } });
  check("no vote on your own answer", r.error === "you cannot vote for yourself", r);
  await must(yuki, { action: "move", room_id: pid, move: { type: "vote", seat: hS, cat: "animaux", accept: false } });
  await must(host, { action: "move", room_id: pid, move: { type: "ready" } });
  d = await must(yuki, { action: "move", room_id: pid, move: { type: "ready" } });
  st = d.room.state;
  const expHost = (hostAns.pays ? 5 : 0) + 0 + (hostAns.prenoms ? 10 : 0) + 0 + 0;
  check("scores: shared 5, contested 0, unique 10, bad 0, doubt rejected", st.phase === "results" && st.round_points[hS] === expHost, { pts: st.points, exp: expHost });
  const expYuki = (yukiAns.pays ? 5 : 0) + (yukiAns.animaux ? 10 : 0) + (yukiAns.villes ? 10 : 0);
  check("other player's points computed the same way", st.round_points[yS] === expYuki, { pts: st.points, exp: expYuki });
  d = await fastForward(pid, "until");
  check("next round: new letter", d.room.state.round_index === 1 && d.room.state.phase === "write" && d.room.state.letter !== L, d.room.state);
  d = await fastForward(pid, "deadline");
  check("time up: review even with empty grids", d.room.state.phase === "review", d.room.state.phase);
  d = await fastForward(pid, "until");
  d = await fastForward(pid, "until");
  d = await fastForward(pid, "deadline");
  d = await fastForward(pid, "until");
  d = await fastForward(pid, "until");
  check("petit bac finished after 3 rounds", d.room.status === "finished", { s: d.room.status, st: d.room.state.phase });

  // ================================================================ Dominos, 4 players
  console.log("Dominos (4 players)");
  d = await openRoom("dominoes", [yuki, p3, p4], { target: 50 });
  const did = d.room.id;
  st = d.room.state;
  check("dominos: 5 tiles each, 8 in the pile", Object.values(st.counts).every((n: any) => n === 5) && st.pile_count === 8, st);
  const priv4 = await myPrivate(p4, did);
  check("each player sees only their own hand", priv4.length === 1 && priv4[0].data.hand.length === 5, priv4);
  check("hands are not in the public state", !("hands" in st) && st.revealed === null, st);
  const notTurn = everyone.find((u) => seatOf(d.players, u) !== d.room.turn_seat)!;
  r = await call(notTurn, { action: "move", room_id: did, move: { type: "pass" } });
  check("moves out of turn refused", r.error === "not your turn", r);
  const turnU = userAt(d.players, d.room.turn_seat);
  r = await call(turnU, { action: "move", room_id: did, move: { type: "play", tile: [9, 9], side: "left" } });
  check("tile not in hand refused", r.error === "tile not in your hand", r);
  r = await call(turnU, { action: "move", room_id: did, move: { type: "draw" } });
  check("drawing while you can play refused", r.error === "you can play", r);

  // Plays the match out with legal moves from each player's own private hand.
  let rounds = 0, moves = 0, chainOk = true, sawDraw = false, sawPass = false;
  for (let step = 0; step < 1500 && d.room.status === "active"; step++) {
    st = d.room.state;
    if (st.phase === "round_end") {
      rounds++;
      if (!st.revealed || !st.round_result) chainOk = false;
      d = await fastForward(did, "until");
      continue;
    }
    for (let k = 1; k < st.chain.length; k++) if (st.chain[k - 1][1] !== st.chain[k][0]) chainOk = false;
    const u = userAt(d.players, d.room.turn_seat);
    const [row] = await myPrivate(u, did);
    const hand: Tile[] = row?.data?.hand ?? [];
    let mv: any = null;
    if (hasMove(hand, st.ends)) {
      for (const t of hand) {
        for (const side of ["left", "right"] as const) if (!mv && placeTile(st.chain, st.ends, t, side)) mv = { type: "play", tile: t, side };
      }
    } else mv = st.pile_count > 0 ? { type: "draw" } : { type: "pass" };
    if (mv.type === "draw") sawDraw = true;
    if (mv.type === "pass") sawPass = true;
    const res = await call(u, { action: "move", room_id: did, move: mv });
    if (res.error === "hand not ready, try again") { await sleep(300); continue; }
    if (res.error) throw new Error(`domino move ${JSON.stringify(mv)}: ${res.error}`);
    d = res.data;
    moves++;
    await sleep(60);
  }
  check("dominos match reaches the 50-point target", d.room.status === "finished" && Math.max(...Object.values(d.room.state.scores) as number[]) >= 50, { s: d.room.state.scores, st: d.room.status });
  check("chain always consistent, hands revealed at each round end", chainOk, null);
  console.log(`     ${rounds + 1} hands, ${moves} moves, draw ${sawDraw}, pass ${sawPass}`);

  // Rematch with 3 players (p4 refuses), then someone leaves during their turn.
  await must(yuki, { action: "rematch", room_id: did, accept: true });
  await must(p3, { action: "rematch", room_id: did, accept: true });
  await must(p4, { action: "rematch", room_id: did, accept: false });
  d = await must(host, { action: "rematch", room_id: did, accept: true });
  await sleep(300);
  check("dominos rematch together with 3 players, fresh hands", d.room.status === "active" && Object.keys(d.room.state.counts).length === 3 && d.room.state.pile_count === 13, d.room.state);
  const [hrow] = await myPrivate(host, did);
  check("new hand is for the new match", hrow?.data?.key === `${d.room.state.nonce}:1`, hrow?.data);
  const quitter = userAt(d.players, d.room.turn_seat);
  d = await must(quitter, { action: "leave", room_id: did });
  check("player leaves on their turn: the game continues with the next one", d.room.status === "active" && d.room.turn_seat !== seatOf(d.players, quitter), d.room);

  // ================================================================ 10 games in a row (rematch, quiz 5 questions)
  console.log("10 games in a row");
  d = await openRoom("quiz", [yuki], { count: 5 });
  const tid = d.room.id;
  let finished = 0;
  for (let g = 0; g < 10; g++) {
    for (let i = 0; i < 5; i++) {
      await must(host, { action: "move", room_id: tid, move: { choice: "a" } });
      await must(yuki, { action: "move", room_id: tid, move: { choice: "b" } });
      d = await fastForward(tid, "reveal.until");
    }
    if (d.room.status === "finished") finished++;
    if (g < 9) {
      await must(yuki, { action: "rematch", room_id: tid, accept: true });
      d = await must(host, { action: "rematch", room_id: tid, accept: true });
    }
  }
  check("10 games back to back in the same room", finished === 10 && d.room.state.round === 10, { finished, round: d.room.state.round });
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
