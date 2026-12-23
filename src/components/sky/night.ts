/*
 * The night sky over the whole screen, as a long exposure shows it. While it turns, each of its stars draws an arc around
 * the pole; as it slows down the arcs shorten into points; and when it all but stands still the faint stars come out,
 * thousands of them, close together along the Milky Way. Some of the bright stars can be one's own: they are lit one by
 * one. And once, a star falls.
 *
 * Nothing is painted on it but stars. How many there are of each brightness is as in the real sky (for every bright one,
 * a great many faint ones), and the Milky Way is only where more of them are. It is black and white, and always the same
 * for the same `seed`.
 *
 * It is made to run on a slow computer. It is two pictures: the bright stars on the dark, which is drawn anew while the
 * sky turns, with as many arcs as the computer has time for; and over it the faint stars, which are drawn once, some rows
 * a frame, before they are needed (`make`). When the sky stands still, so do they: pixel for pixel on the screen's own.
 */
import { TAU, clamp, gnoise, rng, smooth } from "./noise";

export type NightOptions = {
  width: number;
  height: number;
  /** The color of the dark. */
  dark: string;
  /** What stands in the middle of the screen: one's own stars keep clear of it. */
  clear: { w: number; h: number };
  /** How many stars are one's own. */
  own: number;
  seed: number;
};

/** What there is to see in a frame. */
export type NightFrame = {
  /** How far the sky still is from where it comes to rest, and how far it was when the shutter opened (radians). */
  turn: number;
  opened: number;
  /** How much is seen of the dark with its bright stars, and of the faint ones (0…1). */
  stars: number;
  faint: number;
  /** For how long each of one's own stars has been lit, in ms (below zero: not yet). */
  lit: (i: number) => number;
  /** For how long a star has been falling, in ms (below zero: not yet). */
  fall: number;
  /** Seconds. */
  t: number;
};

/** A star that turns: how far it is from the pole, in which direction once the sky is at rest, and its light (1: white). */
type Star = { r: number; a: number; f: number };
type Own = Star & { size: number; beat: number; phase: number };

/** The picture of the faint stars is this much larger than the screen on every side: it still turns a little as it comes up. */
const MARGIN = 60;
/** The most pixels a picture has that is drawn anew in every frame, and one that is drawn once. */
const PIXELS = 5.4e6;
const STILL = 1e7;
/** How high the pole stands: above the middle, as it does in a photograph. */
const POLE = 0.37;
/** A star that turns to so many square pixels of the screen, and no more of them than this. */
const ROOM = 2300;
const MOST = 1100;
/** How many strokes a frame has at most, and at least, however slow the computer is; and the ms between two frames that are too many. */
const STROKES = 2800;
const FEWEST = 420;
const SLOW = 23;
/** What a star without an arc costs, in strokes: so little that there is time for all of them once the sky stands still. */
const POINT = 0.35;
/** Once it does, one's own stars twinkle, in so many pictures a second. */
const TWINKLES = 12;
/** An arc fades towards its end in steps, each longer than the one before: how far along it they end, and how much light they have. A faint star's arc has fewer. */
const FADE = [[0.1, 0.92], [0.24, 0.7], [0.44, 0.44], [0.7, 0.21], [1, 0.07]];
const FAINT = [[0.2, 0.85], [0.55, 0.42], [1, 0.12]];
const SHORT = [[0.55, 0.55], [1, 0.16]];
/** Half the size of the picture of a bright star, in px; and the light from which on any star is as bright as that. */
const GLOW = 18;
const BRIGHT = 1.2;
/** A falling star: for how long it is seen (ms), how far it falls (1: the screen's diagonal), how steeply (radians), and how long the light behind it is, in px. */
const FALL = { time: 620, far: 0.36, slope: 0.46, tail: 210 };
/** How thick the stars lie: for the Milky Way it is worked out for squares this large, in px. */
const SQUARE = 8;
/** The light of the dust where it is thickest: an even part, and a part that is only in some of the pixels (the finer they are, the more in each). */
const DUST = 0.07;
const GRAIN = 0.52;

export class NightSky {
  /** The bright stars on the dark, and the faint ones (once they are all drawn). */
  private readonly near = document.createElement("canvas");
  private readonly pen = this.near.getContext("2d", { alpha: false });
  private far: HTMLCanvasElement | null = null;
  private readonly falling = document.createElement("i");
  private o: NightOptions;
  /** How many pixels the bright stars' picture has to a px of the screen, and whether they are fewer than there could be. */
  private px = 1;
  private rough = false;
  /** The pole on the screen: the sky turns around it. */
  private pole = { x: 0, y: 0 };
  /** The Milky Way: its direction, its scale, and which of all the ways it could look is this one. */
  private way = { c: 1, s: 0, k: 1, z: 0 };
  /** The stars that turn: one's own first, then the others, the brightest before the fainter. */
  private turning: Star[] = [];
  private owned: Own[] = [];
  private glow: HTMLCanvasElement | null = null;
  private work: Generator<void> | null = null;
  /** When the faint stars were all drawn, and when the bright ones were last (seconds). */
  private made = 0;
  private drawn = 0;
  /** The bright stars are drawn as they stand; and there is time for them to twinkle. */
  private stood = false;
  private twinkling = false;
  /** How many strokes this computer has time for in a frame; when the last one was (seconds, and ms by the computer's own clock), and how soon one can follow another (ms). */
  private strokes = STROKES;
  private last = { t: 0, at: performance.now() };
  private pace = 34;

  constructor(box: HTMLElement, options: NightOptions) {
    this.o = options;
    box.append(this.near, this.falling);
    this.near.style.cssText = "display:none;position:absolute;left:0;top:0";
    this.falling.style.cssText = `position:absolute;left:${-FALL.tail}px;top:-1px;width:${FALL.tail}px;height:2px;opacity:0;transform-origin:100% 50%;clip-path:polygon(0 50%,100% 0,100% 100%);background:linear-gradient(90deg,transparent,#ffffff59 55%,#fff)`;
    this.begin();
  }

  destroy() {
    for (const el of [this.near, this.far, this.falling]) el?.remove();
  }

  /** The screen has another size: the same sky, drawn for it (its faint stars come up again once they are). */
  resize(width: number, height: number) {
    this.o = { ...this.o, width, height };
    this.begin();
  }

  // ── What there is ──

  private begin() {
    const { width, height, seed } = this.o;
    this.size();
    this.pole = { x: width / 2, y: height * POLE };
    // It rises to the right; on a phone, steeply.
    const lies = -Math.atan2(height, width) * 0.94 + (rng(seed)() - 0.5) * 0.16;
    this.way = { c: Math.cos(lies), s: Math.sin(lies), k: 2 / Math.hypot(width, height), z: (seed % 977) * 0.37 };
    this.glow = glowing(this.px);
    this.scatter();
    this.far?.remove();
    this.far = null;
    this.work = this.paint();
    this.stood = false;
  }

  /** Gives the bright stars' picture its size, if it has another (`rough`: with no more pixels than on an ordinary screen). */
  private size() {
    const { width, height } = this.o;
    const px = Math.min(fine(width, height, PIXELS), this.rough ? 1 : Infinity);
    const w = Math.round(width * px);
    const h = Math.round(height * px);
    if (px === this.px && w === this.near.width && h === this.near.height) return;
    this.px = px;
    Object.assign(this.near, { width: w, height: h });
    Object.assign(this.near.style, { width: `${w / px}px`, height: `${h / px}px` });
  }

  /** How thick the stars lie at a place (0…1; from the middle of the screen): along the Milky Way, which has clouds in it, and dark lanes of dust. */
  private crowd(x: number, y: number) {
    const { c, s, k, z } = this.way;
    const u = (x * c + y * s) * k;
    const v = (y * c - x * s) * k + 0.1 * gnoise(u * 1.3, 4.2, z);
    if (Math.abs(v) > 0.9) return 0;
    const core = Math.exp(-(((u + 0.12) / 0.62) ** 2));
    const wide = 0.12 + 0.09 * core;
    const band = Math.exp(-((v / wide) ** 2)) * (0.5 + 0.5 * core) + 0.13 * Math.exp(-((v / 0.42) ** 2));
    if (band < 0.012) return band * 0.6;
    const clouds = 0.78 + 0.75 * gnoise(u * 2.6, v * 4.4, z + 7) + 0.5 * gnoise(u * 6.8, v * 10, z + 13);
    // Dust: a rift along the middle that branches, and threads of it aside.
    const wu = u + 0.09 * gnoise(u * 3.1, v * 6.2, z + 31);
    const wv = v + 0.05 * gnoise(u * 4.3, v * 7.1, z + 37);
    const rift = smooth(-0.12, 0.34, gnoise(wu * 2.1, wv * 9, z + 21) + 0.5 * gnoise(wu * 6.4, wv * 21, z + 29)) * Math.exp(-(((v - 0.01) / (wide * 0.62)) ** 2));
    const threads = (1 - Math.min(1, Math.abs(gnoise(wu * 4.2, wv * 13, z + 43)) * 5.5)) * 0.5;
    return clamp(band * Math.max(0.06, clouds) * (1 - 0.93 * rift) * (1 - threads), 0, 1);
  }

  /** One's own stars, spread around what stands in the middle; and the others, all around the pole as far as the corners. */
  private scatter() {
    const { width, height, clear, own, seed } = this.o;
    const random = rng(seed + 1);
    const mid = height * (0.5 - POLE);
    this.owned = [];
    const at: { x: number; y: number }[] = [];
    for (let i = 0; i < own; i++) {
      // Each where there is most room for it.
      let best = { x: 0, y: 0 };
      let most = -1;
      for (let tries = 0, got = 0; got < 9 && tries < 80; tries++) {
        const x = (random() - 0.5) * (width - 44);
        const y = (random() - 0.5) * (height - 44);
        if (Math.abs(x) < clear.w / 2 + 18 && Math.abs(y) < clear.h / 2 + 18) continue;
        got++;
        const room = at.reduce((d, o) => Math.min(d, Math.hypot(o.x - x, o.y - y)), 1e4) * (1.3 - Math.hypot(x / width, y / height));
        if (room > most) [most, best] = [room, { x, y }];
      }
      if (most < 0) break;
      at.push(best);
      this.owned.push({ r: Math.hypot(best.x, best.y + mid), a: Math.atan2(best.y + mid, best.x), f: 0.8, size: 0.78 + 0.9 * random() ** 3, beat: 0.5 + random(), phase: random() * TAU });
    }

    const far = Math.hypot(width / 2, height * (1 - POLE)) + 20;
    const others: Star[] = [];
    for (let i = Math.min(MOST, Math.round((Math.PI * far * far) / ROOM)); i > 0; i--) {
      const s = { r: far * Math.sqrt(random()), a: random() * TAU, f: Math.min(3, 0.16 * random() ** -0.62) };
      // (none right beside one's own)
      const x = s.r * Math.cos(s.a);
      const y = s.r * Math.sin(s.a) - mid;
      if (!at.some((o, i) => Math.hypot(o.x - x, o.y - y) < GLOW * this.owned[i].size * 1.45)) others.push(s);
    }
    this.turning = [...this.owned, ...others.sort((a, b) => b.f - a.f)];
  }

  /** The faint stars, some rows at a time: those one can tell apart, and the dust of those one can't. */
  private *paint() {
    const { width, height, seed } = this.o;
    const px = fine(width + MARGIN * 2, height + MARGIN * 2, STILL);
    const W = Math.round((width + MARGIN * 2) * px);
    const H = Math.round((height + MARGIN * 2) * px);
    const sheet = blank(W, H);
    const c = sheet.getContext("2d") as CanvasRenderingContext2D | null;
    if (!c) return;
    // How thick they lie, for squares of the sky; from one to the next it changes evenly.
    const side = SQUARE * px;
    const cols = Math.ceil(W / side) + 1;
    const rows = Math.ceil(H / side) + 1;
    const thick = new Float32Array(cols * rows);
    for (let y = 0; y < rows; y++) {
      for (let x = 0; x < cols; x++) thick[y * cols + x] = this.crowd(x * SQUARE - MARGIN - width / 2, y * SQUARE - MARGIN - height / 2);
      if (y % 2) yield;
    }
    // (a star has the same light however small the pixels are: on a fine screen it is a smaller, brighter dot)
    const area = px * px;
    const grain = GRAIN * Math.sqrt(px);
    const row = new Float32Array(cols);
    const some = 8;
    let r = Math.imul(seed + 1, 2654435761) | 1;
    for (let top = 0; top < H; top += some) {
      const image = c.createImageData(W, Math.min(some, H - top));
      const light = image.data.fill(255);
      const stars: number[] = [];
      for (let y = 0; y < image.height; y++) {
        const gy = (top + y) / side;
        const iy = Math.min(rows - 2, gy | 0);
        for (let i = 0; i < cols; i++) row[i] = thick[iy * cols + i] + (thick[(iy + 1) * cols + i] - thick[iy * cols + i]) * (gy - iy);
        let at = y * W * 4 + 3;
        for (let x = 0, i = 0; x < W; i++) {
          const end = Math.min(W, Math.ceil((i + 1) * side));
          const by = (row[i + 1] - row[i]) / side;
          let many = row[i] + (x - i * side) * by;
          for (; x < end; x++, at += 4, many += by) {
            r ^= r << 13;
            r ^= r >>> 17;
            r ^= r << 5;
            // (two numbers in one: its upper and its lower half)
            const u = (r >>> 16) / 65536;
            const v = (r & 65535) / 65536;
            light[at] = 255 * many * (DUST + grain * u * u * u * u) + v;
            const star = (0.003 + 0.022 * many) / area;
            if (v < star) stars.push(at, 0.08 * ((v + 1e-5) / star) ** -0.62);
          }
        }
      }
      for (let i = 0; i < stars.length; i += 2) {
        const at = stars[i];
        const f = Math.min(1.2, stars[i + 1]) * area;
        if (f <= 1) light[at] = Math.max(light[at], 255 * f);
        else for (const to of [at, at + 4, at + W * 4, at + W * 4 + 4]) light[to] = Math.max(light[to], 255 * Math.min(1, f / 2.6));
      }
      c.putImageData(image, 0, top);
      yield;
    }
    const el = (this.far = finished(sheet));
    el.style.cssText = `position:absolute;left:${-MARGIN}px;top:${-MARGIN}px;width:${W / px}px;height:${H / px}px;opacity:0;transform-origin:${this.pole.x + MARGIN}px ${this.pole.y + MARGIN}px`;
    this.near.after(this.far);
    this.made = -1;
  }

  /** Works on the picture of the faint stars for so many ms. */
  make(ms: number) {
    const until = performance.now() + ms;
    while (this.work) {
      if (this.work.next().done) this.work = null;
      else if (performance.now() > until) return;
    }
  }

  // ── A frame ──

  draw(n: NightFrame) {
    const { near, far } = this;
    const late = this.late(n);
    const slow = this.strokes < STROKES * 0.3;
    // (while there is nothing to see on it, it isn't on the page: see `finished`)
    near.style.display = n.stars ? "block" : "none";
    near.style.opacity = n.stars.toFixed(3);
    if (far) {
      // (if they are late, they still come up slowly)
      if (this.made < 0) this.made = n.t;
      far.style.opacity = (n.faint * smooth(0, 0.7, n.t - this.made)).toFixed(3);
      far.style.transform = n.turn ? `rotate(${n.turn.toFixed(5)}rad)` : "none";
    }
    this.fall(n);
    if (!n.stars) return;

    const still = !n.turn && !n.opened;
    const lighting = this.owned.length > 0 && n.lit(this.owned.length - 1) < 700;
    const since = n.t - this.drawn;
    if (this.stood && still && !lighting) {
      // Nothing moves any more: one's own stars twinkle, if there is time for that.
      if (late) this.twinkling = false;
      if (!this.twinkling || since < 1 / TWINKLES) return;
    } else if (slow && since < 0.03) return;
    // A slow computer draws what moves roughly, and thirty times a second: one hardly sees it.
    if (!still) this.rough ||= slow;
    else if (!this.stood) {
      this.rough = slow;
      this.twinkling = !slow && this.owned.length > 0;
    }
    this.expose(n);
    this.stood = still;
    this.drawn = n.t;
  }

  /** Whether this frame comes too late after the last one: it has fewer strokes then, and more again when there is time. */
  private late(n: NightFrame) {
    const at = performance.now();
    const apart = at - this.last.at;
    // (a phone that saves its battery has thirty frames a second, and isn't slow)
    if (n.t - this.last.t > 0.004) this.pace = Math.min(this.pace, (n.t - this.last.t) * 1000);
    this.last = { t: n.t, at };
    const enough = Math.max(SLOW, this.pace * 1.4);
    // (before the first arcs, the page itself may be what takes the time)
    if (apart > enough) this.strokes = Math.max(n.stars ? FEWEST : STROKES / 2, this.strokes * 0.6);
    else if (apart < enough * 0.8) this.strokes = Math.min(STROKES, this.strokes * 1.03);
    return apart > enough;
  }

  /** The falling star: from a corner above, towards what stands in the middle. It lights up as it falls, and burns out. */
  private fall(n: NightFrame) {
    const { style } = this.falling;
    const u = n.fall / FALL.time;
    if (u <= 0 || u >= 1) {
      if (style.opacity !== "0") style.opacity = "0";
      return;
    }
    const { width, height, seed } = this.o;
    const side = seed % 2 ? 1 : -1;
    const slope = FALL.slope + ((seed % 7) - 3) * 0.02;
    const way = FALL.far * Math.hypot(width, height) * u;
    const x = width * (0.5 + side * 0.455) - side * way * Math.cos(slope);
    const y = height * 0.045 + way * Math.sin(slope);
    style.transform = `translate(${x.toFixed(1)}px,${y.toFixed(1)}px) rotate(${side > 0 ? Math.PI - slope : slope}rad) scaleX(${(smooth(0, 0.4, u) * (1 - 0.55 * smooth(0.7, 1, u))).toFixed(3)})`;
    style.opacity = (n.stars * smooth(0, 0.16, u) * (1 - smooth(0.6, 1, u))).toFixed(3);
  }

  /** The stars that turn: each a point, and behind it the arc it came along since the shutter opened, fading. */
  private expose(n: NightFrame) {
    const { pen: c, pole, turning, glow } = this;
    const { width, height, dark } = this.o;
    if (!c) return;
    this.size();
    c.setTransform(this.px, 0, 0, this.px, 0, 0);
    c.globalAlpha = 1;
    c.fillStyle = dark;
    c.fillRect(0, 0, width + 1, height + 1);
    c.fillStyle = c.strokeStyle = "#fff";
    const way = n.opened - n.turn;
    let left = this.strokes;
    for (const s of turning) {
      if (left <= 0) break;
      const head = s.a + n.turn;
      const x = pole.x + s.r * Math.cos(head);
      const y = pole.y + s.r * Math.sin(head);
      const long = Math.abs(way) * s.r;
      if (x < -long || y < -long || x > width + long || y > height + long) continue;
      const half = 0.42 + 0.42 * Math.min(1, s.f);
      const light = Math.min(1, 0.26 + 1.15 * s.f);
      if (long > 1.5) {
        // (its light is spread along the arc)
        const dim = 1.15 * light * (1 + long / 40) ** -0.45;
        const fade = long < 8 ? SHORT : s.f < 0.4 ? FAINT : FADE;
        c.lineWidth = half * 1.7;
        let from = 0;
        for (const [to, k] of fade) {
          c.globalAlpha = Math.min(1, dim * k);
          c.beginPath();
          c.arc(pole.x, pole.y, s.r, head + way * (way > 0 ? from : to), head + way * (way > 0 ? to : from));
          c.stroke();
          from = to;
        }
        left -= fade.length;
        if (s.f < 0.3 && long > 30) continue;
      }
      left -= POINT;
      c.globalAlpha = light;
      c.beginPath();
      c.arc(x, y, half, 0, TAU);
      c.fill();
      if (s.f > BRIGHT && glow) {
        const size = GLOW * (0.58 + 0.16 * s.f);
        c.globalAlpha = 0.8;
        c.drawImage(glow, x - size, y - size, size * 2, size * 2);
      }
    }
    this.shine(n);
  }

  /** One's own stars: each flares as it is lit, and then twinkles. */
  private shine(n: NightFrame) {
    const { pen, pole, glow } = this;
    if (!pen || !glow) return;
    this.owned.forEach((s, i) => {
      const since = n.lit(i);
      if (since <= 0) return;
      const up = smooth(0, 90, since);
      const half = GLOW * s.size * (1 + 0.75 * Math.exp(-since / 170)) * (0.6 + 0.4 * up);
      const dim = (1 + Math.sin(n.t * s.beat * 5 + s.phase)) * (1 + Math.sin(n.t * s.beat * 3.1 + s.phase * 7));
      pen.globalAlpha = up * (1 - 0.1 * dim);
      pen.drawImage(glow, pole.x + s.r * Math.cos(s.a + n.turn) - half, pole.y + s.r * Math.sin(s.a + n.turn) - half, half * 2, half * 2);
    });
  }
}

/** How many of a picture's pixels there are to a px of the screen, so that it has no more of them than `most`: they are the screen's own, or squares of them. Otherwise the faint stars, a pixel each, would show a pattern. */
function fine(width: number, height: number, most: number) {
  const px = window.devicePixelRatio || 1;
  return px / Math.max(1, Math.ceil(Math.sqrt((width * height * px * px) / most) - 0.05));
}

/** Something to draw on out of sight. */
function blank(width: number, height: number) {
  if (typeof OffscreenCanvas !== "undefined") return new OffscreenCanvas(width, height);
  return Object.assign(document.createElement("canvas"), { width, height });
}

/** What was drawn on it, for the page. (Not the canvas itself: without a graphics card, the browser copies one that can still be drawn on in every frame, whether or not it was.) */
function finished(sheet: ReturnType<typeof blank>) {
  if (sheet instanceof HTMLCanvasElement) return sheet;
  const el = Object.assign(document.createElement("canvas"), { width: sheet.width, height: sheet.height });
  el.getContext("bitmaprenderer")?.transferFromImageBitmap(sheet.transferToImageBitmap());
  return el;
}

/** A bright star as one sees it: a point, and a little light around it that falls off quickly. */
function glowing(px: number) {
  const el = document.createElement("canvas");
  const n = (el.width = el.height = Math.ceil(GLOW * 2 * px));
  const c = el.getContext("2d");
  if (!c) return null;
  const image = c.createImageData(n, n);
  for (let i = 0; i < n * n; i++) {
    const d = Math.hypot((i % n) + 0.5 - n / 2, Math.floor(i / n) + 0.5 - n / 2) / px;
    const light = 2.6 * Math.exp(-((d / 1.25) ** 2)) + 0.42 * Math.exp(-d / 1.9) + 0.07 * Math.exp(-d / 5);
    image.data.fill(255, i * 4, i * 4 + 3);
    image.data[i * 4 + 3] = 255 * (1 - Math.exp(-light)) * smooth(GLOW, GLOW * 0.55, d);
  }
  c.putImageData(image, 0, 0);
  return el;
}
