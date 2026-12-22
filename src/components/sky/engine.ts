/*
 * The starry sky: a circle of dots with no outline, drawn on a canvas, that listens. Toward the edge the dots get smaller
 * and paler until they are gone. It is a piece of night sky: most dots are faint stars, a few are bright, and they
 * twinkle, each at its own pace. On paper it is the same sky printed in night ink, like a star atlas (the bright stars
 * are the larger, darker dots).
 *
 * · rest: the stars twinkle, and now and then a bright one glints.
 * · voice: the voice spreads over the stars as soft clouds of light, from the middle out. The middle follows each
 *   syllable, the clouds the calmer phrase; a louder voice reaches further and shines brighter; the low, middle and high
 *   sounds light clouds of their own and the light glides between them with the tone of the voice. A bright star glints
 *   when its note of the voice begins. In a pause the light lets go star by star, the bright ones last.
 * · think: soft clouds of light drift through the stars from left to right.
 * · found: every star flares at its own moment, the bright ones most, and the sky settles (then it is at rest). The
 *   same flare can cross it in any state (`flare()`).
 * · off: gray and still.
 * Nothing switches: every dot changes color and size without a step, and one state eases into the next. `size` makes the
 * circle smaller without touching the dots (the fade moves in); `shown` brings the stars out from the middle, or folds
 * them back; `paused` holds every star still where it is (a page's pause: it hears nothing, though an opening or a
 * change of size it has begun still finishes, and light on its way out still goes). With reduced motion nothing drifts
 * and nothing sparkles: the clouds stay where they are and only brighten and dim with the voice.
 *
 * Use (any page, any source of sound):
 *   const sky = new SkyEngine(canvas, { mode: "rest" });
 *   sky.listen = () => bands;  // asked once a frame in "voice": SKY_BANDS values 0…1, low to high (~90 Hz…5 kHz), or null
 *   sky.set({ mode: "voice" }); sky.set({ size: 0.54 }); sky.set({ shown: false });
 *   sky.dots();  // the stars as they stand, for what the sky turns into
 *   sky.destroy();
 * A microphone's AnalyserNode gives the bands (voice/meter.ts); `murmur` (./murmur) acts a voice out. The colors are the
 * canvas's CSS variables --sky-star, --sky-cloud and --sky-hot (design tokens); a light star means a night sky.
 * It paints only while something changes, and not while the page is hidden or the canvas is out of view. At rest, when
 * only the twinkle moves, it paints 30 times a second (a slow twinkle needs no more) and sleeps in between; after a while
 * at rest with nothing new the twinkle slows down to a stop, and it paints nothing until something changes.
 * Each frame's dots go to the graphics card in one draw (gl.ts); without WebGL they are filled on a 2D canvas, in
 * batches.
 */
import { HEAT_STEPS, TAKE_STEPS, oklab, palette, parseColor, type Rgb } from "./color";
import { SkyGl } from "./gl";
import { TAU, bezier, clamp, gnoise, hash3, smooth, smoother } from "./noise";

export type SkyMode = "rest" | "voice" | "think" | "found" | "off";
export type SkyState = { mode: SkyMode; size: number; shown: boolean; paused: boolean };
/** What the sky hears this frame: SKY_BANDS values 0…1 from a voice's low end to its high, or null in silence. */
export type SkyListen = () => ArrayLike<number> | null;

export const SKY_BANDS = 16;
const B = SKY_BANDS;

// What it heard, a row per tick at HZ: the bands, how loud, the calmer loudness of the phrase, how much of the light
// goes to the low, middle and high clouds, the loudness of the syllable, and each band's attack (how far it has just
// risen above its own calmer level).
const HZ = 120;
const ROWS = 132;
const LOUD = B;
const PHRASE = B + 1;
const TONE = B + 2;
const SYLLABLE = B + 5;
const ATTACK = B + 6;
const CH = 2 * B + 6;
/** Where the voice's low, middle and high sounds begin and end, in bands. */
const PARTS = [2, 6, 10, 15];

/** Weights of the states it eases between ("found" is rest, after a flare). */
const REST = 0;
const VOICE = 1;
const THINK = 2;
const OFF = 3;
const WEIGHT: Record<SkyMode, number> = { rest: REST, voice: VOICE, think: THINK, found: REST, off: OFF };

/** Quiet dots are drawn in batches, one path per step of strength. */
const BATCHES = 256;
const OPEN_S = 1.1;
const CLOSE_S = 0.42;
const MOVE_S = 0.72;
const moveEase = bezier(0.65, 0, 0.15, 1);
/** It opens fast and lands slowly. */
const openEase = (q: number) => 1 - Math.pow(1 - q, 1.7);
/** At rest only the twinkle moves, and it needs no more frames a second than this. */
const REST_FPS = 30;
/** After this many seconds at rest with nothing new, the twinkle slows down to a stop (over DOZE_S) and the sky holds
 *  still; anything new brings it back (over WAKE_S). */
const IDLE_S = 8;
const DOZE_S = 2.4;
const WAKE_S = 0.6;

// The look, tuned by eye.
const O = {
  pitch: 8, // px between dots
  r0: 1.25, // a quiet dot's radius
  grow: 1, // how much a lit dot grows
  rmax: 0.38, // the largest radius, in pitches
  edge0: 0.5, // where the fade toward the edge begins and ends (radii)
  edge1: 1,
  small: 0.14, // how small a dot gets at the edge
  // the voice: seconds to spread from the middle to the edge; how much a slow noise bends that path; how far out a
  // quiet and a loud voice reach; where a cloud begins and where it is full (in spreads of the noise over the circle)
  delay: 0.45,
  warp: 0.25,
  reach0: 0.32,
  reach1: 0.8,
  cloud0: 0.1,
  cloud1: 1.4,
  // the middle: how much it is lit whatever the clouds do, how wide it is, and how much less the clouds count there;
  // the rim: how much harder a cloud is to light there, and how much of that a loud voice takes away; how much further
  // the clouds bloom when a phrase begins
  heart: 1.3,
  hk: 5,
  calm: 0.7,
  rim: 2.6,
  far: 0.5,
  bloom: 2,
  // how many clouds fit across a radius; how much a finer noise frays them; how much the loudest part of the voice
  // outshines the others and how long the light takes to glide to it; how strongly the voice lights the clouds; how
  // much more the bright stars take of it, and how soon they turn hot
  csize: 1.25,
  wisp: 0.45,
  tone: 2,
  glide: 0.18,
  vgain: 1,
  starV: 0.35,
  starHot: 0.7,
  // how far a slow noise pulls the clouds out of shape and how fine it is; how fast they change in silence and with a
  // loud voice; how fast they drift outward with a loud voice (doublings of their distance per second)
  curl: 0.22,
  wfreq: 1.3,
  morph0: 0.04,
  morph1: 0.3,
  zoom: 0.3,
  // the stars in the light: how brightly one glints when its note begins, and how soon that is full; how much of it
  // does not wait for its own twinkle; how much happens outside the clouds; how far out the stars answer; how much more
  // the middle follows the syllables; how much faster everything twinkles with a loud voice; how strongly a star
  // glints on its own at rest
  spark: 1.2,
  sgain: 2.4,
  sgate: 0.7,
  sbase: 0.4,
  sreach: 0.8,
  beat: 0.3,
  quick: 1.4,
  wink: 0.5,
  // think: seconds per step of the flow; clouds across a radius; how far they flow each step; where a cloud begins and
  // where it is full; how bright. found: how long the stars take to flare one after another, how long a flare fades
  runT: 2.2,
  ksize: 1.9,
  flow: 1.9,
  kcloud0: 0,
  kcloud1: 1.5,
  kgain: 0.85,
  burst: 0.6,
  flare: 0.35,
  // color: how much light makes a dot fully hot; how much hotter a glint is; how little light takes a faint dot from its
  // ink to the light's color. The quiet dots: how much they calm down under the light. Opening: how wide the front is
  // and how bright each star flashes as it comes out. How much the circle swells with the voice; the quiet dots' slow
  // patches (scale and drift)
  heat: 1.25,
  glint: 0.6,
  take: 0.3,
  hush: 0.7,
  open: 0.3,
  ring: 0.3,
  swell: 0.025,
  noise: 0.008,
  drift: 0.12,
};
/** How many seconds after it is found a flare can still be seen. */
const FLARE_S = O.burst + 0.09 + 6 * O.flare;
/** How dim the stars are when it is off. */
const OFF_DIM = 0.55;

const reducedQuery = () => window.matchMedia("(prefers-reduced-motion: reduce)");

export class SkyEngine {
  /** Asked once a frame while the mode is "voice". */
  listen: SkyListen | null = null;

  private readonly canvas: HTMLCanvasElement;
  /** Where the dots are drawn: WebGL, or else a 2D canvas (neither: nothing is drawn). */
  private readonly gl: SkyGl | null;
  private readonly ctx: CanvasRenderingContext2D | null;
  private mode: SkyMode;
  private shown: boolean;
  private paused: boolean;
  private slow: boolean;

  // the clock, the clouds' change and outward drift, the twinkle, and the quiet dots' slow drift
  private t = 0;
  private vz = 0;
  private zc = 0;
  private tw = 0;
  private dz = 0;
  private dt = 1 / 60;
  /** When it started to think, and when it found what it was looking for. */
  private tk = 0;
  private tg = -99;

  private readonly wt = new Float32Array([1, 0, 0, 0]);
  private readonly ws = new Float32Array([1, 0, 0, 0]);
  private readonly hist = new Float32Array(ROWS * CH);
  private hi = 0;
  private acc = 0;
  private readonly cur = new Float32Array(CH);
  private readonly part = new Float32Array(3);
  private readonly tone = new Float32Array([0.34, 0.33, 0.33]);
  private readonly sl = new Float32Array(B);
  private lvs = 0;
  private las = 0;
  // how the clouds spread over the circle a moment ago (mean, deviation), for the voice and for thinking
  private cm = 0;
  private cd = 0.18;
  private km = 0;
  private kd = 0.22;

  // opening (0…1, eased) and size (eased from one value to the next)
  private openQ = 0;
  private appear = 0;
  private size: number;
  private sizeFrom: number;
  private sizeTo: number;
  private sizeQ = 1;

  // the grid: I dots each way from the middle, D across
  private I = -1;
  private D = 0;
  // per dot: the light it has taken, its size and the speed of its size (a spring), the heat of its glints
  private e = new Float32Array(0);
  private s = new Float32Array(0);
  private vs = new Float32Array(0);
  private h = new Float32Array(0);
  // per dot, for good: how much of the voice it takes, its twinkle's phase and pace, its brightness, when it flares,
  // the note it listens to and how late, how brightly it glints, and how slowly it lets go of the light (one of 8 paces)
  private gain = new Float32Array(0);
  private ph = new Float32Array(0);
  private mag = new Float32Array(0);
  private spd = new Float32Array(0);
  private dl = new Float32Array(0);
  private amp = new Float32Array(0);
  private sb = new Uint8Array(0);
  private sd = new Uint8Array(0);
  private fk = new Uint8Array(0);
  private readonly fall = new Float32Array(8);
  // the quiet dots of a frame, sorted into batches
  private rb = new Float32Array(0);
  private rq = new Uint8Array(0);
  private ord = new Int32Array(0);
  private readonly bn = new Int32Array(BATCHES);
  private readonly boff = new Int32Array(BATCHES);
  private readonly bpos = new Int32Array(BATCHES);

  // the canvas as it is seen
  private w = 0;
  private hgt = 0;
  private dpr = 1;
  private kz = 1;
  private dirty = true;
  // the colors, as CSS (2D) and as numbers (WebGL)
  private styles: string[] = [];
  private rgb: Float32Array = new Float32Array(0);
  private inkA = 0.3;
  private litA = 1.25;

  private raf = 0;
  /** The sleep between two frames at rest (a timer). */
  private nap = 0;
  private last = 0;
  private settled = false;
  // how long it has been at rest with nothing new (s), how fast it twinkles (0…1: it slows to a stop after a while),
  // and whether only the twinkle moves (it paints at REST_FPS)
  private restFor = 0;
  /** How bright the last flare is (1: as "found"). */
  private flash = 1;
  private pace = 1;
  private twinkling = false;
  private hidden = false;
  private offScreen = false;
  private cleared = true;
  private gone = false;
  /** While `dots` asks: the frame's dots, as they are drawn. */
  private taken: number[] | null = null;
  private readonly off: (() => void)[] = [];

  constructor(canvas: HTMLCanvasElement, state: Partial<SkyState> = {}) {
    this.canvas = canvas;
    // a context the browser took away and gave back paints the sky again
    this.gl = SkyGl.attach(canvas, () => {
      this.dirty = true;
      this.cleared = false;
      this.wake();
    });
    this.ctx = this.gl ? null : canvas.getContext("2d");
    this.mode = state.mode ?? "rest";
    this.shown = state.shown ?? true;
    this.paused = state.paused ?? false;
    this.size = this.sizeFrom = this.sizeTo = clamp(state.size ?? 1, 0.05, 1);
    const w = WEIGHT[this.mode];
    this.wt.fill(0);
    this.ws.fill(0);
    this.wt[w] = this.ws[w] = 1;
    const reduced = reducedQuery();
    this.slow = reduced.matches;
    this.readColors();

    const watch = <T extends EventTarget>(target: T, type: string, fn: () => void) => {
      target.addEventListener(type, fn);
      this.off.push(() => target.removeEventListener(type, fn));
    };
    watch(reduced, "change", () => {
      this.slow = reduced.matches;
      this.wake();
    });
    watch(document, "visibilitychange", () => {
      this.hidden = document.hidden;
      this.wake();
    });
    // the theme is the page's: a new one paints the sky again
    const scheme = window.matchMedia("(prefers-color-scheme: dark)");
    const recolor = () => {
      this.readColors();
      this.wake();
    };
    watch(scheme, "change", recolor);
    const theme = new MutationObserver(recolor);
    theme.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "class", "style"] });
    const refit = () => {
      this.dirty = true;
      this.wake();
    };
    const resized = new ResizeObserver(refit);
    resized.observe(canvas);
    // a new screen density (the window moved to another screen, the page zoomed) needs a canvas fitted again, even when
    // its size on the page stays the same; each change is watched for at the density it leaves the page at
    let density = () => {};
    const dense = () => {
      const q = window.matchMedia(`(resolution: ${window.devicePixelRatio}dppx)`);
      const changed = () => {
        density();
        dense();
        refit();
      };
      q.addEventListener("change", changed);
      density = () => q.removeEventListener("change", changed);
    };
    dense();
    // (several changes can come at once: the last is how it is now)
    const seen = new IntersectionObserver((entries) => {
      this.offScreen = !entries[entries.length - 1].isIntersecting;
      this.wake();
    });
    seen.observe(canvas);
    this.off.push(() => {
      theme.disconnect();
      resized.disconnect();
      density();
      seen.disconnect();
    });
    this.hidden = document.hidden;
    this.wake();
  }

  /** Changes what it does: its mode, the circle's size (0…1, eased), whether it is out, whether it is paused. */
  set(state: Partial<SkyState>) {
    const { mode, sizeTo, shown, paused } = this;
    if (state.mode && state.mode !== this.mode) {
      // the light starts flowing from where it is; the stars flare from the moment it is found
      if (state.mode === "think") this.tk = this.t;
      if (state.mode === "found") {
        this.tg = this.t;
        this.flash = 1;
      }
      this.mode = state.mode;
    }
    if (state.size !== undefined) {
      const to = clamp(state.size, 0.05, 1);
      if (to !== this.sizeTo) {
        this.sizeFrom = this.size;
        this.sizeTo = to;
        this.sizeQ = this.slow ? 1 : 0;
        if (this.slow) this.size = to;
      }
    }
    if (state.shown !== undefined) this.shown = state.shown;
    if (state.paused !== undefined) this.paused = state.paused;
    // anything new brings the twinkle back
    if (this.mode !== mode || this.sizeTo !== sizeTo || this.shown !== shown || this.paused !== paused) this.restFor = 0;
    this.wake();
  }

  destroy() {
    this.gone = true;
    cancelAnimationFrame(this.raf);
    clearTimeout(this.nap);
    this.raf = 0;
    this.nap = 0;
    for (const f of this.off) f();
    this.off.length = 0;
    this.listen = null;
    this.gl?.release();
  }

  // ── the loop

  /** The stars flare, each at its own moment, whatever the sky is doing (Speak: a task has come out of it). */
  flare(bright = 1) {
    this.tg = this.t;
    this.flash = bright;
    this.restFor = 0;
    this.wake();
  }

  /**
   * The stars exactly as they stand now, for what the sky turns into (Speak: the tasks in the list): five numbers each,
   * where it is in the window (x, y), its radius, its strength (0…1) and how light its color is (0…1).
   */
  dots(): Float32Array {
    const taken: number[] = (this.taken = []);
    const { dt } = this;
    // (the same frame again: no time has passed)
    this.dt = 0;
    this.draw();
    this.dt = dt;
    this.taken = null;
    const box = this.canvas.getBoundingClientRect();
    const scale = box.width / (this.w || 1);
    for (let i = 0; i < taken.length; i += 5) {
      taken[i] = box.left + taken[i] * scale;
      taken[i + 1] = box.top + taken[i + 1] * scale;
      taken[i + 2] *= scale;
    }
    return new Float32Array(taken);
  }

  private wake() {
    this.settled = false;
    this.twinkling = false;
    // (asleep between two frames at rest, the next frame comes soon enough, and at full pace)
    if (this.raf || this.nap || this.hidden || this.offScreen || this.gone) return;
    this.last = performance.now();
    this.raf = requestAnimationFrame(this.frame);
  }

  /** At rest, the next frame, drawn when it is due (the screen shows it with its next frame). */
  private readonly napped = () => {
    this.nap = 0;
    if (!this.hidden && !this.offScreen && !this.gone) this.frame(performance.now());
  };

  private readonly frame = (now: number) => {
    this.raf = 0;
    const dt = clamp((now - this.last) / 1000, 0, 0.05);
    this.last = now;
    this.advance(dt);
    this.draw();
    if (this.settled || this.hidden || this.offScreen) return;
    // at rest it sleeps between its frames: a timer wakes it, and no frame of the screen's is asked for meanwhile
    if (this.twinkling) this.nap = window.setTimeout(this.napped, 1000 / REST_FPS);
    else this.raf = requestAnimationFrame(this.frame);
  };

  private advance(dt: number) {
    // opening and folding back
    this.openQ = clamp(this.openQ + (this.shown ? dt / (this.slow ? 0.3 : OPEN_S) : -dt / CLOSE_S), 0, 1);
    this.appear = openEase(this.openQ);
    if (this.sizeQ < 1) {
      this.sizeQ = Math.min(1, this.sizeQ + dt / MOVE_S);
      this.size = this.sizeFrom + (this.sizeTo - this.sizeFrom) * moveEase(this.sizeQ);
    }
    // paused, its clocks stop and it hears nothing: the dots only move while what was on its way finishes (an opening
    // and the light it brings, a change of size, light letting go), and then stay exactly where they are
    if (this.paused) {
      this.dt = dt;
      return;
    }
    const bands = this.mode === "voice" && this.listen ? this.listen() : null;
    this.step(dt, bands);
  }

  /** Takes in what it heard (or silence) and moves its clocks on. */
  private step(dt: number, bands: ArrayLike<number> | null) {
    if (this.slow) dt *= 0.6;
    this.t += dt;
    const cur = this.cur;
    const sl = this.sl;
    let lv = 0;
    const ksl = 1 - Math.exp(-dt / 0.14);
    for (let b = 0; b < B; b++) {
      const x = bands ? clamp(bands[b] ?? 0, 0, 1) : 0;
      const c = cur[b];
      cur[b] = c + (x - c) * (1 - Math.exp(-dt / (x > c ? 0.03 : 0.11)));
      if (cur[b] > lv) lv = cur[b];
      // the band's attack: what a star glints at, so it sparks when a sound begins and not for as long as it lasts
      sl[b] += (cur[b] - sl[b]) * ksl;
      cur[ATTACK + b] = cur[b] > sl[b] ? cur[b] - sl[b] : 0;
    }
    cur[LOUD] = lv;
    // the syllables, a little rounded; the phrases, calmer, so the light spreads and settles instead of twitching
    this.lvs += (lv - this.lvs) * (1 - Math.exp(-dt / (lv > this.lvs ? 0.06 : 0.17)));
    this.las += (lv - this.las) * (1 - Math.exp(-dt / (lv > this.las ? 0.11 : 0.38)));
    cur[PHRASE] = this.las;
    cur[SYLLABLE] = this.lvs;
    // the low, middle and high sounds, each as loud as its loudest band
    const part = this.part;
    const tone = this.tone;
    let top = 0;
    for (let g = 0; g < 3; g++) {
      let gl = 0;
      for (let b = PARTS[g]; b < PARTS[g + 1]; b++) if (cur[b] > gl) gl = cur[b];
      part[g] += (gl - part[g]) * (1 - Math.exp(-dt / (gl > part[g] ? 0.06 : 0.22)));
      if (part[g] > top) top = part[g];
    }
    // the light leans toward the clouds of the loudest part and glides there; in a pause it stays where it was
    if (top > 0.04) {
      const t0 = Math.pow(part[0] / (top + 0.04), O.tone) + 0.02;
      const t1 = Math.pow(part[1] / (top + 0.04), O.tone) + 0.02;
      const t2 = Math.pow(part[2] / (top + 0.04), O.tone) + 0.02;
      const ts = 1 / (t0 + t1 + t2);
      const kt = (1 - Math.exp(-dt / O.glide)) * clamp(top * 5, 0, 1);
      tone[0] += (t0 * ts - tone[0]) * kt;
      tone[1] += (t1 * ts - tone[1]) * kt;
      tone[2] += (t2 * ts - tone[2]) * kt;
    }
    cur[TONE] = tone[0];
    cur[TONE + 1] = tone[1];
    cur[TONE + 2] = tone[2];
    // a state eases in: wt follows the mode and ws follows wt
    const wt = this.wt;
    const ws = this.ws;
    const k1 = 1 - Math.exp(-dt / 0.17);
    const now = WEIGHT[this.mode];
    for (let m = 0; m < 4; m++) {
      wt[m] += ((m === now ? 1 : 0) - wt[m]) * k1;
      ws[m] += (wt[m] - ws[m]) * k1;
    }
    if (!this.slow) {
      // the clouds change slowly, and faster with more voice; with a voice they drift outward; everything twinkles
      // faster while it hears a voice or works; off, it all stands still; after a while at rest with nothing new the
      // twinkle and the quiet dots' drift slow down to a stop, and anything new brings them back
      this.pace = this.restFor > IDLE_S ? Math.max(0, this.pace - dt / DOZE_S) : Math.min(1, this.pace + dt / WAKE_S);
      const live = (1 - ws[OFF]) * smooth(0, 1, this.pace);
      this.vz += dt * (O.morph0 + O.morph1 * this.las);
      this.zc += dt * O.zoom * this.las * ws[VOICE];
      this.tw += dt * (1 + O.quick * Math.max(this.las * ws[VOICE], 0.5 * ws[THINK])) * live;
      this.dz += dt * live;
    }
    this.acc += dt;
    while (this.acc >= 1 / HZ) {
      this.acc -= 1 / HZ;
      this.hi = (this.hi + 1) % ROWS;
      this.hist.set(cur, this.hi * CH);
    }
    this.dt = dt;
  }

  // ── what it looks like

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
    this.styles = palette(star, cloud, hot);
    this.rgb = new Float32Array(this.styles.length * 3);
    this.styles.forEach((css, i) => this.rgb.set(parseColor(css) ?? star, i * 3));
    this.gl?.colors(this.rgb);
  }

  /** Fits the canvas to the size it is seen at, so the dots stay sharp and keep their size. */
  private layout() {
    if (!this.dirty) return;
    this.dirty = false;
    const cv = this.canvas;
    const w = cv.clientWidth;
    const h = cv.clientHeight;
    // the page may show it larger or smaller than it is (a transform): draw at the size it is seen
    const bw = cv.getBoundingClientRect().width;
    const kz = w > 0 && bw > 0 ? clamp(bw / w, 0.05, 4) : 1;
    const dpr = Math.min(Math.min(3, window.devicePixelRatio || 1) * kz, 2400 / Math.max(1, w, h));
    this.w = w;
    this.hgt = h;
    this.kz = kz;
    this.dpr = dpr;
    cv.width = Math.max(1, Math.round(w * dpr));
    cv.height = Math.max(1, Math.round(h * dpr));
    const I = Math.ceil(Math.min(w, h) / 2 / O.pitch);
    if (I !== this.I) this.grid(I);
  }

  /** The dots, each with its own constants (the same dot is the same star at any size of the canvas). */
  private grid(I: number) {
    this.I = I;
    const D = 2 * I + 1;
    const N = D * D;
    this.D = D;
    this.e = new Float32Array(N);
    this.s = new Float32Array(N).fill(1);
    this.vs = new Float32Array(N);
    this.h = new Float32Array(N);
    this.gain = new Float32Array(N);
    this.ph = new Float32Array(N);
    this.mag = new Float32Array(N);
    this.spd = new Float32Array(N);
    this.dl = new Float32Array(N);
    this.amp = new Float32Array(N);
    this.sb = new Uint8Array(N);
    this.sd = new Uint8Array(N);
    this.fk = new Uint8Array(N);
    this.rb = new Float32Array(N * 3);
    this.rq = new Uint8Array(N);
    this.ord = new Int32Array(N);
    this.gl?.room(N);
    for (let i = -I; i <= I; i++)
      for (let j = -I; j <= I; j++) {
        const k = (i + I) * D + (j + I);
        this.gain[k] = 0.72 + 0.56 * hash3(i, j, 3);
        this.ph[k] = TAU * hash3(i, j, 11);
        // most stars are faint, a few are bright
        const m = hash3(i, j, 29);
        this.mag[k] = m * m * m * m;
        this.spd[k] = 1.1 + 2.6 * hash3(i, j, 31);
        this.dl[k] = hash3(i, j, 47);
        this.sb[k] = 2 + Math.floor(12.999 * hash3(i, j, 53));
        this.sd[k] = Math.floor(26 * hash3(i, j, 59));
        this.amp[k] = smooth(0.2, 0.75, this.mag[k]);
        this.fk[k] = Math.min(7, Math.floor(5 * hash3(i, j, 61) + 3.2 * this.amp[k]));
      }
  }

  /** Back to quiet: nothing lit, nothing remembered (once it has folded away). */
  private reset() {
    this.e.fill(0);
    this.s.fill(1);
    this.vs.fill(0);
    this.h.fill(0);
    this.hist.fill(0);
    this.cur.fill(0);
    this.part.fill(0);
    this.sl.fill(0);
    this.lvs = 0;
    this.las = 0;
    this.tg = -99;
  }

  private draw() {
    const gl = this.gl;
    const ctx = this.ctx;
    if (!gl && !ctx) {
      // nowhere to draw: it stays still
      this.settled = true;
      this.twinkling = false;
      return;
    }
    this.layout();
    const w = this.w;
    const h = this.hgt;
    const ap = this.appear;
    if (w < 4 || h < 4 || ap <= 0) {
      if (!this.cleared) {
        if (gl) gl.clear();
        else if (ctx) {
          ctx.setTransform(1, 0, 0, 1, 0, 0);
          ctx.clearRect(0, 0, this.canvas.width, this.canvas.height);
        }
        this.cleared = true;
        this.reset();
      }
      // nothing to draw: it waits for a size, or to be shown again
      this.settled = w < 4 || h < 4 || !this.shown;
      this.twinkling = false;
      return;
    }
    if (gl) gl.begin();
    else if (ctx) {
      ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
    }
    this.cleared = false;

    const p = O.pitch;
    const I = this.I;
    const D = this.D;
    const t = this.t;
    const dt = this.dt;
    const ws = this.ws;
    const hist = this.hist;
    const hi = this.hi;
    const slow = this.slow;
    const cx = w / 2;
    const cy = h / 2;
    // the circle: its radius follows `size`, and it swells a little with the voice
    const R = (Math.min(w, h) / 2) * this.size * (1 + O.swell * this.las * ws[VOICE]);
    const iR = 1 / R;
    const vW = ws[VOICE];
    const kW = ws[THINK];
    const still = ws[OFF];
    const vOn = vW > 0.002;
    const kOn = kW > 0.002;
    const tg = t - this.tg;
    const gOn = tg < FLARE_S;
    // a dot takes the light quickly and lets go of it slowly, every star at its own pace, the bright ones last: a cloud
    // that leaves dissolves into stars instead of dimming as one
    const aRise = 1 - Math.exp(-dt / 0.06);
    const fall = this.fall;
    for (let f = 0; f < 8; f++) fall[f] = 1 - Math.exp(-dt / (0.13 + 0.035 * f));
    const kS = 400;
    const sub = Math.max(1, Math.ceil(dt * 240));
    const h2 = dt / sub;
    const damp = 2 * 0.5 * Math.sqrt(kS);
    const rmax = p * O.rmax;
    const rk = rmax * 0.78;
    const rg = rmax - rk;
    const stars = slow ? 0.4 : 1;
    // the smallest dot that still shows at the size the page is seen
    const r0 = Math.max(O.r0, 0.5 / this.kz);
    // opening: a front runs from the middle to the edge, and behind it the stars are out
    const opening = ap < 1;
    const front = ap * (1 + O.open);
    const ringA = O.ring * (1 - 0.6 * ap);
    // while it hears a voice or works, the quiet dots calm down so the light has the circle to itself
    const hush = 1 - O.hush * clamp(clamp(this.las * 1.5, 0, 1) * vW + 0.5 * kW, 0, 1);
    const dim = 1 - OFF_DIM * still;
    const rb = this.rb;
    const rq = this.rq;
    const bn = this.bn;
    const qmax = BATCHES - 1;
    const styles = this.styles;
    bn.fill(0);
    let nr = 0;
    const vz = this.vz;
    const wz = vz * 0.7 + this.dz * 0.03;
    const tw = this.tw;
    const las = this.las;
    const lvs = this.lvs;
    const litA = this.litA;
    const inkA = this.inkA;
    const taken = this.taken;
    const rgb = this.rgb;
    // the clouds drift outward: two layers of the same clouds, one coming in small while the other goes out large, so the
    // drift never ends and never jumps
    const fA = this.zc - Math.floor(this.zc);
    const fB = fA + 0.5 - Math.floor(fA + 0.5);
    let sA = O.csize * Math.pow(2, 0.5 - fA);
    const sB = O.csize * Math.pow(2, 0.5 - fB);
    let qA = 0.5 - 0.5 * Math.cos(TAU * fA);
    let qB = 1 - qA;
    let qN = 1 / Math.sqrt(qA * qA + qB * qB);
    if (slow) {
      qA = 1;
      qB = 0;
      qN = 1;
      sA = O.csize;
    }
    const kx = ((t - this.tk) / O.runT) * O.flow;
    const curl = slow ? 0 : O.curl;
    let cs0 = 0;
    let cs1 = 0;
    let csn = 0;
    let ks0 = 0;
    let ks1 = 0;
    let ksn = 0;
    let moving = 0;
    // the noise lies over the dots at a slant, each layer at its own, so no cloud ever ends along a row of dots
    const rAc = Math.cos(0.52);
    const rAs = Math.sin(0.52);
    const rBc = Math.cos(-0.93);
    const rBs = Math.sin(-0.93);
    const rWc = Math.cos(1.13);
    const rWs = Math.sin(1.13);
    const rKc = Math.cos(0.41);
    const rKs = Math.sin(0.41);
    const sr2 = -0.5 / (O.sreach * O.sreach);
    const winkA = O.wink * ws[REST];
    const tz = this.dz * O.drift;
    const e0 = O.edge0;
    const e1 = O.edge1;
    for (let i = -I; i <= I; i++) {
      const dx = i * p;
      const rx = dx * iR;
      const ax = Math.abs(rx);
      if (ax >= 1) continue;
      const x = cx + dx;
      const axn = ax * ax;
      for (let j = -I; j <= I; j++) {
        const dyv = j * p;
        const ry = dyv * iR;
        const ay = Math.abs(ry);
        if (ay >= 1) continue;
        const rho = Math.sqrt(axn + ay * ay);
        const k = (i + I) * D + (j + I);
        if (rho >= e1) {
          // outside the circle (it got smaller): the dot forgets its light
          this.e[k] = 0;
          this.h[k] = 0;
          this.s[k] = 1;
          this.vs[k] = 0;
          continue;
        }
        // toward the edge: 1 in the middle, 0 where the circle ends
        const te = smoother(e0, e1, rho);
        const m = te < 1 ? 1 - te : 0;
        let g = 1;
        let crest = 0;
        if (opening) {
          // the stars come out from the middle, each at its own moment, so the opening has no front and no ring
          g = slow ? ap : smooth(0, 1, (front - 0.6 * rho - 0.4 * this.dl[k]) / O.open);
          if (g <= 0.001) continue;
          crest = slow ? 0 : 4 * g * (1 - g);
        }
        const y0 = cy + dyv;
        const mg = this.mag[k];
        const gk = 0.7 + 0.3 * this.gain[k];
        // the star's own twinkle, 0…1: two paces that never line up. tq is its brightness, gt how far into a glint
        let tk = 0.5;
        let tq = 0.25;
        let gt = 0.3;
        if (!slow) {
          const pa = tw * this.spd[k] + this.ph[k];
          tk = 0.5 + 0.3 * Math.sin(pa) + 0.2 * Math.sin(pa * 1.618 + 1.3 * this.ph[k]);
          tq = tk * tk;
          const gq = (tk - 0.6) / 0.36;
          gt = gq <= 0 ? 0 : gq >= 1 ? 1 : gq * gq * (3 - 2 * gq);
        }
        let E = 0;
        let H = 0;
        let sp = 0;
        let wx = 0;
        let qx = 0;
        let qy = 0;
        if (vOn || kOn) {
          // a slow noise pulls the clouds out of shape, so they are wisps and not blobs
          const ux = (rx * rWc - ry * rWs) * O.wfreq;
          const uy = (rx * rWs + ry * rWc) * O.wfreq;
          wx = gnoise(ux + 3.1, uy - 2.7, wz + 11);
          qx = rx + curl * wx;
          qy = ry + curl * gnoise(ux - 5.4, uy + 1.9, wz + 23);
        }
        if (vOn) {
          // the voice reaches this dot a moment after the middle, along a path the same noise bends
          const ago = slow ? 0 : clamp(rho + O.warp * 1.5 * wx, 0, 1.25) * O.delay;
          const hf = ago * HZ;
          const hk = Math.floor(hf);
          const hr = hf - hk;
          const h0 = ((hi - hk + ROWS) % ROWS) * CH;
          const h1 = ((hi - hk - 1 + ROWS) % ROWS) * CH;
          // what rises spreads out from the middle; what falls quiets the whole sky at once, so a pause leaves no ring
          let La = hist[h0 + PHRASE];
          let Lb = hist[h0 + SYLLABLE];
          La += (hist[h1 + PHRASE] - La) * hr;
          Lb += (hist[h1 + SYLLABLE] - Lb) * hr;
          if (La > las) La = las;
          if (Lb > lvs) Lb = lvs;
          // how far out it reaches: further with a louder voice
          const loud = clamp(La * 1.6, 0, 1);
          const rr = rho / (O.reach0 + O.reach1 * loud);
          // the low, middle and high sounds each light their own soft clouds
          let w0 = hist[h0 + TONE];
          let w1 = hist[h0 + TONE + 1];
          let w2 = hist[h0 + TONE + 2];
          w0 += (hist[h1 + TONE] - w0) * hr;
          w1 += (hist[h1 + TONE + 1] - w1) * hr;
          w2 += (hist[h1 + TONE + 2] - w2) * hr;
          let ax2 = (qx * rAc - qy * rAs) * sA;
          let ay2 = (qx * rAs + qy * rAc) * sA;
          let cn = qA * (w0 * gnoise(ax2 + 1.1, ay2 + 7.7, vz) + w1 * gnoise(ax2 - 6.2, ay2 + 2.9, vz + 3.7) + w2 * gnoise(ax2 + 9.4, ay2 - 4.6, vz + 7.1));
          // a finer noise frays their edges into wisps
          let dn = qA * gnoise(ax2 * 2.1 + 31.7, ay2 * 2.1 - 12.3, vz * 1.6 + 5.5);
          if (qB > 0.004) {
            ax2 = (qx * rBc - qy * rBs) * sB;
            ay2 = (qx * rBs + qy * rBc) * sB;
            cn += qB * (w0 * gnoise(ax2 + 18.4, ay2 + 7.7, vz) + w1 * gnoise(ax2 + 11.1, ay2 + 2.9, vz + 3.7) + w2 * gnoise(ax2 + 26.7, ay2 - 4.6, vz + 7.1));
            dn += qB * gnoise(ax2 * 2.1 - 17.9, ay2 * 2.1 + 40.2, vz * 1.6 + 5.5);
          }
          cn = (cn / Math.sqrt(w0 * w0 + w1 * w1 + w2 * w2 + 1e-6) + O.wisp * dn) * qN;
          // measured against how the clouds spread over the circle a moment ago, so they always cover about as much
          cs0 += cn;
          cs1 += cn * cn;
          csn++;
          // the middle always takes the voice, and the clouds reach out from it; when a phrase begins (the syllables run
          // ahead of the calmer loudness) they bloom a little further
          const core = Math.exp(-O.hk * rho * rho);
          const cl = smooth(
            O.cloud0,
            O.cloud1,
            ((cn - this.cm) / (this.cd + 0.01)) * (1 - O.calm * core) + O.heart * core - O.rim * (1 - O.far * loud) * rho * rho + (Lb > La ? O.bloom * (Lb - La) : 0),
          );
          // the middle follows the syllables, the clouds around it the calmer phrases
          const wa = 0.62 - O.beat * core;
          const lv = clamp((wa * La + (1 - wa) * Lb) * O.vgain, 0, 1);
          // all stars take the voice alike, so the clouds keep their soft shape; the bright ones a little more
          const sv = (0.85 + O.starV * mg) * gk;
          E += vW * lv * Math.exp(-0.5 * rr * rr) * cl * sv * (0.9 + 0.1 * tk);
          if (!slow) {
            // every bright star listens to one note and glints when it begins, each a moment later than the last and
            // most of all inside the clouds: the stars sparkle in time with the words
            const note = hist[((hi - this.sd[k] + ROWS) % ROWS) * CH + ATTACK + this.sb[k]];
            sp = vW * O.spark * clamp(note * O.sgain, 0, 1) * (O.sgate + (1 - O.sgate) * gt) * this.amp[k] * (O.sbase + (1 - O.sbase) * cl) * Math.exp(sr2 * rho * rho);
            E += sp;
            H += sp;
          }
        }
        if (kOn) {
          // soft clouds of light drift through the stars from left to right; the stars in them glint
          const ux = qx * O.ksize - kx;
          const uy = qy * O.ksize + 4.1;
          const kn = slow
            ? 0
            : gnoise(ux * rKc - uy * rKs, ux * rKs + uy * rKc, t * 0.1) + O.wisp * gnoise((ux * rKs + uy * rKc) * 2.1 + 9.2, (uy * rKs - ux * rKc) * 2.1 - 3.3, t * 0.16 + 7);
          ks0 += kn;
          ks1 += kn * kn;
          ksn++;
          const kc = slow ? 0.45 : smooth(O.kcloud0, O.kcloud1, (kn - this.km) / (this.kd + 0.01));
          const kv = (0.85 + O.starV * mg) * gk;
          sp = slow ? 0 : 0.5 * kc * gt * this.amp[k];
          const kr = kW * O.kgain * Math.exp(-0.5 * rho * rho);
          E += kr * ((0.05 + 0.95 * kc) * kv * (0.9 + 0.1 * tk) + sp);
          H += kr * sp;
        }
        if (gOn) {
          // found: every star flares at its own moment, the bright ones most, and then the sky settles
          const u = tg - (slow ? 0 : this.dl[k] * O.burst);
          const fl = slow ? smooth(0, 0.2, tg) * (1 - smooth(0.5, 1.3, tg)) : smooth(0, 0.09, u) * Math.exp(-Math.max(0, u - 0.09) / O.flare);
          sp = fl * (0.22 + 0.9 * clamp(mg * 2.2, 0, 1)) * gk * this.flash;
          E += sp;
          H += sp;
        }
        if (crest) E += ringA * crest;
        E *= 1 - still;
        H *= 1 - still;
        let e = this.e[k];
        let hh = this.h[k];
        const aFall = fall[this.fk[k]];
        e += (E - e) * (E > e ? aRise : aFall);
        hh += (H - hh) * (H > hh ? aRise : aFall);
        this.e[k] = e;
        this.h[k] = hh;
        // the size lands on a spring
        let s = this.s[k];
        let vs = this.vs[k];
        const target = 1 + O.grow * e;
        for (let q = 0; q < sub; q++) {
          vs += (-kS * (s - target) - damp * vs) * h2;
          s += vs * h2;
        }
        this.s[k] = s;
        this.vs[k] = vs;
        const change = Math.abs(E - e) + Math.abs(target - s) + Math.abs(vs) * 0.01;
        if (change > moving) moving = change;
        const n = slow ? 0.5 : clamp(0.5 + 0.7 * gnoise(x * O.noise + 3.1, y0 * O.noise, tz), 0, 1);
        const rest = 0.12 + 0.88 * n * n * hush;
        let quietR = 0.76 + 0.44 * rest;
        let quietA = inkA * (0.36 + 0.64 * rest) * dim;
        // each star has its own brightness and twinkles at its own pace, the bright ones more; at rest a bright one
        // glints now and then: for a moment it is larger and stronger
        const wk = winkA * gt * gt * this.amp[k];
        quietA *= (1 + stars * (mg * 4.2 - 0.3) * (0.5 + 0.72 * tq)) * (1 + wk);
        quietR *= (1 + stars * mg * (0.5 + 0.14 * tq)) * (1 + 0.45 * wk);
        const ee = e > 1 ? 1 : e;
        // smaller and paler toward the edge, until the dots are gone
        const mr = 1 - (1 - O.small) * Math.pow(te, 0.8);
        const ma = Math.pow(m, 0.7);
        // a dot never stops short at its largest or at solid: it comes up to them softly
        let r = r0 * quietR * (s > 0.4 ? s : 0.4);
        if (r > rk) r = rmax - rg * Math.exp((rk - r) / rg);
        r *= mr;
        // a dot is its quiet ink and, over it, the light it has taken
        const aq = quietA * (1 - ee);
        let al = e * litA;
        if (al > 0.75) al = 1 - 0.25 * Math.exp((0.75 - al) * 4);
        let a = ma * (aq + al);
        if (opening) {
          a *= g;
          r *= 0.35 + 0.65 * g;
        }
        if (a < 0.004 || r < 0.05) continue;
        if (e < 0.004) {
          if (taken) taken.push(x, y0, r, a > 1 ? 1 : a, rgb[1]);
          if (gl) {
            gl.dot(x, y0, r, 0, a > 1 ? 1 : a);
            continue;
          }
          // quiet dots: finer steps where they are faint, so a slow twinkle never steps
          const qq = Math.round(Math.sqrt(a > 1 ? 1 : a) * qmax);
          if (qq < 1) continue;
          const m3 = nr * 3;
          rb[m3] = x;
          rb[m3 + 1] = y0;
          rb[m3 + 2] = r;
          rq[nr] = qq;
          bn[qq]++;
          nr++;
          continue;
        }
        // a bright star stays the brightest light in a lit cloud: it turns hot sooner than the faint ones, and most of
        // all in a glint
        const ce = e + O.starHot * stars * mg * (0.6 + 0.6 * tq) * smooth(0.03, 0.25, e) + O.glint * hh;
        const row = Math.round((al / (aq * O.take + al)) * (TAKE_STEPS - 1));
        const color = row * HEAT_STEPS + Math.round(smooth(0.05, O.heat, ce) * (HEAT_STEPS - 1));
        if (taken) taken.push(x, y0, r, a > 1 ? 1 : a, rgb[color * 3 + 1]);
        if (gl) {
          gl.dot(x, y0, r, color, a > 1 ? 1 : a);
          continue;
        }
        if (!ctx) continue;
        ctx.globalAlpha = a > 1 ? 1 : a;
        ctx.fillStyle = styles[color];
        ctx.beginPath();
        ctx.arc(x, y0, r, 0, TAU);
        ctx.fill();
      }
    }
    // how the clouds spread over the circle this frame, for the next one (paused, as they stopped)
    const ck = this.paused ? 0 : 1 - Math.exp(-dt / 0.25);
    if (csn > 8) {
      const mean = cs0 / csn;
      this.cm += (mean - this.cm) * ck;
      this.cd += (Math.sqrt(Math.max(0, cs1 / csn - mean * mean)) - this.cd) * ck;
    }
    if (ksn > 8) {
      const mean = ks0 / ksn;
      this.km += (mean - this.km) * ck;
      this.kd += (Math.sqrt(Math.max(0, ks1 / ksn - mean * mean)) - this.kd) * ck;
    }
    // the quiet dots, a batch per strength (WebGL draws every dot of the frame at once)
    if (gl) gl.end(this.dpr);
    else if (ctx) this.batches(ctx, nr);
    // At rest: it has opened and has its size, nothing is heard, nothing is on its way, and no dot is moving any more but
    // for the twinkle. Still: at rest with nothing twinkling (any more), or paused once it has opened, has its size and
    // no dot is moving any more.
    const opened = this.openQ === (this.shown ? 1 : 0) && this.sizeQ >= 1;
    const rest = opened && this.mode !== "voice" && Math.abs(ws[WEIGHT[this.mode]] - 1) < 1e-3 && !gOn && moving < 1e-3;
    const twinkles = !slow && still < 0.999 && this.pace > 0;
    this.restFor = rest ? this.restFor + dt : 0;
    this.twinkling = rest && twinkles && !this.paused;
    this.settled = opened && ((this.paused && moving < 1e-3) || (rest && !twinkles));
  }

  /** The quiet dots on a 2D canvas: one path for each step of strength. */
  private batches(ctx: CanvasRenderingContext2D, nr: number) {
    const rb = this.rb;
    const rq = this.rq;
    const bn = this.bn;
    const qmax = BATCHES - 1;
    const off = this.boff;
    const pos = this.bpos;
    const ord = this.ord;
    let acc = 0;
    for (let q = 0; q < BATCHES; q++) {
      off[q] = acc;
      pos[q] = acc;
      acc += bn[q];
    }
    for (let z = 0; z < nr; z++) ord[pos[rq[z]]++] = z;
    ctx.fillStyle = this.styles[0];
    for (let q = 1; q < BATCHES; q++) {
      if (!bn[q]) continue;
      const qa = q / qmax;
      ctx.globalAlpha = qa * qa;
      ctx.beginPath();
      for (let z = off[q], end = off[q] + bn[q]; z < end; z++) {
        const m4 = ord[z] * 3;
        const bx = rb[m4];
        const by = rb[m4 + 1];
        const br = rb[m4 + 2];
        ctx.moveTo(bx + br, by);
        ctx.arc(bx, by, br, 0, TAU);
      }
      ctx.fill();
    }
    ctx.globalAlpha = 1;
  }
}

/** A CSS color as sRGB (any color CSS knows: a canvas reads it back as "#rrggbb" or "rgba(…)"); null if it isn't one. */
let probe: CanvasRenderingContext2D | null | undefined;
function cssColor(v: string): Rgb | null {
  probe ??= document.createElement("canvas").getContext("2d");
  if (!probe) return null;
  probe.fillStyle = "#000";
  probe.fillStyle = v;
  return parseColor(String(probe.fillStyle));
}
