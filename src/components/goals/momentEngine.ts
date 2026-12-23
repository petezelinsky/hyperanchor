"use client";

/**
 * The moment a goal is reached: the lights go down, and its card comes to the middle of the screen and turns over. The
 * night sky turns with it, its stars drawing arcs, and stands still when the card does (sky/night.ts). As the card counts
 * the steps done for the goal, a star is lit for each; then the faint stars come out, and one falls. The card stands
 * there a while (it leans after the pointer), then flies to its place on the shelf as the lights come up again.
 *
 * One clock moves it all, so the card and the sky agree in every frame; and all it does in a frame is move what is drawn
 * already, so it runs smoothly on a slow computer, too.
 */
import { NightSky } from "../sky/night";
import { bezier, clamp, smooth } from "../sky/noise";

/** A box on the screen. */
export type Box = { x: number; y: number; w: number; h: number };

/** What it moves (Moment.tsx draws it). */
export type Parts = {
  root: HTMLElement;
  veil: HTMLElement;
  /** Where the sky is drawn. */
  sky: HTMLElement;
  /** Where the card is, which moves over the screen; in it the card, which turns: its two sides (and how dark each is), the light on its edge, and what is on the side that comes up. */
  place: HTMLElement;
  card: HTMLElement;
  shade: HTMLElement;
  dusk: HTMLElement;
  glint: HTMLElement;
  back: HTMLElement;
  words: HTMLElement;
  sheen: HTMLElement;
  rim: HTMLElement;
  /** The number of steps, which counts up; the weeks, which rise; what the card becomes on the shelf, once it is known. */
  count: () => HTMLElement | null;
  weeks: () => HTMLElement[];
  tile: () => HTMLElement | null;
};

export type Options = {
  /** The card on the page, which it starts from; without one it comes up in the middle of the screen. */
  from: Box | null;
  /** The card's size on the screen, how thick it is, and its corner, as it stands there. */
  w: number;
  h: number;
  thick: number;
  radius: number;
  /** The steps done for the goal: a star each. */
  steps: number;
  /** Every goal has a sky of its own. */
  seed: number;
  words: (n: number) => string;
  /** The card is about to leave: the page makes room for it, and `land` is told where. */
  onHome: () => void;
  onDone: () => void;
};

// ── The clock (ms) ──
/** The lights go down; the card comes to the middle; it turns over. */
const DARK = 640;
const RISE = 980;
const TURN_AT = 360;
const TURN = 1780;
/** It stands there this long once it has turned; and this long after the pointer last moved over it. */
const REST = 2300;
const PLAY = 1300;
/** It flies to its place, and the lights come up. */
const HOME = 780;
/** A click right after the one that began it is that one's second half, and changes nothing. */
const DOUBLE = 420;
/** The number counts up, and the weeks rise one after another. */
const COUNT = 900;
/** Once all is still, a star falls: the wish has come true. */
const FALL_AT = TURN_AT + TURN + 420;
/** The most stars there are for steps. */
const MOST = 160;
/** The sky turns this far with the card (radians), and its stars are seen as they were for so long (ms). */
const SKY_TURN = 1.9;
const SHUTTER = 230;
/** How far away the eye is, in px: nearer, and the card would look bent as it turns. */
const EYE = 1500;

const mix = (a: number, b: number, k: number) => a + (b - a) * k;
/** 0 up to `a`, 1 from `b` on, softly between. */
const soft = (x: number, a: number, b: number) => smooth(a, b, x);
/** The card sets off softly and arrives softly, across a little sooner than up or down, so its way is an arc. */
const across = bezier(0.3, 0, 0.1, 1);
const along = bezier(0.42, 0, 0.14, 1);
/** It draws back a little before it turns, is quick on its edge, and closes slowly. */
const turning = bezier(0.52, -0.1, 0.12, 1);
const homing = bezier(0.5, 0, 0.12, 1);

type Pose = { x: number; y: number; s: number; turn: number; tip: number; near: number };

export class MomentEngine {
  private readonly el: Parts;
  private readonly o: Options;
  private readonly sky: NightSky;
  private W = window.innerWidth;
  private H = window.innerHeight;
  /** When the card's other side has all but closed: it says how much was done from then on. */
  private readonly shut: number;
  private readonly stars: number;
  private start = 0;
  private last = 0;
  private until = TURN_AT + TURN + REST;
  private pose: Pose;
  private lean = { x: 0, y: 0 };
  private tilt = { x: 0, y: 0 };
  /** On its way home: since when, from where, to where. */
  private home: { at: number; pose: Pose; to: (Box & { radius: number }) | null } | null = null;
  private leaving = false;
  private counted = -1;
  private told = false;
  private raf = 0;

  constructor(el: Parts, o: Options) {
    this.el = el;
    this.o = o;
    this.stars = Math.min(MOST, o.steps);
    this.sky = new NightSky(el.sky, { width: this.W, height: this.H, dark: getComputedStyle(el.veil).backgroundColor, clear: { w: o.w, h: o.h }, own: this.stars, seed: o.seed });
    // (The eye is the place's: Safari's engine doesn't draw a card with two sides whose own transform has it.)
    el.place.style.perspective = `${EYE}px`;
    this.pose = this.at(0);
    this.shut = this.when(168);
    this.raf = requestAnimationFrame(this.frame);
  }

  destroy() {
    cancelAnimationFrame(this.raf);
    this.sky.destroy();
  }

  /** The pointer over the card, from its middle to its edges (-1…1 each way): the card leans after it, and stays. */
  point(x: number, y: number) {
    this.lean = { x: clamp(x, -1, 1), y: clamp(y, -1, 1) };
    if (!this.leaving) this.until = Math.max(this.until, this.last - this.start + PLAY);
  }
  /** The pointer is elsewhere: the card straightens. */
  rest() {
    this.lean = { x: 0, y: 0 };
  }
  /** Enough: the card goes home now. */
  skip() {
    if (this.last - this.start > DOUBLE) this.leave();
  }
  /** The window has another size (a phone's keyboard went away, say): the middle is elsewhere now, and the sky is drawn for it. */
  resize() {
    if (window.innerWidth === this.W && window.innerHeight === this.H) return;
    this.W = window.innerWidth;
    this.H = window.innerHeight;
    this.sky.resize(this.W, this.H);
    // (no room for the card any more, as when a phone is turned on its side)
    if (this.W < this.o.w || this.H < this.o.h) this.leave();
  }

  /** The page has made room: the card flies to its place there (with none: it goes out where it is). */
  land(to: (Box & { radius: number }) | null) {
    if (this.home) return;
    this.home = { at: performance.now(), pose: { ...this.pose }, to };
    // (from here on it is a sheet of paper, not a slab: it gets another shape on its way)
    this.el.card.classList.add("home");
  }

  private leave() {
    if (this.leaving) return;
    this.leaving = true;
    this.o.onHome();
  }

  // ── The card ──

  private turnAt(t: number) {
    return 180 * turning((t - TURN_AT) / TURN);
  }
  /** When the card has turned this far. */
  private when(turn: number) {
    let lo = TURN_AT + TURN * 0.1;
    let hi = TURN_AT + TURN;
    for (let i = 0; i < 20; i++) {
      const t = (lo + hi) / 2;
      if (this.turnAt(t) < turn) lo = t;
      else hi = t;
    }
    return hi;
  }

  /** Where the card is at `t`, up to the time it leaves. */
  private at(t: number): Pose {
    const { from, w } = this.o;
    const cx = this.W / 2;
    const cy = this.H / 2;
    const turn = this.turnAt(t);
    // Comes nearer as it turns, and goes back into its place.
    const near = 90 * Math.sin(Math.PI * clamp((t - TURN_AT) / TURN, 0, 1)) ** 1.4;
    // Once it stands there it is never quite still.
    const k = soft(t, TURN_AT + TURN * 0.72, TURN_AT + TURN + 900);
    const s = (t - TURN_AT - TURN * 0.72) / 1000;
    const sway = { turn: 2.6 * Math.sin(s * 0.9) * k - this.tilt.x * 10 * k, tip: 1.3 * Math.sin(s * 0.63 + 0.6) * k + this.tilt.y * 8 * k };
    if (!from) {
      const up = along(t / 620);
      return { x: cx, y: cy + mix(26, 0, up), s: mix(0.92, 1, up), turn: turn + sway.turn, tip: sway.tip, near };
    }
    const x = across(t / RISE);
    const y = along(t / RISE);
    return {
      x: mix(from.x + from.w / 2, cx, x),
      y: mix(from.y + from.h / 2, cy, y),
      s: mix(from.w / w, 1, y),
      turn: turn + sway.turn,
      // It leans back a little as it is lifted off the page.
      tip: 9 * Math.sin(Math.PI * clamp(t / RISE, 0, 1)) + sway.tip,
      near,
    };
  }

  // ── A frame ──

  private frame = (now: number) => {
    this.raf = requestAnimationFrame(this.frame);
    if (!this.start) this.start = this.last = now;
    const apart = now - this.last;
    this.last = now;
    const t = now - this.start;
    const ease = 1 - Math.exp(-Math.min(64, apart) / 150);
    this.tilt.x += (this.lean.x - this.tilt.x) * ease;
    this.tilt.y += (this.lean.y - this.tilt.y) * ease;
    if (this.home) return this.goHome(now, t);
    if (t >= this.until) this.leave();

    const p = (this.pose = this.at(t));
    this.el.veil.style.opacity = `${soft(t, 0, DARK)}`;
    if (!this.o.from) this.el.place.style.opacity = `${soft(t, 0, 320)}`;
    this.place(p);
    this.tell(t);
    this.night(t);
  };

  /** The sky, which turns as the card does (`seen`: how much of it there still is as the lights come up). */
  private night(t: number, seen = 1) {
    // (what takes time is done on the card's way to the middle, before the first stars are seen)
    if (t > 60) this.sky.make(5);
    const turn = (at: number) => SKY_TURN * (1 - turning((at - TURN_AT) / TURN));
    // (the shutter closes sooner and sooner, so that every arc has shortened into a point when the card stands still)
    const open = SHUTTER * (1 - soft(t, this.shut - 250, this.shut + 520));
    this.sky.draw({
      turn: turn(t),
      opened: turn(t - open),
      stars: soft(t, 420, 1000) * seen,
      faint: soft(t, this.shut - 150, this.shut + 850) * seen,
      fall: t - FALL_AT,
      lit: (i) => t - this.shut + 420 - COUNT * (1 - (1 - (i + 0.5) / this.stars) ** (1 / 3)),
      t: t / 1000,
    });
  }

  /** Home: the stars go out, the lights come up, and the card flies to its place, getting its shape on the way. */
  private goHome(now: number, t: number) {
    const { at, pose, to } = this.home!;
    const { w, h, radius } = this.o;
    const u = now - at;
    const k = homing(u / HOME);
    this.el.veil.style.opacity = `${1 - soft(u, 60, 560)}`;
    this.tell(t);
    if (to) {
      const s = to.w / w;
      const p: Pose = {
        x: mix(pose.x, to.x + to.w / 2, homing(u / (HOME * 0.94))),
        y: mix(pose.y, to.y + (h * s) / 2, k),
        s: mix(pose.s, s, k),
        turn: mix(pose.turn, 180, soft(u, 0, HOME * 0.62)),
        tip: mix(pose.tip, 0, soft(u, 0, HOME * 0.62)),
        // (so that the side it shows is level with the page as it lands)
        near: mix(pose.near, -this.o.thick / 2, k),
      };
      this.pose = p;
      this.place(p);
      // Its lower part folds away, down to the height of a tile; the tile's words come up in place of the card's.
      this.el.back.style.height = `${mix(h, to.h / s, k)}px`;
      this.el.back.style.borderRadius = `${mix(radius, to.radius / s, k)}px`;
      this.el.words.style.opacity = `${1 - soft(u, HOME * 0.12, HOME * 0.44)}`;
      const tile = this.el.tile();
      if (tile) tile.style.opacity = `${soft(u, HOME * 0.3, HOME * 0.68)}`;
      this.el.sheen.style.opacity = this.el.rim.style.opacity = `${1 - k}`;
    } else {
      const p = { ...pose, y: pose.y - 34 * k, s: pose.s * mix(1, 0.94, k) };
      this.pose = p;
      this.place(p);
      this.el.root.style.opacity = `${1 - soft(u, 60, 420)}`;
    }
    this.night(t, 1 - soft(u, 0, 300));
    if (u < HOME) return;
    cancelAnimationFrame(this.raf);
    this.o.onDone();
  }

  /** Puts the card there. */
  private place(p: Pose) {
    const { w, h } = this.o;
    this.el.place.style.transform = `translate(${(p.x - w / 2).toFixed(2)}px, ${(p.y - h / 2).toFixed(2)}px)`;
    this.el.card.style.transform = `translateZ(${p.near.toFixed(2)}px) rotateX(${p.tip.toFixed(3)}deg) rotateY(${p.turn.toFixed(3)}deg) scale(${p.s.toFixed(4)})`;
    // A side is darker the further it is turned from the eye.
    this.el.shade.style.opacity = `${soft(p.turn, 4, 88) * 0.8}`;
    this.el.dusk.style.opacity = `${(1 - soft(p.turn, 92, 168)) * 0.7}`;
    this.el.glint.style.opacity = `${soft(p.turn, 34, 84) * (1 - soft(p.turn, 96, 146))}`;
    this.el.glint.style.transform = `translateY(${mix(-24, 24, soft(p.turn, 34, 146)).toFixed(2)}%)`;
    // The other side comes round with the light running across it. (In steps too small to be seen: each of them has the whole side drawn anew.)
    const sheen = mix(-96, 34, soft(p.turn, 92, 184)) - this.tilt.x * 26 - (p.turn - 180) * (p.turn > 172 ? 1.6 : 0);
    this.el.sheen.style.transform = `translateX(${Math.round(sheen * 4) / 4}%)`;
  }

  /** The number counts up to the steps done, and the weeks rise, as the card closes. */
  private tell(t: number) {
    const from = this.shut - 420;
    if (this.told || (t < from - 60 && this.counted === 0)) return;
    const el = this.el.count();
    if (el) {
      const n = Math.round(this.o.steps * (1 - (1 - clamp((t - from) / COUNT, 0, 1)) ** 3));
      if (n !== this.counted) el.textContent = this.o.words(n);
      this.counted = n;
    }
    const weeks = this.el.weeks();
    weeks.forEach((week, i) => (week.style.transform = `scaleY(${along((t - from - i * 38) / 560)})`));
    this.told = t > from + Math.max(COUNT, weeks.length * 38 + 560);
  }
}
