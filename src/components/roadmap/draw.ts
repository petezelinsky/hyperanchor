/*
 * The roads as shapes. The way you are on is in ink, and so is the one pointed at or open; all the others are gray. One
 * rule: a filled road has a plan; one that is only edged (gray between two lines of ink, or two gray lines) has none yet.
 * Numbers in, path data out: drawn anew at every step of a zoom.
 */
import { tip, WEEK, type Frame, type Plan, type View } from "./layout";
import { between, cut, lengths, mix, ribbon, spot, straight, way, type Point, type Width } from "./road";

/** What a shape is filled with: a gray road, the edges of an empty one, ink, or the page itself. */
export type Tone = "road" | "edge" | "ink" | "page";
/** (`o`: how much of it shows, all of it when nothing is said.) */
export type Shape = { d: string; tone: Tone; o?: number };

/** The edge of an empty road. */
const EDGE = 1.5;
const shape = (d: string, tone: Tone, o = 1): Shape[] => (d && o > 0 ? [{ d, tone, o }] : []);
/** Empty roads, as one: where they meet, they open into each other. */
const hollow = (lines: Point[][], width: Width, edge: Tone): Shape[] => [
  ...shape(lines.map((p) => ribbon(p, width)).join(""), edge),
  ...shape(lines.map((p) => ribbon(p, (y) => width(y) - 2 * EDGE)).join(""), edge === "ink" ? "road" : "page"),
];
const filled = (lines: Point[][], width: Width, tone: Tone, o = 1) => shape(lines.map((p) => ribbon(p, width)).join(""), tone, o);

const r2 = (v: number) => Math.round(v * 100) / 100;
const dot = (x: number, y: number, r: number) => `M${r2(x - r)} ${r2(y)}a${r2(r)} ${r2(r)} 0 1 0 ${r2(2 * r)} 0a${r2(r)} ${r2(r)} 0 1 0 ${r2(-2 * r)} 0Z`;
const diamond = (x: number, y: number, r: number) => `M${r2(x)} ${r2(y - r)}L${r2(x + r)} ${r2(y)} ${r2(x)} ${r2(y + r)} ${r2(x - r)} ${r2(y)}Z`;

/** A goal ahead, for its road: the height of its name, and whether it has any step planned. */
export type Sign = { y: number; planned: boolean };
/** The way in ink. */
export type Route = {
  /** Which of the goals, the nearest first. */
  i: number;
  /** Its own steps: their days and heights, the nearest first; and whether the first of them is the next step (the big ring). */
  own: { days: number; y: number }[];
  first: boolean;
  /** Where it has nothing planned. */
  empty: { from: number; to: number | null }[];
  /** How much of its later pieces with a plan shows (0: only the one you are on). */
  later: number;
};

/** The way to a goal at that height, from another height of the road on. */
const wayTo = (v: View, y: number, from: number) => way(v.F.X, from, y, tip(v.F.end, v.road(y)), v.turn(y));

/** Every goal's road in gray, the same whichever is looked at. `signs`: the nearest first. */
export function roadsAhead(v: View, signs: Sign[]): Shape[] {
  if (!signs.length) return [];
  const line = (i: number, from: number) => wayTo(v, signs[i].y, from);
  /** Where a goal's road leaves the main one. */
  const exit = (i: number) => signs[i].y + v.turn(signs[i].y);
  const planned = signs.map((s) => s.planned);
  const last = planned.lastIndexOf(true);
  const full = planned.flatMap((on, i) => (on ? [line(i, i === last ? v.next : exit(i) + 2)] : []));
  const top = signs.length - 1;
  const bare = planned.flatMap((on, i) => (on ? [] : [line(i, i === top ? (last < 0 ? v.next : exit(last)) : exit(i) + 2)]));
  // The main road goes on, empty, to the farthest goal.
  return [...hollow(bare, v.road, "edge"), ...filled(full, v.road, "road")];
}

/** The way to one goal, in ink: its edges all along it, and the pieces with a plan (null: no goal at all, the road ahead is
 *  open). One way over another: all the edges first, then all the pieces, so what is planned on either is filled. */
export function roadTo(v: View, signs: Sign[], route: Route | null): { edge: Shape[]; ink: Shape[] } {
  const { X, ring } = v.F;
  if (!route || !signs[route.i]) return { edge: hollow([straight(X, v.you, -20)], v.road, "ink"), ink: [] };
  const all = wayTo(v, signs[route.i].y, v.you);
  if (!route.empty.length) return { edge: [], ink: filled([all], v.road, "ink") };
  const len = lengths(all);
  const end = len[len.length - 1];
  /** How far along it a height is (over the turn, none of its steps stands). */
  const along = (y: number) => between(v.you - y, 0, end);
  const big = along(v.next);
  // The plan reaches a little past a step on either side of it.
  const past = (s: { y: number }) => (s.y === v.next ? ring + 12 : mix(5, 16, Math.min(1, v.z)));
  const pieces: [number, number][] = [];
  let from: number | null = 0;
  for (const e of route.empty) {
    const before = route.own.filter((s) => s.days < e.from).at(-1);
    const after = e.to === null ? undefined : route.own.find((s) => s.days > e.to!);
    // Nothing planned from the start: only the piece from you to the ring is filled, or, when that is its own first step
    // and it is far off, none at all before it.
    if (from !== null && (before || !route.first)) pieces.push([from, before ? along(before.y) + past(before) : big]);
    from = after ? along(after.y) - (after.y === v.next ? 0 : past(after)) : null;
  }
  if (from !== null) pieces.push([from, end]);
  const parts = pieces.filter(([a, b]) => b - a > 1).map(([a, b]) => ({ line: piece(all, a, b), o: a <= big ? 1 : route.later * between((b - a - 8) / 16, 0, 1) }));
  return {
    edge: hollow([all], v.road, "ink"),
    ink: [...filled(parts.filter((x) => x.o === 1).map((x) => x.line), v.road, "ink"), ...parts.flatMap((x) => (x.o < 1 ? filled([x.line], v.road, "ink", x.o) : []))],
  };
}

/** Of these heights, the ones with room between them, the nearest first; `others` have theirs already. */
function apart(heights: number[], gap: number, others: number[] = [], clear = 0) {
  const kept: number[] = [];
  for (const y of [...heights].sort((a, b) => b - a)) if (kept.every((k) => Math.abs(k - y) >= gap) && others.every((o) => Math.abs(o - y) >= clear)) kept.push(y);
  return kept;
}

/** What stands on the way pointed at, seen from afar: a hole in the road for every step, a diamond for what is in the way
 *  (their heights); what is in the way comes first where there isn't room for both. And behind you, the weeks with
 *  something done for it. */
export function signsOn(v: View, steps: number[], snags: number[], weeks: number[]): Shape[] {
  const marks = apart(snags, 13);
  return [
    ...shape(weeks.map((y) => dot(v.F.X, y, weekDot(v, y))).join(""), "ink"),
    ...shape(apart(steps, 9, marks, 10.5).map((y) => dot(v.F.X, y, 3.1)).join(""), "page"),
    ...shape(marks.map((y) => diamond(v.F.X, y, 5.6)).join(""), "ink"),
    ...shape(marks.map((y) => diamond(v.F.X, y, 4)).join(""), "page"),
  ];
}

/** The ways off the road behind you, to the goals reached: where the sign of one stands. */
export const wonAt = (F: Frame) => F.end - (F.phone ? 7 : 8);
const offTo = (v: View, y: number, from: number) => way(v.F.X, from, y, wonAt(v.F), v.off);

/** The road behind you, with a way off it to every goal reached (their heights, the latest first). */
export function roadsBehind(v: View, won: number[]): Shape[] {
  if (v.back - v.you < 1) return [];
  return filled([straight(v.F.X, v.back, v.you), ...won.map((y) => offTo(v, y, y + v.off + 2))], v.gone, "road");
}

/**
 * The way a goal reached came along, pointed at: from the first step done for it up to its own turn, seen from afar with
 * a hole for every week with one (`steps`: their heights).
 */
export function roadCame(v: View, y: number, steps: number[]): Shape[] {
  const line = offTo(v, y, Math.max(y + v.off + 2, ...steps));
  const holes = v.z < 0.5 ? [...new Set(steps.map(Math.round))].filter((s) => s > y + v.off) : [];
  return [...filled([line], v.gone, "ink"), ...shape(holes.map((s) => dot(v.F.X, s, weekDot(v, s))).join(""), "page")];
}
/** A week's dot on the road behind you, at a height. */
export const weekDot = (v: View, y: number) => Math.max(1.4, v.gone(y) * 0.2);
/** Where a week behind you is, seen from afar. */
export const weekY = (p: Plan, v: View, ago: number) => v.you + p.past + ago * WEEK;

/** A piece of a line, from one length along it to another. */
function piece(line: Point[], a: number, b: number): Point[] {
  const head = cut(line, b);
  if (a <= 0) return head;
  const len = lengths(head);
  return [spot(head, len, a), ...head.filter((_, i) => len[i] > a)];
}
