/*
 * The roads as shapes, for the two layouts (layout.ts). The way you are on is in ink, all the others gray. One rule: a
 * filled road has a plan; one that is only edged (gray between two lines of ink, or two gray lines) has none yet.
 * Numbers in, path data out.
 */
import { tip, WEEK, type MarkAt, type OpenPlan, type RestPlan } from "./layout";
import { between, cut, lengths, reach, ribbon, spot, straight, way, type Point, type Width } from "./road";

/** What a shape is filled with: a gray road, the edges of an empty one, ink, or the page itself. */
export type Tone = "road" | "edge" | "ink" | "page";
export type Shape = { d: string; tone: Tone };

/** The edge of an empty road. */
const EDGE = 1.5;
/** A filled piece after a gap shows from this length on (a shorter one would be a blot). */
const PIECE = 40;
const shape = (d: string, tone: Tone): Shape[] => (d ? [{ d, tone }] : []);
/** Empty roads, as one: where they meet, they open into each other. */
const hollow = (lines: Point[][], width: Width, edge: Tone): Shape[] => [
  ...shape(lines.map((p) => ribbon(p, width)).join(""), edge),
  ...shape(lines.map((p) => ribbon(p, (y) => width(y) - 2 * EDGE)).join(""), edge === "ink" ? "road" : "page"),
];
const filled = (lines: Point[][], width: Width, tone: Tone) => shape(lines.map((p) => ribbon(p, width)).join(""), tone);

const r2 = (v: number) => Math.round(v * 100) / 100;
/** A dot, and a diamond, as paths. */
const dot = (x: number, y: number, r: number) => `M${r2(x - r)} ${r2(y)}a${r2(r)} ${r2(r)} 0 1 0 ${r2(2 * r)} 0a${r2(r)} ${r2(r)} 0 1 0 ${r2(-2 * r)} 0Z`;
export const diamond = (x: number, y: number, r: number) => `M${r2(x)} ${r2(y - r)}l${r2(r)} ${r2(r)}l${r2(-r)} ${r2(r)}l${r2(-r)} ${r2(-r)}Z`;

/** The way of the goal that is lit, by the days ahead: how far off the goal is, where nothing is planned, its steps and what is in the way. */
export type Route = {
  /** Which of the goals, the nearest first. */
  i: number;
  days: number | null;
  /** How far off the next step is, the one with the big ring, when it is a step to this goal. */
  next: number | null;
  empty: { from: number; to: number | null }[];
  /** Pointed at: its steps and what is in the way show, and every piece of it with a plan (else only the first one). */
  lit: boolean;
  stops: number[];
  snags: number[];
};

/** Every goal's road at rest. `planned`: whether each has any step ahead. */
export function restRoads(p: RestPlan, planned: boolean[], route: Route | null): { gray: Shape[]; ink: Shape[]; signs: string } {
  const { X, end } = p.F;
  const line = (i: number, from: number) => way(X, from, p.signs[i].y, tip(end, p.road(p.signs[i].y)), p.turn(p.signs[i].y));
  /** Where a goal's road leaves the main one. */
  const exit = (i: number) => p.signs[i].y + p.turn(p.signs[i].y);
  const last = planned.lastIndexOf(true);
  const full = planned.flatMap((on, i) => (on ? [line(i, i === last ? p.yNext : exit(i) + 2)] : []));
  const top = p.signs.length - 1;
  const bare = planned.flatMap((on, i) => (on ? [] : [line(i, i === top ? (last < 0 ? p.yNext : exit(last)) : exit(i) + 2)]));
  // The main road goes on, empty, to the farthest goal.
  const gray = [...hollow(bare, p.road, "edge"), ...filled(full, p.road, "road")];

  // No goal at all: the road ahead is open.
  if (!route) return { gray, ink: hollow([straight(X, p.yYou, -20)], p.road, "ink"), signs: "" };

  const line0 = line(route.i, p.yYou);
  const len = lengths(line0);
  const all = len[len.length - 1];
  /** The next step's ring, along the way. From just over it to the road's end run the days after it (after today, when it is another goal's). */
  const ring = p.yYou - p.yNext;
  const from = ring + p.F.ring + 12;
  const base = reach(route.next ?? 0);
  const far = route.days === null ? 1 : reach(Math.max((route.next ?? 0) + 1, route.days));
  const along = (days: number) => from + between((reach(days) - base) / (far - base), 0, 1) * (all - from - 6);

  // Its steps, and what is in the way: each one shows by itself, also when their days are close.
  const size = (l: number) => Math.max(1.2, p.road(spot(line0, len, l)[1]) * 0.19);
  const half = (l: number) => p.road(spot(line0, len, l)[1]) * 0.5 + 3.5;
  const snags = route.snags.map(along);
  const places = apart(
    route.stops.map((d) => ({ at: along(d), r: size(along(d)) })),
    snags.map((l) => ({ at: l, r: half(l) + 0.5 })),
    all - 6,
  );
  const stops = route.stops.flatMap((day, i) => (places[i] === null ? [] : [{ day, l: places[i], r: size(places[i]) }]));

  // The pieces with a plan, from you on, between its empty stretches: their days, and from where to where they go.
  const pieces: { since: number; until: number; a: number; b: number }[] = [];
  let at: { since: number; a: number } | null = { since: 0, a: 0 };
  for (const e of route.empty) {
    if (route.next !== null && e.to !== null && e.to < route.next) {
      // Before the next step itself: the plan begins with it.
      at = { since: e.to + 1, a: ring };
      continue;
    }
    // Nothing planned from the start: only the piece from you to the ring is filled.
    if (at) pieces.push({ ...at, until: e.from - 1, b: e.from <= 1 ? ring : along(e.from - 0.5) });
    // (Up to the goal itself: nothing follows.)
    at = e.to === null || (route.days !== null && e.to >= route.days) ? null : { since: e.to + 1, a: along(e.to + 0.5) };
  }
  if (at && at.a < all - 4) pieces.push({ ...at, until: Infinity, b: all });
  const within = (day: number, x: { since: number; until: number }) => day >= x.since && day <= x.until;
  // (Each goes a little past its own steps, wherever they came to stand.)
  for (const x of pieces)
    for (const s of stops)
      if (within(s.day, x)) {
        x.a = Math.min(x.a, s.l - s.r - 3);
        x.b = Math.max(x.b, s.l + s.r + 3);
      }
  const shown = pieces.filter(({ a, b }, i) => !i || (route.lit && b - a >= PIECE));
  const ink = route.empty.length ? [...hollow([line0], p.road, "ink"), ...filled(shown.map(({ a, b }) => piece(line0, a, b)), p.road, "ink")] : filled([line0], p.road, "ink");

  // The steps are holes in the ink, and ink where the road is empty round them.
  const dots = (on: boolean) =>
    stops
      .filter((s) => (!route.empty.length || shown.some((x) => within(s.day, x))) === on)
      .map(({ l, r }) => dot(...spot(line0, len, l), r))
      .join("");
  const signs = snags.map((l) => diamond(...spot(line0, len, l), half(l))).join("");
  return { gray, ink: [...ink, ...shape(dots(true), "page"), ...shape(dots(false), "ink")], signs };
}

/** Between two things on a road, at least this much of it. */
const AIR = 2;
/**
 * Where dots stand along a road (each `at` a length of it, the nearest first) so that every one shows by itself: as near
 * to its own place as the one before it and what stands on the road already (`fixed`) allow, and none past `end`. A dot
 * there is no room for has no place (null).
 */
export function apart(dots: { at: number; r: number }[], fixed: { at: number; r: number }[], end: number): (number | null)[] {
  /** The nearest place from `at` on (`dir` -1: back from it) that is clear of what stands there already. */
  const clear = (at: number, r: number, dir: 1 | -1) => {
    for (const f of [...fixed].sort((p, q) => (p.at - q.at) * dir)) if (Math.abs(at - f.at) < f.r + r + AIR) at = f.at + dir * (f.r + r + AIR);
    return at;
  };
  const out: number[] = [];
  dots.forEach(({ at, r }, i) => out.push(clear(i ? Math.max(at, out[i - 1] + dots[i - 1].r + r + AIR) : at, r, 1)));
  // Too far on at the end of the road: they move back together, as far as they must.
  let max = end;
  for (let i = out.length - 1; i >= 0 && out[i] > max; i--) {
    out[i] = clear(max, dots[i].r, -1);
    max = out[i] - dots[i].r - AIR - (dots[i - 1]?.r ?? 0);
  }
  const first = Math.min(dots[0]?.at ?? 0, end);
  return out.map((l) => (l < first - 0.01 ? null : l));
}

/** The road behind you, with a way off it to every goal reached. */
export function pastRoads(p: RestPlan): Shape[] {
  if (p.yBack === null) return [];
  const { X, end } = p.F;
  return filled([straight(X, p.yBack, p.yYou), ...p.won.map((y) => way(X, y + p.off + 2, y, end - 8, p.off))], p.back, "road");
}

/**
 * The way a goal reached (which of them, the latest first) came along, pointed at: from the first week something was done
 * for it up to its own turn, with a hole for every such week. `weeks`: how many weeks ago they were; `at`: the one it was
 * reached in.
 */
export function cameRoad(p: RestPlan, i: number, weeks: number[], at: number): Shape[] {
  const { X, end } = p.F;
  const y = p.won[i];
  const first = Math.max(at, ...weeks);
  const from = Math.max(y + p.off + 2, p.yPast + first * WEEK);
  const line = way(X, from, y, end - 8, p.off);
  const len = lengths(line);
  // Each where that week is on the road; the last ones, in the turn, as far along as they are in time.
  const holes = weeks.map((w) => spot(line, len, Math.max(0, Math.min(from - (p.yPast + Math.max(w, at) * WEEK), ((first - Math.max(w, at)) / Math.max(1, first - at)) * (from - y)))));
  return [...filled([line], p.back, "ink"), ...shape(holes.map(([x, v]) => dot(x, v, weekDot(p, v))).join(""), "page")];
}
/** A week's dot on the road behind you, at a height. */
export const weekDot = (p: RestPlan, y: number) => Math.max(1.4, p.back(y) * 0.2);

/** A piece of a line, from one length along it to another. */
function piece(line: Point[], a: number, b: number): Point[] {
  const head = cut(line, b);
  if (a <= 0) return head;
  const len = lengths(head);
  return [spot(head, len, a), ...head.filter((_, i) => len[i] > a)];
}

/** What stands on an opened goal's way, for its roads. */
type OnWay = { kind: "step" | "idea" | "gap" | "snag" | "other" | "goal"; days: number | null };

/** The opened goal's way in full, and the other goals' roads leaving it. */
export function openRoads(
  p: OpenPlan,
  marks: OnWay[],
  {
    empty,
    next,
    planned,
    beyond,
    before,
  }: {
    /** Its stretches with nothing planned; and how far off the next step is (null: it has none). */
    empty: { from: number; to: number | null }[];
    next: number | null;
    /** Of the lines ahead: whether that goal has any step planned. */
    planned: Map<number, boolean>;
    /** There are goals after this one; and steps behind you that aren't shown: the road goes on there. */
    beyond: boolean;
    before: boolean;
  },
) {
  const { X, end, phone } = p.F;
  const at = (i: number): MarkAt => p.marks[i];
  const g = marks.findIndex((x) => x.kind === "goal");
  const goal = at(g);
  const thin = phone ? 5 : 6;
  const round = 22;
  const foot = goal.y + p.turn;

  // The other goals: a thin road each, off the main one.
  const others = marks.flatMap((x, i) => (x.kind === "other" ? [{ y: at(i).y, on: planned.get(i) ?? true, beyond: i > g }] : []));
  const lastOn = others.filter((o) => o.beyond && o.on).at(-1);
  const lastBeyond = others.filter((o) => o.beyond).at(-1);
  const leave = (o: { y: number }, from: number) => way(X, from, o.y, tip(end, thin), round);
  const grayOnes = others.filter((o) => o.on).map((o) => leave(o, o === lastOn ? foot : o.y + round + 2));
  const bareOnes = others.filter((o) => !o.on).map((o) => leave(o, o === lastBeyond ? (lastOn ? lastOn.y + round : foot) : o.y + round + 2));
  // On a phone the other goals have no line of their own: the road only goes on, when there is more of it.
  if (phone && beyond) grayOnes.push(straight(X, foot, -20));
  const gray = [...hollow(bareOnes, () => thin, "edge"), ...filled(grayOnes, () => thin, "road")];

  // The way itself: filled as far as there is a plan, empty where there is none.
  const to = tip(end, p.road(goal.y));
  const main = way(X, p.yYou, goal.y, to, p.turn);
  let ink: Shape[];
  if (!empty.length) ink = filled([main], p.road, "ink");
  else {
    // The plan reaches a little past a step on either side of it (on a phone the lines are nearer to each other).
    const own = marks.flatMap((x, i) => (x.kind === "step" ? [{ days: x.days!, y: at(i).y, r: phone ? 18 : 24 }] : []));
    const steps = (next === null ? own : [...own, { days: next, y: p.yNext, r: p.F.ring + (phone ? 8 : 14) }]).sort((a, b) => a.days - b.days || b.y - a.y);
    const parts: Point[][] = [];
    let from: number | null = p.yYou;
    for (const e of empty) {
      const before = steps.filter((s) => s.days < e.from).at(-1);
      // (No step at all: the piece from you to the ring that makes one.)
      const stop = before ? before.y - before.r : next === null ? p.yNext : null;
      if (from !== null && stop !== null && from > stop) parts.push(straight(X, from, stop));
      const after = e.to === null ? undefined : steps.find((s) => s.days > e.to!);
      from = after ? after.y + after.r : null;
    }
    if (from !== null) parts.push(way(X, from, goal.y, to, p.turn));
    ink = [...hollow([main], p.road, "ink"), ...filled(parts, p.road, "ink")];
  }
  const signs = marks.flatMap((x, i) => (x.kind === "snag" ? [diamond(X, at(i).y, phone ? 9.5 : 10.5)] : [])).join("");
  const ideas = marks.flatMap((x, i) => (x.kind === "idea" ? [at(i).y] : []));
  const back = p.behind.length ? ribbon(straight(X, before ? p.height + 20 : p.behind[p.behind.length - 1].y, p.yYou), () => 5) : "";
  return { gray: [...shape(back, "road"), ...gray], ink, signs, ideas };
}
