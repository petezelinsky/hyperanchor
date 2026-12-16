/*
 * Where things stand on the Roadmap. Time runs up the screen and today is a line across it. `u` is px up from the foot
 * of the map, `w` px to the right of the first line. A view is how much time a px is, and where it starts: `z` px a day,
 * `t0` the moment at u = 0.
 */
import { clamp, type World } from "./world";

/** The sizes the map is drawn with. A computer's map stands in the middle; a phone's (or a narrow one) keeps to the left. */
export type Geo = {
  /** The canvas, and the width of it the map uses (the panel takes the rest). */
  VW: number;
  VH: number;
  FW: number;
  /** Where the first line stands, and how far apart the lines are; a line's turn; from the lines to the goals; from a goal to its name. */
  cross: number;
  LW: number;
  R: number;
  EXIT: number;
  GAP: number;
  /** The room between names stacked together. */
  SG: number;
  /** The longest mark beside the calendar, and where the calendar stands: at the right of its words, by the lines, or at the left. */
  TK: number;
  rulerRight: boolean;
  rulerGap: number;
  rulerX: number;
  tickX: number;
  /** A step done; a step planned on the way you're on; how close to the arrow nothing is drawn; an obstacle; a goal; a goal reached. */
  DOT: number;
  BEAD: number;
  NEAR: number;
  OB: number;
  RING: number;
  DISC: number;
  /** The goals' names, and the way you're on. */
  NAME: number;
  LINE: number;
};

/** Narrower than this, the map takes the phone's sizes, the calendar at its left. */
const COMPACT = 640;

export function geoFor(w: number, h: number, free: number, phone: boolean): Geo {
  if (phone || free < COMPACT)
    return {
      VW: w,
      VH: h,
      FW: free,
      cross: 94,
      LW: 11,
      R: 7,
      EXIT: 22,
      GAP: 15,
      SG: 4,
      TK: 18,
      rulerRight: false,
      rulerGap: 14,
      rulerX: 14,
      tickX: 62,
      DOT: 1.9,
      BEAD: 3.6,
      NEAR: 13,
      OB: 5.2,
      RING: 5.5,
      DISC: 6,
      NAME: 13,
      LINE: 3,
    };
  return {
    VW: w,
    VH: h,
    FW: free,
    cross: Math.round(Math.max(free * 0.4, 430)),
    LW: 22,
    R: 11,
    EXIT: 72,
    GAP: 18,
    SG: 7,
    TK: 36,
    rulerRight: true,
    rulerGap: 18,
    rulerX: 0,
    tickX: 0,
    DOT: 2.3,
    BEAD: 4.2,
    NEAR: 15,
    OB: 6,
    RING: 6.5,
    DISC: 7,
    NAME: 14,
    LINE: 3,
  };
}

/** Where the map is: how close (`z`, px a day) and the moment at its foot (`t0`, a day number). */
export type View = { z: number; t0: number };

/** A goal's line for a view: its column (`w`), where it starts (`ua`) and where it turns off to its goal (`ub`). */
export type LaneAt = { id: string; reached: boolean; w: number; ua: number; ub: number };

export type Layout = {
  z: number;
  U: (t: number) => number;
  T: (u: number) => number;
  /** Today's line. */
  uYou: number;
  uStart: number;
  lanes: LaneAt[];
  by: Map<string, LaneAt>;
  /** From the first line to the last, and to the column of goals. */
  span: number;
  wCol: number;
  /** Where a line is at a height: straight up, then a quarter circle to the right, then level to its goal. */
  wOf: (l: LaneAt, u: number) => number;
};

export function layout(W: World, G: Geo, v: View): Layout {
  const { z, t0 } = v;
  const U = (t: number) => (t - t0) * z;
  const T = (u: number) => t0 + u / z;
  const S = Math.max(1, W.slots);
  const uYou = Math.round(U(W.nowT));
  const lanes: LaneAt[] = W.lanes.map((l) => {
    let ub = Math.round(U(l.b));
    if (l.reached) ub = Math.min(ub, uYou - G.DISC - 9); // reached just now: it stands clear of today's line
    return { id: l.id, reached: l.reached, w: (S - 1 - l.slot) * G.LW, ua: U(l.a), ub };
  });
  // Two goals on the same day would stand on each other: the later of them moves off, away from today.
  const room = G.RING * 2 + 5;
  const ahead = lanes.filter((l) => !l.reached).sort((p, q) => p.ub - q.ub);
  for (let i = 1; i < ahead.length; i++) ahead[i].ub = Math.max(ahead[i].ub, ahead[i - 1].ub + room);
  const behind = lanes.filter((l) => l.reached).sort((p, q) => q.ub - p.ub);
  for (let i = 1; i < behind.length; i++) behind[i].ub = Math.min(behind[i].ub, behind[i - 1].ub - room);
  for (const l of lanes) l.ua = Math.min(l.ua, l.ub - G.R - 4);
  const span = (S - 1) * G.LW;
  const wOf = (l: LaneAt, u: number) => {
    const k = u - (l.ub - G.R);
    return k <= 0 ? l.w : k >= G.R ? l.w + G.R : l.w + G.R - Math.sqrt(G.R * G.R - k * k);
  };
  return { z, U, T, uYou, uStart: U(W.T0), lanes, by: new Map(lanes.map((l) => [l.id, l])), span, wCol: span + G.EXIT, wOf };
}

// ── Views: how much time to a screen, and where it stands ──

export type Scale = "week" | "month" | "year";

/**
 * The part of the canvas the map is seen in, counted up from its foot: `lo` is what covers the foot (the next step, a
 * sheet), `span` the height up to its head. `phone` sizes it as a phone's.
 */
export type Frame = { lo: number; span: number; phone: boolean };

/** Where today's line stands: two fifths up a computer's map; on a phone, a little over what covers its foot. */
const youAt = (f: Frame) => (f.phone ? f.lo + 150 : Math.round(clamp(f.span * 0.4, 170, 340)));
const zMax = (f: Frame) => (f.phone ? 140 : 260);
const zMin = (W: World, f: Frame) => (f.span - f.lo) / (W.END - W.T0 + 90);

/** The map never leaves the view altogether: so close and no closer, and the road stays in sight. */
export function hold(W: World, f: Frame, v: View): View {
  const z = clamp(v.z, zMin(W, f), zMax(f));
  const lo = f.lo / z;
  const span = f.span / z;
  return { z, t0: clamp(v.t0, W.T0 - lo - (span - lo) * 0.3, W.END - span + (span - lo) * (f.phone ? 0.5 : 0.55)) };
}

/** Closer or further, as near `z` as the map allows, with the moment `t` at the height `u`. */
export function put(W: World, f: Frame, t: number, u: number, z: number): View {
  const zz = clamp(z, zMin(W, f), zMax(f));
  return hold(W, f, { z: zz, t0: t - u / zz });
}

/** A view of a scale: a week or a month to a screen around today, or the year, from today to the last goal. */
export function frameOf(W: World, f: Frame, scale: Scale): View {
  const you = youAt(f);
  const last = Math.max(W.nowT + 30, ...W.goals.map((g) => g.end));
  const z =
    scale === "week"
      ? f.phone
        ? 64
        : 96
      : scale === "month"
        ? f.phone
          ? 13
          : 22
        : f.phone
          ? (f.span - 8 - you) / (last + 20 - W.nowT)
          : (f.span - 26 - you) / (last + 26 - W.nowT);
  return hold(W, f, { z, t0: W.nowT - you / z });
}

/** What can be opened: a goal (ahead or reached) or a week behind you (its first day). */
export type Sel = { kind: "goal"; id: string } | { kind: "week"; a: number };

/**
 * Open, the map makes room: a goal ahead fits from you to where its line ends (on a phone, in the part over the sheet);
 * a goal reached or a week comes into the part of the map left free. Null when it is in sight already.
 */
export function fitFor(W: World, f: Frame, v: View, sel: Sel): View | null {
  const U = (t: number) => (t - v.t0) * v.z;
  const line = sel.kind === "goal" ? W.by.get(sel.id) : undefined;
  const head = f.span - (f.phone ? 34 : 54);
  if (line?.kind === "goal") {
    const you = f.phone ? f.lo + 34 : youAt(f);
    if (!f.phone && U(W.nowT) >= 90 && U(line.end) <= head) return null;
    const z = clamp((head - you) / Math.max(f.phone ? 3 : 4, line.end - W.nowT), zMin(W, f), zMax(f));
    return hold(W, f, { z, t0: W.nowT - you / z });
  }
  const t = sel.kind === "week" ? sel.a + 3.5 : line ? line.n + 0.5 : W.nowT;
  const u = U(t);
  if (u >= f.lo + 40 && u <= head - 10) return null;
  return hold(W, f, { z: v.z, t0: t - (f.lo + (f.span - f.lo) * 0.45) / v.z });
}
