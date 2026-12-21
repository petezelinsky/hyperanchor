"use client";

import { drawWords, wordsIn } from "../dust";

/*
 * A task that was just said comes into the list out of the stars: a few hundred of them leave the sky over the list as
 * fine dust, drift down in an arc and settle on the letters of its title, first word to last, and the words come up
 * under them. With the sky gone (what lands after Done) they gather from the line of stars that kept the task's place.
 * All of it is drawn on one canvas over the page, which is there only while something is falling. The first word can be
 * read 0.2 s after the task is known, all of them within 0.4 s; with reduced motion the row simply fades in (motion.ts).
 */

/** The sky's circle on the screen. */
export type Circle = { x: number; y: number; r: number };

/**
 * One star: where it leaves from (on the screen) and which way, where in the title it lands (from the title's corner)
 * and which way it comes there, when it leaves and how long it is on its way (ms). `rest`: how bright it is until then.
 */
type Star = { x: number; y: number; ox: number; oy: number; tx: number; ty: number; ix: number; iy: number; at: number; life: number; size: number; light: number; rest: number; phase: number };
type Fall = { title: HTMLElement; ink: string; stars: Star[]; start: number; over: number };

const PITCH = 8; // px between the sky's stars (sky/engine.ts), and between the ones that keep a task's place
const MOST = 320; // stars to a title
const MELT = 200; // ms for a star to go out once it has landed and the letters are there
const LIGHTS = 8; // how finely strengths are grouped for drawing
const SIZES = [1.4, 1.9, 2.7]; // px across
const EDGE = 64; // px over which the words come up, from the first to the last

const falls: Fall[] = [];
let layer: HTMLCanvasElement | null = null;
let ink: CanvasRenderingContext2D | null = null;
let ratio = 1;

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
  for (let y = 0.6; y < H; y += 1.3)
    for (let x = 0.6; x < W; x += 1.3) if (data[(Math.floor(y * 2) * W * 2 + Math.floor(x * 2)) * 4 + 3] > 110) on.push([x, y]);
  // Evenly thinned out when there are too many.
  const keep = Math.min(1, MOST / on.length);
  return on.filter(() => Math.random() < keep).sort((a, b) => a[0] - b[0]);
}

/**
 * The task in `row` arrives. `sky`: where the stars come from (null: from the line that kept its place). `placed`: a
 * place was kept for it, so its card is there already.
 */
export function fallInto(row: HTMLElement, sky: Circle | null, placed: boolean) {
  const title = titleOf(row);
  if (!placed) row.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 180, easing: "ease-out" });
  if (!title) return;
  const box = title.getBoundingClientRect();
  // (the sign-in page shows its list larger on big screens)
  const scale = Math.round((box.width / (title.offsetWidth || box.width)) * 50) / 50 || 1;
  const on = letters(title, box, scale);
  if (!on.length) return;
  const rnd = Math.random;
  const right = on[on.length - 1][0] || 1;
  const grid = (v: number) => Math.round(v / PITCH) * PITCH;
  // Where they leave from: all over the sky, more from its lower half; the ones on its left go to the first letters.
  const from = on.map(([x]): [number, number] => {
    if (!sky) return [box.left + grid((x / right) * Math.min(right, 232) + (rnd() - 0.5) * 16), box.top + box.height / 2 + grid((rnd() - 0.5) * 20)];
    const a = rnd() * Math.PI * (rnd() < 0.7 ? 1 : -1);
    const far = Math.sqrt(rnd()) * 0.8 * sky.r;
    return [sky.x + grid(Math.cos(a) * far), sky.y + grid(Math.sin(a) * far)];
  });
  if (sky) from.sort((a, b) => a[0] - b[0] + (rnd() - 0.5) * 60);
  const stars = on.map(([tx, ty], i): Star => {
    const [x, y] = from[i];
    const dx = box.left + tx - x;
    const dy = box.top + ty - y;
    // Down out of the sky first, then over, and down onto the letter.
    const wide = sky ? 32 : 6;
    return {
      x,
      y,
      ox: dx * 0.12 + (rnd() - 0.5) * wide,
      oy: dy * (0.3 + rnd() * 0.2),
      tx,
      ty,
      ix: -dx * 0.16 + (rnd() - 0.5) * wide,
      iy: -dy * (0.28 + rnd() * 0.2),
      at: (tx / right) * 80 + rnd() * 50,
      life: (sky ? 250 : 200) + rnd() * 80,
      size: rnd() < 0.14 ? 2 : rnd() < 0.42 ? 1 : 0,
      light: 0.4 + rnd() * 0.5,
      rest: sky ? 0 : 0.35,
      phase: rnd() * 6,
    };
  });
  // The line that kept the place goes out as the others come down on it.
  if (sky && placed)
    for (let tx = PITCH / 2; tx < 200; tx += PITCH)
      for (const dy of [-1, 0, 1]) {
        const ty = box.height / 2 + dy * PITCH;
        stars.push({ x: box.left + tx, y: box.top + ty, ox: 0, oy: 0, tx, ty, ix: 0, iy: 0, at: 0, life: 1, size: 0, light: 0.3 * (1 - tx / 260), rest: 1, phase: 0 });
      }
  falls.push({ title, ink: getComputedStyle(title).color, stars, start: performance.now(), over: Math.max(...stars.map((s) => s.at + s.life)) + MELT });
  // The words come up under the stars as these land, first to last.
  const end = right / scale;
  const shown = `linear-gradient(90deg, #000 ${end}px, transparent ${end + EDGE}px) 0 0 / ${end + EDGE}px 100% no-repeat`;
  title.style.setProperty("-webkit-mask", shown);
  title.style.setProperty("mask", shown);
  const reveal = title.animate([{ maskPosition: `${-end - EDGE}px 0` }, { maskPosition: "0 0" }], { duration: 230, delay: sky ? 135 : 100, fill: "backwards" });
  reveal.onfinish = reveal.oncancel = () => {
    title.style.removeProperty("-webkit-mask");
    title.style.removeProperty("mask");
  };
  row.querySelector("[data-day]")?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 240, delay: 200, fill: "backwards" });
  if (!layer) open();
}

/** A task that has just been corrected comes into focus again: its title, or its day. */
export function freshen(row: HTMLElement, title: boolean, day: boolean) {
  const parts = [title && titleOf(row), day && row.querySelector<HTMLElement>("[data-day]")];
  for (const el of parts)
    if (el)
      el.animate(
        [
          { opacity: 0, filter: "blur(6px)" },
          { opacity: 1, filter: "blur(0)" },
        ],
        { duration: 420, easing: "cubic-bezier(.2,.8,.2,1)" },
      );
}

function open() {
  ratio = Math.min(window.devicePixelRatio || 1, 2);
  layer = document.createElement("canvas");
  layer.setAttribute("aria-hidden", "true");
  // Over Speak's screen (90), under dialogs (100).
  Object.assign(layer.style, { position: "fixed", inset: "0", width: "100vw", height: "100dvh", pointerEvents: "none", zIndex: "95" });
  layer.width = Math.ceil(window.innerWidth * ratio);
  layer.height = Math.ceil(window.innerHeight * ratio);
  document.body.appendChild(layer);
  ink = layer.getContext("2d");
  requestAnimationFrame(frame);
}

function close() {
  layer?.remove();
  layer = ink = null;
}

/** Off softly, and softly down. */
const ease = (q: number) => (q < 0.5 ? 2 * q * q : 1 - 2 * (1 - q) ** 2);
/** A point of the curve that leaves `a` towards `a + o` and comes to `b` from `b + i`. */
const curve = (a: number, o: number, b: number, i: number, q: number) => {
  const p = 1 - q;
  return a * p * p * p + 3 * (a + o) * p * p * q + 3 * (b + i) * p * q * q + b * q * q * q;
};

function frame(now: number) {
  const g = ink;
  if (!layer || !g) return close();
  for (let i = falls.length - 1; i >= 0; i--) if (!falls[i].title.isConnected || now - falls[i].start > falls[i].over) falls.splice(i, 1);
  if (!falls.length) return close();
  g.setTransform(ratio, 0, 0, ratio, 0, 0);
  g.clearRect(0, 0, window.innerWidth, window.innerHeight);
  g.lineCap = "round";
  for (const f of falls) {
    // The row may still be moving, or the page scrolling: the stars land where the title is now.
    const box = f.title.getBoundingClientRect();
    const t = now - f.start;
    const groups: Path2D[] = [];
    for (const s of f.stars) {
      const age = t - s.at;
      if ((age < 0 && !s.rest) || age > s.life + MELT) continue;
      const q = Math.min(1, Math.max(0, age / s.life));
      const e = ease(q);
      const x = curve(s.x, s.ox, box.left + s.tx, s.ix, e);
      const y = curve(s.y, s.oy, box.top + s.ty, s.iy, e);
      // It lights up as it leaves, twinkles on its way, is brightest as it lands, and goes out in the letter.
      const light = (s.rest + (1 - s.rest) * Math.min(1, q * 3)) * (s.light + (1 - s.light) * q ** 3) * (0.86 + 0.14 * Math.sin(t * 0.03 + s.phase)) * (1 - Math.max(0, age - s.life) / MELT);
      if (light < 0.04) continue;
      const group = Math.min(LIGHTS - 1, Math.floor(light * LIGHTS)) * SIZES.length + (q > 0.85 ? 0 : s.size);
      const path = (groups[group] ??= new Path2D());
      path.moveTo(x, y);
      // (a line of no length draws nothing in some browsers, even with round ends)
      path.lineTo(x + 0.01, y);
    }
    g.strokeStyle = f.ink;
    groups.forEach((path, i) => {
      g.globalAlpha = (Math.floor(i / SIZES.length) + 0.6) / LIGHTS;
      g.lineWidth = SIZES[i % SIZES.length];
      g.stroke(path);
    });
  }
  g.globalAlpha = 1;
  requestAnimationFrame(frame);
}
