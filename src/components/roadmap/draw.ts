/*
 * Painting the road. Ahead it is the navigator's line: a strand for each goal, side by side, as wide as the road where
 * you stand. Each goal leaves in turn in a branch and stands at its date as a ring, so the road narrows as it goes; the
 * last goal is straight ahead. Behind you is the road you walked, light, as wide as the effort of what got done there.
 * A goal you reached lies on it, a disc. No tasks on the road: they are in the panel.
 */
import { MONTHS, MONTHS_SHORT, dayShort, formatShort, shortRange } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { S, back, clamp, dayDate, monthStart, smooth, warp, weekOf, ymdOf, type World } from "./world";

const TAU = 2 * Math.PI;
const ROAD = 28; // the road ahead where you stand: a strand for each goal, side by side
const SW_MIN = 3.5; // a strand is never thinner or thicker than this
const SW_MAX = 10;
export const GOAL_R = 6.5; // a goal: a ring; a goal you reached: a disc
const HALF_MIN = 1.5; // behind you: half the road's width after days off, and after the hardest days
const HALF_MAX = ROAD / 2;
const REACH = 110; // a branch: how far to the side its goal stands, and over what height it leaves the road
const RISE = 150;
/** The family the page is set in, when it can't be read. */
export const FAM = '-apple-system, BlinkMacSystemFont, "SF Pro Text", Inter, system-ui, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif';

export type Pal = {
  land: string;
  ink: string;
  ink2: string;
  ink3: string;
  past: string;
  pastHov: string;
  pastOn: string;
  dim: string;
  dimHov: string;
  tick: string;
  halo: string;
  sel: string;
};
/** The map's colors: the page's tokens (design/tokens.json), read again whenever the theme changes (see the engine). */
export const PAL_TOKENS: Record<keyof Pal, string> = {
  land: "--surface",
  ink: "--ink",
  ink2: "--ink-2",
  ink3: "--ink-3",
  past: "--map-past",
  pastHov: "--map-past-hover",
  pastOn: "--map-past-on",
  dim: "--map-dim",
  dimHov: "--map-dim-hover",
  tick: "--map-tick",
  halo: "--map-halo",
  sel: "--map-select",
};

/** What the pointer is on, or what is open: a goal, or a stretch of days (from the ruler, or the road behind you). */
export type Mark = { kind: "goal"; goal: string } | { kind: "day" | "week" | "month"; a: number; b: number; rule?: boolean };
export type View = { z: number; cy: number };
export type Rect = { x: number; y: number; w: number; h: number };
export type Rule = Rect & { a: number; b: number; kind: "day" | "week" | "month" };
export type Hit = { g: string; tx: number; ty: number; box: Rect | null; hid: boolean; done: boolean; pts: number[] };
/** What a frame shows: the days in view, where you stand, and what the pointer can touch. */
export type Seen = { a: number; b: number; you: { x: number; y: number }; x0: number; half: number; sw: number; rules: Rule[]; hits: Hit[] };

export type DrawOpts = {
  font: string;
  hover: Mark | null;
  sel: Mark | null;
  /** What lies over the map (the next step, the panel): no words go under it. */
  blocks: Rect[];
  /** The width the panel takes at the right edge. */
  inset: number;
  /** Where you stand, while you move after a step is done. */
  now?: number | null;
  /** Arriving: the road grows up from you, 0…1. */
  grow?: number | null;
  /** A glint running up the strand of a goal, 0…1. */
  lit?: { g: string; k: number; strong?: boolean } | null;
};

const overlap = (a: Rect, b: Rect) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
function rgba(color: string, a: number) {
  const m = /^#([0-9a-f]{6})$/i.exec(color.trim());
  const v = m ? parseInt(m[1], 16) : 0xffffff;
  return `rgba(${(v >> 16) & 255},${(v >> 8) & 255},${v & 255},${a})`;
}
export const trunkX = (VW: number) => Math.round(VW * 0.485);

/* The effort of the days behind you, spread along the road: a day's effort reaches about `sig` days to each side.
   A hard stretch of this person's own year fills the road. */
function spread(W: World, sig: number) {
  const key = Math.round(Math.log(sig) * 12);
  const hit = W.cache.get(key);
  if (hit) return hit;
  const s = Math.exp(key / 12);
  const r = Math.ceil(3 * s);
  const ker: number[] = [];
  for (let k = -r; k <= r; k++) ker.push(Math.exp((-k * k) / (2 * s * s)));
  const len = W.NOW - W.T0 + 1;
  const e = new Float64Array(len);
  const vals: number[] = [];
  for (let n = W.T0; n <= W.NOW; n++) {
    let v = 0;
    let ws = 0;
    for (let k = -r; k <= r; k++) {
      const i = n + k;
      if (i < W.T0 || i > W.NOW) continue; // at the ends: only the days there are
      v += ker[k + r] * W.day(i).E;
      ws += ker[k + r];
    }
    e[n - W.T0] = ws ? v / ws : 0;
    if (n < W.NOW) vals.push(e[n - W.T0]);
  }
  vals.sort((p, q) => p - q);
  const out = { e, ref: Math.max(1, vals[Math.floor(vals.length * 0.95)] ?? 1) };
  W.cache.set(key, out);
  return out;
}

/** Words cut to a width, with an ellipsis; remembered, since the same few are drawn every frame. */
const cut = new Map<string, string>();
function fit(ctx: CanvasRenderingContext2D, s: string, max: number) {
  if (ctx.measureText(s).width <= max) return s;
  const key = `${ctx.font}|${Math.round(max)}|${s}`;
  const known = cut.get(key);
  if (known !== undefined) return known;
  let lo = 0;
  let hi = s.length;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (ctx.measureText(s.slice(0, mid).trimEnd() + "…").width <= max) lo = mid;
    else hi = mid - 1;
  }
  const out = lo ? s.slice(0, lo).trimEnd() + "…" : "";
  if (cut.size > 400) cut.clear();
  cut.set(key, out);
  return out;
}

type GoalMark = {
  g: string;
  name: string;
  sub: string;
  done: boolean;
  side: number;
  x0: number;
  y1: number;
  hh: number;
  x: number;
  y: number;
  t: number;
  a: number;
  // its words
  text?: string;
  lx?: number;
  ly?: number;
  nw?: number;
  lft?: boolean;
  below?: boolean;
  box?: Rect;
  hid?: boolean;
  shown?: boolean;
};

export function draw(ctx: CanvasRenderingContext2D, W: World, VW: number, VH: number, v: View, pal: Pal, o: DrawOpts): Seen {
  const z = v.z;
  const land = pal.land;
  const { T0, END, NOW } = W;
  const nowT = o.now ?? W.nowT;
  const SL = W.strands;
  const N = SL.length;
  const tree = N >= 2;
  const X0 = trunkX(VW);
  const EW = VW - o.inset;
  const narrow = VW < 560;
  const hov = o.hover;
  const sel = o.sel;
  const focus = sel?.kind === "goal" ? sel.goal : null; // a goal that is open: the rest steps back
  const point = hov?.kind === "goal" ? hov.goal : null;
  const font = (px: number, wt = 400) => (ctx.font = `${wt} ${px}px ${o.font}`);
  const WE = warp(W, z); // close up, today is taller than the other days
  const Y = (t: number) => VH / 2 + (T0 - S(W, t, WE) - v.cy) * z;
  const TY = (y: number) => back(W, T0 - v.cy - (y - VH / 2) / z, WE);
  const tTop = TY(0);
  const tBot = TY(VH);
  const pad = 200 / z;
  const blocks = o.blocks;
  const blocked = (r: Rect, more?: Rect[]) => blocks.some((b) => overlap(r, b)) || !!more?.some((b) => overlap(r, b));

  ctx.clearRect(0, 0, VW, VH);
  ctx.fillStyle = land;
  ctx.fillRect(0, 0, VW, VH);
  ctx.lineJoin = "round";
  ctx.lineCap = "round";

  // ── arriving: the road grows up from where you are
  const gk = o.grow ?? 1;
  const front = gk >= 1 ? Infinity : nowT + (END - nowT) * (1 - Math.pow(1 - gk, 2.2));
  const you = { x: X0, y: Y(nowT) };
  const born = (x: number, y: number) => (gk >= 1 ? 1 : smooth(0, 1, (gk * 1500 - Math.hypot(x - you.x, y - you.y)) / 70));

  function rrect(r: Rect, rad: number) {
    rad = Math.max(0, Math.min(rad, r.w / 2, r.h / 2));
    ctx.beginPath();
    ctx.moveTo(r.x + rad, r.y);
    ctx.arcTo(r.x + r.w, r.y, r.x + r.w, r.y + r.h, rad);
    ctx.arcTo(r.x + r.w, r.y + r.h, r.x, r.y + r.h, rad);
    ctx.arcTo(r.x, r.y + r.h, r.x, r.y, rad);
    ctx.arcTo(r.x, r.y, r.x + r.w, r.y, rad);
    ctx.closePath();
  }
  function text(s: string, x: number, y: number, color: string) {
    ctx.lineJoin = "round";
    ctx.strokeStyle = land;
    ctx.lineWidth = 4;
    ctx.strokeText(s, x, y);
    ctx.fillStyle = color;
    ctx.fillText(s, x, y);
  }

  // ── behind you: the road you walked, as wide as the effort of what got done there. From far away its width tells the
  //    months apart, closer the weeks; close up a day shows, and a day off narrows the road to a thread
  const SP = spread(W, Math.max(1.5 - 0.9 * smooth(40, 90, z), 12 / z));
  const eAt = (n: number) => SP.e[clamp(n, T0, NOW) - T0] ?? 0;
  function half(t: number) {
    const u = t - 0.5;
    const n0 = Math.floor(u);
    const f = u - n0;
    const e = eAt(n0) + (eAt(n0 + 1) - eAt(n0)) * f;
    return HALF_MIN + (HALF_MAX - HALF_MIN) * Math.min(1, e / SP.ref);
  }

  // ── the goals: ahead each stands at its date, at the end of its branch or straight ahead; the ones you reached lie on
  //    the road behind you. From far away the branches are smaller, and on a narrow screen they stay closer in.
  const far = clamp(z / 2.2, 0.55, 1);
  const reach = REACH * far * (narrow ? 0.6 : 1);
  const rise = RISE * far;
  const SW = N ? clamp(ROAD / N, SW_MIN, SW_MAX) : SW_MAX;
  const ONE = Math.min(SW_MAX, ROAD / 2);
  const LANE = new Map<string, number>();
  const SIDE = new Map<string, number>();
  {
    const right: string[] = [];
    const left: string[] = [];
    const mid: string[] = [];
    SL.forEach((s, i) => {
      const sd = tree && i < N - 1 ? (i % 2 ? -1 : 1) : 0; // to the right and to the left in turn
      SIDE.set(s.g, sd);
      (sd < 0 ? left : sd > 0 ? right : mid).push(s.g);
    });
    left.concat(mid, right.reverse()).forEach((g, i) => LANE.set(g, tree ? (i - (N - 1) / 2) * SW : 0));
  }
  const marks: GoalMark[] = [];
  for (const s of SL) {
    const yt = Y(s.tip);
    const side = SIDE.get(s.g) ?? 0;
    const hh = side ? Math.max(0, Math.min(rise, you.y - 14 - yt)) : 0;
    const x0 = X0 + (LANE.get(s.g) ?? 0);
    marks.push({
      g: s.g,
      name: s.name,
      sub: s.sub,
      done: false,
      side,
      x0,
      y1: yt + hh,
      hh,
      x: side ? X0 + side * reach : x0,
      y: yt,
      t: s.tip,
      a: gk >= 1 ? 1 : smooth(0, 1, ((front - s.tip) * z) / 30),
    });
  }
  for (const r of W.reached) {
    let t = r.tip;
    let yt = Y(t);
    if (Math.abs(yt - you.y) < 26) {
      yt = you.y + 26; // right beside you: it stands clear of you
      t = TY(yt);
    }
    marks.push({ g: r.g, name: r.name, sub: r.sub, done: true, side: 0, x0: X0, y1: yt, hh: 0, x: X0, y: yt, t, a: gk >= 1 ? 1 : born(X0, yt) });
  }
  let lastM: GoalMark | null = null;
  for (const m of marks) if (!m.done && !m.side && (!lastM || m.y < lastM.y)) lastM = m;

  // ── words. A goal says its name, and nothing else until you point at it: then it says its date too. Laid out first, so
  //    the ruler can give way to them.
  const gboxes: Rect[] = [];
  const tops = { L: Infinity, C: Infinity, R: Infinity };
  let active: GoalMark | null = null;
  const nameSize = narrow ? 13.5 : 14.5;
  font(nameSize, 600);
  // every ring is in the way of a name but its own
  const ringBox = (q: GoalMark): Rect => ({ x: q.x - GOAL_R - 4, y: q.y - GOAL_R - 4, w: 2 * GOAL_R + 8, h: 2 * GOAL_R + 8 });
  const clash = (r: Rect, self: GoalMark) => gboxes.some((b) => overlap(r, b)) || marks.some((q) => q !== self && q.a > 0.02 && overlap(r, ringBox(q)));
  const place = (m: GoalMark, lx: number, lft: boolean, cy: number) => {
    // the room up to the edge, less the box's own padding (9) and a margin, so a name that fits is never cut off at the edge
    const room = Math.min(narrow ? 200 : 260, lft ? lx - 14 : EW - 14 - lx);
    const s = room >= 44 ? fit(ctx, m.name, room) : "";
    const nw = s ? ctx.measureText(s).width : 0;
    return { s, nw, lx, lft, box: { x: (lft ? lx - nw : lx) - 9, y: cy - 13, w: Math.ceil(nw) + 18, h: 26 } };
  };
  for (const m of marks.slice().sort((p, q) => q.y - p.y)) {
    const tip = !m.done && !!m.side;
    const col = tip ? (m.side < 0 ? "L" : "R") : "C";
    const cy = Math.min(m.y, tops[col] - 22);
    if (cy < -40 || cy > VH + 40) continue;
    let at = tip
      ? place(m, m.x + m.side * (GOAL_R + 11), m.side < 0, cy)
      : place(m, m.done ? X0 + Math.max(half(m.t), GOAL_R + 2.5) + 11 : m.x + GOAL_R + 12, false, cy);
    // the goal at the end of the road says its name to the right; when a goal close in time stands there, to the left
    if (!tip && !m.done && clash(at.box, m)) {
      const left = place(m, m.x - GOAL_R - 12, true, cy);
      if (left.s && !clash(left.box, m) && left.box.x >= 4) at = left;
    }
    m.text = at.s;
    m.lx = at.lx;
    m.ly = cy;
    m.nw = at.nw;
    m.lft = at.lft;
    m.below = tip || at.lft;
    tops[col] = cy;
    m.box = at.box;
    m.hid = !at.s || blocked(m.box) || m.box.x + m.box.w > EW - 4 || m.box.x < 4; // under the next step or the panel: the words wait
    if (m.a < 0.02 || m.hid) continue;
    gboxes.push(m.box);
    m.shown = true;
    if (point === m.g || (focus === m.g && !active)) active = m;
  }

  // ── time: a ruler at the left edge. From far away it counts months, closer weeks, close up days. Its words open the panel.
  const aMo = 1 - smooth(8.5, 10, z);
  const aWk = smooth(10, 11.5, z) * (1 - smooth(60, 68, z));
  const aDy = smooth(70, 78, z);
  const rules: Rule[] = [];
  const thisYear = ymdOf(NOW).y;
  function rule(alpha: number, a: number, b: number, name: string, cur: boolean, kind: Rule["kind"]) {
    const ya = Math.round(Y(a)) + 0.5;
    const hh = 10;
    ctx.globalAlpha = alpha;
    if (ya > 6 && ya < VH - 6 && !blocked({ x: 0, y: ya - 4, w: 14, h: 8 })) {
      ctx.strokeStyle = pal.tick;
      ctx.lineWidth = 1;
      ctx.lineCap = "butt";
      ctx.beginPath();
      ctx.moveTo(0, ya);
      ctx.lineTo(10, ya);
      ctx.stroke();
    }
    if (!name) return false; // a tick alone
    let cy = (Y(a) + Y(b)) / 2;
    if (Y(a) - Y(b) > VH * 0.5) cy = clamp(clamp(cy, Y(b) + 24, Y(a) - 24), 150, VH - 80); // a stretch taller than the screen: its word stays in view
    if (cy < hh + 6 || cy > VH - hh - 6 || cy < Y(b) + 8 || cy > Y(a) - 8) return false;
    const on = (hov && hov.kind !== "goal" && hov.rule && hov.a === a && hov.b === b) || (sel && sel.kind !== "goal" && sel.a === a && sel.b === b);
    font(12, cur || on ? 600 : 500);
    const wdt = ctx.measureText(name).width;
    if (blocked({ x: 14, y: cy - hh, w: wdt + 12, h: 2 * hh }, gboxes)) return false;
    if (on) {
      ctx.fillStyle = sel && sel.kind !== "goal" && sel.a === a && sel.b === b ? pal.sel : pal.halo;
      rrect({ x: 10, y: cy - hh - 3, w: wdt + 20, h: 2 * hh + 6 }, 9);
      ctx.fill();
    }
    ctx.fillStyle = cur || on ? pal.ink : pal.ink3;
    ctx.fillText(name, 20, cy + 0.5);
    if (alpha > 0.5) rules.push({ x: 6, y: cy - hh - 5, w: wdt + 28, h: 2 * hh + 10, a, b, kind });
    return true;
  }
  ctx.textAlign = "left";
  ctx.textBaseline = "middle";
  if (aMo > 0.01) {
    // Far out the months get thin: then every second, third or sixth says its name, counted from this month so that it
    // always does, and the rest keep only their tick. A word carries its year when the year changes.
    const names = narrow ? MONTHS_SHORT : MONTHS;
    const per = 30.44 * z;
    const k = [1, 2, 3, 6].find((n) => n * per >= 34) ?? 12;
    const now = ymdOf(NOW);
    const at = now.y * 12 + now.m - 1;
    let year = 0;
    let { y, m } = ymdOf(Math.floor(tBot));
    for (let i = 0; i < 1200; i++) {
      const t = monthStart(y, m);
      if (t > tTop) break;
      const b = monthStart(y, m + 1);
      const said = (((y * 12 + m - 1 - at) % k) + k) % k === 0;
      if (said || per >= 6) {
        const name = said ? names[m - 1] + (y !== year ? ` ${y}` : "") : "";
        if (rule(aMo, t, b, name, t <= NOW && NOW < b, "month")) year = y;
      }
      if (++m > 12) {
        m = 1;
        y++;
      }
    }
  }
  if (aWk > 0.01)
    for (let d = weekOf(Math.floor(tBot)); d < tTop; d += 7) rule(aWk, d, d + 7, shortRange(dayDate(d), dayDate(d + 6), thisYear), d <= NOW && NOW < d + 7, "week");
  if (aDy > 0.01)
    for (let d = Math.floor(tBot); d < tTop; d++) rule(aDy, d, d + 1, d === NOW ? tr("Today") : `${dayShort(dayDate(d))} ${ymdOf(d).d}`, d === NOW, "day");
  ctx.globalAlpha = 1;
  ctx.lineCap = "round";

  function band(a: number, b: number, color: string, alpha = 1) {
    // the road behind you between two moments, filled
    a = Math.max(a, T0);
    b = Math.min(b, nowT);
    const y0 = Math.max(Y(b), -8);
    const y1 = Math.min(Y(a), VH + 8);
    if (!(y1 - y0 > 0.5)) return;
    const L: number[] = [];
    const R: number[] = [];
    for (let y = y0; ; y = Math.min(y + 2, y1)) {
      const h = half(TY(y));
      L.push(X0 - h, y);
      R.push(X0 + h, y);
      if (y >= y1) break;
    }
    ctx.globalAlpha = alpha;
    ctx.fillStyle = color;
    ctx.beginPath();
    ctx.moveTo(L[0], L[1]);
    for (let i = 2; i < L.length; i += 2) ctx.lineTo(L[i], L[i + 1]);
    for (let i = R.length - 2; i >= 0; i -= 2) ctx.lineTo(R[i], R[i + 1]);
    ctx.closePath();
    ctx.fill();
    if (a <= T0 && Y(T0) < VH + 8) {
      // where it began: a round end
      ctx.beginPath();
      ctx.arc(X0, Y(T0), half(T0), 0, TAU);
      ctx.fill();
    }
    ctx.globalAlpha = 1;
  }
  if (Math.min(nowT, tTop + pad) > Math.max(T0, tBot - pad)) band(Math.max(T0, tBot - pad), Math.min(nowT, tTop + pad), pal.past);
  // a stretch that fills the view needs no tone: there is nothing to tell it from
  const cover = (a: number, b: number) => {
    const ya = Math.max(0, Y(Math.min(b, END)));
    const yb = Math.min(VH, Y(Math.max(a, T0)));
    return 1 - smooth(0.42, 0.78, Math.max(0, yb - ya) / VH);
  };
  function tonePast(q: Mark | null, color: string) {
    // a stretch behind you that is open or pointed at: darker
    if (!q || q.kind === "goal") return;
    const a = Math.max(q.a, T0, tBot - pad);
    const b = Math.min(q.b, nowT, tTop + pad);
    const k = cover(q.a, q.b);
    if (b > a && k > 0.01) band(a, b, color, k);
  }
  const same = hov && sel && hov.kind !== "goal" && sel.kind !== "goal" && hov.a === sel.a && hov.b === sel.b;
  if (hov && !same) tonePast(hov, pal.pastHov);
  tonePast(sel, pal.pastOn);

  // ── ahead: a strand for each goal, side by side. Each leaves for its goal in turn, so the road narrows as it goes; the
  //    last goal is straight ahead. A goal pointed at or open keeps its whole way dark; the other strands step back.
  //    With no goal ahead, one line fades out.
  const ink = pal.ink;
  const topY = lastM ? lastM.y + GOAL_R : Y(Math.min(END, tTop + pad));
  const tone = (m: GoalMark) =>
    focus ? (m.g === focus ? ink : m.g === point ? pal.dimHov : pal.dim) : point ? (m.g === point ? ink : pal.dimHov) : ink;
  function strand(m: GoalMark, color: string) {
    if (m.done || you.y < -40 || m.y > VH + 40) return;
    ctx.beginPath();
    ctx.moveTo(m.x0, you.y);
    ctx.lineTo(m.x0, m.side ? m.y1 : m.y + GOAL_R - 1);
    if (m.side) ctx.bezierCurveTo(m.x0, m.y1 - m.hh * 0.62, m.x0 + m.side * reach * 0.28, m.y, m.x - m.side * GOAL_R, m.y);
    ctx.lineCap = "butt";
    ctx.lineWidth = SW + 0.6;
    ctx.strokeStyle = color;
    ctx.stroke();
  }
  function single(ya: number, yb: number, color: string, wd: number) {
    if (!(ya > yb)) return;
    ctx.beginPath();
    ctx.moveTo(X0, ya);
    ctx.lineTo(X0, yb);
    ctx.lineCap = "butt";
    ctx.lineWidth = wd;
    ctx.strokeStyle = color;
    ctx.stroke();
  }
  const fm = focus ? (marks.find((m) => m.g === focus && !m.done) ?? null) : null;
  if (you.y > -200 && tBot - pad < END) {
    if (front < Infinity) {
      ctx.save();
      ctx.beginPath();
      ctx.rect(0, Y(front), VW, VH + 400);
      ctx.clip();
    }
    if (tree) {
      for (const m of marks) if (!m.done && tone(m) !== ink) strand(m, tone(m));
      for (const m of marks) if (!m.done && tone(m) === ink) strand(m, ink);
    } else {
      single(you.y, topY, focus || point ? pal.dimHov : ink, ONE);
      const pm = fm ?? (point ? (marks.find((m) => m.g === point && !m.done) ?? null) : null);
      if (pm) single(you.y, pm.y + GOAL_R, ink, ONE);
    }
    if (!lastM) {
      // nothing ahead yet: past the last day it fades
      const f0 = Y(W.last + 1);
      const f1 = Y(END);
      single(you.y, Math.max(f1, -40), ink, ONE);
      if (f0 > -10 && f1 < VH + 10) {
        const fd = ctx.createLinearGradient(0, f0, 0, f1);
        fd.addColorStop(0, rgba(land, 0));
        fd.addColorStop(1, rgba(land, 1));
        ctx.fillStyle = fd;
        ctx.fillRect(X0 - ONE / 2 - 2, f1 - 2, ONE + 4, f0 - f1 + 2);
      }
    }
    // now and then a glint runs from you up the strand of your next step's goal; after a step is done, a brighter one
    const lit = o.lit;
    if (lit) {
      const lg = marks.find((m) => m.g === lit.g && !m.done);
      const lx = lg && tree ? lg.x0 : X0;
      const stop = lg ? (lg.side ? lg.y1 : lg.y + GOAL_R + 2) : topY;
      const len = you.y - stop;
      const k = lit.k;
      const lreach = Math.min(len, 900);
      const e = k * k * (3 - 2 * k);
      const dash = lit.strong ? 96 : 70;
      const s0 = 18 + e * Math.max(0, lreach - 18 - dash * 0.4);
      const s1 = Math.min(len, s0 + dash);
      if (s1 > s0 && !(focus && (!fm || fm.g !== lit.g))) {
        const al = (lit.strong ? 0.85 : 0.55) * Math.sin(Math.PI * Math.min(1, k * 1.04));
        const gl = ctx.createLinearGradient(0, you.y - s0, 0, you.y - s1);
        gl.addColorStop(0, rgba(land, 0));
        gl.addColorStop(0.5, rgba(land, al));
        gl.addColorStop(1, rgba(land, 0));
        ctx.beginPath();
        ctx.moveTo(lx, you.y - s0);
        ctx.lineTo(lx, you.y - s1);
        ctx.lineCap = "butt";
        ctx.lineWidth = Math.max(1.5, (tree ? SW : ONE) - 2.5);
        ctx.strokeStyle = gl;
        ctx.stroke();
      }
    }
    if (front < Infinity) ctx.restore();
  }
  ctx.lineCap = "round";

  // ── the goals: a ring ahead, a disc behind you
  const ringTone = (m: GoalMark) => {
    const t = m.done ? (focus && focus !== m.g ? pal.dim : ink) : tone(m);
    return t === pal.dim ? pal.tick : t;
  };
  for (const m of marks) {
    if (m.y < -30 || m.y > VH + 30 || m.a < 0.02) continue;
    const on = point === m.g || focus === m.g;
    const R = GOAL_R;
    ctx.globalAlpha = m.a;
    if (on) {
      // under the ring, never over it
      ctx.beginPath();
      ctx.arc(m.x, m.y, R + 9, 0, TAU);
      ctx.fillStyle = focus === m.g ? pal.sel : pal.halo;
      ctx.fill();
    }
    if (m.done) {
      ctx.beginPath();
      ctx.arc(m.x, m.y, R + 2.5, 0, TAU);
      ctx.fillStyle = land;
      ctx.fill();
      ctx.beginPath();
      ctx.arc(m.x, m.y, R, 0, TAU);
      ctx.fillStyle = ringTone(m);
      ctx.fill();
    } else {
      ctx.beginPath();
      ctx.arc(m.x, m.y, R - 0.4, 0, TAU);
      ctx.fillStyle = land;
      ctx.fill();
      ctx.lineWidth = on ? 3 : 2.4;
      ctx.strokeStyle = ringTone(m);
      ctx.stroke();
    }
    if (o.lit?.strong && o.lit.g === m.g && o.lit.k > 0.62) {
      // the light arrives: the goal answers
      const u = (o.lit.k - 0.62) / 0.38;
      ctx.globalAlpha = 0.5 * (1 - u);
      ctx.beginPath();
      ctx.arc(m.x, m.y, GOAL_R + 3 + 14 * u, 0, TAU);
      ctx.lineWidth = 1.5;
      ctx.strokeStyle = pal.ink;
      ctx.stroke();
    }
  }
  ctx.globalAlpha = 1;

  ctx.textBaseline = "middle";
  function words(m: GoalMark, on: boolean) {
    const stepBack = (focus && focus !== m.g && point !== m.g) || (!focus && point && point !== m.g);
    ctx.globalAlpha = m.a;
    ctx.textAlign = m.lft ? "right" : "left";
    font(nameSize, 600);
    text(m.text ?? "", m.lx ?? 0, (m.ly ?? 0) + 0.5, stepBack ? pal.ink3 : m.done ? pal.ink2 : pal.ink);
    if (on && m.sub) {
      font(12.5, 400);
      if (m.below) text(m.sub, m.lx ?? 0, (m.ly ?? 0) + 18.5, pal.ink3);
      else {
        // beside the name, or under it when there is no room
        const sx = (m.lx ?? 0) + (m.nw ?? 0) + 10;
        if (sx + ctx.measureText(m.sub).width < EW - 8) text(m.sub, sx, (m.ly ?? 0) + 1, pal.ink3);
        else text(m.sub, m.lx ?? 0, (m.ly ?? 0) + 18.5, pal.ink3);
      }
    }
    ctx.textAlign = "left";
  }
  for (const m of marks) if (m.shown && !(point === m.g || focus === m.g)) words(m, false);
  for (const m of marks) if (m.shown && (point === m.g || focus === m.g) && m !== active) words(m, true);
  if (active) words(active, true);
  ctx.globalAlpha = 1;

  // where it began
  const ys = Y(T0);
  if (T0 < NOW - 1 && ys > -20 && ys < VH + 20 && ys - you.y > 30) {
    font(12.5, 500);
    const r = { x: X0 + half(T0) + 3, y: ys - 10, w: 160, h: 20 };
    if (!blocked(r, gboxes)) text(`${tr("Start")} · ${formatShort(dayDate(T0))}`, X0 + half(T0) + 12, ys + 0.5, pal.ink3);
  }
  ctx.globalAlpha = 1;

  // ── what the pointer can touch: a goal's ring, its name, and its branch
  let hiY = you.y;
  for (const m of marks) if (!m.done && m.side) hiY = Math.min(hiY, m.y1);
  function along(m: GoalMark) {
    const P: number[] = [];
    if (m.done || !tree) return P;
    if (m.side) {
      const c1y = m.y1 - m.hh * 0.62;
      const c2x = m.x0 + m.side * reach * 0.28;
      const x3 = m.x - m.side * GOAL_R;
      for (let i = 0; i <= 14; i++) {
        const u = i / 14;
        const q = 1 - u;
        P.push(q * q * q * m.x0 + 3 * q * q * u * m.x0 + 3 * q * u * u * c2x + u * u * u * x3, q * q * q * m.y1 + 3 * q * q * u * c1y + 3 * q * u * u * m.y + u * u * u * m.y);
      }
    } else for (let y = Math.min(hiY, you.y - 20); y > m.y; y -= 7) P.push(m.x0, y);
    return P;
  }
  // what the bar above names: the stretch the ruler shows, less a sliver at either edge
  const sa = TY(VH - 16);
  const sb = TY(16);
  return {
    a: sa,
    b: Math.max(sb, sa + 1),
    you,
    x0: X0,
    half: HALF_MAX,
    sw: tree ? SW : ONE,
    rules,
    hits: marks.map((m) => ({ g: m.g, tx: m.x, ty: m.y, box: m.shown ? (m.box ?? null) : null, hid: !!m.hid, done: m.done, pts: along(m) })),
  };
}
