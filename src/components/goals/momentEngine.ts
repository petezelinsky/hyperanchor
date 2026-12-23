"use client";

/**
 * The moment a goal is reached: the page makes way, and the goal's card comes to the middle of the window and turns over.
 * Behind it the starry sky comes out, the one that listens in Speak, in a make light enough for its size here
 * (../sky/wide): a circle of dots so large that they stand all around the card. When the card has closed on the steps
 * done for the goal, the stars flare once, each at its own moment, as they do in Speak when a task is found, and settle.
 * The card stands there a while (it leans after the pointer), then flies to its place on the shelf as the page comes back.
 *
 * It is all the app's own: its paper, its ink, its sky. One clock moves the card and the sky, and all a frame does to the
 * card is move what is drawn already.
 */
import { WideSky } from "../sky/wide";
import { bezier, clamp, smooth } from "../sky/noise";

/** A box on the screen. */
export type Box = { x: number; y: number; w: number; h: number };

/** What it moves (Moment.tsx draws it). */
export type Parts = {
  root: HTMLElement;
  veil: HTMLElement;
  /** What the sky is drawn on. */
  sky: HTMLCanvasElement;
  /** Where the card is, which moves over the screen; in it the card's shadow on the page behind, and the card, which turns: its two sides (and how dark each is), the light on its edge, and what is on the side that comes up. */
  place: HTMLElement;
  shadow: HTMLElement;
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
  /** The steps done for the goal. */
  steps: number;
  words: (n: number) => string;
  /** The card is about to leave: the page makes room for it, and `land` is told where. */
  onHome: () => void;
  onDone: () => void;
};

// ── The clock (ms) ──
/** The page makes way; the card comes to the middle; it turns over. */
const DARK = 640;
const RISE = 980;
const TURN_AT = 360;
const TURN = 1780;
/** It stands there this long once it has turned; and this long after the pointer last moved over it. */
const REST = 2300;
const PLAY = 1300;
/** It flies to its place, and the page comes back. */
const HOME = 780;
/** A click right after the one that began it is that one's second half, and changes nothing. */
const DOUBLE = 420;
/** The number counts up, and the weeks rise one after another. */
const COUNT = 900;
/** The sky comes out as the card begins to turn. Its stars flare when the card has closed, about half as brightly as in Speak: there they are what one looks at, here they stand behind the card. */
const SKY_AT = 520;
const FLARE = 0.55;
/** How large the sky is: its circle's radius, in the card's own (from its middle to a corner). Its dots fade toward the edge from halfway out, which is about where the card ends. */
const SKY = 1.6;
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
  private readonly sky: WideSky;
  /** The sky is out; its stars have flared. */
  private out = false;
  private flared = false;
  private W = window.innerWidth;
  private H = window.innerHeight;
  /** When the card's other side has all but closed: it says how much was done from then on. */
  private readonly shut: number;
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
    this.sky = new WideSky(el.sky);
    this.fit();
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
  /** The window has another size (a phone's keyboard went away, say): the middle is elsewhere now, and the sky with it. */
  resize() {
    if (window.innerWidth === this.W && window.innerHeight === this.H) return;
    this.W = window.innerWidth;
    this.H = window.innerHeight;
    this.fit();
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

  /** The sky stands around the middle of the window. */
  private fit() {
    this.sky.fit(this.W / 2, this.H / 2, (SKY * Math.hypot(this.o.w, this.o.h)) / 2, this.W, this.H);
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
    this.el.shadow.style.opacity = `${soft(t, 0, RISE * 0.6)}`;
    this.place(p);
    this.tell(t);
    this.stars(t);
    if (this.sky.still) this.el.sky.style.opacity = `${this.sky.shown(t)}`;
  };

  /** The sky: its stars come out from behind the card, and flare once when the card has closed (`leaving`: the card is on its way home, and nothing begins any more). */
  private stars(t: number, leaving = false) {
    if (!this.out && !leaving && t > SKY_AT) {
      this.out = true;
      this.sky.open(t);
    }
    if (this.out && !this.flared && !leaving && t > this.shut) {
      this.flared = true;
      this.sky.flare(t, FLARE);
    }
    this.sky.draw(t);
  }

  /** Home: the stars go out, the page comes back, and the card flies to its place, getting its shape on the way. */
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
      this.el.shadow.style.opacity = `${1 - soft(u, 0, HOME * 0.7)}`;
    } else {
      const p = { ...pose, y: pose.y - 34 * k, s: pose.s * mix(1, 0.94, k) };
      this.pose = p;
      this.place(p);
      this.el.root.style.opacity = `${1 - soft(u, 60, 420)}`;
    }
    // (the sky is gone before the page is back: from then on nothing is drawn behind the card)
    const gone = soft(u, 0, 300);
    if (gone < 1) this.stars(t, true);
    this.el.sky.style.opacity = `${(this.sky.still ? this.sky.shown(t) : 1) * (1 - gone)}`;
    if (u < HOME) return;
    cancelAnimationFrame(this.raf);
    this.o.onDone();
  }

  /** Puts the card there. */
  private place(p: Pose) {
    const { w, h } = this.o;
    this.el.place.style.transform = `translate(${(p.x - w / 2).toFixed(2)}px, ${(p.y - h / 2).toFixed(2)}px)`;
    this.el.card.style.transform = `translateZ(${p.near.toFixed(2)}px) rotateX(${p.tip.toFixed(3)}deg) rotateY(${p.turn.toFixed(3)}deg) scale(${p.s.toFixed(4)})`;
    // Its shadow is as wide as the card is seen: a line when it stands on its edge.
    this.el.shadow.style.transform = `scale(${(p.s * Math.max(0.02, Math.abs(Math.cos((p.turn * Math.PI) / 180)))).toFixed(4)}, ${p.s.toFixed(4)})`;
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
