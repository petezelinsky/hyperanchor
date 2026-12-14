/*
 * The map's moving parts: where you look (a zoom and a moment), the pointer, the wheel and two fingers, the keys, and
 * the little animations. It paints on its own, frame by frame, and tells the page only what the page shows: the card
 * under the pointer, what to open, the days in view and the scale.
 */
import { ARRIVING_MS, FADE, FAM, LANDING_MS, PAL_TOKENS, RULE_X, draw, goalKey, isStretch, obstacleKey, trunkX, type Hit, type Mark, type Pal, type Rect, type Seen, type View } from "./draw";
import { S, back, clamp, warp, type World } from "./world";

export type Scale = "week" | "month" | "year";
/** The card for what the pointer is on: beside its word on the ruler, beside the line, or at the bottom. */
export type Card = { mark: Mark; x: number; y: number; side: "left" | "right" | "bottom" };

const ZMAX = 230; // px for a day, at the closest
const Z_WEEK = 144;
const Z_MONTH = 26;
/** The panel's width, with its margin: it lies over the map's empty side and moves nothing. */
export const DRAWER = 352;
const CARD_H = 86;
const OB_CARD_H = 156; // an obstacle's card: what it is, why, and what to do
/** A goal that stands elsewhere now (one with no date stands past its obstacles, and they have just come) goes there in this long. */
const MOVE_MS = 520;
/** Obstacles that come together land one after another, the nearest first, this far apart. */
const LAND_GAP_MS = 70;
/** The map's clock never moves by more than this in one frame (two frames at 60 a second). */
const FRAME_MAX_MS = 34;

export const scaleOf = (z: number): Scale => (z >= 60 ? "week" : z >= 9 ? "month" : "year");

type Callbacks = {
  card: (c: Card | null) => void;
  open: (m: Mark) => void;
  /** The days in view, and whether you are among them. */
  span: (a: number, b: number, today: boolean) => void;
  /** The scale changed by zooming (not when the page asked for one). */
  scale: (s: Scale) => void;
  kb: (on: boolean) => void;
  escape: () => void;
};
type Els = { canvas: HTMLCanvasElement; host: HTMLElement; top: HTMLElement | null; you: HTMLElement | null };

const calm = () => typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
export const same = (p: Mark | null, q: Mark | null) => {
  if (p === q) return true;
  if (!p || !q || p.kind !== q.kind) return false;
  if (p.kind === "goal") return q.kind === "goal" && p.goal === q.goal;
  if (p.kind === "obstacle") return q.kind === "obstacle" && p.id === q.id;
  return isStretch(q) && p.a === q.a && p.b === q.b && !p.rule === !q.rule;
};

export class MapEngine {
  private W: World;
  private cv: HTMLCanvasElement;
  private host: HTMLElement;
  private topEl: HTMLElement | null;
  private youEl: HTMLElement | null;
  private cb: Callbacks;
  private view: View | null = null;
  private vw = 0;
  private vh = 0;
  private dpr = 2;
  private pal = {} as Pal;
  private font = FAM;
  private seen: Seen | null = null;
  private hover: Mark | null = null;
  private pointed: Mark | null = null; // a goal the keyboard is on (its button in the list for screen readers)
  private sel: Mark | null = null;
  private inset = 0;
  private scaleNow: Scale;
  private touched = false; // the person moved the map: a new size keeps what they look at
  private raf = 0;
  private fa = 0; // flying
  private ga = 0; // you moving after a step is done
  private pa = 0; // the glint
  private wa = 0; // arriving
  private beat = 0;
  /** The map's own clock for what arrives, in ms. It moves with the frames and never by more than two frames' worth at
   *  once: when the page is busy (it is, as it opens) the motion waits for it instead of skipping ahead. */
  private clock = 0;
  private ticked = 0;
  /** Arriving: when the map opened, on that clock (null once everything stands). */
  private entered: number | null = null;
  /** What came after the map opened: when it begins to land. */
  private landing = new Map<string, number>();
  /** A goal on its way to where it now stands: from where, and since when. */
  private moving = new Map<string, { from: number; at: number }>();
  private flow: { g: string; k: number } | null = null;
  private anim: { now: number; glint: number; g: string; strong: boolean } | null = null;
  private drag: { x: number; y: number; t: number; moved: boolean; touch: boolean } | null = null;
  private pts = new Map<number, { x: number; y: number }>();
  private pinch: { d0: number; z0: number; t: number } | null = null;
  private quietFocus = false;
  private lastSpan = "";
  private cur = "";
  private ro: ResizeObserver | null = null;
  private mo: MutationObserver | null = null;
  private off: (() => void)[] = [];

  constructor(els: Els, W: World, scale: Scale, cb: Callbacks) {
    this.cv = els.canvas;
    this.host = els.host;
    this.topEl = els.top;
    this.youEl = els.you;
    this.W = W;
    this.cb = cb;
    this.scaleNow = scale;
    this.readLook();
    const on = <K extends keyof HTMLElementEventMap>(el: HTMLElement, k: K, f: (e: HTMLElementEventMap[K]) => void, o?: AddEventListenerOptions) => {
      el.addEventListener(k, f as EventListener, o);
      this.off.push(() => el.removeEventListener(k, f as EventListener, o));
    };
    const cv = this.cv;
    on(cv, "pointerdown", (e) => this.down(e));
    on(cv, "pointermove", (e) => this.move(e));
    on(cv, "pointerup", (e) => this.up(e, false));
    on(cv, "pointercancel", (e) => this.up(e, true));
    // a mouse that leaves takes its pointing along; a finger always "leaves" as it lifts, and what it showed stays
    on(cv, "pointerleave", (e) => {
      if (e.pointerType !== "touch" && !this.drag && !this.pinch) this.setHover(null);
    });
    on(cv, "wheel", (e) => this.wheel(e), { passive: false });
    on(cv, "dblclick", (e) => this.twice(e));
    on(cv, "keydown", (e) => this.key(e));
    on(cv, "focus", () => this.cb.kb(!this.drag && !this.quietFocus && !this.pts.size));
    on(cv, "blur", () => this.cb.kb(false));
    const onVisible = () => this.paint();
    document.addEventListener("visibilitychange", onVisible);
    this.off.push(() => document.removeEventListener("visibilitychange", onVisible));
    this.ro = new ResizeObserver(() => this.sync());
    this.ro.observe(this.host);
    if (this.topEl) this.ro.observe(this.topEl);
    // the theme is the page's: a new one paints the map again
    this.mo = new MutationObserver(() => {
      this.readLook();
      this.paint();
    });
    this.mo.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "data-accent", "class", "style"] });
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    const onScheme = () => {
      this.readLook();
      this.paint();
    };
    mq.addEventListener("change", onScheme);
    this.off.push(() => mq.removeEventListener("change", onScheme));
    if (document.fonts) {
      document.fonts.ready.then(() => {
        this.readLook();
        this.paint();
      });
    }
    this.beat = window.setInterval(() => this.pulse(), 5200);
    this.sync();
  }

  destroy() {
    for (const f of this.off) f();
    this.off = [];
    this.ro?.disconnect();
    this.mo?.disconnect();
    window.clearInterval(this.beat);
    for (const id of [this.raf, this.fa, this.ga, this.pa, this.wa]) cancelAnimationFrame(id);
  }

  /** The map's colors and type, from the page (its tokens and its font). */
  private readLook() {
    const cs = getComputedStyle(this.host);
    this.pal = Object.fromEntries(Object.entries(PAL_TOKENS).map(([k, name]) => [k, cs.getPropertyValue(name).trim()])) as Pal;
    const fam = cs.fontFamily;
    this.font = fam && !/serif/.test(fam.replace(/sans-serif/g, "")) ? fam : FAM;
  }

  // ── what is drawn

  setWorld(W: World) {
    const old = this.W;
    if (W === old) return;
    const keep = this.view ? this.ty(this.vh / 2) : null;
    const fromNow = this.anim ? this.anim.now : old.nowT;
    this.W = W;
    if (this.view && keep !== null) this.view = this.hold(this.put(keep, this.vh / 2, this.view.z));
    if (this.view && !calm()) this.greet(old, W);
    // The far end of the road moved while the person hadn't touched the map: its frame takes all of it in again.
    if (this.view && !this.touched && !this.sel && Math.abs(W.last - old.last) > 0.5) {
      const to = this.frame(this.scaleNow);
      if (Math.abs(Math.log(to.z / this.view.z)) > 0.004 || Math.abs(to.cy - this.view.cy) * this.view.z > 1) this.fly(to);
    }
    // a step of today done (or undone): you move along the line, and a light runs on to its goal
    if (old.NOW === W.NOW && Math.abs(old.nowT - W.nowT) > 1e-6 && this.view && !calm()) {
      const done = W.day(W.NOW).done > old.day(old.NOW).done;
      const g = W.next?.kind === "task" ? W.next.item.g : (W.dest?.g ?? null);
      this.moveYou(fromNow, W.nowT, done, g ?? "_");
    } else this.paint();
  }

  /** What the new world has that the one before it had not lands on the line (Claude has just looked ahead), the nearest
   *  first; a goal that stands elsewhere now goes there, and what is new waits until it is nearly there. While the map
   *  is still arriving the line brings them, as it brings everything else: only what it has passed lands by itself. */
  private greet(old: World, W: World) {
    const had = new Set<string>();
    const was = new Map<string, number>();
    for (const s of old.strands) {
      had.add(goalKey(s.g));
      was.set(s.g, this.tipNow(s.g, s.tip));
    }
    for (const h of old.hurdles) had.add(obstacleKey(h.id));
    let wait = 0;
    for (const s of W.strands) {
      const from = was.get(s.g);
      if (from === undefined || Math.abs(from - s.tip) < 0.01) continue;
      this.moving.set(s.g, { from, at: this.clock });
      wait = MOVE_MS * 0.6;
    }
    const gap = this.entered === null ? LAND_GAP_MS : LAND_GAP_MS / 2;
    const fresh = [
      ...W.strands.filter((s) => !had.has(goalKey(s.g))).map((s) => ({ key: goalKey(s.g), t: s.tip })),
      ...W.hurdles.filter((h) => !had.has(obstacleKey(h.id))).map((h) => ({ key: obstacleKey(h.id), t: h.t })),
    ].sort((p, q) => p.t - q.t);
    fresh.forEach((m, i) => this.landing.set(m.key, this.clock + wait + i * gap));
    if (this.landing.size || this.moving.size) this.tick();
  }
  /** Where a goal stands on the line right now: on its way, when it is moving. */
  private tipNow(g: string, tip: number) {
    const m = this.moving.get(g);
    if (!m) return tip;
    const k = 1 - Math.pow(1 - clamp((this.clock - m.at) / MOVE_MS, 0, 1), 3);
    return m.from + (tip - m.from) * k;
  }
  /** The world as it is painted: a goal on its way to a new place is where it has got to. */
  private staged(): World {
    if (!this.moving.size) return this.W;
    return { ...this.W, strands: this.W.strands.map((s) => (this.moving.has(s.g) ? { ...s, tip: this.tipNow(s.g, s.tip) } : s)) };
  }

  setSel(sel: Mark | null, inset: number) {
    this.sel = sel;
    this.inset = inset;
    if (sel) this.setHover(null);
    this.paint();
  }

  /** A goal the keyboard is on: the map shows it as under the pointer. */
  point(m: Mark | null) {
    this.pointed = m;
    this.paint();
  }

  /** After the page changed what lies over the map (the next step's words): measure again. */
  layout() {
    this.placeTop();
    this.paint();
  }

  // ── views. A view is a zoom (px for a day) and the moment that stands in the middle of the screen (cy = days before the start, upward)

  private ys(t: number) {
    const v = this.view as View;
    return this.vh / 2 + (this.W.T0 - S(this.W, t, warp(this.W, v.z)) - v.cy) * v.z;
  }
  private ty(y: number) {
    const v = this.view as View;
    return back(this.W, this.W.T0 - v.cy - (y - this.vh / 2) / v.z, warp(this.W, v.z));
  }
  /** A moment at a height of the screen, at a zoom. */
  private put(t: number, y: number, z: number): View {
    return this.hold({ z, cy: this.W.T0 - S(this.W, t, warp(this.W, z)) - (y - this.vh / 2) / z });
  }
  /** A moment at a zoom. ahead: you stand low on the screen and the path runs on from you. */
  private aim(t: number, z: number, ahead: boolean) {
    return this.put(clamp(t, this.W.T0, this.W.END), this.vh * (ahead ? 0.66 : 0.5), z);
  }
  /** How far down the next step and its pill reach, and the stretch under them where the line goes out of sight: the
   *  road's far end stays clear of both. */
  private topClear() {
    const t = this.topEl;
    return t ? Math.max(96, t.offsetTop + t.offsetHeight + 16 + FADE) : 178;
  }
  private frame(s: Scale | "all"): View {
    const W = this.W;
    const vh = this.vh;
    const top = this.topClear();
    if (s === "week") return this.aim(W.nowT, Z_WEEK, true);
    if (s === "month") return this.aim(W.nowT, Z_MONTH, true);
    if (s === "all") return this.put(W.T0, vh - 62, Math.max(0.2, (vh - 62 - top) / Math.max(1, W.last - W.T0)));
    // the goals ahead, and the last months behind you. Goals far ahead pull the view back (down to about three years
    // on a screen), so the first look shows all of them; the ruler then names fewer months.
    const below = Math.min(250, Math.round(vh * 0.3));
    return this.put(W.nowT, vh - below, clamp((vh - below - top) / Math.max(1, W.last - W.nowT), 0.45, 4.4));
  }
  private zMin() {
    return Math.min(1.6, Math.max(0.2, (this.vh - 62 - this.topClear()) / Math.max(1, this.W.last - this.W.T0)));
  }
  /** The path never leaves the view altogether. */
  private hold(v: View): View {
    const m = (this.vh * 0.42) / v.z;
    return { z: v.z, cy: clamp(v.cy, -(this.W.END - this.W.T0) - m, m) };
  }
  private stop() {
    cancelAnimationFrame(this.fa);
    this.fa = 0;
  }
  private fly(to: View, ms = 560) {
    const from = this.view;
    this.stop();
    this.setHover(null);
    to = this.hold(to);
    if (!from || calm() || ms === 0) {
      this.view = to;
      this.paint();
      return;
    }
    const t0 = performance.now();
    const zoomed = Math.abs(Math.log(to.z / from.z)) > 0.02;
    const tick = () => {
      const k = Math.min(1, (performance.now() - t0) / ms);
      const e = 1 - Math.pow(1 - k, 3);
      const z = from.z * Math.pow(to.z / from.z, e);
      const u = zoomed ? (1 / from.z - 1 / z) / (1 / from.z - 1 / to.z) : e; // the moment aimed at moves straight across the screen
      this.view = k < 1 ? { z, cy: from.cy + (to.cy - from.cy) * u } : to;
      this.fa = k < 1 ? requestAnimationFrame(tick) : 0;
      this.drawNow();
    };
    this.fa = requestAnimationFrame(tick);
  }
  private seesNow() {
    if (!this.view) return null;
    const y = this.ys(this.anim ? this.anim.now : this.W.nowT);
    return y > 30 && y < this.vh - 30 ? y : null;
  }
  /** The moment the view is about: you, when you are in it. */
  private focusT() {
    return this.seesNow() !== null ? this.W.nowT : clamp(this.ty(this.vh / 2), this.W.T0, this.W.END);
  }

  /** The page picked a scale: the map goes there, around you when you are in view. */
  preset(s: Scale) {
    this.scaleNow = s;
    if (!this.view) return;
    this.touched = true;
    if (s === "year") return this.fly(this.frame("year"));
    const t = this.focusT();
    this.fly(this.aim(t, s === "week" ? Z_WEEK : Z_MONTH, t === this.W.nowT));
  }
  /** Earlier or later, by a step that suits the scale: a day, a week, a month or a season. */
  step(dir: -1 | 1) {
    if (!this.view) return;
    this.touched = true;
    const z = this.view.z;
    const t = clamp(this.ty(this.vh / 2), this.W.T0, this.W.END);
    this.fly(this.aim(clamp(t + dir * (z >= 300 ? 1 : z >= 60 ? 7 : z >= 9 ? 30 : 91), this.W.T0, this.W.END), z, false), 420);
  }
  /** Back to where you stand, at the scale you are at. */
  today() {
    if (!this.view) return;
    this.fly(this.frame(scaleOf(this.view.z)));
  }
  /** A scale picked again: its own view, around you, whatever the map was moved to since. */
  home(s: Scale) {
    this.scaleNow = s;
    if (!this.view) return;
    this.touched = true;
    this.fly(this.frame(s));
  }
  private zoomAt(z: number, y: number) {
    z = clamp(z, this.zMin(), ZMAX);
    return this.put(this.ty(y), y, z);
  }
  private zoomBy(f: number) {
    if (!this.view) return;
    this.touched = true;
    const z = this.view.z * f;
    const to = f < 1 && z <= this.zMin() * 1.02 ? this.frame("all") : this.zoomAt(z, this.seesNow() ?? this.vh / 2);
    this.fly(to, 320);
    this.told(to.z);
  }
  /** The scale after a zoom of the person's own: the page's switch follows it. */
  private told(z: number) {
    const s = scaleOf(z);
    if (s !== this.scaleNow) {
      this.scaleNow = s;
      this.cb.scale(s);
    }
  }

  /** The panel lies over the empty side of the map, so the road stays where it is. Only when what was opened is out of
   *  sight the map moves, at the same zoom, as far as it takes to see it. */
  reveal(sel: Mark) {
    if (!this.view) return;
    const W = this.W;
    const top = this.topClear() - 20;
    const bot = this.vh - 70;
    let a: number;
    let b: number;
    if (sel.kind === "goal" || sel.kind === "obstacle") {
      const t =
        sel.kind === "goal" ? (W.strands.find((s) => s.g === sel.goal)?.tip ?? W.reached.find((s) => s.g === sel.goal)?.tip) : W.hurdles.find((h) => h.id === sel.id)?.t;
      if (t === undefined) return;
      a = b = t;
    } else {
      a = Math.max(sel.a, W.T0);
      b = Math.min(sel.b, W.END);
    }
    const ya = this.ys(b);
    const yb = this.ys(a);
    let dy = 0;
    if (yb - ya > bot - top) {
      if (ya > bot - 60 || yb < top + 60) dy = (top + bot) / 2 - (ya + yb) / 2; // taller than the screen: enough that it shows
    } else if (ya < top) dy = top - ya;
    else if (yb > bot) dy = bot - yb;
    if (Math.abs(dy) < 1) return;
    this.fly({ z: this.view.z, cy: this.view.cy - dy / this.view.z }, 420);
  }

  // ── painting

  private sync() {
    const cv = this.cv;
    const w = cv.clientWidth;
    const h = cv.clientHeight;
    if (!w || !h) return;
    const dpr = Math.min(3, Math.max(2, window.devicePixelRatio || 1));
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(h * dpr)) {
      cv.width = Math.round(w * dpr);
      cv.height = Math.round(h * dpr);
    }
    const keep = this.view ? this.ty(this.vh / 2) : null;
    const resized = this.vw !== w || this.vh !== h;
    const born = !this.view;
    this.vw = w;
    this.vh = h;
    this.dpr = dpr;
    this.placeTop();
    if (born) {
      this.view = this.frame(this.scaleNow);
      if (!calm()) {
        this.entered = this.clock;
        this.tick();
      }
    } else if (resized && this.view) {
      // untouched, the view keeps its frame; moved, it keeps the moment in the middle
      this.view = this.touched || keep === null ? this.hold(this.put(keep ?? this.W.nowT, h / 2, this.view.z)) : this.frame(this.scaleNow);
    }
    this.drawNow();
  }
  /** The next step and its pill stand over the road, centred on it, on whole pixels, inside the map. */
  private placeTop() {
    const top = this.topEl;
    if (!top || !this.vw) return;
    const w = top.offsetWidth;
    const x = clamp(Math.round(trunkX(this.vw) - w / 2), 12, Math.max(12, this.vw - w - 12));
    const v = `${x}px`;
    if (top.style.left !== v) top.style.left = v;
    if (top.dataset.set !== "true") top.dataset.set = "true";
  }
  private paint() {
    if (this.raf) return;
    this.raf = requestAnimationFrame(() => {
      this.raf = 0;
      this.drawNow();
    });
  }
  /** What lies over the map: the next step with its pill, and the panel. */
  private blocks(): Rect[] {
    const out: Rect[] = [];
    const top = this.topEl;
    if (top && top.offsetWidth) out.push({ x: top.offsetLeft - 14, y: 0, w: top.offsetWidth + 28, h: top.offsetTop + top.offsetHeight + 10 });
    if (this.inset > 1) out.push({ x: this.vw - this.inset - 4, y: 0, w: this.inset + 4, h: this.vh });
    return out;
  }
  private drawNow() {
    const cv = this.cv;
    const v = this.view;
    if (!v || !this.vw) return;
    const ctx = cv.getContext("2d");
    if (!ctx) return;
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    const an = this.anim;
    const landing = this.landing;
    const seen = draw(ctx, this.staged(), this.vw, this.vh, v, this.pal, {
      font: this.font,
      hover: this.hover ?? this.pointed,
      sel: this.sel,
      blocks: this.blocks(),
      inset: this.inset,
      now: an ? an.now : null,
      enter: this.entered === null ? null : this.clock - this.entered,
      since: landing.size
        ? (key) => {
            const at = landing.get(key);
            return at === undefined ? null : this.clock - at;
          }
        : null,
      lit: an ? { g: an.g, k: an.glint, strong: an.strong } : this.flow ? { g: this.flow.g, k: this.flow.k } : null,
    });
    this.seen = seen;
    const you = this.youEl;
    if (you) {
      const off = seen.you.y < -40 || seen.you.y > this.vh + 40;
      you.style.transform = `translate(${seen.you.x.toFixed(2)}px,${seen.you.y.toFixed(2)}px)`;
      you.style.visibility = off ? "hidden" : "visible";
    }
    const today = this.seesNow() !== null;
    const key = `${Math.floor(seen.a)}|${Math.ceil(seen.b)}|${today}`;
    if (key !== this.lastSpan) {
      this.lastSpan = key;
      this.cb.span(seen.a, seen.b, today);
    }
  }

  /** Runs the map's clock while something arrives (the line as the map opens, what lands on it, a goal going to a new
   *  place), and paints every frame of it. */
  private tick() {
    if (this.wa) return;
    this.ticked = performance.now();
    const run = (now: number) => {
      this.clock += clamp(now - this.ticked, 0, FRAME_MAX_MS);
      this.ticked = now;
      if (this.entered !== null && this.clock - this.entered >= ARRIVING_MS) this.entered = null;
      for (const [key, at] of this.landing) if (this.clock - at >= LANDING_MS) this.landing.delete(key);
      for (const [g, m] of this.moving) if (this.clock - m.at >= MOVE_MS) this.moving.delete(g);
      this.wa = this.entered !== null || this.landing.size || this.moving.size ? requestAnimationFrame(run) : 0;
      // flying, or you moving along the line: those paint every frame themselves
      if (!this.fa && !this.ga) this.drawNow();
    };
    this.wa = requestAnimationFrame(run);
  }
  /** Now and then a little light runs up the line from you towards the goal of your next step: this is where you are going. */
  private pulse() {
    const W = this.W;
    if (calm() || this.pa || this.fa || this.ga || this.wa || this.drag || this.pinch || this.hover || this.sel || document.hidden || !this.view || this.seesNow() === null) return;
    const g = W.next?.kind === "task" ? W.next.item.g : W.next?.kind === "step" ? W.next.step.goalId : (W.dest?.g ?? null);
    const t0 = performance.now();
    const run = () => {
      const k = (performance.now() - t0) / 1700;
      this.pa = 0;
      if (k >= 1 || this.fa || this.ga || this.drag) {
        this.flow = null;
        this.drawNow();
        return;
      }
      this.flow = { g: g ?? "_", k };
      this.drawNow();
      this.pa = requestAnimationFrame(run);
    };
    this.pa = requestAnimationFrame(run);
  }
  /** You move to where you now stand: a little hop forward when a step got done, and light runs on to its goal. */
  private moveYou(from: number, to: number, done: boolean, g: string) {
    cancelAnimationFrame(this.ga);
    const t0 = performance.now();
    const run = () => {
      const k = Math.min(1, (performance.now() - t0) / 1250);
      const e = 1 - Math.pow(1 - Math.min(1, k * 2.2), 3);
      const z = this.view ? this.view.z : 1;
      const hop = done ? (10 * Math.sin(Math.PI * Math.min(1, k * 1.4)) * (1 - Math.min(1, k * 1.4)) * 1.6) / z : 0;
      this.anim = k < 1 ? { now: from + (to - from) * e + hop, glint: k, g, strong: done } : null;
      this.ga = k < 1 ? requestAnimationFrame(run) : 0;
      this.drawNow();
    };
    this.ga = requestAnimationFrame(run);
  }

  // ── the pointer

  private at(e: { clientX: number; clientY: number }) {
    const r = this.cv.getBoundingClientRect();
    return { x: ((e.clientX - r.left) * this.vw) / (r.width || 1), y: ((e.clientY - r.top) * this.vh) / (r.height || 1) };
  }
  private setCursor(c: string) {
    if (c !== this.cur) {
      this.cur = c;
      this.cv.dataset.cur = c;
    }
  }
  private down(e: PointerEvent) {
    if (e.button > 0 || !this.view) return;
    this.cb.kb(false);
    this.stop();
    const p = this.at(e);
    this.pts.set(e.pointerId, p);
    try {
      this.cv.setPointerCapture(e.pointerId);
    } catch {
      /* a pointer that is already gone */
    }
    if (this.pts.size === 2) {
      // two fingers: closer or further, around the point between them
      const [a, b] = [...this.pts.values()];
      this.pinch = { d0: Math.max(10, Math.hypot(a.x - b.x, a.y - b.y)), z0: this.view.z, t: this.ty((a.y + b.y) / 2) };
      this.drag = null;
      this.setHover(null);
      return;
    }
    if (this.pts.size > 2) return;
    // the moment under the pointer stays under it
    this.drag = { x: p.x, y: p.y, t: this.ty(p.y), moved: false, touch: e.pointerType === "touch" };
    // the keys go to the map, without a frame around it: that frame is for a person on the keyboard only
    if (document.activeElement !== this.cv) {
      this.quietFocus = true;
      this.cv.focus({ preventScroll: true });
      this.quietFocus = false;
    }
  }
  private move(e: PointerEvent) {
    const p = this.at(e);
    if (this.pts.has(e.pointerId)) this.pts.set(e.pointerId, p);
    if (this.pinch && this.pts.size >= 2 && this.view) {
      const [a, b] = [...this.pts.values()];
      const d = Math.max(10, Math.hypot(a.x - b.x, a.y - b.y));
      const z = clamp((this.pinch.z0 * d) / this.pinch.d0, this.zMin(), ZMAX);
      this.touched = true;
      this.view = this.put(this.pinch.t, (a.y + b.y) / 2, z);
      this.paint();
      return;
    }
    const d = this.drag;
    if (!d) {
      if (e.pointerType !== "touch") this.setHover(this.pick(p));
      return;
    }
    if (!d.moved && Math.hypot(p.x - d.x, p.y - d.y) < 4) return;
    if (!d.moved) {
      d.moved = true;
      this.touched = true;
      this.setHover(null);
      this.setCursor("grabbing");
    }
    if (this.view) this.view = this.put(d.t, p.y, this.view.z);
    this.paint();
  }
  private up(e: PointerEvent, cancelled: boolean) {
    this.pts.delete(e.pointerId);
    try {
      this.cv.releasePointerCapture(e.pointerId);
    } catch {
      /* not captured */
    }
    if (this.pinch) {
      if (this.pts.size < 2) {
        if (this.view) this.told(this.view.z);
        this.pinch = null;
        this.drag = null;
      }
      return;
    }
    const d = this.drag;
    this.drag = null;
    if (!d) return;
    const p = this.at(e);
    let h = this.pick(p);
    if (d.moved || cancelled) {
      this.setCursor(h && !d.touch ? "pointer" : "grab");
      this.setHover(d.touch ? null : h);
      return;
    }
    if (d.touch && h) {
      // a first touch shows, the next goes in. From far away a day is a few pixels tall: a second touch close to the day
      // shown is on it.
      const hv = this.hover;
      if (hv && isStretch(hv) && isStretch(h) && !hv.rule && !h.rule && this.view && Math.abs(this.ys((hv.a + hv.b) / 2) - p.y) <= 14) h = hv;
      if (!same(hv, h)) {
        this.setHover(h);
        return;
      }
    }
    if (h) {
      this.setHover(null);
      this.cb.open(h);
    } else if (d.touch) this.setHover(null);
  }
  /** What a point belongs to: a word of the ruler, a goal or an obstacle (its circle or diamond, or its words), or a day
   *  anywhere on the line, behind you or ahead up to the last goal. */
  private pick(p: { x: number; y: number }): Mark | null {
    const G = this.seen;
    const v = this.view;
    if (!G || !v || p.x > this.vw - this.inset) return null;
    const W = this.W;
    for (const h of G.rules) if (p.x >= h.x && p.x <= h.x + h.w && p.y >= h.y && p.y <= h.y + h.h) return { kind: h.kind, a: h.a, b: h.b, rule: true };
    // the nearest circle or diamond in reach (once it has landed), else the words the point is on
    let best: Hit | null = null;
    let bd = Infinity;
    for (const h of G.hits) {
      const d = Math.hypot(p.x - h.x, p.y - h.y);
      if (d <= h.r && d < bd) {
        best = h;
        bd = d;
      }
    }
    if (!best) best = G.hits.find((h) => h.box && p.x >= h.box.x - 4 && p.x <= h.box.x + h.box.w + 4 && p.y >= h.box.y - 2 && p.y <= h.box.y + h.box.h + 2) ?? null;
    if (best) return best.mark;
    const t = this.ty(p.y);
    if (t < W.T0 || t > G.end || Math.abs(p.x - G.x0) > G.reach(t)) return null;
    const n = Math.floor(t);
    return { kind: "day", a: n, b: n + 1 };
  }
  private setHover(h: Mark | null) {
    if (!this.drag) this.setCursor(h ? "pointer" : "grab");
    if (same(h, this.hover)) return;
    this.hover = h;
    this.cb.card(h && h.kind !== "goal" ? this.place(h) : null);
    this.paint();
  }
  /** Where the card stands. For a word of the time, to the left of the word; for a day, to the left of the line level
   *  with it (over the time said there); for an obstacle, to the right of the line, where its own words begin (the card
   *  says them again). Where there is no room on that side, on the other; on a narrow screen at the bottom. */
  private place(h: Exclude<Mark, { kind: "goal" }>): Card {
    if (this.vw < 560) return { mark: h, x: 12, y: 0, side: "bottom" };
    const G = this.seen;
    const W = this.W;
    const el = this.topEl;
    const x0 = G ? G.x0 : this.vw / 2;
    const fit = (y: number, x: number, side: Card["side"], ch = CARD_H): Card => {
      // under the next step, never over it
      const a = side === "left" ? x : x - 300;
      const lo = el && a < el.offsetLeft + el.offsetWidth + 12 && a + 300 > el.offsetLeft - 12 ? el.offsetTop + el.offsetHeight + 12 : 12;
      return { mark: h, x: Math.round(x), y: Math.round(clamp(y - ch / 2, lo, Math.max(lo, this.vh - ch - 12))), side };
    };
    if (h.kind === "obstacle") {
      const o = W.hurdles.find((x) => x.id === h.id);
      const y = o ? this.ys(o.t) : this.vh / 2;
      const right = x0 + 20 + 300 <= this.vw - this.inset - 8;
      return fit(y, right ? x0 + 20 : x0 - 20, right ? "left" : "right", OB_CARD_H);
    }
    const across = x0 + 26 + 300 <= this.vw - this.inset - 8;
    if (h.rule) {
      const r = G?.rules.find((x) => x.a === h.a && x.b === h.b) ?? { x: x0 - RULE_X - 90, y: this.vh / 2 - 10, w: 90, h: 20 };
      const left = r.x - 8 - 300 >= 12 || !across;
      return fit(r.y + r.h / 2, left ? r.x - 8 : x0 + 26, left ? "right" : "left");
    }
    const left = x0 - 26 - 300 >= 12 || !across;
    return fit(this.ys((Math.max(h.a, W.T0) + Math.min(h.b, W.END)) / 2), left ? x0 - 26 : x0 + 26, left ? "right" : "left");
  }
  private wheel(e: WheelEvent) {
    if (!this.view) return;
    e.preventDefault(); // the map zooms, not the page around it
    this.stop();
    if (Math.abs(e.deltaX) > Math.abs(e.deltaY)) return;
    const p = this.at(e);
    const dy = e.deltaMode === 1 ? e.deltaY * 16 : e.deltaY;
    this.touched = true;
    this.view = this.zoomAt(this.view.z * Math.exp(-dy * (e.ctrlKey ? 0.012 : 0.0022)), p.y);
    this.setHover(null);
    this.told(this.view.z);
    this.paint();
  }
  private twice(e: MouseEvent) {
    // a double click off the line: closer, around the pointer
    e.preventDefault();
    if (!this.view) return;
    const p = this.at(e);
    if (this.pick(p)) return;
    this.touched = true;
    const to = this.zoomAt(this.view.z * 2, p.y);
    this.fly(to, 320);
    this.told(to.z);
  }
  private key(e: KeyboardEvent) {
    const k = e.key;
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (k === "ArrowLeft" || k === "ArrowRight" || k === "ArrowUp" || k === "ArrowDown") {
      e.preventDefault();
      this.cb.kb(true);
      this.step(k === "ArrowLeft" || k === "ArrowDown" ? -1 : 1);
    } else if (k === "+" || k === "=") {
      e.preventDefault();
      this.cb.kb(true);
      this.zoomBy(2);
    } else if (k === "-" || k === "_") {
      e.preventDefault();
      this.cb.kb(true);
      this.zoomBy(0.5);
    } else if (k === "0" || k === "Home") {
      e.preventDefault();
      this.cb.kb(true);
      this.preset("year");
      this.cb.scale("year");
    } else if (k === "Escape" && this.sel) {
      e.preventDefault();
      this.cb.escape();
    } else if (k === "Tab") this.cb.kb(true);
  }
}
