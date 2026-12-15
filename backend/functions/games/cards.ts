// Card games rules: « 8 américain » (crazy_eights, 52 cards) and Nova Color (novacolor, 108 cards, original design).
// Cards are short strings:
//   crazy_eights: rank + suit, e.g. "7H", "10S", "QD", "AC" (suits S H D C)
//   novacolor:    color + value, e.g. "C7", "PS" (skip), "MR" (reverse), "AD" (+2); wilds "W" and "W4"
//                 colors C (cyan) P (pink) M (mint) A (amber)
import { shuffle } from "./rules.ts";

export type CardGame = "crazy_eights" | "novacolor";
export const SUITS = ["S", "H", "D", "C"];
export const RANKS = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"];
export const NC_COLORS = ["C", "P", "M", "A"];
export const NC_VALUES = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "S", "R", "D"];

export function deckFor(game: CardGame): string[] {
  const out: string[] = [];
  if (game === "crazy_eights") {
    for (const s of SUITS) for (const r of RANKS) out.push(r + s);
    return out;
  }
  for (const c of NC_COLORS) {
    out.push(c + "0");
    for (const v of NC_VALUES.slice(1)) out.push(c + v, c + v);
  }
  for (let i = 0; i < 4; i++) out.push("W", "W4");
  return out;
}

export function isWild(game: CardGame, card: string): boolean {
  return game === "crazy_eights" ? rankOf(game, card) === "8" : card[0] === "W";
}

/** Suit (crazy eights) or color (nova color); "" for a Nova wild. */
export function colorOf(game: CardGame, card: string): string {
  if (game === "crazy_eights") return card.slice(-1);
  return card[0] === "W" ? "" : card[0];
}

export function rankOf(game: CardGame, card: string): string {
  return game === "crazy_eights" ? card.slice(0, -1) : card[0] === "W" ? card : card.slice(1);
}

export function validCard(game: CardGame, card: unknown): card is string {
  return typeof card === "string" && deckFor(game).includes(card);
}

export function validColor(game: CardGame, color: unknown): color is string {
  return typeof color === "string" && (game === "crazy_eights" ? SUITS : NC_COLORS).includes(color);
}

/** Playable on `top` when the active color/suit is `color`. */
export function canPlay(game: CardGame, card: string, top: string, color: string): boolean {
  if (isWild(game, card)) return true;
  if (colorOf(game, card) === color) return true;
  if (game === "novacolor" && top[0] === "W") return false;
  return rankOf(game, card) === rankOf(game, top);
}

export function hasPlayable(game: CardGame, hand: string[], top: string, color: string): boolean {
  return hand.some((c) => canPlay(game, c, top, color));
}

export function cardPoints(game: CardGame, card: string): number {
  const r = rankOf(game, card);
  if (game === "crazy_eights") {
    if (r === "8") return 50;
    if (r === "A") return 1;
    if (r === "J" || r === "Q" || r === "K") return 10;
    return Number(r);
  }
  if (r === "W" || r === "W4") return 50;
  if (r === "S" || r === "R" || r === "D") return 20;
  return Number(r);
}

export const handPoints = (game: CardGame, hand: string[]) => hand.reduce((s, c) => s + cardPoints(game, c), 0);

export function handSizeFor(game: CardGame, players: number): number {
  return game === "crazy_eights" && players > 2 ? 5 : 7;
}

/** A card that can open the discard pile: no 8 for crazy eights, a number for Nova Color. */
function goodOpener(game: CardGame, card: string): boolean {
  if (game === "crazy_eights") return rankOf(game, card) !== "8";
  return /^[CPMA][0-9]$/.test(card);
}

export function dealCards(game: CardGame, seats: number[]) {
  let deck = shuffle(deckFor(game));
  const n = handSizeFor(game, seats.length);
  const hands: Record<string, string[]> = {};
  seats.forEach((s, i) => { hands[s] = deck.slice(i * n, i * n + n); });
  deck = deck.slice(seats.length * n);
  const idx = deck.findIndex((c) => goodOpener(game, c));
  const top = deck.splice(idx, 1)[0];
  return { hands, pile: shuffle(deck), top };
}

/** Moves the discard pile (minus the top card) back under the draw pile when it is empty. */
export function refill(pile: string[], discard: string[]) {
  if (pile.length > 0 || discard.length <= 1) return { pile, discard };
  const top = discard[discard.length - 1];
  return { pile: shuffle(discard.slice(0, -1)), discard: [top] };
}

/** Round result: the player who emptied their hand scores everyone else's cards; on a blocked
 *  round, the lowest hand wins (null on a tie). */
export function cardRoundResult(game: CardGame, hands: Record<string, string[]>, seats: number[], emptiedBy: number | null) {
  const total = (w: number) => seats.filter((s) => s !== w).reduce((sum, s) => sum + handPoints(game, hands[s] ?? []), 0);
  if (emptiedBy !== null) return { winner: emptiedBy, points: total(emptiedBy), blocked: false };
  let low = Infinity, winners: number[] = [];
  for (const s of seats) {
    const p = handPoints(game, hands[s] ?? []);
    if (p < low) { low = p; winners = [s]; } else if (p === low) winners.push(s);
  }
  if (winners.length !== 1) return { winner: null, points: 0, blocked: true };
  return { winner: winners[0], points: total(winners[0]), blocked: true };
}
