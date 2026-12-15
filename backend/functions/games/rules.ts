// Server-side rules for NovaGames rooms. Ported from the Swift game files so the online games
// play exactly like the local ones. Pure functions only: no I/O.

// ------------------------------------------------------------------ dice
export function rollDie(): number {
  const a = new Uint32Array(1);
  crypto.getRandomValues(a);
  return (a[0] % 6) + 1;
}

export function shuffle<T>(arr: T[]): T[] {
  const out = arr.slice();
  for (let i = out.length - 1; i > 0; i--) {
    const a = new Uint32Array(1);
    crypto.getRandomValues(a);
    const j = a[0] % (i + 1);
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}

// ------------------------------------------------------------------ Ludo (LudoRules)
// Progress: -1 base, 0…50 shared track, 51…55 home column, 56 finished.
export const LUDO_STARTS = [0, 13, 26, 39];
export const LUDO_SAFE = new Set([0, 13, 26, 39, 8, 21, 34, 47]);

export function ludoColors(count: number): number[] {
  return count === 2 ? [0, 2] : count === 3 ? [0, 1, 2] : [0, 1, 2, 3];
}

export function ludoAbsolute(seat: number, progress: number): number | null {
  if (progress < 0 || progress > 50) return null;
  return (LUDO_STARTS[seat] + progress) % 52;
}

export function ludoTarget(progress: number, roll: number): number | null {
  if (progress === -1) return roll === 6 ? 0 : null;
  if (progress === 56) return null;
  const t = progress + roll;
  return t <= 56 ? t : null;
}

export function ludoMovable(tokens: number[][], seat: number, roll: number): number[] {
  return [0, 1, 2, 3].filter((i) => ludoTarget(tokens[seat][i], roll) !== null);
}

export function ludoCaptures(tokens: number[][], seats: number[], seat: number, progress: number): [number, number][] {
  const a = ludoAbsolute(seat, progress);
  if (a === null || LUDO_SAFE.has(a)) return [];
  const out: [number, number][] = [];
  for (const s of seats) {
    if (s === seat) continue;
    for (let i = 0; i < 4; i++) if (ludoAbsolute(s, tokens[s][i]) === a) out.push([s, i]);
  }
  return out;
}

// ------------------------------------------------------------------ Snakes & Ladders
export const LADDERS: Record<number, number> = { 4: 14, 9: 31, 21: 42, 28: 84, 51: 67, 72: 91, 80: 99 };
export const SNAKES: Record<number, number> = { 17: 7, 54: 34, 62: 19, 64: 60, 87: 24, 93: 73, 95: 75, 98: 79 };

// ------------------------------------------------------------------ Checkers (CheckersRules)
// 1 / 2 = bottom man / king (moves up), -1 / -2 = top side. Captures mandatory, kings fly.
export type CheckersMove = { path: number[]; captured: number[] };
const DIRS = [[-1, -1], [-1, 1], [1, -1], [1, 1]];
const sideOf = (v: number) => (v > 0 ? 1 : v < 0 ? -1 : 0);
const inside = (r: number, c: number) => r >= 0 && r < 8 && c >= 0 && c < 8;

export function checkersInitial(): number[] {
  const b = new Array(64).fill(0);
  for (let r = 0; r < 8; r++) {
    for (let c = 0; c < 8; c++) {
      if ((r + c) % 2 !== 1) continue;
      if (r < 3) b[r * 8 + c] = -1;
      else if (r > 4) b[r * 8 + c] = 1;
    }
  }
  return b;
}

function checkersCaptures(b: number[], i: number, piece: number, path: number[], taken: number[], out: CheckersMove[]) {
  const r = Math.floor(i / 8), c = i % 8;
  const s = sideOf(piece);
  const king = Math.abs(piece) === 2;
  let found = false;
  for (const [dr, dc] of DIRS) {
    let k = 1;
    if (king) while (inside(r + dr * k, c + dc * k) && b[(r + dr * k) * 8 + c + dc * k] === 0) k++;
    const er = r + dr * k, ec = c + dc * k;
    if (!inside(er, ec)) continue;
    const e = er * 8 + ec;
    if (sideOf(b[e]) !== -s || taken.includes(e)) continue;
    let l = 1;
    while (inside(er + dr * l, ec + dc * l) && b[(er + dr * l) * 8 + ec + dc * l] === 0) {
      const land = (er + dr * l) * 8 + ec + dc * l;
      found = true;
      const nb = b.slice();
      nb[land] = piece;
      nb[i] = 0;
      checkersCaptures(nb, land, piece, [...path, land], [...taken, e], out);
      if (!king) break;
      l++;
    }
  }
  if (!found && path.length > 1) out.push({ path, captured: taken });
}

export function checkersMoves(b: number[], s: number): CheckersMove[] {
  const caps: CheckersMove[] = [];
  for (let i = 0; i < 64; i++) if (sideOf(b[i]) === s) checkersCaptures(b, i, b[i], [i], [], caps);
  if (caps.length) return caps;
  const out: CheckersMove[] = [];
  for (let i = 0; i < 64; i++) {
    if (sideOf(b[i]) !== s) continue;
    const r = Math.floor(i / 8), c = i % 8;
    const king = Math.abs(b[i]) === 2;
    for (const [dr, dc] of DIRS) {
      if (!king && dr !== -s) continue;
      let k = 1;
      while (inside(r + dr * k, c + dc * k) && b[(r + dr * k) * 8 + c + dc * k] === 0) {
        out.push({ path: [i, (r + dr * k) * 8 + c + dc * k], captured: [] });
        if (!king) break;
        k++;
      }
    }
  }
  return out;
}

export function checkersApply(b: number[], m: CheckersMove): number[] {
  const nb = b.slice();
  const piece = nb[m.path[0]];
  const to = m.path[m.path.length - 1];
  nb[m.path[0]] = 0;
  for (const x of m.captured) nb[x] = 0;
  let p = piece;
  const row = Math.floor(to / 8);
  if (piece === 1 && row === 0) p = 2;
  if (piece === -1 && row === 7) p = -2;
  nb[to] = p;
  return nb;
}

// ------------------------------------------------------------------ Memory
export const MEMORY_SYMBOLS = [
  "star.fill", "heart.fill", "bolt.fill", "moon.stars.fill", "flame.fill", "leaf.fill",
  "music.note", "gamecontroller.fill", "airplane", "globe.europe.africa.fill", "camera.fill", "crown.fill",
];
