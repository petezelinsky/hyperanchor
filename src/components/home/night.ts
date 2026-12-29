/*
 * How the night comes over the iPhone when one speaks (ios/Hyperanchor/Features/Voice/Night.swift), on a canvas of the
 * phone's own size in points. It comes out of the button: at the touch the dots of its sign begin to swell, and the next
 * ones after them, until they run together into the dark; a wave of light rises behind it, and what it leaves in the sky
 * draws together there and becomes the sky that listens. Its numbers are the app's.
 */
import { clamp, smooth, smoother } from "../sky/noise";

type Point = { x: number; y: number };
export type Room = { width: number; height: number; from: Point; sky: Point; radius: number };

/** How far apart the sign's dots are, and the sky's; as large as the sky's dots get. */
const FINE = 4.6;
const PITCH = 8;
const LARGE = 2.3;
/** How much of the way before it is grain, and how wide the wave of light is; both grow over the first points. */
const SOFT = 150;
const WIDE = 264;
const OPENS = 80;
const RUN = 26;
/** How quick everything is: the dark, the light behind it, that light drawing together, and coming to rest. */
const DARK = 6.2;
const LIGHT = 6.3;
const DRAWS = 6;
const SETTLES = 3.2;
/** What the sky was given goes out, from this moment on; the night draws nothing after `OVER` (seconds). */
const FADES = 1.7;
const GIVEN = 0.8;
const OVER = 3.4;
/** Here it comes more slowly than under a finger that waits for it, and by the time the sky listens it goes at the app's own pace. */
const PACE = 0.28;

/** Every movement here: from rest, and to rest. Quick off, and long in coming to a stop. */
const comes = (x: number) => (x <= 0 ? 0 : 1 - (1 + x) * Math.exp(-x));

/** Lets the night fall on `canvas`; `dark` is told when nothing of the page is left to be seen. Answers how to stop it. */
export function nightfall(canvas: HTMLCanvasElement, { width, height, from, sky, radius }: Room, ground: string, dark: () => void) {
  const ctx = canvas.getContext("2d");
  if (!ctx) return dark(), () => {};
  const scale = Math.min(3, ((canvas.getBoundingClientRect().width || width) / width) * (window.devicePixelRatio || 1));
  canvas.width = Math.round(width * scale);
  canvas.height = Math.round(height * scale);

  const corner = Math.hypot(Math.max(from.x, width - from.x), Math.max(from.y, height - from.y));
  const middle = Math.hypot(from.x - sky.x, from.y - sky.y);
  const sets = -4.4 * FINE;
  const rises = -6 * FINE;
  // The sheet of dots round the button, the nearest first.
  const sheet: [x: number, y: number, far: number][] = [];
  const reach = (a: number, b: number) => Math.ceil(Math.max(a, b - a) / FINE);
  const nx = reach(from.x, width);
  const ny = reach(from.y, height);
  for (let i = -nx; i <= nx; i++)
    for (let j = -ny; j <= ny; j++) {
      const x = from.x + i * FINE;
      const y = from.y + j * FINE;
      if (x > -FINE && x < width + FINE && y > -FINE && y < height + FINE) sheet.push([x, y, Math.hypot(i, j) * FINE]);
    }
  sheet.sort((a, b) => a[2] - b[2]);
  const stars: [x: number, y: number, luck: number][] = [];
  for (let x = (sky.x % PITCH) - PITCH; x < width + PITCH; x += PITCH) for (let y = (sky.y % PITCH) - PITCH; y < height + PITCH; y += PITCH) stars.push([x, y, Math.random()]);

  let raf = 0;
  let last = 0;
  let time = 0;
  let near = 0;
  let over = false;
  const frame = (now: number) => {
    time += last ? (Math.min(100, now - last) / 1000) * (PACE + (1 - PACE) * smooth(0.45, 1.3, time)) : 0;
    last = now;
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    ctx.clearRect(0, 0, width, height);
    // The dark: whole up to its front, grain before it.
    const front = sets + (1.12 * corner + 320 - sets) * comes(DARK * time);
    const soft = 8 * FINE + (SOFT - 8 * FINE) * comes((front - sets) / OPENS);
    if (!over) {
      ctx.fillStyle = ground;
      const whole = front - 0.05 * soft;
      ctx.beginPath();
      if (whole > 0) ctx.arc(from.x, from.y, whole + 1, 0, 7);
      while (near < sheet.length && sheet[near][2] < whole - 2) near++;
      for (let i = near; i < sheet.length; i++) {
        const [x, y, far] = sheet[i];
        const k = (front + 0.95 * soft - far) / soft;
        if (k <= 0) break;
        const r = 3.4 * smooth(0, 1, k);
        if (r < 0.2) continue;
        ctx.moveTo(x + r, y);
        ctx.arc(x, y, r, 0, 7);
      }
      ctx.fill();
      if (whole >= corner) {
        over = true;
        dark();
      }
    }
    // The light behind it.
    const lit = rises + (middle + 1.4 * radius - rises) * comes(LIGHT * time);
    const wide = 7 + WIDE * comes((lit - rises) / OPENS);
    const crest = 1 - smoother(0.3, 0.86, time);
    const run = RUN * crest;
    const held = (1 - comes(FADES * Math.max(0, time - GIVEN))) * (1 - smoother(2, OVER, time));
    const ahead = middle - lit;
    const beam = radius + 0.57 * (ahead + Math.hypot(ahead, 0.35 * radius));
    const close = radius * (0.27 + 0.7 * (1 - comes(SETTLES * time))) + (middle + 0.4 * radius) * (1 - comes(DRAWS * time));
    ctx.fillStyle = "#fff";
    for (const [px, py, luck] of stars) {
      const dx = px - from.x;
      const dy = py - from.y;
      const r = Math.max(0.001, Math.hypot(dx, dy));
      const past = lit - r;
      if (past <= 0) continue;
      const there = smooth(0, 0.16 * wide, past);
      const left = 1 - Math.min(1, past / (0.95 * wide));
      const short = run * smooth(16, 150, r) * left * left * left;
      const far = Math.hypot(sky.x - px, sky.y - py);
      const on = crest * (1 - smooth(0.14 * wide, wide, past)) * (1 - smooth(0.8 * beam, 1.2 * beam, far + (luck - 0.5) * 60));
      const stays = Math.pow(held, 1.5 - luck) * (1 - smooth(0.8 * radius, 1.2 * radius, far)) * (1 - on);
      const all = there * (1 - smooth(0.8 * close - 8, 1.2 * close + 8, far + (luck - 0.5) * 0.3 * close));
      const heart = Math.exp((-5 * far * far) / (radius * radius));
      const light = all * (on * (0.5 + 0.45 * luck) + stays * (1 - 0.4 * (1 - luck) * (1 - 0.8 * heart)));
      const size = LARGE * all * (on + stays * (0.46 + (0.3 + 0.2 * heart) * held)) * (0.74 + 0.34 * luck);
      if (light < 0.02 || size < 0.15) continue;
      ctx.globalAlpha = clamp(light, 0, 1);
      ctx.beginPath();
      ctx.arc(px - (dx / r) * short, py - (dy / r) * short, size, 0, 7);
      ctx.fill();
    }
    ctx.globalAlpha = 1;
    if (time < OVER) raf = requestAnimationFrame(frame);
    else ctx.clearRect(0, 0, width, height);
  };
  raf = requestAnimationFrame(frame);
  return () => cancelAnimationFrame(raf);
}
