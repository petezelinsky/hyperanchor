/*
 * Painting the road, as a navigator shows a route. Ahead it is one slim line, from you up to your last goal: every goal a
 * circle on it at its date, and every obstacle Claude sees coming a small diamond on it at the day it is likely to start.
 * The stretch you are on, up to the nearest goal, is dark; the rest of the way is quiet until you point at a goal on it.
 * Everything on the line says its name to the right of it, in one column: a goal in its own weight, an obstacle more
 * quietly. Far ahead the line goes out of sight before it reaches the next step. Behind you is the road you walked,
 * light, a little wider where more got done; a goal you reached lies on it, a disc. The time is words to the left of the
 * line, with no lines of their own. No tasks on the line: the day under the pointer lights up, and opens with its tasks.
 *
 * Arriving, the line draws itself from you up to the last goal, and each circle and diamond lands as the line reaches it,
 * its words a moment after. One that comes later (Claude has just looked ahead) lands the same way.
 */
import { MONTHS, MONTHS_SHORT, dayShort, formatShort, shortRange } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { S, back, clamp, dayDate, monthStart, smooth, warp, weekOf, ymdOf, type Hurdle, type World } from "./world";

const TAU = 2 * Math.PI;
const ROAD = 12; // behind you, the road at its widest
const LINE = 6; // ahead, the line
export const GOAL_R = 7; // a goal: a ring
const DONE_R = 5.5; // a goal you reached: a disc, as heavy to the eye as the ring
const OB_R = 5.6; // an obstacle: a diamond, this far from its middle to a corner
const HALF_MIN = 1.25; // behind you: half the road's width after days off, and after the hardest days
const HALF_MAX = ROAD / 2;
/** Where everything on the line says its name: this far to the right of it. */
const WORDS_X = GOAL_R + 13;
/** Where the time is said: its words end this far to the left of the line (clear of you). */
export const RULE_X = 28;
/** Far ahead the line goes out of sight over this many pixels, before it reaches the next step. */
export const FADE = 48;
/** The family the page is set in, when it can't be read. */
export const FAM = '-apple-system, BlinkMacSystemFont, "SF Pro Text", Inter, system-ui, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif';

/* Arriving, in ms. The page settles for a moment, then the line draws itself; a circle or a diamond lands as the line
   comes within a few pixels of it, and its words follow. */
const ENTER_WAIT = 70;
const LINE_MS = 620;
const LAND_MS = 260;
const WORDS_WAIT = 80;
const WORDS_MS = 220;
const LEAD_PX = 14;
/** How long a circle or a diamond takes to land, words and all. */
export const LANDING_MS = WORDS_WAIT + WORDS_MS;
/** How long arriving takes, from the first frame to the last word. */
export const ARRIVING_MS = ENTER_WAIT + LINE_MS + LANDING_MS;
/* The line's tip along its way, 0…1 in → 0…1 out: a soft start (a slow first frame never shows as a jump), most of the
   way in the first half, and a long, quiet end. `tipWhen` is the same curve read backwards: when the tip gets that far. */
const tipAt = (k: number) => 1 - Math.pow(1 - Math.pow(clamp(k, 0, 1), 1.5), 2.4);
const tipWhen = (p: number) => Math.pow(1 - Math.pow(1 - clamp(p, 0, 1), 1 / 2.4), 1 / 1.5);
const easeOut = (k: number) => 1 - Math.pow(1 - clamp(k, 0, 1), 3);
/** How a goal and an obstacle are named to the engine: what tells one that has just come from the ones that stood. */
export const goalKey = (id: string) => `g:${id}`;
export const obstacleKey = (id: string) => `o:${id}`;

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

/** What the pointer is on, or what is open: a goal, an obstacle, or a stretch of days (a day on the line, or a word of the ruler). */
export type Mark = { kind: "goal"; goal: string } | { kind: "obstacle"; id: string } | { kind: "day" | "week" | "month"; a: number; b: number; rule?: boolean };
export type Stretch = Extract<Mark, { a: number }>;
export const isStretch = (m: Mark | null): m is Stretch => !!m && m.kind !== "goal" && m.kind !== "obstacle";
export type View = { z: number; cy: number };
export type Rect = { x: number; y: number; w: number; h: number };
export type Rule = Rect & { a: number; b: number; kind: "day" | "week" | "month" };
/** A goal or an obstacle on the line, for the pointer: its circle or diamond, and its words when they show. */
export type Hit = { mark: Mark; x: number; y: number; r: number; box: Rect | null };
/** What a frame shows: the days in view, where you stand, and what the pointer can touch. */
export type Seen = {
  a: number;
  b: number;
  you: { x: number; y: number };
  x0: number;
  /** How far from the middle of the line a point still touches it, at a moment. */
  reach: (t: number) => number;
  /** The line's far end: past it there is nothing to point at. */
  end: number;
  rules: Rule[];
  hits: Hit[];
};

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
  /** Arriving: how long the map has been open, in ms (null once everything stands). */
  enter?: number | null;
  /** A goal or an obstacle that came after the map opened: how long ago it began to land, in ms (below zero: not yet). */
  since?: ((key: string) => number | null) | null;
  /** A glint running up the line to a goal, 0…1. */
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

/** A goal or an obstacle on the line, with its words once they are laid out. */
type Spot = {
  mark: Mark;
  g: string;
  name: string;
  sub: string;
  /** A goal you reached (a disc on the road behind you). */
  done: boolean;
  ob: Hurdle | null;
  x: number;
  y: number;
  t: number;
  /** How long ago it began to land, in ms (Infinity: it stands). */
  age: number;
  /** As it lands: how much of it shows, 0…1, and its size, 0.5…1. */
  a: number;
  s: number;
  text?: string;
  ly?: number;
  nw?: number;
  /** Its date goes under the name (no room beside it). */
  under?: boolean;
  box?: Rect;
  shown?: boolean;
};

export function draw(ctx: CanvasRenderingContext2D, W: World, VW: number, VH: number, v: View, pal: Pal, o: DrawOpts): Seen {
  const z = v.z;
  const land = pal.land;
  const ink = pal.ink;
  const { T0, END, NOW } = W;
  const nowT = o.now ?? W.nowT;
  const X0 = trunkX(VW);
  const EW = VW - o.inset;
  const narrow = VW < 560;
  const hov = o.hover;
  const sel = o.sel;
  const goalOfOb = (id: string) => W.hurdles.find((h) => h.id === id)?.g ?? null;
  // A goal that is open (or the goal of an open obstacle): its way stays dark, the rest steps back. A goal pointed at
  // does the same, more lightly.
  const focus = sel?.kind === "goal" ? sel.goal : sel?.kind === "obstacle" ? goalOfOb(sel.id) : null;
  const point = hov?.kind === "goal" ? hov.goal : null;
  const obOn = (id: string) => (hov?.kind === "obstacle" && hov.id === id) || (sel?.kind === "obstacle" && sel.id === id);
  const obSelected = (id: string) => sel?.kind === "obstacle" && sel.id === id;
  // A goal whose obstacle the pointer is on answers softly.
  const nearGoal = hov?.kind === "obstacle" ? goalOfOb(hov.id) : null;
  // what steps back: everything not of the goal that is open, or pointed at
  const stepsBack = (g: string) => (focus ? focus !== g && point !== g : !!point && point !== g);
  const font = (px: number, wt = 400) => (ctx.font = `${wt} ${px}px ${o.font}`);
  const WE = warp(W, z); // close up, today is taller than the other days
  const Y = (t: number) => VH / 2 + (T0 - S(W, t, WE) - v.cy) * z;
  const TY = (y: number) => back(W, T0 - v.cy - (y - VH / 2) / z, WE);
  const tTop = TY(0);
  const tBot = TY(VH);
  const pad = 200 / z;
  const blocks = o.blocks;
  const blocked = (r: Rect, more?: Rect[]) => blocks.some((b) => overlap(r, b)) || !!more?.some((b) => overlap(r, b));
  // Far ahead the line goes out of sight just under the next step (or the top edge), and what stands on it there with it:
  // nothing shows through from behind the next step.
  const cap = blocks.find((b) => b.y <= 0 && b.x <= X0 && X0 <= b.x + b.w);
  const fogY = cap ? cap.y + cap.h - 6 : -8;
  const clear = (y: number) => smooth(fogY, fogY + FADE, y);

  ctx.clearRect(0, 0, VW, VH);
  ctx.fillStyle = land;
  ctx.fillRect(0, 0, VW, VH);
  ctx.lineJoin = "round";
  ctx.lineCap = "round";

  const you = { x: X0, y: Y(nowT) };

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
  function diamond(x: number, y: number, r: number) {
    ctx.beginPath();
    ctx.moveTo(x, y - r);
    ctx.lineTo(x + r, y);
    ctx.lineTo(x, y + r);
    ctx.lineTo(x - r, y);
    ctx.closePath();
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

  // ── what stands on the line: the goals ahead (a ring at their date), the goals reached (a disc on the road behind
  //    you), and the obstacles (a diamond at their day)
  const goals: Spot[] = [];
  const tips = new Map<string, number>();
  for (const s of W.strands) {
    const y = Y(s.tip);
    tips.set(s.g, s.tip);
    goals.push({ mark: { kind: "goal", goal: s.g }, g: s.g, name: s.name, sub: s.sub, done: false, ob: null, x: X0, y, t: s.tip, age: Infinity, a: 1, s: 1 });
  }
  for (const r of W.reached) {
    let t = r.tip;
    let y = Y(t);
    if (Math.abs(y - you.y) < 26) {
      y = you.y + 26; // right beside you: it stands clear of you
      t = TY(y);
    }
    goals.push({ mark: { kind: "goal", goal: r.g }, g: r.g, name: r.name, sub: r.sub, done: true, ob: null, x: X0, y, t, age: Infinity, a: 1, s: 1 });
  }
  let lastM: Spot | null = null;
  for (const m of goals) if (!m.done && (!lastM || m.y < lastM.y)) lastM = m;
  // the line ahead ends at the last goal; with none, it runs on and fades
  const topT = lastM ? lastM.t : END;
  const topY = lastM ? lastM.y + GOAL_R : Y(Math.min(END, tTop + pad));

  // ── arriving: the line draws itself from you up to its end (as much of it as is in view), and what stands on it lands
  //    as the tip comes near. What came after the map opened lands by itself. The past lies still.
  const enter = o.enter ?? null;
  const run = Math.max(1, you.y - Math.max(topY, -40));
  const tipY = enter === null ? -Infinity : you.y - run * tipAt((enter - ENTER_WAIT) / LINE_MS);
  function settle(m: Spot, key: string) {
    const late = o.since?.(key) ?? null;
    const first = enter === null ? Infinity : enter - ENTER_WAIT - LINE_MS * tipWhen((you.y - m.y - LEAD_PX) / run);
    m.age = late === null ? first : Math.min(first, late);
    m.a = clamp((m.age / LAND_MS) * 2.2, 0, 1);
    m.s = 0.5 + 0.5 * easeOut(m.age / LAND_MS);
  }
  for (const m of goals) if (!m.done) settle(m, goalKey(m.g));
  const obs: Spot[] = [];
  // One that would sit on you, on a goal's ring or on another obstacle waits for a closer look. Kept first: the one
  // pointed at or open, then those of the goal pointed at or open, then the soonest.
  const rank = (h: Hurdle) => (obOn(h.id) ? 0 : h.g === focus || h.g === point ? 1 : 2);
  const taken: number[] = [];
  for (const h of W.hurdles.slice().sort((p, q) => rank(p) - rank(q) || p.t - q.t)) {
    const y = Y(h.t);
    if (y < -40 || y > VH + 40) continue;
    // while its goal is still on its way to where it now stands (see the engine), the line doesn't reach this far yet
    if (h.t > (tips.get(h.g) ?? Infinity)) continue;
    if (Math.abs(y - you.y) < 22 || goals.some((m) => !m.done && Math.abs(m.y - y) < GOAL_R + OB_R + 3) || taken.some((q) => Math.abs(q - y) < 2 * OB_R + 4)) continue;
    taken.push(y);
    const m: Spot = { mark: { kind: "obstacle", id: h.id }, g: h.g, name: h.o.title, sub: "", done: false, ob: h, x: X0, y, t: h.t, age: Infinity, a: 1, s: 1 };
    settle(m, obstacleKey(h.id));
    obs.push(m);
  }

  // ── words, in one column to the right of the line. A goal says its name, and nothing else until you point at it: then
  //    its date too; the nearest goal ahead says it a little louder, like the stretch that leads to it. An obstacle says
  //    what it is, more quietly. Laid out first, so the time can give way to them; names that would sit on each other
  //    move up, and a thin line keeps them to their mark.
  const boxes: Rect[] = [];
  const nameSize = narrow ? 13.5 : 14.5;
  const obSize = narrow ? 12.5 : 13;
  let nextM: Spot | null = null;
  for (const m of goals) if (!m.done && (!nextM || m.y > nextM.y)) nextM = m;
  const loud = (m: Spot) => (m === nextM && !stepsBack(m.g)) || point === m.g || focus === m.g;
  const wordFont = (m: Spot) => (m.ob ? font(obSize, 400) : font(nameSize, loud(m) ? 600 : 500));
  const spots = goals.concat(obs);
  const lx = X0 + WORDS_X;
  let top = Infinity;
  for (const m of spots.slice().sort((p, q) => q.y - p.y)) {
    const isOb = !!m.ob;
    wordFont(m);
    // the room up to the edge, less the box's own padding (9) and a margin, so a name that fits is never cut off
    const room = Math.min(narrow ? (isOb ? 170 : 200) : isOb ? 240 : 260, EW - 14 - lx);
    const s = room >= 44 ? fit(ctx, m.name, room) : "";
    const nw = s ? ctx.measureText(s).width : 0;
    // a goal you point at says its date too: beside the name, or under it when there is no room, and then the words
    // below it keep further off
    let under = false;
    if (!isOb && m.sub && (point === m.g || focus === m.g)) {
      font(12.5, 400);
      under = lx + nw + 10 + ctx.measureText(m.sub).width >= EW - 8;
    }
    const gap = isOb ? 20 : under ? 40 : 22;
    const cy = Math.min(m.y, top - gap);
    if (cy < -40 || cy > VH + 40) continue;
    const box = { x: lx - 9, y: cy - 12, w: Math.ceil(nw) + 18, h: under ? 42 : 24 };
    m.text = s;
    m.ly = cy;
    m.nw = nw;
    m.under = under;
    m.box = box;
    top = cy;
    // under the next step or the panel, or off the edge: the words wait
    const hid = !s || blocked(box) || box.x + box.w > EW - 4;
    if (hid) continue;
    // the time gives way to the words from the first frame, before they have landed: nothing has to move aside later
    boxes.push(box);
    m.shown = m.age > WORDS_WAIT;
  }

  // ── time: words to the left of the line, with no lines of their own. From far away they count months, closer weeks,
  //    close up days. A word opens the panel.
  const aMo = 1 - smooth(8.5, 10, z);
  const aWk = smooth(10, 11.5, z) * (1 - smooth(60, 68, z));
  const aDy = smooth(70, 78, z);
  const rules: Rule[] = [];
  const thisYear = ymdOf(NOW).y;
  const stretchOn = (q: Mark | null, a: number, b: number) => isStretch(q) && q.a === a && q.b === b;
  const ruleX = X0 - RULE_X; // where a word ends
  function rule(alpha: number, a: number, b: number, name: string, cur: boolean, kind: Rule["kind"]) {
    const hh = 10;
    let cy = (Y(a) + Y(b)) / 2;
    // a stretch taller than the screen: its word stays in view, clear of the next step
    if (Y(a) - Y(b) > VH * 0.5) cy = clamp(clamp(cy, Y(b) + 24, Y(a) - 24), Math.max(150, fogY + FADE), VH - 80);
    if (cy < hh + 6 || cy > VH - hh - 6 || cy < Y(b) + 8 || cy > Y(a) - 8) return false;
    const on = (isStretch(hov) && hov.rule && hov.a === a && hov.b === b) || stretchOn(sel, a, b);
    font(12, cur || on ? 600 : 500);
    const wdt = ctx.measureText(name).width;
    const x = ruleX - wdt;
    if (x < 4 || blocked({ x: x - 6, y: cy - hh, w: wdt + 12, h: 2 * hh }, boxes)) return false;
    ctx.globalAlpha = alpha;
    if (on) {
      ctx.fillStyle = stretchOn(sel, a, b) ? pal.sel : pal.halo;
      rrect({ x: x - 10, y: cy - hh - 3, w: wdt + 20, h: 2 * hh + 6 }, 9);
      ctx.fill();
    }
    ctx.globalAlpha = alpha * clear(cy - hh);
    ctx.fillStyle = cur || on ? pal.ink : pal.ink3;
    ctx.fillText(name, x, cy + 0.5);
    if (alpha > 0.5) rules.push({ x: x - 14, y: cy - hh - 5, w: wdt + 22, h: 2 * hh + 10, a, b, kind });
    return true;
  }
  ctx.textAlign = "left";
  ctx.textBaseline = "middle";
  if (aMo > 0.01) {
    // Far out the months get thin: then every second, third or sixth says its name, counted from this month so that it
    // always does. A word carries its year when the year changes.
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
      if (said && rule(aMo, t, b, names[m - 1] + (y !== year ? ` ${y}` : ""), t <= NOW && NOW < b, "month")) year = y;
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

  // ── a day (or a stretch) pointed at or open: soft ground under the line there, a little wider than the line, so even a
  //    day too thin to see shows where it is
  // a stretch that fills the view needs no tone: there is nothing to tell it from
  const cover = (a: number, b: number) => {
    const ya = Math.max(0, Y(Math.min(b, END)));
    const yb = Math.min(VH, Y(Math.max(a, T0)));
    return 1 - smooth(0.42, 0.78, Math.max(0, yb - ya) / VH);
  };
  function ground(q: Mark | null, color: string) {
    if (!isStretch(q)) return;
    const a = Math.max(q.a, T0, tBot - pad);
    const b = Math.min(q.b, topT, tTop + pad);
    if (!(b > a)) return;
    const k = cover(q.a, q.b);
    if (k < 0.01) return;
    let y0 = Y(b);
    let y1 = Y(a);
    if (y1 - y0 < 12) {
      const c = (y0 + y1) / 2;
      y0 = c - 6;
      y1 = c + 6;
    }
    const mid = (a + b) / 2;
    const w = (y1 - y0 > 40 ? HALF_MAX : Math.max(LINE / 2, mid < nowT ? half(clamp(mid, T0, nowT)) : 0)) + 8;
    ctx.globalAlpha = k;
    ctx.fillStyle = color;
    rrect({ x: X0 - w, y: y0, w: 2 * w, h: y1 - y0 }, 9);
    ctx.fill();
    ctx.globalAlpha = 1;
  }
  const sameStretch = isStretch(hov) && isStretch(sel) && hov.a === sel.a && hov.b === sel.b;
  if (!sameStretch) ground(hov, pal.halo);
  ground(sel, pal.sel);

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
  function tonePast(q: Mark | null, color: string) {
    // a stretch behind you that is open or pointed at: darker, and never thinner than a few pixels
    if (!isStretch(q)) return;
    let a = Math.max(q.a, T0, tBot - pad);
    let b = Math.min(q.b, nowT, tTop + pad);
    if (!(b > a)) return;
    const k = cover(q.a, q.b);
    if (k < 0.01) return;
    if (Y(a) - Y(b) < 6) {
      const c = (Y(a) + Y(b)) / 2;
      a = Math.max(T0, TY(c + 3));
      b = Math.min(nowT, TY(c - 3));
    }
    if (b > a) band(a, b, color, k);
  }
  if (!sameStretch) tonePast(hov, pal.pastHov);
  tonePast(sel, pal.pastOn);

  // ── ahead: the line, from you to the last goal. The stretch you are on, up to the nearest goal, is dark, and the rest
  //    of the way quiet. A goal pointed at or open keeps its whole way dark; past an open one the line steps back
  //    further. With no goal ahead, the whole line is quiet: it runs on and fades out.
  function single(ya: number, yb: number, color: string) {
    // arriving, the line reaches as far as its tip, and is round there
    const tip = yb < tipY;
    if (tip) yb = tipY;
    if (!(ya > yb)) return;
    ctx.beginPath();
    ctx.moveTo(X0, ya);
    ctx.lineTo(X0, yb);
    ctx.lineCap = "butt";
    ctx.lineWidth = LINE;
    ctx.strokeStyle = color;
    ctx.stroke();
    if (tip) {
      ctx.beginPath();
      ctx.arc(X0, yb, LINE / 2, 0, TAU);
      ctx.fillStyle = color;
      ctx.fill();
    }
  }
  const fm = focus ? (goals.find((m) => m.g === focus && !m.done) ?? null) : null;
  const pm = fm ?? (point ? (goals.find((m) => m.g === point && !m.done) ?? null) : null);
  const lead = pm ?? nextM;
  if (you.y > -200 && tBot - pad < END) {
    single(you.y, topY, fm ? pal.dim : pal.dimHov);
    if (lead) single(you.y, lead.y + GOAL_R, ink);
    if (!lastM) {
      // nothing ahead yet: past the last day it fades
      const f0 = Y(W.last + 1);
      const f1 = Y(END);
      if (f0 > -10 && f1 < VH + 10) {
        const fd = ctx.createLinearGradient(0, f0, 0, f1);
        fd.addColorStop(0, rgba(land, 0));
        fd.addColorStop(1, rgba(land, 1));
        ctx.fillStyle = fd;
        ctx.fillRect(X0 - LINE / 2 - 2, f1 - 2, LINE + 4, f0 - f1 + 2);
      }
    }
    // now and then a glint runs from you up the line to your next step's goal; after a step is done, a brighter one
    const lit = o.lit;
    if (lit) {
      const lg = goals.find((m) => m.g === lit.g && !m.done);
      const stop = lg ? lg.y + GOAL_R + 2 : topY;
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
        ctx.moveTo(X0, you.y - s0);
        ctx.lineTo(X0, you.y - s1);
        ctx.lineCap = "butt";
        ctx.lineWidth = LINE - 2;
        ctx.strokeStyle = gl;
        ctx.stroke();
      }
    }
  }
  ctx.lineCap = "round";
  // far ahead all of it goes out of sight: the line, the road and the ground under them
  if (fogY + FADE > 0) {
    const fog = ctx.createLinearGradient(0, fogY, 0, fogY + FADE);
    for (const k of [0, 0.25, 0.5, 0.75, 1]) fog.addColorStop(k, rgba(land, 1 - k * k * (3 - 2 * k)));
    ctx.fillStyle = fog;
    ctx.fillRect(X0 - HALF_MAX - 12, 0, ROAD + 24, fogY + FADE);
  }

  // ── a day ahead pointed at or open: its stretch of the line turns hollow, a bead that shows from any distance
  function bead(q: Mark | null, on: boolean) {
    if (!isStretch(q) || q.kind !== "day") return;
    const a = Math.max(q.a, nowT);
    const b = Math.min(q.b, topT);
    if (!(b > a)) return;
    const y0 = Y(b);
    const y1 = Y(a);
    if (y1 < -20 || y0 > VH + 20) return;
    const h = Math.max(y1 - y0 - 2, 8);
    const w = LINE + 6;
    ctx.globalAlpha = clear((y0 + y1) / 2 - h / 2);
    rrect({ x: X0 - w / 2, y: (y0 + y1) / 2 - h / 2, w, h }, w / 2);
    ctx.fillStyle = land;
    ctx.fill();
    ctx.lineWidth = on ? 2.2 : 1.6;
    ctx.strokeStyle = ink;
    ctx.stroke();
    ctx.globalAlpha = 1;
  }
  if (enter === null) {
    if (!sameStretch) bead(hov, false);
    bead(sel, true);
  }

  // ── the obstacles: a small diamond on the line, white inside like a goal's ring
  for (const m of obs) {
    if (m.y < -30 || m.y > VH + 30 || m.a < 0.02 || !m.ob) continue;
    const on = obOn(m.ob.id);
    ctx.globalAlpha = m.a * clear(m.y - OB_R);
    if (on) {
      // under the diamond, never over it
      ctx.beginPath();
      ctx.arc(m.x, m.y, OB_R + 10, 0, TAU);
      ctx.fillStyle = obSelected(m.ob.id) ? pal.sel : pal.halo;
      ctx.fill();
    }
    diamond(m.x, m.y, (on ? OB_R + 0.6 : OB_R) * m.s);
    ctx.fillStyle = land;
    ctx.fill();
    ctx.lineJoin = "round";
    ctx.lineWidth = on ? 2.4 : 2;
    ctx.strokeStyle = stepsBack(m.g) && !on ? pal.tick : ink;
    ctx.stroke();
  }
  ctx.globalAlpha = 1;

  // ── the goals: a ring ahead, a disc behind you
  for (const m of goals) {
    if (m.y < -30 || m.y > VH + 30 || m.a < 0.02) continue;
    const on = point === m.g || focus === m.g;
    const R = (m.done ? DONE_R : GOAL_R) * m.s;
    const show = m.a * clear(m.y - GOAL_R);
    ctx.globalAlpha = show;
    if (on || nearGoal === m.g) {
      // under the ring, never over it
      ctx.beginPath();
      ctx.arc(m.x, m.y, R + 9, 0, TAU);
      ctx.fillStyle = focus === m.g ? pal.sel : pal.halo;
      ctx.fill();
    }
    const tone = stepsBack(m.g) ? pal.tick : ink;
    if (m.done) {
      ctx.beginPath();
      ctx.arc(m.x, m.y, R + 2.5, 0, TAU);
      ctx.fillStyle = land;
      ctx.fill();
      ctx.beginPath();
      ctx.arc(m.x, m.y, R, 0, TAU);
      ctx.fillStyle = tone;
      ctx.fill();
    } else {
      ctx.beginPath();
      ctx.arc(m.x, m.y, R - 0.4, 0, TAU);
      ctx.fillStyle = land;
      ctx.fill();
      ctx.lineWidth = on ? 3 : 2.4;
      ctx.strokeStyle = tone;
      ctx.stroke();
    }
    if (o.lit?.strong && o.lit.g === m.g && o.lit.k > 0.62) {
      // the light arrives: the goal answers
      const u = (o.lit.k - 0.62) / 0.38;
      ctx.globalAlpha = 0.5 * (1 - u) * show;
      ctx.beginPath();
      ctx.arc(m.x, m.y, GOAL_R + 3 + 14 * u, 0, TAU);
      ctx.lineWidth = 1.5;
      ctx.strokeStyle = pal.ink;
      ctx.stroke();
    }
  }
  ctx.globalAlpha = 1;

  // ── their words, with a thin line back to the mark when they had to move up
  ctx.textBaseline = "middle";
  function words(m: Spot, on: boolean) {
    const isOb = !!m.ob;
    const back = stepsBack(m.g) && !on;
    // landing, the words come out of the line into their place
    const k = easeOut((m.age - WORDS_WAIT) / WORDS_MS);
    const x = lx - 6 * (1 - k);
    const ly = m.ly ?? 0;
    ctx.globalAlpha = k * clear(ly - 10);
    if (m.y - ly > 11) {
      // the words moved well up from their mark: a hairline joins them
      const x1 = m.x + (isOb ? OB_R : GOAL_R) + 3;
      const x2 = x - 3;
      ctx.beginPath();
      ctx.moveTo(x1, m.y);
      ctx.lineTo((x1 + x2) / 2, m.y);
      ctx.lineTo((x1 + x2) / 2, ly);
      ctx.lineTo(x2, ly);
      ctx.lineWidth = 1;
      ctx.lineJoin = "round";
      ctx.strokeStyle = pal.tick;
      ctx.stroke();
    }
    wordFont(m);
    text(m.text ?? "", x, ly + 0.5, back ? pal.ink3 : isOb ? (on ? ink : pal.ink2) : m.done ? pal.ink2 : ink);
    if (on && m.sub) {
      font(12.5, 400);
      // beside the name, or under it when there is no room (the layout kept that line free)
      if (m.under) text(m.sub, x, ly + 18.5, pal.ink3);
      else text(m.sub, x + (m.nw ?? 0) + 10, ly + 1, pal.ink3);
    }
  }
  const isOn = (m: Spot) => (m.ob ? obOn(m.ob.id) : point === m.g || focus === m.g);
  for (const m of spots) if (m.shown && !isOn(m)) words(m, false);
  for (const m of spots) if (m.shown && isOn(m)) words(m, true);
  ctx.globalAlpha = 1;

  // where it began
  const ys = Y(T0);
  if (T0 < NOW - 1 && ys > -20 && ys < VH + 20 && ys - you.y > 30) {
    font(12.5, 500);
    const r = { x: lx - 9, y: ys - 10, w: 160, h: 20 };
    if (!blocked(r, boxes)) text(`${tr("Start")} · ${formatShort(dayDate(T0))}`, lx, ys + 0.5, pal.ink3);
  }
  ctx.globalAlpha = 1;

  // what the bar above names: the stretch the ruler shows, less a sliver at either edge
  const sa = TY(VH - 16);
  const sb = TY(16);
  return {
    a: sa,
    b: Math.max(sb, sa + 1),
    you,
    x0: X0,
    reach: (t: number) => (t <= nowT ? Math.max(18, half(clamp(t, T0, nowT)) + 8) : 18),
    // arriving, the line ends at its tip
    end: enter === null ? topT : Math.min(topT, TY(tipY)),
    rules,
    // what has landed can be pointed at
    hits: goals
      .filter((m) => m.age >= LAND_MS)
      .map((m): Hit => ({ mark: m.mark, x: m.x, y: m.y, r: 15, box: m.shown ? (m.box ?? null) : null }))
      .concat(obs.filter((m) => m.age >= LAND_MS).map((m): Hit => ({ mark: m.mark, x: m.x, y: m.y, r: 13, box: m.shown ? (m.box ?? null) : null }))),
  };
}
