/*
 * Where everything on the Roadmap stands. The road goes straight up from you: what is ahead stands on it by its days, a
 * goal at the end of a way of its own to the right; behind you, what got done. The page is looked at from as near as the
 * person likes: from afar (0) only the goals, nearer (1) every step and everything in the way on a line of its own,
 * close by (2) with what there is to know about each. Every thing has its place at those three, and in between it goes
 * in a straight line from one to the next: coming nearer is one smooth move.
 *
 * Only numbers and words here, measured by the `Measure` handed in: the page draws them, and a test can check them.
 */
import { between, mix, reach, type Width } from "./road";
import { LEAD, wrap, type Measure, type Setting } from "./type";

export type Frame = {
  /** The map's width, and the height of the window's part that shows it. */
  W: number;
  H: number;
  /** Narrow, as a phone is: no column of dates, a thumb's height for every line. */
  phone: boolean;
  /** The margin at the sides; the dates' right edge; the middle of the road; the left edge of the steps' names, and of the goals'; the right margin. */
  M: number;
  c1: number;
  X: number;
  step: number;
  c2: number;
  right: number;
  /** Where a goal's own way ends, just before its name. */
  end: number;
  /** The radius of the next step's ring, and of the arrow that is you. */
  ring: number;
};

/** Narrower than this, the map is a phone's. */
const NARROW = 620;

export function frameOf(W: number, H: number): Frame {
  if (W < NARROW) {
    const [M, X] = [20, 40];
    const c2 = X + 54;
    return { W, H, phone: true, M, c1: 0, X, step: X + 30, c2, right: W - M, end: c2 - 12, ring: 17 };
  }
  // The dates, the way to a goal and its name stand in the middle of the map together.
  const t = between((W - NARROW) / 420, 0, 1);
  const M = 28;
  const [dates, side, names] = [mix(88, 112, t), Math.round(mix(92, 138, t)), mix(210, 290, t)];
  const gap = 34;
  const X = Math.round(Math.max(M + dates + gap, (W - dates - gap - side - names) / 2 + dates + gap));
  return { W, H, phone: false, M, c1: X - gap, X, step: X + gap, c2: X + side, right: W - M, end: X + side - 16, ring: Math.round(mix(19, 21, t)) };
}

/** Where a road's middle line ends for its round end to come as near to the name as every other one's. */
export const tip = (end: number, width: number) => end + 3 - width / 2;

/** Something at the three distances: from afar, nearer, close by. */
export type Three = readonly [number, number, number];
/** As near as it goes. */
export const NEAREST = 2;
/** What it comes to in between. */
export const at = (v: Three, z: number) => (z <= 1 ? mix(v[0], v[1], z) : mix(v[1], v[2], z - 1));

/**
 * What stands on the way. Ahead: the next step (or a place for one), the steps after it, the ones Claude suggests, what
 * is in the way, the goals. Behind you: what is done, what was left on its day (from afar all of it in one, `fold`), the
 * goals reached.
 */
export type Kind = "next" | "step" | "idea" | "snag" | "goal" | "done" | "late" | "fold" | "won";
export type Cast = {
  key: string;
  kind: Kind;
  /** The goal it belongs to. */
  goal: string | null;
  /** How many days off it is placed (behind you: less than 0; null: no date, after everything); and how many it is, when a
   *  step comes after the date of its goal and stands before it all the same. */
  days: number | null;
  real?: number;
  title: string;
  /** Its day in words ("": the line before it says so already). */
  date: string;
  /** What there is to know about it, thing by thing. */
  more: string[];
  /** Behind you: how many weeks before this one. */
  week?: number;
};
export type Placed = Cast & {
  /** Its name and the small lines under it, set in type. */
  name: Setting;
  small: string[];
  /** How far its first line is from you: ahead of you, or behind. */
  at: Three;
  /** How much room it takes over that line and under it, nearer and close by. */
  up: number;
  down: readonly [number, number];
};
export type Plan = {
  F: Frame;
  ahead: Placed[];
  behind: Placed[];
  /** Which of those ahead is the next step. */
  next: number;
  /** Where you stand in the window when all of the way is looked at from afar. */
  you: number;
  /** How much of the page is over you, and under you; and how far the road behind you goes back (0: there is none yet). */
  over: Three;
  under: Three;
  back: Three;
  /** From afar, the weeks behind you: how far from you this one is; and how many there are. */
  past: number;
  weeks: number;
  /** On the way here from the plan before it (blendPlan). */
  shift?: Shift;
};

/** What a plan on its way from the one before it still has of that one, and what is new in it. */
export type Shift = {
  /** What has left its line (done, moved, another goal's): how far from you it is (behind you: less than 0), and how much
   *  of it still shows. */
  gone: { x: Placed; up: Three; o: number }[];
  /** How much shows of what has just come. */
  fresh: ReadonlyMap<string, number>;
};

/** From a week behind you to the one before it, seen from afar. */
export const WEEK = 8;
/** The small lines: their size, and from one to the next. */
export const SMALL = 13;
export const SMALL_LEAD = 18;
/** How big a name is. */
const sizeOf = (F: Frame, kind: Kind) => (kind === "next" ? 20 : kind === "goal" ? (F.phone ? 17 : 16) : F.phone && (kind === "step" || kind === "snag" || kind === "idea") ? 15 : 14);
const weightOf = (kind: Kind) => (kind === "next" || kind === "goal" ? 600 : kind === "step" || kind === "snag" ? 500 : 400);
/** How round the way to a goal turns: near you and at the far end, from afar; the same everywhere, nearer. */
const TURN = { phone: { near: 36, far: 20, all: 32 }, wide: { near: 84, far: 32, all: 58 } };
const turnOf = (F: Frame) => (F.phone ? TURN.phone : TURN.wide);
/** The same for the ways off the road behind you. */
const offOf = (F: Frame) => (F.phone ? 20 : 26);
/** How far under its first line a text's last line is. */
const under = (s: Setting) => (s.lines.length - 1) * s.size * LEAD;
/** What a phone says right under a goal's name: its date. */
const meta = (F: Frame, kind: Kind) => (F.phone && (kind === "goal" || kind === "won") ? SMALL_LEAD : 0);

export function planOf(
  F: Frame,
  m: Measure,
  {
    ahead,
    behind,
    lines,
    last,
    weeks,
  }: {
    /** The nearest first; the next step is among them, and there is one. */
    ahead: Cast[];
    /** The latest first. */
    behind: Cast[];
    /** What has a line of its own right behind you, seen from afar: the step done last, the ones left behind, goals reached since. */
    lines: ("last" | "left" | "won")[];
    /** Which one is the step done last. */
    last: string | null;
    /** How many weeks there are behind you (0: nothing is done yet). */
    weeks: number;
  },
): Plan {
  const { phone, ring } = F;
  const turn = turnOf(F);
  const off = offOf(F);

  const set = (c: Cast): Omit<Placed, "at"> => {
    const own = c.kind === "goal" || c.kind === "won";
    const left = own ? F.c2 : F.step;
    const [size, weight] = [sizeOf(F, c.kind), weightOf(c.kind)];
    // A phone has the day at the end of the line.
    const day = phone && c.date && !own ? m.wide(c.date, SMALL, 400) + 14 : 0;
    const room = Math.min(F.right - left - day, c.kind === "next" ? 480 : 400);
    const most = c.kind === "next" ? (phone ? 3 : 2) : c.kind === "goal" || c.kind === "step" || c.kind === "snag" || c.kind === "idea" ? 2 : 1;
    const name = { text: c.title, size, weight, lines: wrap(c.title, size, weight, room, most, m) };
    const small = c.more.flatMap((text) => wrap(text, SMALL, 400, Math.min(F.right - left, 380), 3, m, false));
    const low = under(name) + meta(F, c.kind);
    const row = phone ? 24 : 20;
    const [up, foot] =
      c.kind === "next" ? [ring + 14, ring + 15] : c.kind === "goal" ? [row + 4, row + 2] : c.kind === "done" || c.kind === "won" ? [row - 4, row - 4] : [row, row];
    // (The way to a goal turns off under its name, where no step's words may stand.)
    const side = c.kind === "goal" ? turn.all + 14 : c.kind === "won" ? off + 12 : 0;
    return { ...c, name, small, up, down: [Math.max(foot + low, side), Math.max(foot + low + (small.length ? small.length * SMALL_LEAD + 6 : 0), side)] };
  };
  const front = ahead.map(set);
  const rear = behind.map(set);
  const next = front.findIndex((x) => x.kind === "next");
  /** How far up the road something is by its days (0 to 1). With no date, just after everything that has one. */
  const dated = ahead.findLast((x) => x.days !== null)?.days;
  const far = (days: number | null) => (days !== null ? reach(days) : dated === undefined || dated === null ? 1 : Math.min(1, reach(dated) + 0.08));

  /* Nearer, and close by: a line for everything, one after another, further apart where more time lies between; and never
     nearer to you than it was from further off (`before`). */
  const pile = (list: typeof front, dir: 1 | -1, level: 0 | 1, time: number, before?: number[]) => {
    let sum = ring + (dir > 0 ? 13 : 12);
    let day = 0;
    return list.map((x, i) => {
      // (Several left behind in one: gone by then, where the first of them is.)
      if (x.kind === "fold") return Math.max(Math.round(sum + list[i + 1].up), before?.[i + 1] ?? 0);
      const now = dir > 0 ? far(x.days) : 0;
      sum += Math.max(0, now - day) * time + (dir > 0 ? x.down[level] : x.up);
      day = Math.max(day, now);
      const y = (sum = Math.max(Math.round(sum), Math.round(before?.[i] ?? 0)));
      sum += dir > 0 ? x.up : x.down[level];
      return y;
    });
  };

  /* From afar. The next step stands right over you, the goals by their dates, as far apart as the window allows. */
  const nextUp = 2 * ring + 28 + under(front[next].name);
  const signs = front.flatMap((x, i) => (x.kind === "goal" ? [i] : []));

  // Behind you, line after line; then week by week.
  let v = ring + (phone ? 8 : 10);
  const lineOf = (h: number) => {
    v += h;
    return Math.round(v - h / 2);
  };
  const [doneH, leftH, wonH] = phone ? [36, 48, 58] : [32, 34, 32];
  let yLast = 0;
  let yLeft = 0;
  const wons: number[] = [];
  for (const x of lines) {
    if (x === "last") yLast = lineOf(doneH);
    else if (x === "left") yLeft = lineOf(leftH);
    else {
      wons.push(lineOf(wonH));
      v += off + 8 - wonH / 2;
    }
  }
  const past = Math.round(v + (lines.length ? 20 : 14));
  const later = wons.length;
  // (The other goals reached stand by their weeks, as near to them as the lines allow.)
  for (const x of rear.filter((r) => r.kind === "won").slice(later)) wons.push(Math.max(past + x.week! * WEEK, wons.length > later ? wons[wons.length - 1] + wonH : 0));
  let w = 0;
  const rear0 = rear.map((x) => (x.kind === "won" ? wons[w++] : x.kind === "late" || x.kind === "fold" ? yLeft : x.key === last ? yLast : past + (x.week ?? 0) * WEEK));
  const back0 = Math.max(0, yLast, yLeft, weeks ? past + (weeks - 1) * WEEK : 0, wons.length ? wons[wons.length - 1] + off + 2 : 0);
  const tail = Math.max(back0, (wons.at(-1) ?? 0) + 14) + (phone ? 28 : 30);

  const H = Math.max(F.H, phone ? 460 : 500);
  const top = phone ? 34 : 58;
  const you = Math.round(between(H - Math.min(tail, phone ? 150 : 210), H * 0.6, H * (phone ? 0.72 : 0.8)));
  const room = you - top - nextUp;
  /** How far over the next step every goal stands: by its time (`up`), and never nearer to the one before than its name needs (`air`). */
  const spread = (air: number, up: number) => {
    let y = 0;
    return signs.map((k, i) => {
      const x = front[k];
      const clear = i ? mix(phone ? 34 : 34, phone ? 58 : 62, air) * (x.days === null && front[signs[i - 1]].days !== null ? 1.4 : 1) : ring + 10 + mix(turn.far, turn.near, air);
      y = Math.max(y + clear + under(x.name) + meta(F, "goal"), far(x.days) * up);
      return y;
    });
  };
  /** The largest share (0 to 1) that still fits. */
  const most = (ok: (t: number) => boolean) => {
    if (ok(1)) return 1;
    let [a, b] = [0, 1];
    for (let i = 0; i < 8; i++) {
      const t = (a + b) / 2;
      if (ok(t)) a = t;
      else b = t;
    }
    return a;
  };
  const fits = (list: number[]) => (list.at(-1) ?? 0) <= room;
  const air = most((t) => fits(spread(t, 0)));
  const time = most((t) => fits(spread(air, room * 1.5 * t)));
  const ups = spread(air, room * 1.5 * time).map((y) => Math.round(nextUp + y));
  const top0 = ups.at(-1) ?? nextUp;

  const front0: number[] = front.map((_, i) => (i === next ? nextUp : 0));
  signs.forEach((k, i) => (front0[k] = ups[i]));
  // What stands between two of those is close together, by its days, yet each for itself while there is room.
  const fixed = [-1, ...front.flatMap((x, i) => (i === next || x.kind === "goal" ? [i] : [])), front.length];
  for (let j = 1; j < fixed.length; j++) {
    const [a, b] = [fixed[j - 1], fixed[j]];
    const n = b - a - 1;
    if (!n) continue;
    const [ya, yb] = [a < 0 ? 0 : front0[a], b < front.length ? front0[b] : top0 + 40];
    const lo = ya + (a < 0 || a === next ? ring + 9 : 9);
    const hi = Math.max(lo, yb - (b === next ? ring + 9 : Math.min(turnUp(F, 0, (yb - nextUp) / Math.max(1, top0 - nextUp)) + 8, (yb - ya) * 0.55)));
    const step = Math.min(8, (hi - lo) / Math.max(1, n - 1));
    const [da, db] = [a < 0 ? 0 : far(front[a].days), b < front.length ? far(front[b].days) : 1];
    let y = lo - step;
    for (let i = 1; i <= n; i++) {
      const want = lo + between((far(front[a + i].days) - da) / (db - da || 1), 0, 1) * (hi - lo);
      y = between(want, y + step, hi - (n - i) * step);
      front0[a + i] = y;
    }
  }

  // Coming nearer always takes the things ahead further apart, also when there are only a few of them.
  const long = (list: number[]) => list.at(-1) ?? 0;
  const least = phone ? 130 : 170;
  const share = far(front.at(-1)?.days ?? 0) || 1;
  const [bare1, bare2] = [long(pile(front, 1, 0, 0)), long(pile(front, 1, 1, 0))];
  const near = pile(front, 1, 0, Math.max(least, (top0 * 1.6 - bare1) / share), front0);
  const close = pile(front, 1, 1, Math.max(least * 1.2, (Math.max(long(near) * 1.15, top0 * 2) - bare2) / share), near);
  const near2 = pile(rear, -1, 0, 0, rear0);
  const close2 = pile(rear, -1, 1, 0, near2);
  // (The steps left behind are one line from afar, and lines of their own from nearer: the one goes where the first of them is.)
  const stack = (list: number[], of: typeof rear) => list[of.length - 1] ?? 0;
  const over0 = Math.max(you, top0 + top);
  const over1 = Math.max(over0, long(near) + (front.at(-1)?.up ?? 0) + top);
  const under0 = Math.max(H - you, tail);
  const end = (list: number[], level: 0 | 1) => (rear.length ? stack(list, rear) + rear[rear.length - 1].down[level] + 40 : 0);
  const under1 = Math.max(under0, end(near2, 0));
  const back = (list: number[]) => (rear.length ? stack(list, rear) + (rear[rear.length - 1].kind === "won" ? off + 2 : 0) : back0);
  const placed = (list: typeof front, a: number[], b: number[], c: number[]): Placed[] => list.map((x, i) => ({ ...x, at: [Math.round(a[i]), b[i], c[i]] }));
  return {
    F,
    ahead: placed(front, front0, near, close),
    behind: placed(rear, rear0, near2, close2),
    next,
    you,
    over: [over0, over1, Math.max(over1, long(close) + (front.at(-1)?.up ?? 0) + top)],
    under: [under0, under1, Math.max(under1, end(close2, 1))],
    back: [back0, back(near2), back(close2)],
    past,
    weeks,
  };
}

/** How round a way turns, seen from so near, that far up the road (0 to 1). */
const turnUp = (F: Frame, z: number, deep: number) => {
  const { near, far: end, all } = turnOf(F);
  return mix(mix(near, end, between(deep, 0, 1)), all, Math.min(1, z));
};

const mix3 = (a: Three, b: Three, t: number): Three => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)];
/** Counted from you up the road, behind you is less than 0 (and the other way round). */
const turned = (v: Three, way: 1 | -1): Three => (way > 0 ? v : [-v[0], -v[1], -v[2]]);
/** What goes is gone before what comes is all there: the two never read as one. */
const going = (t: number) => between(1 - t / 0.5, 0, 1);
const coming = (t: number) => between((t - 0.3) / 0.6, 0, 1);

/** Whether two plans have the same things in the same places. */
export const sameWay = (a: Plan, b: Plan) => {
  const same = (p: Placed[], q: Placed[]) => p.length === q.length && p.every((x, i) => x.key === q[i].key && x.kind === q[i].kind && x.at.every((v, z) => Math.abs(v - q[i].at[z]) < 0.5));
  return same(a.ahead, b.ahead) && same(a.behind, b.behind);
};

/**
 * Between two plans (`t`, 0 to 1): a step was done or moved, a goal opened. What stands in both goes from its old place to
 * its new one; what is new comes up in its place; what has left, or has become something else (the next step done, the
 * one after it the next), goes softly. The distance it is looked at from may change meanwhile.
 */
export function blendPlan(from: Plan, to: Plan, t: number): Plan {
  if (t >= 1) return to;
  const was = new Map<string, { x: Placed; up: Three; o: number }>();
  const note = (list: Placed[], way: 1 | -1) => {
    for (const x of list) was.set(x.key, { x, up: turned(x.at, way), o: from.shift?.fresh.get(x.key) ?? 1 });
  };
  note(from.ahead, 1);
  note(from.behind, -1);
  const fresh = new Map<string, number>();
  const now = new Map<string, Three>();
  const placed = (list: Placed[], way: 1 | -1) =>
    list.map((x): Placed => {
      const old = was.get(x.key);
      if (!old || old.x.kind !== x.kind) {
        fresh.set(x.key, coming(t));
        now.set(x.key, turned(x.at, way));
        return x;
      }
      was.delete(x.key);
      if (old.o < 1) fresh.set(x.key, Math.max(old.o, coming(t)));
      return { ...x, at: turned(mix3(old.up, turned(x.at, way), t), way) };
    });
  const [ahead, behind] = [placed(to.ahead, 1), placed(to.behind, -1)];
  // (The next step done passes you by. Anything else would cross the lines between: it only goes from where it was.)
  const gone = [...was].map(([key, { x, up, o }]) => {
    const there = x.kind === "next" ? now.get(key) : undefined;
    return { x, up: there ? mix3(up, there, t) : up, o: o * going(t) };
  });
  for (const g of from.shift?.gone ?? []) gone.push({ ...g, o: g.o * going(t) });
  return {
    ...to,
    ahead,
    behind,
    over: mix3(from.over, to.over, t),
    under: mix3(from.under, to.under, t),
    back: mix3(from.back, to.back, t),
    past: mix(from.past, to.past, t),
    shift: { gone: gone.filter((g) => g.o > 0.02), fresh },
  };
}

/** The way as it is looked at from one distance: the height of everything on the page. */
export type View = {
  F: Frame;
  z: number;
  height: number;
  /** The arrow that is you; the next step's ring; everything ahead, and behind. */
  you: number;
  next: number;
  ahead: number[];
  behind: number[];
  /** Where the road behind you begins. */
  back: number;
  /** How wide the road is at a height, ahead of you and behind; and how round the way to a goal at that height turns. */
  road: Width;
  gone: Width;
  turn: Width;
  off: number;
};

/** How high the page is from there, and where you stand on it. */
export const heightAt = (p: Plan, z: number) => at(p.over, z) + at(p.under, z);
export const youAt = (p: Plan, z: number) => at(p.over, z);

/** `still`: nothing moves, so every line stands on a whole px. */
export function viewAt(p: Plan, z: number, still = false): View {
  const { F } = p;
  const n = Math.min(1, z);
  const px = (y: number) => (still ? Math.round(y) : y);
  const you = px(youAt(p, z));
  const ahead = p.ahead.map((x) => px(you - at(x.at, z)));
  const next = ahead[p.next];
  // (With nothing after the next step the road narrows all the way up the page.)
  const top = Math.min(next - 1, p.next < ahead.length - 1 ? ahead.at(-1)! : 0);
  const deep = (y: number) => between((next - y) / (next - top), 0, 1);
  const [wide, thin] = F.phone ? [12, mix(5, 9, n)] : [16, mix(6, 11, n)];
  const road = (y: number) => mix(wide, thin, deep(y));
  return {
    F,
    z,
    height: heightAt(p, z),
    you,
    next,
    ahead,
    behind: p.behind.map((x) => px(you + at(x.at, z))),
    back: you + at(p.back, z),
    road,
    gone: (y) => mix(wide, thin, between((y - you) / mix(420, 1200, n), 0, 1)),
    turn: (y) => Math.max(8, Math.min(turnUp(F, z, deep(y)), next - y - F.ring - 5, tip(F.end, road(y)) - F.X)),
    off: offOf(F),
  };
}

/** How much of a thing shows: its sign on the road (its size, 0 to 1), its words, and the small lines under them. At rest
 *  words are there or they aren't; `some`: a little of them would show in motion, so they go softly. */
export type Seen = { dot: number; words: number; small: number; some?: boolean };
/** Those that always have their words. */
const LOUD = new Set<Kind>(["next", "goal", "won", "fold"]);
/** The radius of a step's ring, and of the sign of something in the way. */
export const DOT = 9;

/**
 * What shows from there. A sign on the road grows as you come nearer; its words come up once nothing is in their way.
 * `lit`: the steps on the way to this goal (the open one) show from afar too; `last`: the step done last has its words
 * anyway; `still`: nothing moves, so words are there or they aren't.
 */
export function seenAt(p: Plan, v: View, { lit = null, last = null, still = false }: { lit?: string | null; last?: string | null; still?: boolean } = {}): { ahead: Seen[]; behind: Seen[] } {
  const { z } = v;
  const level = (d: Placed["down"]) => mix(d[0], d[1], between(z - 1, 0, 1));
  const late = p.behind.filter((x) => x.kind === "late").length;
  const loud = (x: Placed) => LOUD.has(x.kind) || x.key === last || (x.kind === "late" && late === 1);
  const folded = 1 - between(z / 0.4, 0, 1);
  type On = { x: Placed | null; y: number; up: number; down: number; says: boolean; out: Seen };
  const make = (x: Placed, y: number): On => {
    const gone = x.kind === "fold";
    return { x, y, up: x.up, down: level(x.down), says: !gone || folded > 0.05, out: { dot: 1, words: gone ? folded : loud(x) ? 1 : 0, small: 0 } };
  };
  const ahead = p.ahead.map((x, i) => make(x, v.ahead[i]));
  const behind = p.behind.map((x, i) => make(x, v.behind[i]));
  const all: On[] = [...ahead, { x: null, y: v.you, up: p.F.ring + 10, down: p.F.ring + 10, says: true, out: { dot: 1, words: 1, small: 0 } }, ...behind].sort((a, b) => a.y - b.y);

  const grown = between(z / 0.9, 0, 1);
  const size = grown * grown * (3 - 2 * grown);
  const near = between((z - 1) / 0.3, 0, 1);
  const shows = (share: number) => (still ? (share > 0.5 ? 1 : 0) : between(share, 0, 1));
  const says = all.filter((o) => o.says);
  const nth = new Map(says.map((o, i) => [o, i]));
  all.forEach((o, i) => {
    if (!o.x) return;
    const x = o.x;
    if (!LOUD.has(x.kind) && x.kind !== "fold") {
      const beside = Math.min(o.y - (all[i - 1]?.y ?? -1e4), (all[i + 1]?.y ?? 1e6) - o.y);
      const mine = lit !== null && x.goal === lit;
      const want = x.key === last || (x.kind === "late" && late === 1) ? 1 : Math.max(size, mine && x.kind !== "done" && x.kind !== "late" ? 0.36 : 0);
      o.out.dot = x.kind === "late" && late > 1 ? want : Math.min(want, Math.max(0, (beside - 3) / (2 * DOT - 3)));
    }
    if (!o.says) return;
    const k = nth.get(o)!;
    const [a, b] = [says[k - 1], says[k + 1]];
    if (!loud(x)) {
      const share = Math.min(a ? (o.y - a.y) / (a.down + o.up) : 9, b ? (b.y - o.y) / (o.down + b.up) : 9);
      const much = ((share - 0.66) / 0.26) * between(z / 0.3, 0, 1);
      o.out.words = shows(much);
      o.out.some = much > 0.03;
    }
    // (The small lines, once there is room for them over the next name.)
    if (x.small.length && near) {
      const need = under(x.name) + meta(p.F, x.kind) + x.small.length * SMALL_LEAD + 14;
      const room = (b ? b.y - Math.min(b.up, p.F.phone ? 20 : 16) : 1e6) - o.y;
      o.out.small = shows(((room - need + 8) / 16) * near) * Math.min(1, o.out.words);
    }
  });
  return { ahead: ahead.map((o) => o.out), behind: behind.map((o) => o.out) };
}

/**
 * A place on the way that is the same one from every distance: between two things ahead (after `i` of them, that share
 * of the way to the next one), past the last of them (so many px), or that share of the way behind you.
 */
export type Spot = { i: number; f: number } | { behind: number };
export function spotAt(p: Plan, z: number, y: number): Spot {
  const u = youAt(p, z) - y;
  if (u < 0) return { behind: -u / at(p.under, z) };
  const ups = p.ahead.map((x) => at(x.at, z));
  const i = ups.findIndex((v) => v > u);
  if (i < 0) return { i: ups.length, f: u - ups[ups.length - 1] };
  const from = i ? ups[i - 1] : 0;
  return { i, f: (u - from) / (ups[i] - from) };
}
export function heightOf(p: Plan, z: number, s: Spot): number {
  const you = youAt(p, z);
  if ("behind" in s) return you + s.behind * at(p.under, z);
  const up = (i: number) => (i ? at(p.ahead[Math.min(i, p.ahead.length) - 1].at, z) : 0);
  return s.i >= p.ahead.length ? you - up(p.ahead.length) - s.f : you - mix(up(s.i), up(s.i + 1), s.f);
}

/** How near to come for the way to one of the things ahead to fit in `room` px over you (0 to 1). */
export function fitting(p: Plan, i: number, room: number): number {
  const [a, b] = p.ahead[i].at;
  return b <= a ? 1 : between((room - a) / (b - a), 0, 1);
}

/** All of the way to one of the goals ahead in the window, `foot` px of it covered from below: how near that is, and how
 *  far down the window you stand. */
export function framing(p: Plan, key: string, foot: number): { i: number; z: number; down: number } | null {
  const i = p.ahead.findIndex((x) => x.key === key);
  if (i < 0) return null;
  const down = Math.min(p.you, p.F.H - foot - p.F.ring - 28);
  return { i, down, z: fitting(p, i, down - (p.F.phone ? 30 : 48)) };
}
