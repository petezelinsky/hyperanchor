"use client";

import { drawWords, wordsIn } from "../dust";
import { reducedMotion } from "../motion";
import { SkyGl } from "../sky/gl";
import { bezier, clamp, smooth } from "../sky/noise";

/*
 * What was said comes into the list, once: when the talk is over, the sky itself becomes the new tasks. Its stars, just
 * as they stood, flow into the list that appears under them and settle on the letters of the titles, and the words come
 * into focus as they land. The stars keep their order on the way (the upper ones go to the first task, the left ones to
 * its first letters), so nothing crosses and nothing scatters: it is one soft movement, and no other row moves. It is
 * drawn on one canvas over the page, which is there only for those two seconds.
 *
 * A task that comes later still (a slow connection) has no sky to come from: it quietly comes into focus in its place.
 */

/**
 * A star on its way: where it stood, its radius and strength there; the title it goes to (-1: none, it goes out where it
 * is) and its place in it, from the title's corner; how far aside its path bends; its radius in the letter; when it
 * leaves and how long it takes (ms).
 */
type Star = { x: number; y: number; r: number; a: number; to: number; tx: number; ty: number; bend: number; end: number; at: number; life: number };

/** The points the letters are read at, this far apart (px); at least so strong is a star that is worth moving. */
const GRAIN = 1;
const SEEN = 0.03;
/** The most stars on their way. */
const MOST = 2800;
/** Each task's stars leave a little after the ones of the task above it (ms), all of them within so long. */
const ROW_APART = 80;
const ROWS_APART = 320;
/** Between the first letter's stars and the last one's, and how ragged that is (ms). */
const ACROSS = 170;
const RAGGED = 90;
/** How long a star is on its way (ms), and up to how much longer. */
const FLIGHT = 1080;
const FLIGHT_MORE = 180;
/** When, on that way, the letters begin to come up under it, and how long a title takes to come up. */
const NEAR = 0.6;
const WORDS_MS = 540;
/** A star goes out in its letter (ms); the ones no letter needs go out where they are. */
const MELT = 300;
const FADE = 560;
/** px over which the words come up, from the first to the last. */
const EDGE = 120;

/** Off softly, then a long soft landing. */
const flow = bezier(0.45, 0, 0.2, 1);
const rnd = Math.random;

type Layer = { canvas: HTMLCanvasElement; gl: SkyGl | null; ctx: CanvasRenderingContext2D | null; ratio: number };
let layer: Layer | null = null;
let raf = 0;

/** The title of the task in this row. */
const titleOf = (row: HTMLElement) => row.querySelector<HTMLElement>("[data-title]");

/** Points on the letters of `title`, from its corner, left to right. `scale`: how much larger it is shown than laid out. */
function letters(title: HTMLElement, box: DOMRect, scale: number): [number, number][] {
  const W = Math.ceil(box.width);
  const H = Math.ceil(box.height);
  if (W < 4 || H < 4) return [];
  const pic = document.createElement("canvas");
  pic.width = W * 2;
  pic.height = H * 2;
  const p = pic.getContext("2d", { willReadFrequently: true });
  if (!p) return [];
  p.scale(2, 2);
  drawWords(p, wordsIn(title, scale), box.left, box.top);
  const data = p.getImageData(0, 0, W * 2, H * 2).data;
  const on: [number, number][] = [];
  for (let y = GRAIN / 2; y < H; y += GRAIN)
    for (let x = GRAIN / 2; x < W; x += GRAIN) if (data[(Math.floor(y * 2) * W * 2 + Math.floor(x * 2)) * 4 + 3] > 110) on.push([x, y]);
  return on;
}

/** How light a CSS color is, 0…1 ("rgb(…)", as computed styles give it). */
function lightness(color: string) {
  const m = /[\d.]+[,\s]+([\d.]+)/.exec(color);
  return m ? Number(m[1]) / 255 : 0;
}

/** Makes the canvas the stars will cross ready (once the talk is over, a moment before it is needed). */
export function readyArrival() {
  if (layer || reducedMotion()) return;
  const canvas = document.createElement("canvas");
  canvas.setAttribute("aria-hidden", "true");
  // Over Speak's screen (90), under dialogs (100).
  Object.assign(canvas.style, { position: "fixed", inset: "0", width: "100vw", height: "100dvh", pointerEvents: "none", zIndex: "95" });
  const W = window.innerWidth;
  const H = window.innerHeight;
  const ratio = Math.min(window.devicePixelRatio || 1, 3, Math.sqrt(9e6 / (W * H)));
  canvas.width = Math.ceil(W * ratio);
  canvas.height = Math.ceil(H * ratio);
  document.body.appendChild(canvas);
  const gl = SkyGl.attach(canvas, () => {});
  layer = { canvas, gl, ctx: gl ? null : canvas.getContext("2d"), ratio };
}

/** Takes the canvas away again: the stars have landed, or it isn't needed after all. */
export function endArrival() {
  cancelAnimationFrame(raf);
  raf = 0;
  layer?.gl?.release();
  layer?.canvas.remove();
  layer = null;
}

/**
 * The sky becomes these rows of the list. `sky`: its stars as they stand (`SkyEngine.dots`); it has to be hidden right
 * after this, which draws them in its place. Answers how long it all takes (ms; 0: there was nothing to show it on).
 * `paper`: what the list stands on, where that isn't the page itself. `first`: the stars are all down before the words come
 * up in their place, and go out as these do, so that no word is ever seen beside its own stars (the main page shows the
 * list large, to people who see it for the first time). `night`: where on the page it is dark; a star is light while it is
 * over that, and in ink everywhere else.
 */
export function skyIntoList(sky: Float32Array, rows: HTMLElement[], paper: HTMLElement = document.body, first = false, night?: (x: number, y: number) => boolean): number {
  if (reducedMotion() || document.hidden || !sky.length) return 0;
  const seen = rows
    .map((row) => ({ row, title: titleOf(row) }))
    .filter((r): r is { row: HTMLElement; title: HTMLElement } => !!r.title)
    .map(({ row, title }) => {
      const box = title.getBoundingClientRect();
      // (the sign-in page shows its list larger on big screens)
      return { row, title, box, scale: Math.round((box.width / (title.offsetWidth || box.width)) * 50) / 50 || 1 };
    })
    .filter(({ box }) => box.bottom > 0 && box.top < window.innerHeight)
    .map((r) => ({ ...r, on: letters(r.title, r.box, r.scale) }))
    .filter((r) => r.on.length);
  if (!seen.length) return 0;
  readyArrival();
  if (!layer || !(layer.gl || layer.ctx)) return endArrival(), 0;
  const [near, wordsMs, melt, more, ragged, flight] = first ? [1, 420, 340, 60, 30, 1500] : [NEAR, WORDS_MS, MELT, FLIGHT_MORE, RAGGED, FLIGHT];

  // The stars in the titles' ink: one of another gray becomes as much fainter as it stands out less from the paper.
  const ink = getComputedStyle(seen[0].title).color;
  const dark = lightness(ink);
  const light = lightness(getComputedStyle(paper).backgroundColor);
  const stars: Star[] = [];
  for (let i = 0; i < sky.length; i += 5) {
    const a = sky[i + 3] * (night ? sky[i + 4] : clamp((sky[i + 4] - light) / (dark - light || 1), 0, 1));
    stars.push({ x: sky[i], y: sky[i + 1], r: sky[i + 2], a, to: -1, tx: 0, ty: 0, bend: 0, end: 0, at: rnd() * 220, life: FADE });
  }

  // The letters get as many as there are to give, every title as dense as the others.
  const letterCount = seen.reduce((n, r) => n + r.on.length, 0);
  const bright = stars.filter((s) => s.a > SEEN).sort((a, b) => b.a - a.a);
  const share = Math.min(1, Math.max(bright.length, 900) / letterCount, MOST / letterCount);
  const wanted = seen.map((r) => r.on.filter(() => rnd() < share).sort((a, b) => a[0] - b[0]));
  const total = wanted.reduce((n, on) => n + on.length, 0);
  const going = bright.slice(0, total);
  // (more letters than stars: some come out of a star beside it on the way)
  for (let i = 0; going.length < total && bright.length; i++) {
    const twin = { ...bright[i % bright.length], a: 0 };
    stars.push(twin);
    going.push(twin);
  }
  going.sort((a, b) => a.y - b.y);
  const wide = Math.max(...seen.map((r) => r.on.reduce((x, p) => Math.max(x, p[0]), 0)));
  const step = Math.min(ROW_APART, ROWS_APART / Math.max(1, seen.length - 1));
  let from = 0;
  let over = 220 + FADE;
  // (the words' own movements: they are set off with the stars, in one frame)
  const words: Animation[] = [];
  wanted.forEach((on, k) => {
    const mine = going.slice(from, (from += on.length)).sort((a, b) => a.x - b.x);
    const { row, title, box, scale } = seen[k];
    mine.forEach((s, i) => {
      const [tx, ty] = on[i];
      const far = Math.hypot(box.left + tx - s.x, box.top + ty - s.y);
      Object.assign(s, { to: k, tx, ty, bend: far * 0.09 + (rnd() - 0.5) * 18, end: 0.72 + rnd() * 0.24, at: 60 + k * step + (tx / wide) * ACROSS + rnd() * ragged, life: flight + rnd() * more });
      over = Math.max(over, s.at + s.life + melt);
    });
    // The words come up under the stars as these come down on them, first to last.
    const end = (on.at(-1)?.[0] ?? 1) / scale;
    const shown = `linear-gradient(90deg, #000 ${end}px, transparent ${end + EDGE}px) 0 0 / ${end + EDGE}px 100% no-repeat`;
    title.style.setProperty("-webkit-mask", shown);
    title.style.setProperty("mask", shown);
    const delay = 60 + k * step + flight * near;
    const reveal = title.animate([{ maskPosition: `${-end - EDGE}px 0` }, { maskPosition: "0 0" }], { duration: wordsMs, delay, easing: "cubic-bezier(.3,.3,.4,1)", fill: "backwards" });
    reveal.onfinish = reveal.oncancel = () => {
      title.style.removeProperty("-webkit-mask");
      title.style.removeProperty("mask");
    };
    words.push(reveal);
    const day = row.querySelector("[data-day]")?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 360, delay: delay + wordsMs * 0.6, easing: "ease-out", fill: "backwards" });
    if (day) words.push(day);
  });

  // (in ink, and light)
  layer.gl?.colors(new Float32Array([dark, dark, dark, 1, 1, 1]));
  layer.gl?.room(stars.length);
  cancelAnimationFrame(raf);
  const titles = seen.map((r) => r.title);
  draw(titles, stars, ink, 0, melt, night);
  let start = 0;
  const frame = (now: number) => {
    // (its clock starts with the first frame that is shown, whatever else the page had to do before it)
    if (!start) {
      start = now;
      for (const a of words) a.startTime = now;
    }
    if (!layer || now - start > over) return endArrival();
    draw(titles, stars, ink, now - start, melt, night);
    raf = requestAnimationFrame(frame);
  };
  raf = requestAnimationFrame(frame);
  return over;
}

/** Without WebGL the stars are drawn a strength and a size at a time. */
const LIGHTS = 10;
const SIZES = [0.8, 1.2, 1.7, 2.4];

/** Every star where it is `t` ms after they set off; landed, it goes out within `melt`. */
function draw(titles: HTMLElement[], stars: Star[], ink: string, t: number, melt: number, night?: (x: number, y: number) => boolean) {
  const { gl, ctx, ratio } = layer!;
  // The page may be scrolled meanwhile: the stars land where the titles are now.
  const boxes = titles.map((title) => (title.isConnected ? title.getBoundingClientRect() : null));
  const groups: Path2D[] = [];
  gl?.begin();
  for (const s of stars) {
    const age = t - s.at;
    const q = clamp(age / s.life, 0, 1);
    let { x, y, r, a } = s;
    if (s.to < 0) a *= 1 - smooth(0, 1, q);
    else {
      const box = boxes[s.to];
      if (!box) continue;
      const e = flow(q);
      const dx = box.left + s.tx - x;
      const dy = box.top + s.ty - y;
      const far = Math.hypot(dx, dy) || 1;
      const aside = Math.sin(Math.PI * e) * s.bend;
      x += dx * e - (dy / far) * aside;
      y += dy * e + (dx / far) * aside;
      r += (s.end - r) * e;
      a = (a + (0.85 - a) * e) * (1 - clamp((age - s.life) / melt, 0, 1));
    }
    if (a < 0.01) continue;
    const light = night?.(x, y) ? 1 : 0;
    if (gl) {
      gl.dot(x, y, r, light, a);
      continue;
    }
    const group = (light * LIGHTS + Math.min(LIGHTS - 1, Math.floor(a * LIGHTS))) * SIZES.length + (r < 1 ? 0 : r < 1.45 ? 1 : r < 2 ? 2 : 3);
    const path = (groups[group] ??= new Path2D());
    path.moveTo(x, y);
    // (a line of no length draws nothing in some browsers, even with round ends)
    path.lineTo(x + 0.01, y);
  }
  gl?.end(ratio);
  if (!ctx) return;
  ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
  ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
  ctx.lineCap = "round";
  groups.forEach((path, i) => {
    const light = Math.floor(i / SIZES.length);
    ctx.strokeStyle = light < LIGHTS ? ink : "#fff";
    ctx.globalAlpha = ((light % LIGHTS) + 0.5) / LIGHTS;
    ctx.lineWidth = SIZES[i % SIZES.length] * 2;
    ctx.stroke(path);
  });
  ctx.globalAlpha = 1;
}

/** Out of a blur into focus. */
const focus = (el: HTMLElement | null | undefined, ms: number, delay = 0) =>
  el?.animate(
    [
      { opacity: 0, filter: "blur(6px)" },
      { opacity: 1, filter: "blur(0)" },
    ],
    { duration: ms, delay, easing: "cubic-bezier(.3,.3,.3,1)", fill: "backwards" },
  );

/** A task that comes after the others: once its place has opened, it comes into focus there. */
export function comeIn(row: HTMLElement) {
  row.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 420, delay: 120, easing: "ease-out", fill: "backwards" });
  focus(titleOf(row), 560, 200);
}

/** Tasks taken back go out together where they stand; `done` then, for the list to close up. */
export function goOut(ids: string[], done: () => void) {
  const rows = ids.flatMap((id) => document.querySelector<HTMLElement>(`[data-task-row="${id}"]`) ?? []);
  if (!rows.length) return done();
  const ms = reducedMotion() ? 120 : 260;
  for (const row of rows) {
    row.style.pointerEvents = "none";
    row.animate([{ opacity: 1 }, { opacity: 0 }], { duration: ms, easing: "ease-in-out", fill: "forwards" });
  }
  // (a tab out of sight doesn't finish animations)
  setTimeout(done, ms);
}

/** A task that has just been corrected comes into focus again: its title, or its day. */
export function freshen(row: HTMLElement, title: boolean, day: boolean) {
  if (title) focus(titleOf(row), 520);
  if (day) focus(row.querySelector<HTMLElement>("[data-day]"), 520);
}
