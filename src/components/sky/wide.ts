/**
 * The starry sky (engine.ts) at a size the listening one is too heavy for: the same stars on the same grid and in the
 * same ink, but all they do is come out, twinkle and flare. It hears nothing and has no clouds, so what a star is
 * gets worked out once and a frame asks little of each: ten thousand of them are no burden to a slow computer.
 *
 * It keeps no time of its own: `draw(t)` paints it as it is at `t` (ms on the caller's clock), `open` and `flare` say
 * when things happen on that clock, and nothing is painted when the picture would be the same. Its canvas is laid over
 * as much of the circle as the window shows, and no more.
 *
 * Where no graphics card draws WebGL (the processor would, holding the page up for every frame), or there is no WebGL,
 * the sky is printed once and stands still (`still`): whoever shows it gives the canvas the strength `shown(t)` says,
 * so it fades in as it opens and swells once, as one, with the flare.
 */
import { HEAT_STEPS, TAKE_STEPS, oklab, palette, parseColor, type Rgb } from "./color";
import { SkyGl } from "./gl";
import { TAU, clamp, gnoise, hash3, smooth, smoother } from "./noise";

// The look is the listening sky's: each of these is the number it has there (engine.ts, `O` and the lines around it).
/** Px between dots, a quiet dot's radius, the largest radius, and where a dot comes up to it softly. */
const PITCH = 8;
const R0 = 1.25;
const RMAX = PITCH * 0.38;
const RK = RMAX * 0.78;
const RG = RMAX - RK;
/** Where the fade toward the edge begins (radii), and how small a dot gets there. */
const EDGE0 = 0.5;
const SMALL = 0.14;
/** The quiet dots' slow patches. */
const NOISE = 0.008;
/** Coming out: how long it takes, how wide the front is, and how bright a star flashes as it comes out. */
const OPEN_S = 1.1;
const FRONT = 0.3;
const RING = 0.3;
/** A flare: how long the stars take to go off one after another, how long each fades, and how long any of it shows. */
const BURST = 0.6;
const FADE = 0.35;
const FLARE_S = BURST + 0.09 + 6 * FADE;
/** How strongly a bright star glints on its own; how much a lit dot grows. */
const WINK = 0.5;
const GROW = 1;
/** Color: how little light takes a faint dot from its ink to the light's, how much makes it hot, and what a bright star and a glint add. */
const TAKE = 0.3;
const HEAT = 1.25;
const STAR_HOT = 0.7;
const GLINT = 0.6;
/** With only the twinkle moving, it needs no more frames a second than this; nor while no star changes more than so much from one frame to the next. */
const REST_FPS = 30;
const SLOW = 0.006;
/**
 * Otherwise it is painted with the screen's frames, though never less than this apart (ms: a fast screen's other frames
 * are the card's). And on a computer that can't keep up (frames this late, so many of them close together) it is painted
 * half as often from then on: what moves in front of it matters more than how finely the stars flare.
 */
const APART = 11.5;
const LATE = 24;
const LATE_ROW = 4;
const APART_BEHIND = 31;
/** Printed, it is shown this strong at rest, with the rest to swell by. */
const STILL = 0.72;
/** Past this far out (radii) a dot is too small and too pale to be seen at all. */
const SEEN = 0.95;
/** A star this faint twinkles too little to be seen: it is worked out once. */
const FAINT = 0.1;
/** How a star's size answers the light it takes: a spring (how stiff, how damped). */
const STIFF = 400;
const DAMP = 20;

// A sine and a flare's rise and fall, read from tables: a frame asks for them tens of thousands of times.
const TURNS = 1024;
const SIN = Float32Array.from({ length: TURNS }, (_, i) => Math.sin((TAU * i) / TURNS));
const PER_TURN = TURNS / TAU;
const PER_S = 360;
const GLOW = Float32Array.from({ length: Math.ceil(FLARE_S * PER_S) + 1 }, (_, i) => smooth(0, 0.09, i / PER_S) * Math.exp(-Math.max(0, i / PER_S - 0.09) / FADE));

export class WideSky {
  /** Printed once, as it is at rest (see above). */
  readonly still: boolean;
  private readonly canvas: HTMLCanvasElement;
  private readonly gl: SkyGl | null;
  /** Printed: the canvas takes a finished picture (which costs a page without a graphics card nothing to show), or is drawn on. */
  private readonly taker: ImageBitmapRenderingContext | null;
  private readonly ctx: CanvasRenderingContext2D | null;
  private ink: Rgb = [0, 0, 0];
  private inkA = 0.3;
  private litA = 1.25;
  private dpr = 1;

  // per star, for good: where it is, when it comes out, how much smaller and paler the edge makes it, its radius and ink
  // at rest, its brightness and how brightly it glints, how much of a flare it takes and when, its twinkle's phase and
  // pace, and how slowly it lets go of the light (one of 8 paces)
  private n = 0;
  private x = new Float32Array(0);
  private y = new Float32Array(0);
  private order = new Float32Array(0);
  private mr = new Float32Array(0);
  private ma = new Float32Array(0);
  private qr = new Float32Array(0);
  private qa = new Float32Array(0);
  /** A faint star's radius and strength at rest, as they are drawn (a bright one's change with its twinkle). */
  private r1 = new Float32Array(0);
  private a1 = new Float32Array(0);
  private mag = new Float32Array(0);
  private amp = new Float32Array(0);
  private takes = new Float32Array(0);
  private dl = new Float32Array(0);
  private ph = new Float32Array(0);
  private spd = new Float32Array(0);
  private fk = new Uint8Array(0);
  // per star, as it goes: the light it has taken, the heat of it, its size and the speed of its size (a spring)
  private e = new Float32Array(0);
  private h = new Float32Array(0);
  private s = new Float32Array(0);
  private vs = new Float32Array(0);
  private readonly fall = new Float32Array(8);
  /** How many stars have light in them (none: nothing but the twinkle moves). */
  private lit = 0;

  /** When it began to come out and when it flared (ms, the caller's clock), and how bright the flare is. */
  private openAt: number | null = null;
  private flareAt: number | null = null;
  private flash = 1;
  /** When it was last painted, and how much its stars were still changing then (the twinkle aside). */
  private painted = -1e9;
  private moving = 1;
  /** When a frame was last asked for, how many came late lately, and whether the computer has fallen behind. */
  private asked = 0;
  private lagging = 0;
  private behind = false;

  constructor(canvas: HTMLCanvasElement) {
    this.canvas = canvas;
    // (nothing on it yet: a canvas out of sight costs the page nothing)
    canvas.style.display = "none";
    // a context the browser took away and gave back paints the sky again
    this.gl = cardDraws() ? SkyGl.attach(canvas, () => (this.painted = -1e9)) : null;
    this.taker = this.gl || typeof OffscreenCanvas === "undefined" ? null : canvas.getContext("bitmaprenderer");
    this.ctx = this.gl || this.taker ? null : canvas.getContext("2d");
    this.still = !this.gl;
    this.readColors();
  }

  destroy() {
    this.gl?.release();
  }

  /** The circle: its middle in the window (cx, cy) and its radius, and the window's size. */
  fit(cx: number, cy: number, R: number, W: number, H: number) {
    cx = Math.round(cx);
    cy = Math.round(cy);
    const left = Math.max(0, Math.floor(cx - R));
    const top = Math.max(0, Math.floor(cy - R));
    const w = Math.max(1, Math.min(W, Math.ceil(cx + R)) - left);
    const h = Math.max(1, Math.min(H, Math.ceil(cy + R)) - top);
    const { canvas } = this;
    canvas.style.left = `${left}px`;
    canvas.style.top = `${top}px`;
    canvas.style.width = `${w}px`;
    canvas.style.height = `${h}px`;
    // sharp at the screen's own density, and never larger than a graphics card takes in its stride
    this.dpr = Math.min(Math.min(3, window.devicePixelRatio || 1), 2400 / Math.max(w, h));
    canvas.width = Math.max(1, Math.round(w * this.dpr));
    canvas.height = Math.max(1, Math.round(h * this.dpr));
    this.grid(cx - left, cy - top, R, w, h);
    this.painted = -1e9;
    // (printed here, while nothing moves yet: by the time it is shown it has long been ready)
    if (this.still) this.print();
  }

  /** The stars begin to come out, from the middle. */
  open(at: number) {
    if (this.openAt !== null) return;
    this.openAt = at;
    this.canvas.style.display = "";
  }

  /** Every star flares at its own moment, the bright ones most, and the sky settles (`bright`: 1 is as Speak does it when a task is found). */
  flare(at: number, bright = 1) {
    this.flareAt = at;
    this.flash = bright;
  }

  /** How far out it is at `t`: 0…1. */
  private out(t: number) {
    return this.openAt === null ? 0 : 1 - Math.pow(1 - clamp((t - this.openAt) / (OPEN_S * 1000), 0, 1), 1.7);
  }

  /** How strong a still sky is at `t` (0…1): it fades in as it opens, and swells once with the flare. */
  shown(t: number) {
    const tg = this.flareAt === null ? -1 : (t - this.flareAt) / 1000;
    return this.out(t) * (STILL + (1 - STILL) * this.flash * smooth(0, 0.3, tg) * (1 - smooth(0.3, 1.5, tg)));
  }

  // ── what a star is

  private readColors() {
    const cs = getComputedStyle(this.canvas);
    const read = (name: string, fallback: Rgb): Rgb => {
      const v = cs.getPropertyValue(name).trim();
      return (v && cssColor(v)) || fallback;
    };
    const star = read("--sky-star", parseColor(cs.color) ?? [0, 0, 0]);
    const cloud = read("--sky-cloud", star);
    const hot = read("--sky-hot", star);
    // light stars mean a night sky: its quiet stars are fainter, its light comes to solid sooner
    const night = oklab(star)[0] > 0.6;
    this.inkA = night ? 0.24 : 0.3;
    this.litA = night ? 1.6 : 1.25;
    const styles = palette(star, cloud, hot);
    this.ink = parseColor(styles[0]) ?? star;
    const rgb = new Float32Array(styles.length * 3);
    styles.forEach((css, i) => rgb.set(parseColor(css) ?? star, i * 3));
    this.gl?.colors(rgb);
  }

  /** The stars the canvas has room for, each with its own constants (the same dot is the same star at any size). */
  private grid(cx: number, cy: number, R: number, w: number, h: number) {
    const I = Math.ceil(R / PITCH);
    const at: number[] = [];
    for (let i = -I; i <= I; i++) {
      const x = cx + i * PITCH;
      if (x < -RMAX || x > w + RMAX) continue;
      for (let j = -I; j <= I; j++) {
        const y = cy + j * PITCH;
        if (y < -RMAX || y > h + RMAX || Math.hypot(i, j) * PITCH >= R * SEEN) continue;
        at.push(i, j);
      }
    }
    const n = (this.n = at.length / 2);
    const f = () => new Float32Array(n);
    this.x = f();
    this.y = f();
    this.order = f();
    this.mr = f();
    this.ma = f();
    this.qr = f();
    this.qa = f();
    this.r1 = f();
    this.a1 = f();
    this.mag = f();
    this.amp = f();
    this.takes = f();
    this.dl = f();
    this.ph = f();
    this.spd = f();
    this.fk = new Uint8Array(n);
    this.e = f();
    this.h = f();
    this.s = f().fill(1);
    this.vs = f();
    this.lit = 0;
    this.gl?.room(n);
    for (let k = 0; k < n; k++) {
      const i = at[2 * k];
      const j = at[2 * k + 1];
      const rho = (Math.hypot(i, j) * PITCH) / R;
      this.x[k] = cx + i * PITCH;
      this.y[k] = cy + j * PITCH;
      // toward the edge the dots get smaller and paler, until they are gone
      const te = smoother(EDGE0, 1, rho);
      this.mr[k] = 1 - (1 - SMALL) * Math.pow(te, 0.8);
      this.ma[k] = Math.pow(1 - te, 0.7);
      // the quiet dots lie in slow patches (the listening sky's drift; these stay)
      const patch = clamp(0.5 + 0.7 * gnoise((R + i * PITCH) * NOISE + 3.1, (R + j * PITCH) * NOISE, 0), 0, 1);
      const rest = 0.12 + 0.88 * patch * patch;
      this.qr[k] = 0.76 + 0.44 * rest;
      this.qa[k] = this.inkA * (0.36 + 0.64 * rest);
      // most stars are faint, a few are bright
      const m = hash3(i, j, 29);
      const mag = (this.mag[k] = m * m * m * m);
      this.amp[k] = smooth(0.2, 0.75, mag);
      this.takes[k] = (0.22 + 0.9 * clamp(mag * 2.2, 0, 1)) * (0.7 + 0.3 * (0.72 + 0.56 * hash3(i, j, 3)));
      this.dl[k] = hash3(i, j, 47);
      this.ph[k] = TAU * hash3(i, j, 11);
      this.spd[k] = 1.1 + 2.6 * hash3(i, j, 31);
      this.fk[k] = Math.min(7, Math.floor(5 * hash3(i, j, 61) + 3.2 * this.amp[k]));
      // they come out from the middle, each at its own moment, so the opening has no front and no ring
      this.order[k] = 0.6 * rho + 0.4 * this.dl[k];
      // (halfway through its twinkle)
      this.r1[k] = round(R0 * this.qr[k] * (1 + mag * 0.535)) * this.mr[k];
      this.a1[k] = Math.min(1, this.ma[k] * this.qa[k] * (1 + (mag * 4.2 - 0.3) * 0.68));
    }
  }

  // ── what it looks like

  /** Paints the sky as it is at `t`, unless it would be the same picture. */
  draw(t: number) {
    const gl = this.gl;
    if (!gl || this.openAt === null) return;
    const ap = this.out(t);
    const opening = ap < 1;
    const tg = this.flareAt === null ? FLARE_S : (t - this.flareAt) / 1000;
    const flaring = tg >= 0 && tg < FLARE_S;
    const since = t - this.asked;
    this.asked = t;
    if (since > LATE && since < 200) this.behind ||= ++this.lagging >= LATE_ROW;
    else if (this.lagging > 0) this.lagging -= 0.5;
    // with only the twinkle moving, or the last of a flare's light letting go, it needs few frames
    const calm = !opening && this.moving < SLOW;
    if (t - this.painted < (calm ? 1000 / REST_FPS - 2 : this.behind ? APART_BEHIND : APART)) return;
    const dt = clamp((t - this.painted) / 1000, 0, 0.05);
    this.painted = t;

    // a dot takes the light quickly and lets go of it slowly, every star at its own pace, the bright ones last
    const aRise = 1 - Math.exp(-dt / 0.06);
    const fall = this.fall;
    for (let f = 0; f < 8; f++) fall[f] = 1 - Math.exp(-dt / (0.13 + 0.035 * f));
    // its size lands on a spring: where the spring is after dt, exactly, whatever dt is
    const wd = Math.sqrt(STIFF - (DAMP / 2) ** 2);
    const decay = Math.exp((-DAMP / 2) * dt);
    const co = Math.cos(wd * dt);
    const si = Math.sin(wd * dt) / wd;
    const m11 = decay * (co + (DAMP / 2) * si);
    const m12 = decay * si;
    const m21 = -decay * STIFF * si;
    const m22 = decay * (co - (DAMP / 2) * si);
    const front = ap * (1 + FRONT);
    const ringA = RING * (1 - 0.6 * ap);
    const tw = (t / 1000) * PER_TURN;
    const { n, x, y, order, mr, ma, qr, qa, r1, a1, mag, amp, takes, dl, ph, spd, fk, flash, litA } = this;
    // (what a frame asks for tens of thousands of times is at hand: nothing is fetched from another file on the way)
    const takeSteps = TAKE_STEPS - 1;
    const heatSteps = HEAT_STEPS;
    const es = this.e;
    const hs = this.h;
    const ss = this.s;
    const vss = this.vs;
    // (with no light in any star and none on its way, a star is only its twinkle)
    const quiet = !opening && !flaring && this.lit === 0;
    let moving = 0;
    let lit = 0;
    gl.begin();
    for (let k = 0; k < n; k++) {
      const mg = mag[k];
      if (quiet && mg < FAINT) {
        if (a1[k] >= 0.004) gl.dot(x[k], y[k], r1[k], 0, a1[k]);
        continue;
      }
      let g = 1;
      let crest = 0;
      if (opening) {
        g = ramp((front - order[k]) / FRONT);
        if (g <= 0.001) continue;
        crest = 4 * g * (1 - g);
      }
      // the star's own twinkle, 0…1: two paces that never line up. tq is its brightness, gt how far into a glint
      let tq = 0.25;
      let gt = 0;
      if (mg >= FAINT) {
        const pa = tw * spd[k] + ph[k] * PER_TURN;
        const tk = 0.5 + 0.3 * SIN[pa & (TURNS - 1)] + 0.2 * SIN[(pa * 1.618 + 1.3 * ph[k] * PER_TURN) & (TURNS - 1)];
        tq = tk * tk;
        const gq = (tk - 0.6) / 0.36;
        gt = gq <= 0 ? 0 : gq >= 1 ? 1 : gq * gq * (3 - 2 * gq);
      }
      let e = 0;
      let hh = 0;
      let s = 1;
      if (!quiet) {
        let E = 0;
        let H = 0;
        if (flaring) {
          const u = tg - dl[k] * BURST;
          if (u > 0) E = H = GLOW[(u * PER_S) | 0] * takes[k] * flash;
        }
        if (crest) E += ringA * crest;
        e = es[k];
        s = ss[k];
        if (E > 0 || e > 0 || s !== 1) {
          hh = hs[k];
          const aFall = fall[fk[k]];
          e += (E - e) * (E > e ? aRise : aFall);
          hh += (H - hh) * (H > hh ? aRise : aFall);
          const target = 1 + GROW * e;
          const d = s - target;
          const v = vss[k];
          s = target + m11 * d + m12 * v;
          let vs = m21 * d + m22 * v;
          const change = Math.abs(E - e) + Math.abs(target - s) + Math.abs(vs) * 0.01;
          const seen = Math.abs(e - es[k]) + Math.abs(s - ss[k]);
          if (seen > moving) moving = seen;
          // (what can no longer be seen is over)
          if (E === 0 && change < 1e-4 && e < 1e-4) {
            e = hh = vs = 0;
            s = 1;
          } else lit++;
          es[k] = e;
          hs[k] = hh;
          ss[k] = s;
          vss[k] = vs;
        }
      }
      // each star has its own brightness and twinkles at its own pace, the bright ones more; a bright one glints now and
      // then: for a moment it is larger and stronger
      const wk = WINK * gt * gt * amp[k];
      const quietA = qa[k] * (1 + (mg * 4.2 - 0.3) * (0.5 + 0.72 * tq)) * (1 + wk);
      let r = round(R0 * qr[k] * (1 + mg * (0.5 + 0.14 * tq)) * (1 + 0.45 * wk) * (s > 0.4 ? s : 0.4)) * mr[k];
      // a dot is its quiet ink and, over it, the light it has taken
      const aq = quietA * (1 - (e > 1 ? 1 : e));
      let al = e * litA;
      if (al > 0.75) al = 1 - 0.25 * Math.exp((0.75 - al) * 4);
      let a = ma[k] * (aq + al);
      if (opening) {
        a *= g;
        r *= 0.35 + 0.65 * g;
      }
      if (a < 0.004 || r < 0.05) continue;
      if (e < 0.004) {
        gl.dot(x[k], y[k], r, 0, a > 1 ? 1 : a);
        continue;
      }
      // a bright star turns hot sooner than the faint ones
      const ce = e + STAR_HOT * mg * (0.6 + 0.6 * tq) * ramp((e - 0.03) / 0.22) + GLINT * hh;
      const row = Math.round((al / (aq * TAKE + al)) * takeSteps);
      gl.dot(x[k], y[k], r, row * heatSteps + Math.round(ramp((ce - 0.05) / (HEAT - 0.05)) * (heatSteps - 1)), a > 1 ? 1 : a);
    }
    gl.end(this.dpr);
    this.lit = lit;
    this.moving = opening || (flaring && tg < BURST) ? 1 : moving;
  }

  /** The sky at rest, once (every star halfway through its twinkle): dot by dot, each as the graphics card would draw it (gl.ts). */
  private print() {
    const { width, height } = this.canvas;
    const sheet = this.taker ? new OffscreenCanvas(width, height) : null;
    const ctx = sheet ? sheet.getContext("2d") : this.ctx;
    if (!ctx) return;
    const picture = ctx.createImageData(width, height);
    const px = picture.data;
    const [red, green, blue] = this.ink.map((v) => Math.round(v * 255));
    const { n, x, y, r1, a1, dpr } = this;
    for (let k = 0; k < n; k++) {
      if (a1[k] < 0.004 || r1[k] < 0.05) continue;
      // (it is shown at STILL of its strength, so that it has something to swell by)
      let a = Math.min(1, a1[k] / STILL) * 255;
      let r = r1[k] * dpr;
      // a dot under a pixel wide is drawn that wide, and as much fainter as it is smaller
      if (r < 0.7) {
        a *= (r / 0.7) ** 2;
        r = 0.7;
      }
      const cx = x[k] * dpr;
      const cy = y[k] * dpr;
      const right = Math.min(width - 1, Math.floor(cx + r));
      const bottom = Math.min(height - 1, Math.floor(cy + r));
      for (let v = Math.max(0, Math.floor(cy - r)); v <= bottom; v++) {
        for (let u = Math.max(0, Math.floor(cx - r)); u <= right; u++) {
          const cover = r + 0.5 - Math.hypot(u + 0.5 - cx, v + 0.5 - cy);
          if (cover <= 0) continue;
          const o = 4 * (v * width + u);
          px[o] = red;
          px[o + 1] = green;
          px[o + 2] = blue;
          px[o + 3] = a * (cover > 1 ? 1 : cover);
        }
      }
    }
    ctx.putImageData(picture, 0, 0);
    if (sheet) this.taker?.transferFromImageBitmap(sheet.transferToImageBitmap());
  }
}

/** Whether WebGL is the graphics card's own here, and not the processor acting one out (asked once). */
let quick: boolean | undefined;
function cardDraws() {
  if (quick !== undefined) return quick;
  quick = false;
  try {
    const gl = document.createElement("canvas").getContext("webgl", { failIfMajorPerformanceCaveat: true });
    if (!gl) return quick;
    // (a browser names what draws for it; the ones that say only "WebKit WebGL" name it when asked again)
    let by = String(gl.getParameter(gl.RENDERER));
    const more = /webkit/i.test(by) ? gl.getExtension("WEBGL_debug_renderer_info") : null;
    if (more) by = String(gl.getParameter(more.UNMASKED_RENDERER_WEBGL));
    quick = !gl.isContextLost() && !/swiftshader|llvmpipe|softpipe|software|basic render/i.test(by);
    gl.getExtension("WEBGL_lose_context")?.loseContext();
  } catch {
    // (no WebGL at all)
  }
  return quick;
}

/** 0 up to 0, 1 from 1 on, an S-curve between (`smooth`, at hand). */
const ramp = (x: number) => (x <= 0 ? 0 : x >= 1 ? 1 : x * x * (3 - 2 * x));

/** A dot never stops short at its largest: it comes up to it softly. */
const round = (r: number) => (r > RK ? RMAX - RG * Math.exp((RK - r) / RG) : r);

/** A CSS color as sRGB (any color CSS knows: a canvas reads it back as "#rrggbb" or "rgba(…)"); null if it isn't one. */
let probe: CanvasRenderingContext2D | null | undefined;
function cssColor(v: string): Rgb | null {
  probe ??= document.createElement("canvas").getContext("2d");
  if (!probe) return null;
  probe.fillStyle = "#000";
  probe.fillStyle = v;
  return parseColor(String(probe.fillStyle));
}
