"use client";

/**
 * The moment a goal is reached, an eclipse: the lights go down, and its card comes to the middle of the screen and turns
 * over. Behind it a light has come up; with the card on its edge nothing stands before it. Then the other side closes over
 * it, the side of a goal reached: a last bead of light at the corner, a ring that goes out from the card, and what is left
 * is the light around it. Every step done for the goal flies out of that light and stays, a star (a goal of few steps has
 * some small ones besides, so no sky is empty). The card stands there a while (it leans after the pointer), then flies to
 * its place on the shelf as the lights come up again.
 *
 * One clock moves it all (the card, the light behind it, the stars), so they agree in every frame. The light is a shader;
 * where there is no WebGL2 the glow of the card's own style stands in for it (eclipse.css).
 */

/** A box on the screen. */
export type Box = { x: number; y: number; w: number; h: number };

/** What it moves (Moment.tsx draws it). */
export type Parts = {
  root: HTMLElement;
  veil: HTMLElement;
  light: HTMLCanvasElement;
  stars: HTMLCanvasElement;
  /** Where the card is, which moves over the screen; in it the card, which turns: its two sides, and what is on the one that comes up. */
  place: HTMLElement;
  card: HTMLElement;
  shade: HTMLElement;
  back: HTMLElement;
  words: HTMLElement;
  sheen: HTMLElement;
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
  /** The steps done for the goal: a star each. (With few of them, others keep them company.) */
  steps: number;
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
/** The most stars there are for steps, and the fewest there are in all. */
const MOST = 140;
const FEWEST = 34;
/** How far away the eye is, in px: nearer, and the card would look bent as it turns. */
const EYE = 1500;
/** The stars are drawn with this many pixels at most, and the light with this many (it is soft: stretched, it looks the same). */
const SKY = 6e6;
const PIXELS = 2.2e6;

const clamp = (x: number, a = 0, b = 1) => Math.min(b, Math.max(a, x));
const mix = (a: number, b: number, k: number) => a + (b - a) * k;
/** 0 up to `a`, 1 from `b` on, softly between. */
const soft = (x: number, a: number, b: number) => {
  const k = clamp((x - a) / (b - a));
  return k * k * (3 - 2 * k);
};
/** A curve as CSS writes them, as a function of time (0…1). */
function curve(x1: number, y1: number, x2: number, y2: number) {
  const at = (a: number, b: number, s: number) => 3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s;
  return (x: number) => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    let lo = 0;
    let hi = 1;
    for (let i = 0; i < 22; i++) {
      const s = (lo + hi) / 2;
      if (at(x1, x2, s) < x) lo = s;
      else hi = s;
    }
    return at(y1, y2, (lo + hi) / 2);
  };
}
/** The card sets off softly and arrives softly, across a little sooner than up or down, so its way is an arc. */
const across = curve(0.3, 0, 0.1, 1);
const along = curve(0.42, 0, 0.14, 1);
/** It draws back a little before it turns, is quick on its edge, and closes slowly. */
const turning = curve(0.52, -0.1, 0.12, 1);
const homing = curve(0.5, 0, 0.12, 1);

type Pose = { x: number; y: number; s: number; turn: number; tip: number; near: number };
type Star = { x: number; y: number; from: number; for: number; r: number; a: number; beat: number; phase: number; deep: number };
type Dust = { x: number; y: number; far: number; r: number; a: number; beat: number; phase: number; deep: number };

export class Eclipse {
  private readonly el: Parts;
  private readonly o: Options;
  private glow: Glow | null;
  private readonly sky: CanvasRenderingContext2D | null;
  private readonly halo = halo();
  private W = window.innerWidth;
  private H = window.innerHeight;
  private readonly dpr = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(SKY / (this.W * this.H)));
  /** When the card stands on its edge, and when its other side has all but closed. */
  private readonly edge: number;
  private readonly shut: number;
  private readonly steps: Star[] = [];
  private readonly dust: Dust[] = [];
  /** How tall the card is: on its way to the shelf it folds up, down to a tile. */
  private tall: number;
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
  private raf = 0;

  constructor(el: Parts, o: Options) {
    this.el = el;
    this.o = o;
    this.tall = o.h;
    this.glow = Glow.on(el.light, this.W, this.H);
    if (!this.glow) el.root.classList.add("plain");
    this.sky = el.stars.getContext("2d");
    this.fitSky();
    // (The eye is the place's: Safari's engine doesn't draw a card with two sides whose own transform has it.)
    el.place.style.perspective = `${EYE}px`;
    this.pose = this.at(0);
    this.edge = this.when(90);
    this.shut = this.when(168);
    this.scatter();
    this.raf = requestAnimationFrame(this.frame);
  }

  destroy() {
    cancelAnimationFrame(this.raf);
    this.glow?.release();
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
  /** The window has another size (a phone's keyboard went away, say): the middle is elsewhere now, and the stars move with it. */
  resize() {
    const dx = (window.innerWidth - this.W) / 2;
    const dy = (window.innerHeight - this.H) / 2;
    if (!dx && !dy) return;
    this.W += dx * 2;
    this.H += dy * 2;
    for (const s of [...this.steps, ...this.dust]) {
      s.x += dx;
      s.y += dy;
    }
    this.fitSky();
    this.glow?.resize(this.W, this.H);
    // (no room for the card any more, as when a phone is turned on its side)
    if (this.W < this.o.w || this.H < this.o.h) this.leave();
  }
  private fitSky() {
    this.el.stars.width = Math.round(this.W * this.dpr);
    this.el.stars.height = Math.round(this.H * this.dpr);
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
    const near = 90 * Math.sin(Math.PI * clamp((t - TURN_AT) / TURN)) ** 1.4;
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
      tip: 9 * Math.sin(Math.PI * clamp(t / RISE)) + sway.tip,
      near,
    };
  }

  /** The corners of the card on the screen, each drawn in by the corner's radius (it folds up from below). */
  private corners(p: Pose) {
    const { w, h, radius } = this.o;
    const a = (p.turn * Math.PI) / 180;
    const b = (p.tip * Math.PI) / 180;
    const out = new Float32Array(8);
    [-1, 1, 1, -1].forEach((sx, i) => {
      const x = sx * (w / 2 - radius) * p.s;
      const y = (i < 2 ? radius - h / 2 : this.tall - radius - h / 2) * p.s;
      const z1 = -x * Math.sin(a);
      const z = y * Math.sin(b) + z1 * Math.cos(b) + p.near;
      const f = EYE / (EYE - z);
      out[i * 2] = p.x + x * Math.cos(a) * f;
      out[i * 2 + 1] = p.y + (y * Math.cos(b) - z1 * Math.sin(b)) * f;
    });
    return out;
  }

  // ── The stars ──

  /** Where they will be: spread evenly over the screen around the card, each where there is most room for it. */
  private scatter() {
    const { w, h } = this.o;
    const random = seeded(this.o.steps * 7919 + 17);
    const cx = this.W / 2;
    const cy = this.H / 2;
    const clear = (x: number, y: number, room: number) => Math.abs(x - cx) > w / 2 + room || Math.abs(y - cy) > h / 2 + room;
    const own = Math.min(MOST, this.o.steps);
    const n = Math.max(FEWEST, own);
    const spots: { x: number; y: number }[] = [];
    for (let i = 0; i < n; i++) {
      let best = { x: 0, y: 0 };
      let most = -1;
      for (let tries = 0, got = 0; got < 7 && tries < 60; tries++) {
        const x = mix(16, this.W - 16, random());
        const y = mix(16, this.H - 16, random());
        if (!clear(x, y, 16)) continue;
        got++;
        // (nearer the card there are more of them, as nearer the light)
        const far = Math.hypot((x - cx) / this.W, (y - cy) / this.H);
        const room = spots.reduce((d, o) => Math.min(d, Math.hypot(o.x - x, o.y - y)), 1e4) * (1.25 - far);
        if (room > most) [most, best] = [room, { x, y }];
      }
      if (most < 0) break;
      spots.push(best);
    }
    // The goal's own stars are the bright ones, and are spread among the rest.
    const order = spots.map((_, i) => i).sort((a, b) => ((a * 13) % n) - ((b * 13) % n));
    const theirs = new Set(order.slice(0, own));
    spots.forEach(({ x, y }, i) => {
      const big = theirs.has(i) ? mix(own < FEWEST ? 0.35 : 0, 1, random() ** 2.2) : 0;
      this.steps.push({ x, y, from: this.edge - 60 + (i / n) * 420 + random() * 60, for: mix(1150, 1900, random()), r: mix(0.95, 2.1, big), a: mix(0.62, 1, big), beat: mix(0.5, 1.5, random()), phase: random() * 6.28, deep: mix(0.3, 1, big) });
    });
    const grains = Math.round(clamp((this.W * this.H) / 8200, 40, 230));
    for (let i = 0; i < grains; i++) {
      const x = random() * this.W;
      const y = random() * this.H;
      if (!clear(x, y, 6)) continue;
      const faint = random() ** 2;
      this.dust.push({ x, y, far: Math.max(0, Math.hypot(x - cx, y - cy) - w / 2), r: mix(0.4, 0.95, faint), a: mix(0.1, 0.42, faint), beat: mix(0.3, 1.1, random()), phase: random() * 6.28, deep: mix(0.05, 0.3, faint) });
    }
  }

  private drawStars(t: number, lit: number) {
    const c = this.sky;
    if (!c) return;
    c.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    c.clearRect(0, 0, this.W, this.H);
    if (t < this.edge - 60 || lit <= 0) return;
    const cx = this.W / 2;
    const cy = this.H / 2;
    // They stand at different depths, so they move past one another as the card leans; and they drift outward, barely.
    const way = (deep: number) => ({ x: -this.tilt.x * 16 * deep, y: -this.tilt.y * 16 * deep });
    const adrift = 1 + Math.max(0, t - this.shut) * 0.0000042;
    c.fillStyle = c.strokeStyle = "#fff";
    c.lineCap = "round";
    const shine = (beat: number, phase: number) => 0.78 + 0.22 * Math.sin((t / 1000) * beat * 2 + phase);
    const dot = (x: number, y: number, r: number, a: number) => {
      c.globalAlpha = clamp(a * lit);
      c.beginPath();
      c.arc(x, y, r, 0, 6.2832);
      c.fill();
    };
    // The dust is there all the time: it shows as the ring passes over it.
    for (const d of this.dust) {
      const a = soft(t - this.shut, d.far * 0.9 - 60, d.far * 0.9 + 520);
      if (a <= 0) continue;
      const m = way(d.deep);
      dot(cx + (d.x - cx) * adrift + m.x, cy + (d.y - cy) * adrift + m.y, d.r, a * d.a * shine(d.beat, d.phase));
    }
    const out = (k: number) => 1 - (1 - clamp(k)) ** 4;
    for (const s of this.steps) {
      const k = (t - s.from) / s.for;
      if (k <= 0) continue;
      const m = way(s.deep);
      const far = out(k) * adrift;
      const x = cx + (s.x - cx) * far + m.x;
      const y = cy + (s.y - cy) * far + m.y;
      const a = s.a * mix(1, shine(s.beat, s.phase), soft(k, 0.7, 1.4));
      // On its way out of the light it draws a line behind it, shorter as it slows.
      const back = out(k - 46 / s.for) * adrift;
      const line = Math.hypot((s.x - cx) * (far - back), (s.y - cy) * (far - back));
      if (line > 1.2) {
        c.globalAlpha = clamp(a * lit * soft(line, 1, 10) * 0.55);
        c.lineWidth = s.r * 1.3;
        c.beginPath();
        c.moveTo(cx + (s.x - cx) * back + m.x, cy + (s.y - cy) * back + m.y);
        c.lineTo(x, y);
        c.stroke();
      }
      const wide = s.r * 6.5;
      c.globalAlpha = clamp(a * lit * 0.5);
      c.drawImage(this.halo, x - wide, y - wide, wide * 2, wide * 2);
      dot(x, y, s.r, a);
    }
    c.globalAlpha = 1;
  }

  // ── A frame ──

  private frame = (now: number) => {
    this.raf = requestAnimationFrame(this.frame);
    if (!this.start) this.start = this.last = now;
    const dt = Math.min(64, now - this.last);
    this.last = now;
    const t = now - this.start;
    const ease = 1 - Math.exp(-dt / 150);
    this.tilt.x += (this.lean.x - this.tilt.x) * ease;
    this.tilt.y += (this.lean.y - this.tilt.y) * ease;
    if (this.home) return this.goHome(now, t);
    if (t >= this.until) this.leave();

    const p = (this.pose = this.at(t));
    this.el.veil.style.opacity = `${soft(t, 0, DARK)}`;
    if (!this.o.from) this.el.place.style.opacity = `${soft(t, 0, 320)}`;
    this.place(p);
    this.tell(t);
    this.shineOn(p, t, 1);
    this.drawStars(t, 1);
  };

  /** Home: what shines goes out, the lights come up, and the card flies to its place, getting its shape on the way. */
  private goHome(now: number, t: number) {
    const { at, pose, to } = this.home!;
    const { w, h, radius } = this.o;
    const u = now - at;
    const k = homing(u / HOME);
    const lit = 1 - soft(u, 0, 260);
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
      this.tall = mix(h, to.h / s, k);
      this.el.back.style.height = `${this.tall}px`;
      this.el.back.style.borderRadius = `${mix(radius, to.radius / s, k)}px`;
      this.el.words.style.opacity = `${1 - soft(u, HOME * 0.12, HOME * 0.44)}`;
      const tile = this.el.tile();
      if (tile) tile.style.opacity = `${soft(u, HOME * 0.3, HOME * 0.68)}`;
      this.el.back.style.setProperty("--landing", `${k}`);
    } else {
      const p = { ...pose, y: pose.y - 34 * k, s: pose.s * mix(1, 0.94, k) };
      this.pose = p;
      this.place(p);
      this.el.root.style.opacity = `${1 - soft(u, 60, 420)}`;
    }
    this.shineOn(this.pose, t, lit);
    this.drawStars(t, lit);
    if (u < HOME) return;
    cancelAnimationFrame(this.raf);
    this.o.onDone();
  }

  /** Puts the card there. */
  private place(p: Pose) {
    const { w, h } = this.o;
    this.el.place.style.transform = `translate(${(p.x - w / 2).toFixed(2)}px, ${(p.y - h / 2).toFixed(2)}px)`;
    this.el.card.style.transform = `translateZ(${p.near.toFixed(2)}px) rotateX(${p.tip.toFixed(3)}deg) rotateY(${p.turn.toFixed(3)}deg) scale(${p.s.toFixed(4)})`;
    // With the light behind it, a side turning away from the eye is in its own shade.
    this.el.shade.style.opacity = `${soft(p.turn, 4, 84) * 0.82}`;
    // The other side comes round with the light running across it.
    this.el.sheen.style.transform = `translateX(${(mix(-96, 34, soft(p.turn, 92, 184)) - this.tilt.x * 26 - (p.turn - 180) * (p.turn > 172 ? 1.6 : 0)).toFixed(2)}%)`;
  }

  /** The number counts up to the steps done, and the weeks rise, as the card closes over the light. */
  private tell(t: number) {
    const from = this.shut - 420;
    if (t < from - 60 && this.counted === 0) return;
    const el = this.el.count();
    if (el) {
      const n = Math.round(this.o.steps * (1 - (1 - clamp((t - from) / COUNT)) ** 3));
      if (n !== this.counted) el.textContent = this.o.words(n);
      this.counted = n;
    }
    this.el.weeks().forEach((week, i) => (week.style.transform = `scaleY(${along((t - from - i * 38) / 560)})`));
  }

  /** The light, for a card that stands like that. */
  private shineOn(p: Pose, t: number, lit: number) {
    const open = 1 - Math.abs(Math.cos((p.turn * Math.PI) / 180));
    const up = soft(t, TURN_AT + 160, this.edge - 40);
    const past = t - this.shut;
    const before = p.turn < 90;
    const bare = up * (before ? mix(0.1, 1, open ** 1.3) : open ** 1.15);
    const around = soft(p.turn, 104, 176) * (0.94 + 0.06 * Math.sin(t / 900));
    const bead = soft(past, -190, 40) * mix(0.42, 1, Math.exp(-Math.max(0, past - 60) / 520)) * (0.93 + 0.07 * Math.sin(t / 640 + 1));
    const ring = past + 40;
    this.el.card.style.setProperty("--lit", `${(around * lit).toFixed(3)}`);
    const drawn = this.glow?.draw({
      corners: this.corners(p),
      radius: this.o.radius * p.s,
      x: p.x,
      y: p.y,
      bare: bare * lit,
      around: around * lit,
      bead: bead * lit,
      ring: ring > 0 ? 1500 * (1 - Math.exp(-ring / 900)) : 0,
      ringed: ring > 0 ? 0.42 * Math.exp(-ring / 380) * soft(ring, 0, 120) * lit : 0,
      t: t / 1000,
    });
    if (drawn === false) {
      this.glow = null;
      this.el.root.classList.add("plain");
    }
  }
}

/** A little light around a star. */
function halo() {
  const el = document.createElement("canvas");
  el.width = el.height = 64;
  const c = el.getContext("2d");
  if (c) {
    const g = c.createRadialGradient(32, 32, 0, 32, 32, 32);
    [0.62, 0.3, 0.12, 0.035, 0].forEach((a, i) => g.addColorStop(i / 4, `rgba(255, 255, 255, ${a})`));
    c.fillStyle = g;
    c.fillRect(0, 0, 64, 64);
  }
  return el;
}

/** The same numbers every time for the same seed, so a goal's stars are its own. */
function seeded(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let x = Math.imul(s ^ (s >>> 15), 1 | s);
    x = (x + Math.imul(x ^ (x >>> 7), 61 | x)) ^ x;
    return ((x ^ (x >>> 14)) >>> 0) / 4294967296;
  };
}

// ── The light: a shader over the whole screen, under the card ──

const VERT = `#version 300 es
void main(){vec2 p=vec2(gl_VertexID<<1&2,gl_VertexID&2);gl_Position=vec4(p*2.-1.,0.,1.);}`;

const FRAG = `#version 300 es
precision highp float;
uniform vec2 uSize;
uniform float uPx;
uniform vec2 uQ[4];
uniform float uR;
uniform vec2 uAt;
uniform vec3 uLight; // bare, around, bead
uniform vec2 uRing;  // how far out, how strong
uniform float uT;
out vec4 outColor;

float hash(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float hash3(vec3 p) { p = fract(p * .1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
float noise(vec3 p) {
  vec3 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
             mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

/** How far p is from the card's outline (inside it: below zero). */
float outline(vec2 p) {
  float d = 1e9, s = 1.;
  for (int i = 0; i < 4; i++) {
    int j = (i + 3) & 3;
    vec2 e = uQ[j] - uQ[i], w = p - uQ[i];
    vec2 b = w - e * clamp(dot(w, e) / max(dot(e, e), 1e-3), 0., 1.);
    d = min(d, dot(b, b));
    bvec3 c = bvec3(p.y >= uQ[i].y, p.y < uQ[j].y, e.x * w.y > e.y * w.x);
    if (all(c) || all(not(c))) s = -s;
  }
  return s * sqrt(d) - uR;
}

void main() {
  vec2 p = vec2(gl_FragCoord.x, uSize.y * uPx - gl_FragCoord.y) / uPx;
  vec2 d = p - uAt;
  float r = length(d);
  vec2 n = d / max(r, 1e-3);
  float side = outline(p);
  float far = max(side, 0.);
  float light = 0.;

  // The light itself, as long as something of it is to be seen past the card.
  if (uLight.x > 0.001) light += uLight.x * (3. * exp(-r * r / 7800.) + .85 * exp(-r / 125.) + .26 * exp(-r / 430.));

  // What is left around the card: a line of light on its edge, and a glow that streams off it, uneven and slowly moving.
  if (uLight.y > 0.001 && far < 900.) {
    float a = noise(vec3(n * 2.1, uT * .13)) * .62 + noise(vec3(n * 5.3 + 7., far * .004 - uT * .2)) * .38;
    float stream = .3 + 1.9 * a * a;
    float high = .74 - .4 * n.y;
    light += uLight.y * high * (1.1 * exp(-far / 1.5) + .3 * exp(-far / 11.) + (.27 * exp(-far / 54.) + .09 * exp(-far / 220.)) * stream);
  }

  // The ring that goes out from the card as it closes.
  if (uRing.y > 0.001) {
    float k = (side - uRing.x) / (1.6 + uRing.x * .016);
    light += uRing.y * (.8 * exp(-k * k) + .3 * exp(-max(uRing.x - side, 0.) / (18. + uRing.x * .3)) * step(side, uRing.x)) * step(0., side);
  }

  // The last bead of light, at the corner the card is lit from.
  if (uLight.z > 0.001) {
    vec2 b = p - (uQ[1] + uR * vec2(.7071, -.7071));
    // (seen from behind, the corners have changed sides)
    vec2 c = p - (uQ[0] + uR * vec2(.7071, -.7071));
    b = uQ[0].x > uQ[1].x ? c : b;
    float l = length(b);
    light += uLight.z * (2.4 * exp(-l * l / 42.) + .7 * exp(-l / 15.) + .24 * exp(-l / 70.));
  }

  float v = 1. - exp(-1.2 * light);
  // (a grain too fine to see, or so soft a light would show its steps)
  v = clamp(v + (hash(gl_FragCoord.xy + fract(uT) * 61.) - .5) * .011 * smoothstep(0., .02, v), 0., 1.);
  outColor = vec4(v);
}`;

type Light = { corners: Float32Array; radius: number; x: number; y: number; bare: number; around: number; bead: number; ring: number; ringed: number; t: number };

/** Frames further apart than this (ms), again and again, mean the machine can't keep up: fewer pixels then. (A phone that saves power draws thirty a second, and is not slow.) */
const SLOW = 40;

class Glow {
  /** Where the shader takes its numbers. */
  private at: Record<string, WebGLUniformLocation | null> | null = null;
  /** Tells whether it is made yet, where the browser can say so. */
  private readonly soon: { COMPLETION_STATUS_KHR: number } | null;
  private px: number;
  private last = 0;
  private slow = 0;

  /** The light on this canvas; none without WebGL2. (Its shader is made while the card sets off.) */
  static on(canvas: HTMLCanvasElement, w: number, h: number): Glow | null {
    const gl = canvas.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, stencil: false, powerPreference: "high-performance" });
    if (!gl || gl.isContextLost()) return null;
    const program = gl.createProgram();
    for (const [kind, source] of [[gl.VERTEX_SHADER, VERT], [gl.FRAGMENT_SHADER, FRAG]] as const) {
      const s = gl.createShader(kind);
      if (!s) return null;
      gl.shaderSource(s, source);
      gl.compileShader(s);
      gl.attachShader(program, s);
      gl.deleteShader(s);
    }
    gl.linkProgram(program);
    return new Glow(canvas, gl, program, w, h);
  }

  private constructor(
    private readonly canvas: HTMLCanvasElement,
    private readonly gl: WebGL2RenderingContext,
    private readonly program: WebGLProgram,
    private w: number,
    private h: number,
  ) {
    this.px = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(PIXELS / (w * h)));
    this.soon = gl.getExtension("KHR_parallel_shader_compile");
    this.fit();
  }

  /** The shader's numbers, once it is made: null until then (no frame waits for it), false if it could not be. */
  private ready() {
    const { gl, program, soon } = this;
    if (this.at) return this.at;
    if (soon && !gl.getProgramParameter(program, soon.COMPLETION_STATUS_KHR)) return null;
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return false;
    return (this.at = Object.fromEntries(["uSize", "uPx", "uQ", "uR", "uAt", "uLight", "uRing", "uT"].map((name) => [name, gl.getUniformLocation(program, name)])));
  }

  resize(w: number, h: number) {
    this.w = w;
    this.h = h;
    this.fit();
  }

  private fit() {
    this.canvas.width = Math.max(1, Math.round(this.w * this.px));
    this.canvas.height = Math.max(1, Math.round(this.h * this.px));
  }

  /** Draws the light. False: it can't. */
  draw(l: Light): boolean {
    const { gl } = this;
    // Nothing shines yet, or any more: the canvas is cleared once and left alone.
    const dark = l.bare <= 0.001 && l.around <= 0.001 && l.bead <= 0.001 && l.ringed <= 0.001;
    if (dark && !this.last) return true;
    const at = this.ready();
    if (at === false || gl.isContextLost()) return false;
    if (!at) return true;
    const now = performance.now();
    this.slow = this.last && now - this.last > SLOW ? this.slow + 1 : 0;
    this.last = dark ? 0 : now;
    if (this.slow > 5 && this.px > 0.5) {
      this.px *= 0.66;
      this.slow = 0;
      this.fit();
    }
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    if (dark) return true;
    gl.useProgram(this.program);
    gl.uniform2f(at.uSize, this.w, this.h);
    gl.uniform1f(at.uPx, this.canvas.width / this.w);
    gl.uniform2fv(at.uQ, l.corners);
    gl.uniform1f(at.uR, l.radius);
    gl.uniform2f(at.uAt, l.x, l.y);
    gl.uniform3f(at.uLight, l.bare, l.around, l.bead);
    gl.uniform2f(at.uRing, l.ring, l.ringed);
    gl.uniform1f(at.uT, l.t);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    return true;
  }

  release() {
    const { gl, canvas, program } = this;
    gl.deleteProgram(program);
    // (a moment later, and only if the canvas has gone: in development it is taken up again at once)
    setTimeout(() => !canvas.isConnected && gl.getExtension("WEBGL_lose_context")?.loseContext(), 0);
  }
}
