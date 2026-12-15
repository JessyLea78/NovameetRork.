// NovaGames online rooms (2 to 4 players): Ludo, Snakes & Ladders, Checkers, Memory, Quiz battle,
// Snake arena, 2048 race, Pendu, Petit Bac, Dominos, 8 américain and Nova Color. Every state change is validated here with the service role; clients
// only read the rooms they belong to (RLS) and listen to `game_rooms` through Realtime.
//
// POST { action, ... } with the user's bearer token:
//   create   { game, invitees: uuid[] (1…3), settings? } -> new lobby, invitations + notifications
//   settings { room_id, settings }                      -> host changes the settings (lobby, or after the end
//                                                          before the rematch)
//   respond  { room_id, accept }                        -> join or decline (auto-start when everyone answered)
//   start    { room_id }                                -> host starts with ≥ 2 joined players
//   move     { room_id, move }                          -> game move (see per-game handlers)
//   tick     { room_id }                                -> advances timed phases (quiz, 2048, arena)
//   timeout  { room_id }                                -> current player silent for 60 s is removed
//   leave    { room_id }                                -> leave / cancel (host in lobby cancels; after the end,
//                                                          leaves the rematch vote)
//   rematch  { room_id, accept }                        -> after the end: ready (true) or no thanks (false). When every
//                                                          remaining player is ready (≥ 2), the SAME room restarts
//                                                          with fresh scores; someone who refuses or leaves is dropped
//   rematch_start { room_id }                           -> a ready player starts with the other ready ones (≥ 2) once
//                                                          the others stayed silent for 30 s
//   ping     { room_id }                                -> presence (last_seen)
import { AuthError, corsHeaders, createAdminClient, requireAuth } from "../_shared/auth.ts";
import {
  checkersApply, checkersInitial, checkersMoves, LADDERS, ludoCaptures, ludoColors, ludoMovable, ludoTarget,
  MEMORY_SYMBOLS, rollDie, shuffle, SNAKES,
} from "./rules.ts";
import { QUIZ_BANK, QUIZ_CATEGORIES } from "./quiz_bank.ts";
import {
  dealDominoes, dominoOpener, dominoRoundResult, HANGMAN_CATEGORIES, HANGMAN_MAX_ERRORS, hangmanMask, hangmanPoints,
  hangmanShape, hangmanSolved, hasMove, PB_CATEGORIES, PB_DEFAULT, PB_LETTERS, pbScore, pbStatus, pickHangmanWords,
  placeTile, sameTile, type PbStatus, type Tile,
} from "./party_rules.ts";
import {
  canPlay, cardRoundResult, colorOf, type CardGame, dealCards, hasPlayable, isWild, rankOf, refill, validCard, validColor,
} from "./cards.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const GAMES = ["ludo", "snakes_ladders", "checkers", "memory", "quiz", "snake", "2048", "hangman", "petitbac", "dominoes", "crazy_eights", "novacolor"] as const;
type Game = typeof GAMES[number];
const LABEL: Record<Game, string> = {
  ludo: "Ludo", snakes_ladders: "Serpents & Échelles", checkers: "Dames", memory: "Memory",
  quiz: "Quiz", snake: "Snake arena", "2048": "2048", hangman: "Pendu", petitbac: "Petit Bac", dominoes: "Dominos",
  crazy_eights: "8 américain", novacolor: "Nova Color",
};
const MAX_PLAYERS: Record<Game, number> = {
  ludo: 4, snakes_ladders: 4, checkers: 2, memory: 4, quiz: 4, snake: 4, "2048": 4, hangman: 4, petitbac: 4, dominoes: 4,
  crazy_eights: 4, novacolor: 4,
};
const TURN_BASED: Game[] = ["ludo", "snakes_ladders", "checkers", "memory", "dominoes", "crazy_eights", "novacolor"];
const CARD_GAMES: Game[] = ["crazy_eights", "novacolor"];
const HANGMAN_ROUND_MS = 90_000, HANGMAN_REVEAL_MS = 4_000;
const PB_GRACE_MS = 3_000, PB_STOP_MS = 10_000, PB_REVIEW_MS = 30_000, PB_RESULTS_MS = 6_000;
const DOMINO_ROUND_END_MS = 5_000;
const CARD_ROUND_END_MS = 6_000;
const TURN_TIMEOUT_MS = 60_000;
const LOBBY_TTL_MS = 10 * 60_000;
const QUIZ_COUNT = 10, QUIZ_SECONDS = 15, QUIZ_REVEAL_MS = 3_000;
const RACE_MS = 3 * 60_000;
const SNAKE_RACE_MS = 2 * 60_000;
const REMATCH_WAIT_MS = 30_000;
const REMATCH_TTL_MS = 10 * 60_000;

type Room = {
  id: string; game: Game; host_id: string; status: string; max_players: number;
  // deno-lint-ignore no-explicit-any
  state: any; turn_seat: number | null; version: number; winner_seat: number | null; winner_id: string | null;
  end_reason: string | null; created_at: string; started_at: string | null; last_move_at: string;
  // deno-lint-ignore no-explicit-any
  settings: any;
};
/** Writes done only after the room row was saved, so a retried move never sees half-written data. */
type Post = { secrets?: unknown; privates?: { user_id: string; data: unknown }[] };
type Player = {
  room_id: string; user_id: string; seat: number; status: string; score: number; last_seen: string; joined_at?: string | null;
};

class GameError extends Error {
  constructor(message: string, public status = 400) { super(message); }
}
class Conflict extends Error {}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
}

const admin = createAdminClient();

async function load(roomId: string) {
  const [{ data: room, error }, { data: players, error: e2 }] = await Promise.all([
    admin.from("game_rooms").select("*").eq("id", roomId).maybeSingle<Room>(),
    admin.from("game_room_players").select("*").eq("room_id", roomId).order("seat"),
  ]);
  if (error) throw error;
  if (!room) throw new GameError("room not found", 404);
  if (e2) throw e2;
  return { room, players: (players ?? []) as Player[] };
}

/** Writes the room only if nobody changed it meanwhile (optimistic lock on `version`). */
async function save(room: Room, patch: Partial<Room>) {
  const { data, error } = await admin.from("game_rooms")
    .update({ ...patch, version: room.version + 1 })
    .eq("id", room.id).eq("version", room.version).select("*");
  if (error) throw error;
  if (!data || data.length === 0) throw new Conflict();
  return data[0] as Room;
}

async function setPlayer(roomId: string, userId: string, patch: Partial<Player>) {
  const { error } = await admin.from("game_room_players").update(patch).eq("room_id", roomId).eq("user_id", userId);
  if (error) throw error;
}

async function runPost(roomId: string, post?: Post) {
  if (!post) return;
  if (post.secrets !== undefined) {
    const { error } = await admin.from("game_room_secrets").upsert({ room_id: roomId, data: post.secrets });
    if (error) throw error;
  }
  if (post.privates?.length) {
    const rows = post.privates.map((p) => ({ room_id: roomId, user_id: p.user_id, data: p.data, updated_at: nowIso() }));
    const { error } = await admin.from("game_room_private").upsert(rows);
    if (error) throw error;
  }
}

/** Private rows carry `key` = match nonce + round so a row left from an earlier match or round is never used. */
const privKey = (nonce: string, round: number) => `${nonce}:${round}`;
const newNonce = () => crypto.randomUUID().slice(0, 8);

// deno-lint-ignore no-explicit-any
async function readSecrets(roomId: string): Promise<any> {
  const { data } = await admin.from("game_room_secrets").select("data").eq("room_id", roomId).maybeSingle();
  return data?.data ?? null;
}

// deno-lint-ignore no-explicit-any
async function readPrivates(roomId: string): Promise<Record<string, any>> {
  const { data, error } = await admin.from("game_room_private").select("user_id, data").eq("room_id", roomId);
  if (error) throw error;
  // deno-lint-ignore no-explicit-any
  const out: Record<string, any> = {};
  for (const r of data ?? []) out[r.user_id as string] = r.data;
  return out;
}

// ------------------------------------------------------------------ settings
const pickOne = <T>(v: unknown, allowed: readonly T[], def: T): T => (allowed.includes(v as T) ? (v as T) : def);

// deno-lint-ignore no-explicit-any
function normSettings(game: Game, raw: any): Record<string, unknown> {
  const s = raw && typeof raw === "object" ? raw : {};
  switch (game) {
    case "quiz":
      return {
        category: pickOne(s.category, ["mix", ...Object.keys(QUIZ_CATEGORIES)], "mix"),
        count: pickOne(Number(s.count), [5, 10, 15, 20, 30], QUIZ_COUNT),
        difficulty: pickOne(s.difficulty, ["easy", "medium", "hard", "mix"], "mix"),
      };
    case "hangman":
      return {
        category: pickOne(s.category, ["mix", ...Object.keys(HANGMAN_CATEGORIES)], "mix"),
        difficulty: pickOne(s.difficulty, ["easy", "medium", "hard"], "medium"),
        rounds: pickOne(Number(s.rounds), [3, 5], 3),
      };
    case "petitbac": {
      const cats = Array.isArray(s.categories)
        ? [...new Set<string>(s.categories.map(String))].filter((c) => c in PB_CATEGORIES)
        : [];
      return {
        duration: pickOne(Number(s.duration), [60, 90, 120], 90),
        rounds: pickOne(Number(s.rounds), [3, 5], 3),
        categories: cats.length >= 4 && cats.length <= 8 ? cats : PB_DEFAULT,
      };
    }
    case "dominoes":
      return { target: pickOne(Number(s.target), [50, 100], 50) };
    case "crazy_eights":
      return { target: pickOne(Number(s.target), [100, 200], 100) };
    case "novacolor":
      return { target: pickOne(Number(s.target), [100, 200, 300], 200) };
    default:
      return {};
  }
}

async function withRetry<T>(fn: () => Promise<T>): Promise<T> {
  for (let i = 0; ; i++) {
    try { return await fn(); } catch (e) {
      if (e instanceof Conflict && i < 5) { await new Promise((r) => setTimeout(r, 40 + Math.random() * 80)); continue; }
      if (e instanceof Conflict) throw new GameError("the game changed, try again", 409);
      throw e;
    }
  }
}

const nowIso = () => new Date().toISOString();
const joined = (players: Player[]) => players.filter((p) => p.status === "joined");

// ------------------------------------------------------------------ turn helpers
/** Next index in state.order whose player is still in the game. */
function nextTurn(state: { order: number[]; turn: number }, players: Player[], fromIdx: number): number {
  const active = new Set(joined(players).map((p) => p.seat));
  for (let k = 1; k <= state.order.length; k++) {
    const idx = (fromIdx + k) % state.order.length;
    if (active.has(state.order[idx])) return idx;
  }
  return fromIdx;
}

function playerAt(players: Player[], seat: number) { return players.find((p) => p.seat === seat); }

function finishPatch(room: Room, players: Player[], winnerSeat: number | null, reason: string): Partial<Room> {
  return {
    status: "finished", turn_seat: null, winner_seat: winnerSeat,
    winner_id: winnerSeat === null ? null : playerAt(players, winnerSeat)?.user_id ?? null,
    end_reason: reason, last_move_at: nowIso(),
  };
}

/** Highest score wins; a tie for first place is a draw. */
function bestSeat(scores: Record<string, number>, seats: number[]): number | null {
  let best = -Infinity, who: number | null = null, tie = false;
  for (const s of seats) {
    const v = scores[s] ?? 0;
    if (v > best) { best = v; who = s; tie = false; } else if (v === best) tie = true;
  }
  return tie ? null : who;
}

// ------------------------------------------------------------------ initial states
// deno-lint-ignore no-explicit-any
async function initialState(room: Room, players: Player[]): Promise<{ state: any; turn: number | null; post?: Post }> {
  const order = joined(players).map((p) => p.seat).sort((a, b) => a - b);
  const now = Date.now();
  const settings = normSettings(room.game, room.settings);
  switch (room.game) {
    case "ludo": {
      const colors = ludoColors(order.length);
      return { state: { order, turn: 0, colors, tokens: [[-1, -1, -1, -1], [-1, -1, -1, -1], [-1, -1, -1, -1], [-1, -1, -1, -1]], die: null, rolled: false, movable: [], last: null, msg: "" }, turn: order[0] };
    }
    case "snakes_ladders":
      return { state: { order, turn: 0, positions: order.map(() => 0), die: null, last: null }, turn: order[0] };
    case "checkers":
      return { state: { order, turn: 0, board: checkersInitial(), side: 1, quiet: 0, last: [] }, turn: order[0] };
    case "memory": {
      const symbols = shuffle(MEMORY_SYMBOLS).slice(0, 8);
      const deck = shuffle([...symbols, ...symbols]);
      await admin.from("game_room_secrets").upsert({ room_id: room.id, data: { deck } });
      return { state: { order, turn: 0, count: deck.length, matched: {}, open: [], mismatch: null, pairs: {} }, turn: order[0] };
    }
    case "quiz": {
      const { qs, filled, used } = pickQuiz(settings, (await readSecrets(room.id))?.used ?? []);
      await admin.from("game_room_secrets").upsert({ room_id: room.id, data: { questions: qs, answers: {}, used } });
      return { state: { order, ...quizQuestion(qs, 0, now), scores: {}, total: qs.length, filled, settings }, turn: null };
    }
    case "hangman": {
      const prev = await readSecrets(room.id);
      const usedWords: string[] = Array.isArray(prev?.used) ? prev.used : [];
      const words = pickHangmanWords(String(settings.category), String(settings.difficulty), Number(settings.rounds), usedWords);
      const used = [...usedWords, ...words.map((w) => w.word)].slice(-400);
      const nonce = newNonce();
      const state = { order, nonce, rounds: words.length, scores: {}, settings, ...hangmanRound(words, 0, order, now) };
      return {
        state, turn: null,
        post: { secrets: { words, used }, privates: hangmanPrivates(players, nonce, 0, words[0].word) },
      };
    }
    case "petitbac": {
      const rounds = Number(settings.rounds);
      const letters = shuffle(PB_LETTERS).slice(0, rounds);
      const cats = settings.categories as string[];
      const state = {
        order, rounds, scores: {}, settings, nonce: newNonce(), categories: cats, labels: cats.map((c) => PB_CATEGORIES[c]),
        ...pbRound(letters, 0, Number(settings.duration), now),
      };
      return { state, turn: null, post: { secrets: { letters } } };
    }
    case "dominoes": {
      const deal = dominoDeal(players, order, null, newNonce(), 1);
      return {
        state: { ...deal.state, scores: {}, target: settings.target, settings },
        turn: deal.turn, post: deal.post,
      };
    }
    case "crazy_eights":
    case "novacolor": {
      const deal = cardDeal(room.game, players, order, newNonce(), 1);
      return {
        state: { ...deal.state, scores: {}, target: settings.target, settings },
        turn: deal.turn, post: deal.post,
      };
    }
    case "2048":
      return { state: { order, ends_at: new Date(now + RACE_MS).toISOString(), scores: {}, done: {} }, turn: null };
    case "snake":
      return { state: { order, ends_at: new Date(now + SNAKE_RACE_MS).toISOString(), scores: {}, done: {} }, turn: null };
  }
}

// deno-lint-ignore no-explicit-any
function quizQuestion(qs: any[], index: number, now: number) {
  const q = qs[index];
  return {
    index, phase: "question", deadline: new Date(now + QUIZ_SECONDS * 1000).toISOString(),
    question: { q: q.q, answers: q.shuffled, c: QUIZ_CATEGORIES[q.c] ?? q.c }, answered: [], reveal: null,
  };
}

const DIFF_LEVEL: Record<string, number> = { easy: 1, medium: 2, hard: 3 };
const DIFF_NEAR: Record<string, number[]> = { easy: [2, 3], medium: [1, 3], hard: [2, 1] };

/** Same questions for every player: category, then difficulty, topped up with the closest difficulty. */
// deno-lint-ignore no-explicit-any
function pickQuiz(settings: any, usedBefore: string[]) {
  const count = Number(settings.count) || QUIZ_COUNT;
  const inCat = QUIZ_BANK.filter((q) => settings.category === "mix" || q.c === settings.category);
  const used = new Set(usedBefore);
  const fresh = (list: typeof QUIZ_BANK) => {
    const f = list.filter((q) => !used.has(q.q));
    return f.length ? shuffle(f).concat(shuffle(list.filter((q) => used.has(q.q)))) : shuffle(list);
  };
  let picked: typeof QUIZ_BANK = [];
  let filled = false;
  if (settings.difficulty === "mix") picked = fresh(inCat).slice(0, count);
  else {
    picked = fresh(inCat.filter((q) => q.d === DIFF_LEVEL[settings.difficulty])).slice(0, count);
    for (const d of DIFF_NEAR[settings.difficulty] ?? []) {
      if (picked.length >= count) break;
      filled = true;
      picked = picked.concat(fresh(inCat.filter((q) => q.d === d)).slice(0, count - picked.length));
    }
  }
  if (picked.length < count) {
    filled = true;
    const have = new Set(picked.map((q) => q.q));
    picked = picked.concat(fresh(QUIZ_BANK.filter((q) => !have.has(q.q))).slice(0, count - picked.length));
  }
  const qs = picked.map((q) => ({ ...q, shuffled: shuffle(q.a) }));
  const nextUsed = [...usedBefore.filter((t) => !picked.some((q) => q.q === t)), ...picked.map((q) => q.q)].slice(-300);
  return { qs, filled, used: nextUsed };
}

// ------------------------------------------------------------------ Pendu
// deno-lint-ignore no-explicit-any
function hangmanRound(words: any[], index: number, order: number[], now: number) {
  const w = words[index];
  const players: Record<string, unknown> = {};
  for (const s of order) players[s] = { errors: 0, found: 0, solved: false, done: false };
  return {
    round_index: index, phase: "play", shape: hangmanShape(w.word), category: w.label,
    deadline: new Date(now + HANGMAN_ROUND_MS).toISOString(), players, first: null, reveal: null,
  };
}

function hangmanPrivates(players: Player[], nonce: string, round: number, word: string) {
  return joined(players).map((p) => ({
    user_id: p.user_id, data: { key: privKey(nonce, round), round, guessed: [], mask: hangmanShape(word) },
  }));
}

// deno-lint-ignore no-explicit-any
function hangmanAllDone(st: any, players: Player[]) {
  return joined(players).every((p) => st.players[p.seat]?.done);
}

// deno-lint-ignore no-explicit-any
function hangmanReveal(st: any, secrets: any) {
  const w = secrets.words[st.round_index];
  st.phase = "reveal";
  st.reveal = { word: w.display, until: new Date(Date.now() + HANGMAN_REVEAL_MS).toISOString() };
}

// ------------------------------------------------------------------ Petit Bac
function pbRound(letters: string[], index: number, duration: number, now: number) {
  return {
    round_index: index, letter: letters[index], phase: "write", duration,
    deadline: new Date(now + duration * 1000).toISOString(), submitted: [], stopped_by: null,
    answers: null, status: null, votes: {}, ready: [], points: null, round_points: null, until: null,
  };
}

/** Collects everyone's grid (written privately during the round) and opens the review. */
// deno-lint-ignore no-explicit-any
async function pbToReview(room: Room, players: Player[], st: any, extra?: { user_id: string; data: any }) {
  const priv = await readPrivates(room.id);
  if (extra) priv[extra.user_id] = extra.data;
  const answers: Record<string, Record<string, string>> = {};
  const status: Record<string, Record<string, PbStatus>> = {};
  for (const p of joined(players)) {
    const d = priv[p.user_id];
    const mine = d && d.key === privKey(st.nonce, st.round_index) && d.answers && typeof d.answers === "object" ? d.answers : {};
    answers[p.seat] = {};
    status[p.seat] = {};
    for (const c of st.categories as string[]) {
      const text = typeof mine[c] === "string" ? mine[c] : "";
      answers[p.seat][c] = text;
      status[p.seat][c] = pbStatus(c, st.letter, text);
    }
  }
  st.phase = "review";
  st.answers = answers;
  st.status = status;
  st.votes = {};
  st.ready = [];
  st.until = new Date(Date.now() + PB_REVIEW_MS).toISOString();
}

// deno-lint-ignore no-explicit-any
function pbToResults(st: any, players: Player[]) {
  const seats = Object.keys(st.answers ?? {}).map(Number).filter((s) => joined(players).some((p) => p.seat === s));
  const { points, totals } = pbScore(st.categories, seats, st.answers ?? {}, st.status ?? {}, st.votes ?? {});
  for (const s of seats) st.scores[s] = (st.scores[s] ?? 0) + totals[s];
  st.points = points;
  st.round_points = totals;
  st.phase = "results";
  st.until = new Date(Date.now() + PB_RESULTS_MS).toISOString();
}

// ------------------------------------------------------------------ Dominos
function dominoDeal(players: Player[], order: number[], starter: number | null, nonce: string, handNo: number) {
  const { hands, pile } = dealDominoes(order);
  const first = starter !== null && order.includes(starter) ? starter : dominoOpener(hands);
  const counts: Record<string, number> = {};
  for (const s of order) counts[s] = hands[s].length;
  const privates = joined(players).filter((p) => order.includes(p.seat))
    .map((p) => ({ user_id: p.user_id, data: { key: privKey(nonce, handNo), hand_no: handNo, hand: hands[p.seat] } }));
  return {
    state: {
      order, nonce, turn: order.indexOf(first), phase: "play", hand_no: handNo, chain: [], ends: null, counts,
      pile_count: pile.length, passes: 0, last: null, revealed: null, round_result: null, until: null,
    },
    turn: first,
    post: { secrets: { pile }, privates } as Post,
  };
}

/** Ends the hand: reveals everyone's tiles, scores the winner, finishes the match at the target. */
// deno-lint-ignore no-explicit-any
async function dominoRoundEnd(room: Room, players: Player[], st: any, patch: Partial<Room>, myId: string, myHand: Tile[], emptiedBy: number | null) {
  const priv = await readPrivates(room.id);
  const hands: Record<string, Tile[]> = {};
  const seats = joined(players).map((p) => p.seat);
  for (const p of joined(players)) {
    const d = priv[p.user_id];
    hands[p.seat] = p.user_id === myId ? myHand : (d?.key === privKey(st.nonce, st.hand_no) ? d.hand : []) ?? [];
  }
  const res = dominoRoundResult(hands, seats, emptiedBy);
  if (res.winner !== null) st.scores[res.winner] = (st.scores[res.winner] ?? 0) + res.points;
  st.revealed = hands;
  st.round_result = res;
  st.phase = "round_end";
  st.until = new Date(Date.now() + DOMINO_ROUND_END_MS).toISOString();
  patch.turn_seat = null;
  if (res.winner !== null && (st.scores[res.winner] ?? 0) >= st.target) {
    Object.assign(patch, finishPatch(room, players, res.winner, "win"));
    for (const p of joined(players)) await setPlayer(room.id, p.user_id, { score: st.scores[p.seat] ?? 0 });
  }
}

// ------------------------------------------------------------------ Card games (8 américain, Nova Color)
/** Next active seat index following the play direction, `steps` players further. */
function cardNext(st: { order: number[]; dir?: number }, players: Player[], fromIdx: number, steps = 1): number {
  const active = new Set(joined(players).map((p) => p.seat));
  const n = st.order.length, dir = st.dir === -1 ? -1 : 1;
  let idx = fromIdx;
  for (let s = 0; s < steps; s++) {
    for (let k = 1; k <= n; k++) {
      const j = (((idx + dir * k) % n) + n) % n;
      if (active.has(st.order[j])) { idx = j; break; }
    }
  }
  return idx;
}

function cardDeal(game: CardGame, players: Player[], order: number[], nonce: string, handNo: number) {
  const { hands, pile, top } = dealCards(game, order);
  const counts: Record<string, number> = {};
  for (const s of order) counts[s] = hands[s].length;
  const privates = joined(players).filter((p) => order.includes(p.seat))
    .map((p) => ({ user_id: p.user_id, data: { key: privKey(nonce, handNo), hand_no: handNo, hand: hands[p.seat] } }));
  const first = (handNo - 1) % order.length; // the first player rotates every hand
  return {
    state: {
      order, nonce, turn: first, dir: 1, phase: "play", hand_no: handNo, top, color: colorOf(game, top), counts,
      pile_count: pile.length, drawn: false, passes: 0, last: null, revealed: null, round_result: null, until: null,
    },
    turn: order[first],
    post: { secrets: { pile, discard: [top] }, privates } as Post,
  };
}

/** Ends the hand: reveals every hand, scores the winner, finishes the match at the target. */
// deno-lint-ignore no-explicit-any
async function cardRoundEnd(room: Room, players: Player[], st: any, patch: Partial<Room>, priv: Record<string, any>, myId: string, myHand: string[], emptiedBy: number | null) {
  const game = room.game as CardGame;
  const key = privKey(st.nonce, st.hand_no);
  const hands: Record<string, string[]> = {};
  for (const p of joined(players)) {
    const d = priv[p.user_id];
    hands[p.seat] = p.user_id === myId ? myHand : (d?.key === key ? d.hand : []) ?? [];
  }
  const res = cardRoundResult(game, hands, joined(players).map((p) => p.seat), emptiedBy);
  if (res.winner !== null) st.scores[res.winner] = (st.scores[res.winner] ?? 0) + res.points;
  st.revealed = hands;
  st.round_result = res;
  st.phase = "round_end";
  st.drawn = false;
  st.until = new Date(Date.now() + CARD_ROUND_END_MS).toISOString();
  patch.turn_seat = null;
  if (res.winner !== null && (st.scores[res.winner] ?? 0) >= st.target) {
    Object.assign(patch, finishPatch(room, players, res.winner, "win"));
    for (const p of joined(players)) await setPlayer(room.id, p.user_id, { score: st.scores[p.seat] ?? 0 });
  }
}

/** Ends a scored match on points (Pendu, Petit Bac). */
// deno-lint-ignore no-explicit-any
async function finishOnScores(room: Room, players: Player[], st: any, patch: Partial<Room>) {
  Object.assign(patch, finishPatch(room, players, bestSeat(st.scores, joined(players).map((p) => p.seat)), "win"));
  if (patch.winner_seat === null) patch.end_reason = "draw";
  for (const p of joined(players)) await setPlayer(room.id, p.user_id, { score: st.scores[p.seat] ?? 0 });
}

// ------------------------------------------------------------------ actions
async function create(me: string, body: Record<string, unknown>) {
  const game = String(body.game ?? "") as Game;
  if (!GAMES.includes(game)) throw new GameError("invalid game");
  const invitees = Array.isArray(body.invitees) ? [...new Set(body.invitees.map(String))] : [];
  if (invitees.length < 1 || invitees.length > MAX_PLAYERS[game] - 1) throw new GameError("invite between 1 and " + (MAX_PLAYERS[game] - 1) + " friends");
  if (invitees.some((id) => !UUID.test(id) || id === me)) throw new GameError("invalid player");

  // Every invitee must accept invitations from me; nobody in the room may have blocked another.
  for (const id of invitees) {
    const { data: ok, error } = await admin.rpc("can_invite_to_game", { me, other: id });
    if (error) throw error;
    if (!ok) throw new GameError("invite not allowed: this person must follow you or have written to you first", 403);
  }
  const everyone = [me, ...invitees];
  const { data: blocks } = await admin.from("blocks").select("blocker_id, blocked_id")
    .in("blocker_id", everyone).in("blocked_id", everyone);
  if (blocks && blocks.length) throw new GameError("invite not allowed", 403);

  const since = new Date(Date.now() - 10 * 60_000).toISOString();
  const { count } = await admin.from("game_rooms").select("id", { count: "exact", head: true })
    .eq("host_id", me).gte("created_at", since);
  if ((count ?? 0) >= 20) throw new GameError("too many invites, try again later", 429);

  const { data: room, error } = await admin.from("game_rooms")
    .insert({ game, host_id: me, max_players: invitees.length + 1, settings: normSettings(game, body.settings) })
    .select("*").single<Room>();
  if (error) throw error;
  const rows = everyone.map((id, seat) => ({
    room_id: room.id, user_id: id, seat, status: id === me ? "joined" : "invited", joined_at: id === me ? nowIso() : null,
  }));
  const { error: e2 } = await admin.from("game_room_players").insert(rows);
  if (e2) { await admin.from("game_rooms").delete().eq("id", room.id); throw e2; }
  await admin.from("notifications").insert(invitees.map((id) => ({
    user_id: id, actor_id: me, kind: "invite", room_id: room.id,
    body: `vous invite à une partie de ${LABEL[game]}` + (invitees.length > 1 ? ` à ${invitees.length + 1} joueurs` : ""),
  })));
  return load(room.id);
}

async function expireLobby(room: Room) {
  if (room.status === "lobby" && Date.now() - new Date(room.created_at).getTime() > LOBBY_TTL_MS) {
    await save(room, { status: "canceled" });
    throw new GameError("invitation expired", 410);
  }
}

async function startRoom(room: Room, players: Player[]) {
  const ready = joined(players);
  if (ready.length < 2) throw new GameError("at least 2 players must join");
  // Invitations nobody answered are closed when the game starts.
  for (const p of players) if (p.status === "invited") await setPlayer(room.id, p.user_id, { status: "declined" });
  const fresh = players.map((p) => (p.status === "invited" ? { ...p, status: "declined" } : p));
  const init = await initialState(room, fresh);
  const saved = await save(room, { status: "active", state: init.state, turn_seat: init.turn, started_at: nowIso(), last_move_at: nowIso() });
  await runPost(room.id, init.post);
  return saved;
}

async function respond(me: string, roomId: string, accept: boolean) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    const mine = players.find((p) => p.user_id === me);
    if (!mine) throw new GameError("not invited", 403);
    if (room.status !== "lobby") {
      if (mine.status === "invited") throw new GameError("game already started or closed", 409);
      return { room, players };
    }
    await expireLobby(room);
    let after = players;
    if (mine.status === "invited") {
      await setPlayer(roomId, me, accept ? { status: "joined", joined_at: nowIso(), last_seen: nowIso() } : { status: "declined" });
      after = players.map((p) => (p.user_id === me ? { ...p, status: accept ? "joined" : "declined" } : p));
    }
    const pending = after.filter((p) => p.status === "invited").length;
    const ready = joined(after).length;
    if (pending === 0 && ready >= 2) await startRoom(room, after);
    else if (pending === 0 && ready < 2) await save(room, { status: "canceled" });
    else await save(room, {});
    return load(roomId);
  });
}

async function start(me: string, roomId: string) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    if (room.host_id !== me) throw new GameError("only the host can start", 403);
    if (room.status === "active") return { room, players };
    if (room.status !== "lobby") throw new GameError("game closed", 409);
    await expireLobby(room);
    await startRoom(room, players);
    return load(roomId);
  });
}

/** Removes a player from a running game; ends it when fewer than 2 remain. */
async function removePlayer(room: Room, players: Player[], userId: string, reason: "abandon" | "timeout") {
  await setPlayer(room.id, userId, { status: "left" });
  const after = players.map((p) => (p.user_id === userId ? { ...p, status: "left" } : p));
  const left = joined(after);
  if (left.length < 2) {
    // Timed games keep their scores: the remaining player wins by forfeit.
    return save(room, finishPatch(room, after, left[0]?.seat ?? null, reason));
  }
  const st = room.state;
  const leaver = players.find((p) => p.user_id === userId)!;
  const patch: Partial<Room> = { state: st };
  if (typeof st.turn === "number" && room.turn_seat === leaver.seat) {
    st.turn = CARD_GAMES.includes(room.game) ? cardNext(st, after, st.turn) : nextTurn(st, after, st.turn);
    if (room.game === "ludo") { st.rolled = false; st.movable = []; st.die = null; }
    if (room.game === "memory") { st.open = []; }
    patch.turn_seat = st.order[st.turn];
    patch.last_move_at = nowIso();
  }
  if (room.game === "quiz" && st.phase === "question" && allAnswered(st, after)) await quizReveal(room, after, st);
  if (room.game === "hangman" && st.phase === "play" && hangmanAllDone(st, after)) hangmanReveal(st, await readSecrets(room.id));
  if (room.game === "petitbac") {
    if (st.phase === "write" && joined(after).every((p) => st.submitted.includes(p.seat))) await pbToReview(room, after, st);
    else if (st.phase === "review" && joined(after).every((p) => st.ready.includes(p.seat))) pbToResults(st, after);
  }
  if (room.game === "dominoes" && st.phase === "play") st.passes = 0;
  if (CARD_GAMES.includes(room.game) && st.phase === "play") {
    st.passes = 0;
    if (room.turn_seat === leaver.seat) st.drawn = false;
  }
  return save(room, patch);
}

async function leave(me: string, roomId: string) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    const mine = players.find((p) => p.user_id === me);
    if (!mine) throw new GameError("not a player", 403);
    if (room.status === "lobby") {
      if (room.host_id === me) { await save(room, { status: "canceled" }); return load(roomId); }
      await setPlayer(roomId, me, { status: "left" });
      const after = players.map((p) => (p.user_id === me ? { ...p, status: "left" } : p));
      const pending = after.filter((p) => p.status === "invited").length;
      if (joined(after).length < 2 && pending === 0) await save(room, { status: "canceled" });
      else await save(room, {});
      return load(roomId);
    }
    if (room.status === "finished" && mine.status === "joined") {
      // Leaving after the end: out of the rematch, which may now start (or close) without this player.
      await setPlayer(roomId, me, { status: "left" });
      const after = players.map((p) => (p.user_id === me ? { ...p, status: "left" } : p));
      const rm = rematchOf(room);
      delete rm.votes[String(mine.seat)];
      await settleRematch(room, after, rm);
      return load(roomId);
    }
    if (room.status !== "active" || mine.status !== "joined") return { room, players };
    await removePlayer(room, players, me, "abandon");
    return load(roomId);
  });
}

// ------------------------------------------------------------------ rematch in the same room
type Rematch = { votes: Record<string, "yes">; opened_at?: string; closed?: boolean };

function rematchOf(room: Room): Rematch {
  const rm = room.state?.rematch;
  return { votes: { ...(rm?.votes ?? {}) }, opened_at: rm?.opened_at, closed: rm?.closed === true };
}

/** Restarts when every remaining player is ready, closes when fewer than 2 can still play, else just saves. */
async function settleRematch(room: Room, players: Player[], rm: Rematch) {
  const eligible = joined(players);
  const ready = eligible.filter((p) => rm.votes[String(p.seat)] === "yes");
  const pending = eligible.length - ready.length;
  if (pending === 0 && ready.length >= 2) return restartRoom(room, players, ready);
  if (ready.length + pending < 2) rm.closed = true;
  return save(room, { state: { ...room.state, rematch: rm } });
}

/** Same room, same players who said yes: fresh state, scores back to 0, round + 1. */
async function restartRoom(room: Room, players: Player[], ready: Player[]) {
  const keep = new Set(ready.map((p) => p.user_id));
  // Two players who blocked each other since the game never play again together: the blocked one is out.
  const ids = [...keep];
  const { data: blocks } = await admin.from("blocks").select("blocked_id").in("blocker_id", ids).in("blocked_id", ids);
  for (const b of blocks ?? []) keep.delete(b.blocked_id as string);
  for (const p of joined(players)) if (!keep.has(p.user_id)) await setPlayer(room.id, p.user_id, { status: "left" });
  const after = players.map((p) => (p.status === "joined" && !keep.has(p.user_id) ? { ...p, status: "left" } : p));
  if (joined(after).length < 2) {
    return save(room, { state: { ...room.state, rematch: { ...rematchOf(room), closed: true } } });
  }
  const { error } = await admin.from("game_room_players").update({ score: 0 }).eq("room_id", room.id);
  if (error) throw error;
  const init = await initialState(room, after);
  const round = (Number(room.state?.round) || 1) + 1;
  const saved = await save(room, {
    status: "active", state: { ...init.state, round }, turn_seat: init.turn,
    winner_seat: null, winner_id: null, end_reason: null, started_at: nowIso(), last_move_at: nowIso(),
  });
  await runPost(room.id, init.post);
  return saved;
}

/** Host only, in the lobby or after the end (before the rematch). Ready votes are kept. */
async function updateSettings(me: string, roomId: string, raw: unknown) {
  return withRetry(async () => {
    const { room } = await load(roomId);
    if (room.host_id !== me) throw new GameError("only the host can change the settings", 403);
    if (room.status !== "lobby" && room.status !== "finished") throw new GameError("game is running", 409);
    const settings = normSettings(room.game, raw);
    const patch: Partial<Room> = { settings };
    if (room.status === "finished") patch.state = { ...room.state, next_settings_at: nowIso() };
    await save(room, patch);
    return load(roomId);
  });
}

async function rematch(me: string, roomId: string, accept: boolean) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    const mine = players.find((p) => p.user_id === me);
    if (!mine) throw new GameError("not a player", 403);
    if (room.status === "active" && accept && mine.status === "joined") return { room, players }; // already restarted
    if (room.status !== "finished") throw new GameError("game closed", 409);
    if (mine.status !== "joined") throw new GameError("you left this game", 409);
    const rm = rematchOf(room);
    if (rm.closed) throw new GameError("rematch closed", 409);
    if (!rm.opened_at && Date.now() - new Date(room.last_move_at).getTime() > REMATCH_TTL_MS) {
      throw new GameError("rematch expired", 410);
    }
    let after = players;
    if (accept) {
      rm.votes[String(mine.seat)] = "yes";
      rm.opened_at ??= nowIso();
    } else {
      delete rm.votes[String(mine.seat)];
      await setPlayer(roomId, me, { status: "left" });
      after = players.map((p) => (p.user_id === me ? { ...p, status: "left" } : p));
    }
    await settleRematch(room, after, rm);
    return load(roomId);
  });
}

async function rematchStart(me: string, roomId: string) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    if (room.status === "active") return { room, players };
    if (room.status !== "finished") throw new GameError("game closed", 409);
    const rm = rematchOf(room);
    const mine = players.find((p) => p.user_id === me);
    if (!mine || mine.status !== "joined" || rm.votes[String(mine.seat)] !== "yes") throw new GameError("say yes first", 403);
    if (rm.closed) throw new GameError("rematch closed", 409);
    const ready = joined(players).filter((p) => rm.votes[String(p.seat)] === "yes");
    if (ready.length < 2) throw new GameError("at least 2 players must be ready", 409);
    if (Date.now() - new Date(rm.opened_at ?? nowIso()).getTime() < REMATCH_WAIT_MS) throw new GameError("too early", 409);
    await restartRoom(room, players, ready);
    return load(roomId);
  });
}

async function timeout(me: string, roomId: string) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    if (!players.some((p) => p.user_id === me && p.status === "joined")) throw new GameError("not a player", 403);
    if (room.status !== "active" || room.turn_seat === null) return { room, players };
    if (Date.now() - new Date(room.last_move_at).getTime() < TURN_TIMEOUT_MS) throw new GameError("too early", 409);
    const slow = playerAt(players, room.turn_seat);
    if (!slow || slow.user_id === me) throw new GameError("it is your turn", 409);
    await removePlayer(room, players, slow.user_id, "timeout");
    return load(roomId);
  });
}

// ------------------------------------------------------------------ moves
// deno-lint-ignore no-explicit-any
async function move(me: string, roomId: string, mv: any) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    const mine = players.find((p) => p.user_id === me);
    if (!mine || mine.status !== "joined") throw new GameError("not a player", 403);
    if (room.status !== "active") throw new GameError("game is not running", 409);
    if (Date.now() - new Date(mine.last_seen).getTime() > 15_000) await setPlayer(roomId, me, { last_seen: nowIso() });
    const st = structuredClone(room.state);
    const turnBased = TURN_BASED.includes(room.game);
    if (turnBased && room.turn_seat !== mine.seat) throw new GameError("not your turn", 409);
    const patch: Partial<Room> = { state: st, last_move_at: nowIso() };
    let post: Post = {};

    switch (room.game) {
      case "ludo": {
        const color = st.colors[st.turn];
        const colorSeats: number[] = st.colors;
        if (mv?.type === "roll") {
          if (st.rolled) throw new GameError("already rolled");
          st.die = rollDie();
          st.movable = ludoMovable(st.tokens, color, st.die);
          st.last = null;
          if (st.movable.length === 0) {
            st.msg = "no_move";
            st.turn = nextTurn(st, players, st.turn);
            st.rolled = false;
          } else {
            st.rolled = true;
            st.msg = "";
          }
        } else if (mv?.type === "pick") {
          const i = Number(mv.token);
          if (!st.rolled || !st.movable.includes(i)) throw new GameError("illegal move");
          const from = st.tokens[color][i];
          const to = ludoTarget(from, st.die)!;
          st.tokens[color][i] = to;
          let bonus = st.die === 6;
          const caps = ludoCaptures(st.tokens, colorSeats, color, to);
          for (const [s, k] of caps) st.tokens[s][k] = -1;
          st.msg = caps.length ? "capture" : to === 56 ? "home" : st.die === 6 ? "six" : "";
          if (caps.length || to === 56) bonus = true;
          st.last = { color, token: i, from, to, captured: caps };
          st.rolled = false;
          st.movable = [];
          if (st.tokens[color].every((v: number) => v === 56)) {
            Object.assign(patch, finishPatch(room, players, st.order[st.turn], "win"));
            break;
          }
          if (!bonus) st.turn = nextTurn(st, players, st.turn);
        } else throw new GameError("invalid move");
        patch.turn_seat = st.order[st.turn];
        break;
      }
      case "snakes_ladders": {
        if (mv?.type !== "roll") throw new GameError("invalid move");
        const idx = st.turn;
        const roll = rollDie();
        const from = st.positions[idx];
        let to = from + roll;
        let via: string | null = null;
        if (to > 100) { to = from; via = "exact"; }
        else if (LADDERS[to]) { st.positions[idx] = LADDERS[to]; via = "ladder"; }
        else if (SNAKES[to]) { st.positions[idx] = SNAKES[to]; via = "snake"; }
        if (via !== "ladder" && via !== "snake") st.positions[idx] = to;
        st.die = roll;
        st.last = { idx, from, to, end: st.positions[idx], via, roll };
        if (st.positions[idx] === 100) { Object.assign(patch, finishPatch(room, players, st.order[idx], "win")); break; }
        if (roll !== 6) st.turn = nextTurn(st, players, st.turn);
        patch.turn_seat = st.order[st.turn];
        break;
      }
      case "checkers": {
        const path = Array.isArray(mv?.path) ? mv.path.map(Number) : [];
        const legal = checkersMoves(st.board, st.side);
        const m = legal.find((x) => x.path.length === path.length && x.path.every((v, k) => v === path[k]));
        if (!m) throw new GameError("illegal move");
        const piece = st.board[m.path[0]];
        st.board = checkersApply(st.board, m);
        st.quiet = m.captured.length || Math.abs(piece) === 1 ? 0 : st.quiet + 1;
        st.last = m.path;
        st.side = -st.side;
        st.turn = nextTurn(st, players, st.turn);
        if (checkersMoves(st.board, st.side).length === 0) { Object.assign(patch, finishPatch(room, players, mine.seat, "win")); break; }
        if (st.quiet >= 50) { Object.assign(patch, finishPatch(room, players, null, "draw")); break; }
        patch.turn_seat = st.order[st.turn];
        break;
      }
      case "memory": {
        const card = Number(mv?.card);
        const { data: sec } = await admin.from("game_room_secrets").select("data").eq("room_id", roomId).single();
        const deck: string[] = sec!.data.deck;
        if (!Number.isInteger(card) || card < 0 || card >= deck.length) throw new GameError("invalid card");
        if (st.matched[card] || st.open.some((o: { i: number }) => o.i === card)) throw new GameError("card already open");
        st.mismatch = null;
        st.open.push({ i: card, s: deck[card] });
        if (st.open.length === 2) {
          const [a, b] = st.open;
          if (a.s === b.s) {
            st.matched[a.i] = a.s;
            st.matched[b.i] = b.s;
            st.pairs[mine.seat] = (st.pairs[mine.seat] ?? 0) + 1;
            st.open = [];
            if (Object.keys(st.matched).length === deck.length) {
              Object.assign(patch, finishPatch(room, players, bestSeat(st.pairs, st.order), "win"));
              if (patch.winner_seat === null) patch.end_reason = "draw";
              break;
            }
          } else {
            st.mismatch = { a, b, seat: mine.seat };
            st.open = [];
            st.turn = nextTurn(st, players, st.turn);
          }
        }
        patch.turn_seat = st.order[st.turn];
        break;
      }
      case "quiz": {
        if (st.phase !== "question") throw new GameError("too late");
        if (st.answered.includes(mine.seat)) throw new GameError("already answered");
        if (Date.now() > new Date(st.deadline).getTime() + 1_000) throw new GameError("too late");
        const { data: sec } = await admin.from("game_room_secrets").select("data").eq("room_id", roomId).single();
        const data = sec!.data;
        const remaining = Math.max(0, new Date(st.deadline).getTime() - Date.now()) / 1000;
        data.answers[st.index] = data.answers[st.index] ?? {};
        data.answers[st.index][mine.seat] = { choice: String(mv?.choice ?? ""), remaining };
        await admin.from("game_room_secrets").update({ data }).eq("room_id", roomId);
        st.answered.push(mine.seat);
        if (allAnswered(st, players)) await quizReveal(room, players, st, data);
        break;
      }
      case "2048":
      case "snake": {
        // Score race: everyone plays their own board at the same time; best score when all are done or time is up.
        const score = Math.floor(Number(mv?.score));
        const cap = room.game === "snake" ? 2_000 : 400_000;
        if (!Number.isFinite(score) || score < 0 || score > cap) throw new GameError("invalid score");
        st.scores[mine.seat] = Math.max(st.scores[mine.seat] ?? 0, score);
        if (mv?.done) st.done[mine.seat] = true;
        await setPlayer(roomId, me, { score: st.scores[mine.seat] });
        const everyoneDone = joined(players).every((p) => st.done[p.seat]);
        if (everyoneDone || Date.now() >= new Date(st.ends_at).getTime()) finishRace(room, players, st, patch);
        break;
      }
      case "hangman": {
        if (mv?.type !== "guess") throw new GameError("invalid move");
        if (st.phase !== "play") throw new GameError("too late");
        if (Date.now() > new Date(st.deadline).getTime() + 1_000) throw new GameError("too late");
        const me2 = st.players[mine.seat];
        if (!me2 || me2.done) throw new GameError("round over for you");
        const letter = String(mv?.letter ?? "").toUpperCase();
        if (!/^[A-Z]$/.test(letter)) throw new GameError("invalid letter");
        const [secrets, { data: privRow }] = await Promise.all([
          readSecrets(roomId),
          admin.from("game_room_private").select("data").eq("room_id", roomId).eq("user_id", me).maybeSingle(),
        ]);
        const word: string = secrets.words[st.round_index].word;
        const key = privKey(st.nonce, st.round_index);
        const priv = privRow?.data?.key === key ? privRow.data : { guessed: [] };
        const guessed: string[] = Array.isArray(priv.guessed) ? priv.guessed : [];
        if (guessed.includes(letter)) throw new GameError("letter already played");
        guessed.push(letter);
        const mask = hangmanMask(word, guessed);
        if (word.includes(letter)) {
          me2.found = [...mask].filter((c) => /[A-Z]/.test(c)).length;
          if (hangmanSolved(word, guessed)) {
            const first = st.first === null;
            if (first) st.first = mine.seat;
            me2.solved = true;
            me2.done = true;
            st.scores[mine.seat] = (st.scores[mine.seat] ?? 0) + hangmanPoints(me2.errors, first);
          }
        } else {
          me2.errors += 1;
          if (me2.errors >= HANGMAN_MAX_ERRORS) me2.done = true;
        }
        st.last = { seat: mine.seat, hit: word.includes(letter) };
        const done = me2.done;
        post.privates = [{
          user_id: me,
          data: { key, round: st.round_index, guessed, mask, solved: me2.solved },
        }];
        if (done && !me2.solved) st.last.lost = true;
        if (hangmanAllDone(st, players)) hangmanReveal(st, secrets);
        break;
      }
      case "petitbac": {
        const type = mv?.type;
        if (type === "submit") {
          if (st.phase !== "write") throw new GameError("too late");
          if (Date.now() > new Date(st.deadline).getTime() + PB_GRACE_MS) throw new GameError("too late");
          if (st.submitted.includes(mine.seat)) throw new GameError("already sent");
          const raw = mv?.answers && typeof mv.answers === "object" ? mv.answers : {};
          const answers: Record<string, string> = {};
          for (const c of st.categories as string[]) {
            const v = typeof raw[c] === "string" ? raw[c].replace(/\s+/g, " ").trim().slice(0, 40) : "";
            answers[c] = v;
          }
          const data = { key: privKey(st.nonce, st.round_index), round: st.round_index, answers };
          post.privates = [{ user_id: me, data }];
          st.submitted.push(mine.seat);
          const full = (st.categories as string[]).every((c) => answers[c].length > 0);
          if (full && mv?.stop === true && st.stopped_by === null) {
            st.stopped_by = mine.seat;
            const cut = Date.now() + PB_STOP_MS;
            if (cut < new Date(st.deadline).getTime()) st.deadline = new Date(cut).toISOString();
          }
          if (joined(players).every((p) => st.submitted.includes(p.seat))) await pbToReview(room, players, st, { user_id: me, data });
        } else if (type === "vote") {
          if (st.phase !== "review") throw new GameError("too late");
          const seat = Number(mv?.seat), cat = String(mv?.cat ?? "");
          if (seat === mine.seat) throw new GameError("you cannot vote for yourself");
          const s = st.status?.[seat]?.[cat];
          if (s !== "ok" && s !== "doubt") throw new GameError("nothing to vote");
          const key = `${seat}:${cat}`;
          st.votes[key] = { ...(st.votes[key] ?? {}), [mine.seat]: mv?.accept === true };
        } else if (type === "ready") {
          if (st.phase !== "review") throw new GameError("too late");
          if (!st.ready.includes(mine.seat)) st.ready.push(mine.seat);
          if (joined(players).every((p) => st.ready.includes(p.seat))) pbToResults(st, players);
        } else throw new GameError("invalid move");
        break;
      }
      case "dominoes": {
        if (st.phase !== "play") throw new GameError("round over");
        const { data: privRow } = await admin.from("game_room_private").select("data")
          .eq("room_id", roomId).eq("user_id", me).maybeSingle();
        const handKey = privKey(st.nonce, st.hand_no);
        if (privRow?.data?.key !== handKey) throw new GameError("hand not ready, try again", 409);
        const hand: Tile[] = privRow.data.hand;
        const type = mv?.type;
        if (type === "play") {
          const tile = Array.isArray(mv?.tile) ? [Number(mv.tile[0]), Number(mv.tile[1])] as Tile : null;
          const side = mv?.side === "left" ? "left" : "right";
          const idx = tile ? hand.findIndex((t) => sameTile(t, tile)) : -1;
          if (idx < 0) throw new GameError("tile not in your hand");
          const placed = placeTile(st.chain, st.ends, hand[idx], side);
          if (!placed) throw new GameError("illegal move");
          st.chain = placed.chain;
          st.ends = placed.ends;
          const played = hand.splice(idx, 1)[0];
          st.counts[mine.seat] = hand.length;
          st.passes = 0;
          st.last = { seat: mine.seat, type: "play", tile: played, side };
          post.privates = [{ user_id: me, data: { key: handKey, hand_no: st.hand_no, hand } }];
          if (hand.length === 0) { await dominoRoundEnd(room, players, st, patch, me, hand, mine.seat); break; }
          st.turn = nextTurn(st, players, st.turn);
        } else if (type === "draw") {
          if (hasMove(hand, st.ends)) throw new GameError("you can play");
          const secrets = await readSecrets(roomId);
          const pile: Tile[] = secrets?.pile ?? [];
          if (pile.length === 0) throw new GameError("pile is empty");
          hand.push(pile.pop()!);
          st.pile_count = pile.length;
          st.counts[mine.seat] = hand.length;
          st.last = { seat: mine.seat, type: "draw" };
          post = { secrets: { ...secrets, pile }, privates: [{ user_id: me, data: { key: handKey, hand_no: st.hand_no, hand } }] };
        } else if (type === "pass") {
          if (hasMove(hand, st.ends)) throw new GameError("you can play");
          if (st.pile_count > 0) throw new GameError("draw first");
          st.passes += 1;
          st.last = { seat: mine.seat, type: "pass" };
          if (st.passes >= joined(players).length) { await dominoRoundEnd(room, players, st, patch, me, hand, null); break; }
          st.turn = nextTurn(st, players, st.turn);
        } else throw new GameError("invalid move");
        patch.turn_seat = st.order[st.turn];
        break;
      }
      case "crazy_eights":
      case "novacolor": {
        const game = room.game as CardGame;
        if (st.phase !== "play") throw new GameError("round over");
        const handKey = privKey(st.nonce, st.hand_no);
        const priv = await readPrivates(roomId);
        if (priv[me]?.key !== handKey) throw new GameError("hand not ready, try again", 409);
        const hand: string[] = [...priv[me].hand];
        const secrets = await readSecrets(roomId);
        let pile: string[] = secrets?.pile ?? [];
        let discard: string[] = secrets?.discard ?? [st.top];
        const privates: { user_id: string; data: unknown }[] = [];
        const writeHand = (userId: string, h: string[]) =>
          privates.push({ user_id: userId, data: { key: handKey, hand_no: st.hand_no, hand: h } });
        const draw = () => {
          ({ pile, discard } = refill(pile, discard));
          return pile.length > 0 ? pile.pop()! : null;
        };
        const type = mv?.type;
        let emptied = false, blocked = false;
        if (type === "play") {
          const card = mv?.card;
          if (!validCard(game, card)) throw new GameError("invalid card");
          const idx = hand.indexOf(card);
          if (idx < 0) throw new GameError("card not in your hand");
          if (!canPlay(game, card, st.top, st.color)) throw new GameError("illegal move");
          let color = colorOf(game, card);
          if (isWild(game, card)) {
            if (!validColor(game, mv?.color)) throw new GameError("choose a color");
            color = mv.color;
          }
          hand.splice(idx, 1);
          discard.push(card);
          st.top = card;
          st.color = color;
          st.counts[mine.seat] = hand.length;
          st.passes = 0;
          st.drawn = false;
          st.last = { seat: mine.seat, type: "play", card, color };
          writeHand(me, hand);
          if (hand.length === 0) emptied = true;
          else {
            let skip = 0;
            const r = rankOf(game, card);
            if (game === "novacolor") {
              if (r === "R") {
                st.dir = st.dir === -1 ? 1 : -1;
                if (joined(players).length === 2) skip = 1;
              } else if (r === "S") skip = 1;
              else if (r === "D" || r === "W4") {
                const victimSeat = st.order[cardNext(st, players, st.turn)];
                const victim = playerAt(players, victimSeat)!;
                const vrow = priv[victim.user_id];
                const vhand: string[] = vrow?.key === handKey ? [...vrow.hand] : [];
                let drew = 0;
                for (let i = 0; i < (r === "D" ? 2 : 4); i++) {
                  const c = draw();
                  if (c) { vhand.push(c); drew++; }
                }
                st.counts[victimSeat] = vhand.length;
                writeHand(victim.user_id, vhand);
                st.last.victim = victimSeat;
                st.last.drew = drew;
                skip = 1;
              }
              if (skip && r !== "D" && r !== "W4") st.last.skipped = st.order[cardNext(st, players, st.turn)];
            }
            st.turn = cardNext(st, players, st.turn, 1 + skip);
          }
        } else if (type === "draw") {
          if (st.drawn) throw new GameError("already drew");
          const c = draw();
          if (!c) throw new GameError("pile is empty");
          hand.push(c);
          st.counts[mine.seat] = hand.length;
          st.passes = 0;
          st.last = { seat: mine.seat, type: "draw" };
          writeHand(me, hand);
          if (canPlay(game, c, st.top, st.color)) st.drawn = true;
          else {
            st.drawn = false;
            st.last.passed = true;
            st.turn = cardNext(st, players, st.turn);
          }
        } else if (type === "pass") {
          if (!st.drawn) {
            ({ pile, discard } = refill(pile, discard));
            if (pile.length > 0) throw new GameError("draw first");
            if (hasPlayable(game, hand, st.top, st.color)) throw new GameError("you can play");
            st.passes += 1;
            if (st.passes >= joined(players).length) blocked = true;
          }
          st.drawn = false;
          st.last = { seat: mine.seat, type: "pass" };
          if (!blocked) st.turn = cardNext(st, players, st.turn);
        } else throw new GameError("invalid move");
        ({ pile, discard } = refill(pile, discard)); // the public count always means "cards you can draw"
        st.pile_count = pile.length;
        post = { secrets: { pile, discard }, privates };
        if (emptied || blocked) {
          await cardRoundEnd(room, players, st, patch, priv, me, hand, emptied ? mine.seat : null);
          break;
        }
        patch.turn_seat = st.order[st.turn];
        break;
      }
    }
    const saved = await save(room, patch);
    await runPost(roomId, post);
    const { data: after, error } = await admin.from("game_room_players").select("*").eq("room_id", roomId).order("seat");
    if (error) throw error;
    return { room: saved, players: (after ?? []) as Player[] };
  });
}

// deno-lint-ignore no-explicit-any
function allAnswered(st: any, players: Player[]) {
  return joined(players).every((p) => st.answered.includes(p.seat));
}

// deno-lint-ignore no-explicit-any
async function quizReveal(room: Room, players: Player[], st: any, data?: any) {
  if (!data) {
    const { data: sec } = await admin.from("game_room_secrets").select("data").eq("room_id", room.id).single();
    data = sec!.data;
  }
  const q = data.questions[st.index];
  const picks: Record<string, string> = {};
  const gained: Record<string, number> = {};
  for (const p of joined(players)) {
    const a = data.answers?.[st.index]?.[p.seat];
    picks[p.seat] = a?.choice ?? "";
    const ok = a && a.choice === q.a[0];
    gained[p.seat] = ok ? 100 + Math.floor((a.remaining / QUIZ_SECONDS) * 50) : 0;
    st.scores[p.seat] = (st.scores[p.seat] ?? 0) + gained[p.seat];
  }
  st.phase = "reveal";
  st.reveal = { correct: q.a[0], picks, gained, until: new Date(Date.now() + QUIZ_REVEAL_MS).toISOString() };
}

// deno-lint-ignore no-explicit-any
function finishRace(room: Room, players: Player[], st: any, patch: Partial<Room>) {
  const seats = st.order as number[];
  Object.assign(patch, finishPatch(room, players, bestSeat(st.scores, seats), "time_up"));
  if (patch.winner_seat === null) patch.end_reason = "draw";
}

async function tick(me: string, roomId: string) {
  return withRetry(async () => {
    const { room, players } = await load(roomId);
    if (!players.some((p) => p.user_id === me)) throw new GameError("not a player", 403);
    if (room.status !== "active") return { room, players };
    const st = structuredClone(room.state);
    const patch: Partial<Room> = { state: st };
    const now = Date.now();
    let post: Post = {};
    const past = (iso: string | null | undefined, extra = 0) => !!iso && now >= new Date(iso).getTime() + extra;
    if (room.game === "hangman") {
      if (st.phase === "play" && past(st.deadline)) hangmanReveal(st, await readSecrets(roomId));
      else if (st.phase === "reveal" && past(st.reveal?.until)) {
        if (st.round_index + 1 >= st.rounds) await finishOnScores(room, players, st, patch);
        else {
          const secrets = await readSecrets(roomId);
          const order = joined(players).map((p) => p.seat);
          Object.assign(st, hangmanRound(secrets.words, st.round_index + 1, order, now));
          post = { privates: hangmanPrivates(players, st.nonce, st.round_index, secrets.words[st.round_index].word) };
        }
      } else return { room, players };
    } else if (room.game === "petitbac") {
      if (st.phase === "write" && past(st.deadline, PB_GRACE_MS)) await pbToReview(room, players, st);
      else if (st.phase === "review" && past(st.until)) pbToResults(st, players);
      else if (st.phase === "results" && past(st.until)) {
        if (st.round_index + 1 >= st.rounds) await finishOnScores(room, players, st, patch);
        else {
          const secrets = await readSecrets(roomId);
          Object.assign(st, pbRound(secrets.letters, st.round_index + 1, st.duration, now));
        }
      } else return { room, players };
    } else if (room.game === "dominoes") {
      if (st.phase !== "round_end" || !past(st.until)) return { room, players };
      const order = joined(players).map((p) => p.seat).sort((a, b) => a - b);
      const prevWinner = st.round_result?.winner ?? null;
      const deal = dominoDeal(players, order, prevWinner, st.nonce, st.hand_no + 1);
      Object.assign(st, deal.state);
      patch.turn_seat = deal.turn;
      patch.last_move_at = nowIso();
      post = deal.post;
    } else if (room.game === "crazy_eights" || room.game === "novacolor") {
      if (st.phase !== "round_end" || !past(st.until)) return { room, players };
      const order = joined(players).map((p) => p.seat).sort((a, b) => a - b);
      const deal = cardDeal(room.game, players, order, st.nonce, st.hand_no + 1);
      Object.assign(st, deal.state);
      patch.turn_seat = deal.turn;
      patch.last_move_at = nowIso();
      post = deal.post;
    } else if (room.game === "quiz") {
      if (st.phase === "question" && now >= new Date(st.deadline).getTime()) {
        await quizReveal(room, players, st);
      } else if (st.phase === "reveal" && now >= new Date(st.reveal.until).getTime()) {
        if (st.index + 1 >= st.total) {
          Object.assign(patch, finishPatch(room, players, bestSeat(st.scores, joined(players).map((p) => p.seat)), "win"));
          if (patch.winner_seat === null) patch.end_reason = "draw";
          for (const p of joined(players)) await setPlayer(roomId, p.user_id, { score: st.scores[p.seat] ?? 0 });
        } else {
          const { data: sec } = await admin.from("game_room_secrets").select("data").eq("room_id", roomId).single();
          Object.assign(st, quizQuestion(sec!.data.questions, st.index + 1, now));
        }
      } else return { room, players };
    } else if (room.game === "2048" || room.game === "snake") {
      if (now < new Date(st.ends_at).getTime()) return { room, players };
      finishRace(room, players, st, patch);
    } else return { room, players };
    const saved = await save(room, patch);
    await runPost(roomId, post);
    const { data: after, error } = await admin.from("game_room_players").select("*").eq("room_id", roomId).order("seat");
    if (error) throw error;
    return { room: saved, players: (after ?? []) as Player[] };
  });
}

async function ping(me: string, roomId: string) {
  const { data } = await admin.from("game_room_players").select("user_id").eq("room_id", roomId).eq("user_id", me).maybeSingle();
  if (!data) throw new GameError("not a player", 403);
  await setPlayer(roomId, me, { last_seen: nowIso() });
  return { ok: true };
}

// ------------------------------------------------------------------ entry point
const MESSAGES: Record<number, string> = { 401: "Unauthorized" };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const { user } = await requireAuth(req);
    const body = await req.json().catch(() => ({}));
    const action = String(body.action ?? "");
    const roomId = String(body.room_id ?? "");
    if (action !== "create" && !UUID.test(roomId)) throw new GameError("room_id required");
    let out: unknown;
    switch (action) {
      case "create": out = await create(user.id, body); break;
      case "respond": out = await respond(user.id, roomId, body.accept === true); break;
      case "start": out = await start(user.id, roomId); break;
      case "move": out = await move(user.id, roomId, body.move); break;
      case "tick": out = await tick(user.id, roomId); break;
      case "timeout": out = await timeout(user.id, roomId); break;
      case "leave": out = await leave(user.id, roomId); break;
      case "ping": out = await ping(user.id, roomId); break;
      case "rematch": out = await rematch(user.id, roomId, body.accept === true); break;
      case "rematch_start": out = await rematchStart(user.id, roomId); break;
      case "settings": out = await updateSettings(user.id, roomId, body.settings); break;
      default: throw new GameError("unknown action");
    }
    return json(out);
  } catch (err) {
    if (err instanceof AuthError) return json({ error: MESSAGES[401] }, 401);
    if (err instanceof GameError) return json({ error: err.message }, err.status);
    console.error("games failed", err);
    return json({ error: "games failed" }, 500);
  }
});
