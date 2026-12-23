/*
 * Where the Goals page puts things. On a computer the goals in progress stand on one grid, every card upright, whole
 * and the same size, between the two edges of the page; the goals reached lie on a shelf under it, a tile a goal, in
 * the same columns. On a phone the cards are a row to swipe and the tiles lie one above another.
 */

/** A card at full size: it keeps this shape, and is scaled as a whole. */
export const CARD_W = 300;
export const CARD_H = 424;
/** On the grid no card is narrower than this: as many stand in a row as fit at this width or more. */
const CARD_MIN = 255;
/** From the edge of the page to the first card and above the first row, and from one card to the next (goals.css has the same). */
export const SIDE = 16;
const TOP = 16;
const GAP = 12;
/** Phones: from one card to the next in the row, and at least this much of the next card in view. */
const RAIL_GAP = 10;
const EDGE = 40;
/** Phones: how many goals reached the shelf shows before Show all. */
export const PHONE_TILES = 3;

/** The grid: how many columns, how wide and tall a card is, and its size (1: full size). */
export type Grid = { cols: number; w: number; h: number; k: number };

/** The grid across `span` (the page from edge to edge): the cards fill each row, up to their full size. */
export function gridOf(span: number): Grid {
  const room = Math.max(0, span - 2 * SIDE);
  const cols = Math.max(1, Math.floor((room + GAP) / (CARD_MIN + GAP)));
  const w = Math.max(0, Math.min(CARD_W, (room - (cols - 1) * GAP) / cols));
  const k = w / CARD_W;
  return { cols, w, h: CARD_H * k, k };
}

/** Where card `i` stands on the grid: its top left corner, in the page's own coordinates, and its size. */
export const slotOf = (g: Grid, i: number) => ({ x: SIDE + (i % g.cols) * (g.w + GAP), y: TOP + Math.floor(i / g.cols) * (g.h + GAP), s: g.k });

/** Phones: a card's size in the row, full size unless the phone is too narrow to show the next card's edge beside it. */
export const railScale = (width: number) => Math.max(0, Math.min(1, (width - SIDE - RAIL_GAP - EDGE) / CARD_W));

export type Arrow = "ArrowLeft" | "ArrowRight" | "ArrowUp" | "ArrowDown";

/**
 * Where an arrow key goes from `i`, counting the cards on the grid first and then the tiles on the shelf, both in rows
 * of `cols`: ← and → to the one before or after, ↑ and ↓ to the one above or below, from the grid's last row down to
 * the shelf and back up. Where there is nothing that way, it stays.
 */
export function step(i: number, key: Arrow, cards: number, tiles: number, cols: number): number {
  const all = cards + tiles;
  if (key === "ArrowLeft") return Math.max(0, i - 1);
  if (key === "ArrowRight") return Math.min(all - 1, i + 1);
  const lastRow = (n: number) => Math.floor((n - 1) / cols);
  if (key === "ArrowDown") {
    if (i < cards) {
      // A row of cards below: the card under it, or the last one of that row if it is shorter.
      if (Math.floor(i / cols) < lastRow(cards)) return Math.min(i + cols, cards - 1);
      return tiles ? cards + Math.min(i % cols, Math.min(cols, tiles) - 1) : i;
    }
    const j = i - cards;
    return Math.floor(j / cols) < lastRow(tiles) ? cards + Math.min(j + cols, tiles - 1) : i;
  }
  if (i >= cards) {
    const j = i - cards;
    if (j >= cols) return i - cols;
    // Up from the shelf: the card above in the grid's last row, or that row's last card.
    const start = lastRow(cards) * cols;
    return cards ? start + Math.min(j, cards - 1 - start) : i;
  }
  return i >= cols ? i - cols : i;
}
