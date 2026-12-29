/*
 * The first screen's thirty pieces (Pieces.tsx): where each of them stands in every one of the five things they show, and
 * how it goes from one to the next. They are all one shape, a line with round ends: a bar of sound, a task, a day, a minute.
 */
import { bezier, clamp } from "../sky/noise";

/** Where a piece is (its middle), how large, how far turned (degrees), and how much ink is in it (0: the pale of what is still to come). */
export type Piece = { x: number; y: number; w: number; h: number; turn: number; ink: number };
/** The stage, in its own units. `narrow`: a phone's. */
export type Stage = { W: number; H: number; narrow: boolean };

export const COUNT = 30;
export const WIDE: Stage = { W: 1080, H: 300, narrow: false };
export const NARROW: Stage = { W: 358, H: 236, narrow: true };

const each = Array.from({ length: COUNT }, (_, i) => i);
const MIDDLE = (COUNT - 1) / 2;

// ── A voice ──

/** How loud it is at `t` (s): syllables, in phrases, with a breath between them. */
const loud = (t: number) => {
  const phrase = 0.5 + 0.5 * Math.sin(t * 1.35 - 0.3);
  const syllable = 0.5 + 0.5 * Math.sin(t * 4.9 + 1.4 * Math.sin(t * 1.9));
  return (0.46 + 0.62 * phrase) * (0.5 + 0.56 * syllable);
};
/** The sound goes out from the middle, and every bar has a height of its own. `near`: how close the pointer is to it (0…1). */
export const voice = (i: number, t: number, { W, H, narrow }: Stage, near = 0): Piece => {
  const far = Math.abs(i - MIDDLE) / MIDDLE;
  const w = narrow ? 5.6 : 16;
  const own = 0.62 + 0.38 * Math.sin(i * 2.399 + t * 2.1) * Math.sin(i * 1.13 + 0.7);
  const high = (0.12 + 0.88 * Math.cos((far * Math.PI) / 2.12)) * own * loud(t - far * 0.55);
  return { x: W / 2 + (i - MIDDLE) * (narrow ? 12.1 : 36), y: H / 2, w, h: w + (H - 12 - w) * clamp(high + near * 0.34, 0, 1), turn: 0, ink: 1 };
};

// ── The week ──

/** The tasks of its seven days, today in the middle; and once the three that are too many have moved. */
const DAYS = [3, 4, 5, 9, 4, 3, 2];
const placed = DAYS.flatMap((n, day) => Array.from({ length: n }, (_, row) => ({ day, row })));
const moves = new Map([
  [18, { day: 4, row: 4 }],
  [19, { day: 5, row: 3 }],
  [20, { day: 6, row: 2 }],
]);
export const dayAt = (day: number, { W, narrow }: Stage) => W / 2 + (day - 3) * (narrow ? 52.4 : 150);
const task = ({ day, row }: { day: number; row: number }, stage: Stage, ink: number): Piece => {
  const [w, h, step] = stage.narrow ? [42, 11, 17] : [112, 19, 28];
  return { x: dayAt(day, stage), y: stage.H - (stage.narrow ? 36 : 42) - h / 2 - row * step, w, h, turn: 0, ink };
};
export const week = (i: number, _: number, stage: Stage) => task(placed[i], stage, 1);
export const lighter = (i: number, _: number, stage: Stage) => task(moves.get(i) ?? placed[i], stage, moves.has(i) ? 1 : 0);

// ── A goal, day by day ──

/** Which place each piece takes: the ones on the left go to the places on the left, so that none cross. */
const byX = (at: (n: number) => { x: number; y: number }) => [...each].sort((a, b) => at(a).x - at(b).x || at(a).y - at(b).y);
const pair = (from: (n: number) => { x: number; y: number }, to: (n: number) => { x: number; y: number }) => {
  const places = byX(to);
  const out: number[] = [];
  byX(from).forEach((piece, k) => (out[piece] = places[k]));
  return out;
};
const cell = (n: number, { W, H, narrow }: Stage) => {
  const [across, d, dx, dy] = narrow ? [6, 38, 59, 48] : [10, 62, 102, 94];
  const down = COUNT / across;
  return { x: W / 2 + ((n % across) - (across - 1) / 2) * dx, y: H / 2 + (Math.floor(n / across) - (down - 1) / 2) * dy, w: d, h: d };
};
const cells = new Map([WIDE, NARROW].map((s) => [s, pair((n) => lighter(n, 0, s), (n) => cell(n, s))]));
/** Eleven days are behind; the others fill, one after another. */
export const goal = (i: number, t: number, stage: Stage): Piece => {
  const n = cells.get(stage)![i];
  return { ...cell(n, stage), turn: 0, ink: n < 11 ? 1 : clamp((t - 0.7 - (n - 11) * 0.11) / 0.35, 0, 1) };
};

// ── One thing, for a while ──

const minute = (n: number, { W, H, narrow }: Stage) => {
  const [long, wide] = narrow ? [28, 9] : [38, 11];
  const r = H / 2 - long / 2 - 2;
  const a = (n / COUNT) * 2 * Math.PI;
  // (turned half round it is the same: it never has to turn by more than a quarter)
  return { x: W / 2 + r * Math.sin(a), y: H / 2 - r * Math.cos(a), w: wide, h: long, turn: ((n * 12 + 90) % 180) - 90 };
};
const minutes = new Map([WIDE, NARROW].map((s) => [s, pair((n) => goal(n, 0, s), (n) => minute(n, s))]));
/** The five minutes that have gone are pale. */
export const focus = (i: number, t: number, stage: Stage): Piece => {
  const n = minutes.get(stage)![i];
  return { ...minute(n, stage), ink: n < 5 ? 1 - clamp((t - 0.2 - n * 0.16) / 0.5, 0, 1) : 1 };
};

// ── From one to the next ──

const go = bezier(0.5, 0, 0.16, 1);
const part = (p: number, from: number, to: number) => go(clamp((p - from) / (to - from), 0, 1));
const mix = (a: number, b: number, k: number) => a + (b - a) * k;

/** A piece on its way, `p` of it behind it: it draws together into a dot, goes over, and opens into what it is there. */
export function between(a: Piece, b: Piece, p: number, { narrow }: Stage): Piece {
  if (p <= 0) return a;
  if (p >= 1) return b;
  const k = part(p, 0.12, 0.86);
  const same = a.w === b.w && a.h === b.h;
  const dot = narrow ? 8 : 18;
  const shut = part(p, 0, 0.46);
  const open = part(p, 0.54, 1);
  const size = (m: number, n: number) => (same ? m : mix(mix(m, dot, shut), n, open));
  const far = Math.hypot(b.x - a.x, b.y - a.y);
  return {
    x: mix(a.x, b.x, k),
    y: mix(a.y, b.y, k) - Math.sin(Math.PI * k) * Math.min(narrow ? 18 : 46, far * (same ? 0.22 : 0.1)),
    w: size(a.w, b.w),
    h: size(a.h, b.h),
    turn: mix(a.turn, b.turn, k),
    ink: mix(a.ink, b.ink, part(p, 0.05, 0.6)),
  };
}

/** When a piece sets off (ms): the middle first. */
export const late = (i: number, to: number) => (to === 2 ? (i > 17 && i < 21 ? (20 - i) * 150 + 250 : 0) : Math.abs(i - MIDDLE) * 22);
