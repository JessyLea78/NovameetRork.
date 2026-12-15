// Pure rules for the word and tile party games (Pendu, Petit Bac, Dominos). No I/O.
import { WORDS } from "./words_fr.ts";
import { shuffle } from "./rules.ts";

// ------------------------------------------------------------------ text
export function stripAccents(s: string): string {
  return s.replace(/œ/g, "oe").replace(/Œ/g, "OE").replace(/æ/g, "ae").replace(/Æ/g, "AE")
    .normalize("NFD").replace(/[\u0300-\u036f]/g, "");
}

// ------------------------------------------------------------------ Pendu
export const HANGMAN_CATEGORIES: Record<string, string> = {
  animaux: "Animaux", pays: "Pays", villes: "Villes", fruits_legumes: "Fruits et légumes",
  metiers: "Métiers", objets: "Objets", sports: "Sports",
};
export const HANGMAN_MAX_ERRORS = 6;

export function hangmanWord(s: string): string { return stripAccents(s).toUpperCase(); }
export function letterCount(s: string): number { return (hangmanWord(s).match(/[A-Z]/g) ?? []).length; }

export function hangmanDifficultyOf(word: string): "easy" | "medium" | "hard" {
  const n = letterCount(word);
  return n <= 6 ? "easy" : n <= 9 ? "medium" : "hard";
}

export interface HangmanPick { word: string; display: string; category: string; label: string }

export function pickHangmanWords(category: string, difficulty: string, count: number, avoid: string[] = []): HangmanPick[] {
  const cats = category === "mix" ? Object.keys(HANGMAN_CATEGORIES) : [category];
  const pool: HangmanPick[] = [];
  for (const c of cats) {
    for (const w of WORDS[c] ?? []) {
      if (letterCount(w) < 4) continue;
      pool.push({ word: hangmanWord(w), display: w, category: c, label: HANGMAN_CATEGORIES[c] ?? c });
    }
  }
  const avoidSet = new Set(avoid);
  const fit = (p: HangmanPick, d: string) => hangmanDifficultyOf(p.display) === d && !avoidSet.has(p.word);
  let list = shuffle(pool.filter((p) => fit(p, difficulty)));
  if (list.length < count) list = list.concat(shuffle(pool.filter((p) => !fit(p, difficulty) && !avoidSet.has(p.word))));
  if (list.length < count) list = list.concat(shuffle(pool));
  const out: HangmanPick[] = [];
  const seen = new Set<string>();
  for (const p of list) {
    if (seen.has(p.word)) continue;
    seen.add(p.word); out.push(p);
    if (out.length >= count) break;
  }
  return out;
}

/** Public shape: "_" for each letter, punctuation and spaces shown. */
export function hangmanShape(word: string): string {
  return [...word].map((ch) => /[A-Z]/.test(ch) ? "_" : ch).join("");
}

export function hangmanMask(word: string, guessed: string[]): string {
  const g = new Set(guessed);
  return [...word].map((ch) => /[A-Z]/.test(ch) ? (g.has(ch) ? ch : "_") : ch).join("");
}

export function hangmanSolved(word: string, guessed: string[]): boolean {
  return !hangmanMask(word, guessed).includes("_");
}

export function hangmanPoints(errors: number, first: boolean): number {
  return 10 + 2 * Math.max(0, HANGMAN_MAX_ERRORS - errors) + (first ? 3 : 0);
}

// ------------------------------------------------------------------ Petit Bac
export const PB_CATEGORIES: Record<string, string> = {
  prenoms: "Prénom", pays: "Pays", villes: "Ville", animaux: "Animal", metiers: "Métier",
  objets: "Objet", fruits_legumes: "Fruit ou légume", celebrites: "Célébrité", sports: "Sport",
};
export const PB_DEFAULT = ["prenoms", "pays", "villes", "animaux", "metiers", "objets"];
export const PB_LETTERS = "ABCDEFGHIJLMNOPRSTV".split("");

const ARTICLES = /^(le |la |les |l'|l |un |une |des |du |de la |de l'|d')/;

export function pbNormalize(s: string): string {
  let t = stripAccents(s).toLowerCase().trim().replace(/[’`]/g, "'");
  t = t.replace(/-/g, " ").replace(/\s+/g, " ");
  for (let i = 0; i < 2; i++) t = t.replace(ARTICLES, "");
  t = t.replace(/[^a-z' ]/g, "").replace(/'/g, " ").replace(/\s+/g, " ").trim();
  return t.split(" ").map((w) => w.length > 3 ? w.replace(/[sx]$/, "") : w).join(" ");
}

let pbIndex: Record<string, Set<string>> | null = null;
export function pbDictionary(): Record<string, Set<string>> {
  if (pbIndex) return pbIndex;
  const idx: Record<string, Set<string>> = {};
  for (const cat of Object.keys(PB_CATEGORIES)) {
    const set = new Set<string>();
    for (const w of WORDS[cat] ?? []) {
      const n = pbNormalize(w);
      if (n) set.add(n);
      if (cat === "celebrites") {
        const parts = n.split(" ");
        const last = parts[parts.length - 1];
        if (parts.length > 1 && last.length >= 3) set.add(last);
      }
    }
    idx[cat] = set;
  }
  pbIndex = idx;
  return idx;
}

export type PbStatus = "empty" | "bad" | "ok" | "doubt";

export function pbStatus(cat: string, letter: string, answer: string): PbStatus {
  const n = pbNormalize(answer ?? "");
  if (!n) return "empty";
  if (n[0] !== letter.toLowerCase()) return "bad";
  return pbDictionary()[cat]?.has(n) ? "ok" : "doubt";
}

/** Votes map: voterSeat -> true (accept) / false (reject). */
export function pbValid(status: PbStatus, votes: Record<string, boolean> | undefined): boolean {
  if (status === "empty" || status === "bad") return false;
  let yes = 0, no = 0;
  for (const v of Object.values(votes ?? {})) v ? yes++ : no++;
  return status === "ok" ? no <= yes : yes > no;
}

/**
 * answers[seat][cat] raw text; status[seat][cat]; votes["seat:cat"][voter].
 * Returns points[seat][cat] and totals per seat: 10 unique valid, 5 shared valid, 0 otherwise.
 */
export function pbScore(cats: string[], seats: number[], answers: Record<string, Record<string, string>>,
  status: Record<string, Record<string, PbStatus>>, votes: Record<string, Record<string, boolean>>) {
  const points: Record<string, Record<string, number>> = {};
  const totals: Record<string, number> = {};
  for (const s of seats) { points[s] = {}; totals[s] = 0; }
  for (const cat of cats) {
    const valid: { seat: number; norm: string }[] = [];
    for (const s of seats) {
      const st = status[s]?.[cat] ?? "empty";
      if (pbValid(st, votes[`${s}:${cat}`])) valid.push({ seat: s, norm: pbNormalize(answers[s]?.[cat] ?? "") });
      else points[s][cat] = 0;
    }
    for (const v of valid) {
      const shared = valid.some((o) => o.seat !== v.seat && o.norm === v.norm);
      points[v.seat][cat] = shared ? 5 : 10;
    }
    for (const s of seats) totals[s] += points[s][cat] ?? 0;
  }
  return { points, totals };
}

// ------------------------------------------------------------------ Dominos
export type Tile = [number, number];

export function dominoSet(): Tile[] {
  const out: Tile[] = [];
  for (let a = 0; a <= 6; a++) for (let b = a; b <= 6; b++) out.push([a, b]);
  return out;
}

export function handSize(players: number): number { return players <= 2 ? 7 : 5; }

export const sameTile = (x: Tile, y: Tile) => (x[0] === y[0] && x[1] === y[1]) || (x[0] === y[1] && x[1] === y[0]);
export const pips = (hand: Tile[]) => hand.reduce((s, t) => s + t[0] + t[1], 0);

export function canPlaySide(tile: Tile, ends: [number, number] | null, side: "left" | "right"): boolean {
  if (!ends) return true;
  const v = side === "left" ? ends[0] : ends[1];
  return tile[0] === v || tile[1] === v;
}

export function hasMove(hand: Tile[], ends: [number, number] | null): boolean {
  return hand.some((t) => canPlaySide(t, ends, "left") || canPlaySide(t, ends, "right"));
}

/** Returns new chain and ends, or null if illegal. Chain tiles are oriented left→right. */
export function placeTile(chain: Tile[], ends: [number, number] | null, tile: Tile, side: "left" | "right") {
  if (!ends) return { chain: [[tile[0], tile[1]] as Tile], ends: [tile[0], tile[1]] as [number, number] };
  if (!canPlaySide(tile, ends, side)) return null;
  if (side === "left") {
    const other = tile[0] === ends[0] ? tile[1] : tile[0];
    return { chain: [[other, ends[0]] as Tile, ...chain], ends: [other, ends[1]] as [number, number] };
  }
  const other = tile[0] === ends[1] ? tile[1] : tile[0];
  return { chain: [...chain, [ends[1], other] as Tile], ends: [ends[0], other] as [number, number] };
}

/** Seat holding the highest double, else the heaviest tile. */
export function dominoOpener(hands: Record<string, Tile[]>): number {
  let best = -1, seat = Number(Object.keys(hands)[0]);
  for (const [s, hand] of Object.entries(hands)) {
    for (const t of hand) {
      const v = t[0] === t[1] ? 100 + t[0] : t[0] + t[1];
      if (v > best) { best = v; seat = Number(s); }
    }
  }
  return seat;
}

export function dealDominoes(seats: number[]) {
  const deck = shuffle(dominoSet());
  const n = handSize(seats.length);
  const hands: Record<string, Tile[]> = {};
  seats.forEach((s, i) => { hands[s] = deck.slice(i * n, i * n + n); });
  return { hands, pile: deck.slice(seats.length * n) };
}

/** Round result: winner seat (null = tie on a blocked game) and the points they score. */
export function dominoRoundResult(hands: Record<string, Tile[]>, seats: number[], emptiedBy: number | null) {
  if (emptiedBy !== null) {
    const pts = seats.filter((s) => s !== emptiedBy).reduce((sum, s) => sum + pips(hands[s] ?? []), 0);
    return { winner: emptiedBy, points: pts, blocked: false };
  }
  let low = Infinity, winners: number[] = [];
  for (const s of seats) {
    const p = pips(hands[s] ?? []);
    if (p < low) { low = p; winners = [s]; } else if (p === low) winners.push(s);
  }
  if (winners.length !== 1) return { winner: null, points: 0, blocked: true };
  const w = winners[0];
  const pts = seats.filter((s) => s !== w).reduce((sum, s) => sum + pips(hands[s] ?? []), 0);
  return { winner: w, points: pts, blocked: true };
}
