/**
 * The ring behind a reached goal's card: the card's own outline, left there once for every step done for the goal.
 *
 * As the card comes round, an outline of it sets off from behind it and goes half way about its middle. Every step it
 * passes stays where it was by then, as a few fine lines close together, and what it closes to is a ring: the goal's own
 * figure, for seven steps make another than seventy. The ring lies in the card's plane, so it comes round with the card
 * and leans with it, and the light goes over it as over an engraving: the lines that run with the light stand out, those
 * across it lie back.
 *
 * A graphics card draws it where there is one: the outline is one strip of triangles, a line is that strip turned, and
 * a frame is as many small draws as there are lines. Elsewhere a 2D canvas strokes them, at a pixel to a point. The ring
 * keeps no time of its own: its owner says how far it is open, and how the card stands.
 */
import { parseColor, type Rgb } from "../sky/color";
import { clamp, smooth, smoother } from "../sky/noise";
import type { Pose } from "./momentEngine";

/** About how many lines a ring has, and the most (half as many where the processor draws them). A step gets as many of them as bring the ring near that, and they take up this much of the room it has (the only step there is: all of it). */
const LINES = 80;
const MOST = 96;
const TIGHT = 0.5;
/** How much larger than the card the outlines are once the ring is open: this much, or less (but not this little) where the window isn't tall enough for the whole ring. */
const LARGE = 1.14;
const SMALL = 1.04;
const MARGIN = 14;
/** How strong the ink of a line is, and of the outline that leads. */
const INK = 0.22;
const LEAD = 0.85;
/** A line just left has this much more of it, which wears off as the leading one gets this far away (rad). */
const FRESH = 1.3;
const TRAIL = 0.3;
/** A line comes to its place softly: it begins to lag this far before it, and is there when the leading one is as far past it (rad). */
const SOFT = 0.1;
/** The way the leading one goes, so that the last line has come to its place too. */
const WAY = Math.PI + SOFT;
/** Across the light a line has this much of its strength; the leading one, which is what the eye follows, this much. */
const LOW = 0.25;
const LEAD_LOW = 0.8;
/** Where the light comes from when the card has turned (rad), how much it moves for every radian the card turns, and how fast it goes on by itself, as the ring does (rad a second). */
const LIGHT = 0.9;
const GLINT = 2.2;
const LIGHT_PACE = 0.09;
const PACE = 0.036;
/** When the ring has closed, the light runs round it once (ms), and the lines are this much stronger on its way. */
const ROUND = 1150;
const GLEAM = 0.8;
/** A corner of the outline is so many straight pieces. */
const CORNER = 8;
/** Points in a corner, and floats to a corner of a triangle: where it is, which way the outline runs there, which side of the line it is on. */
const EACH = CORNER + 1;
const STRIDE = 5;

const RAD = Math.PI / 180;

/** What the ring is of: the card's size and corner (px), the steps done, how far away the eye is. */
type Of = { w: number; h: number; radius: number; steps: number; eye: number };

/** How a frame is seen: where the card's middle is on the canvas; where its right and its down point in space, at the outlines' size; how far the eye is from the page and from the card's plane; the light's direction in that plane; the strength of it all. */
type View = { x: number; y: number; right: [number, number, number]; down: [number, number, number]; eye: number; from: number; light: [number, number]; ink: number };

/** What draws the lines: a frame begins, and each line comes with how far it has turned, how strong it is, and how much of that it keeps across the light. */
type Painter = { begin(v: View): void; line(turn: number, ink: number, low: number): void; destroy(): void };

export class Ring {
  private readonly canvas: HTMLCanvasElement;
  private readonly of: Of;
  private readonly painter: Painter | null;
  /** Where each line comes to rest, in the order the leading one passes them (rad). */
  private readonly places: number[] = [];
  private readonly ink: number;
  private readonly size: number;
  /** Half the canvas's side (px). */
  private readonly half: number;
  private shown = false;
  /** When it closed. */
  private closed: number | null = null;

  constructor(canvas: HTMLCanvasElement, of: Of) {
    this.canvas = canvas;
    this.of = of;
    const quick = cardDraws();
    const most = quick ? MOST : MOST / 2;
    const steps = clamp(of.steps, 1, most);
    const each = Math.max(1, Math.min(Math.floor(most / steps), Math.round((LINES * most) / MOST / steps)));
    const tight = TIGHT + (1 - TIGHT) * steps ** -1.5;
    for (let step = 0; step < steps; step++) for (let i = 0; i < each; i++) this.places.push((Math.PI * (step + (i / each) * tight)) / steps);
    this.ink = INK * Math.sqrt(LINES / this.places.length);

    // The canvas is as large as the ring can be seen, however it turns: at its nearest to the eye it looks larger than it is.
    const corner = Math.hypot(of.w, of.h) / 2;
    this.size = clamp((window.innerHeight / 2 - MARGIN) / corner, SMALL, LARGE);
    const r = this.size * corner;
    this.half = Math.ceil((r * of.eye) / Math.sqrt((of.eye - 100) ** 2 - r * r)) + 2;
    const dpr = quick ? Math.min(3, window.devicePixelRatio || 1, 1200 / this.half) : 1;
    canvas.style.visibility = "hidden";
    canvas.style.width = canvas.style.height = `${this.half * 2}px`;
    canvas.width = canvas.height = Math.round(this.half * 2 * dpr);
    const points = outline(of.w, of.h, of.radius);
    const color = parseColor(getComputedStyle(canvas).color) ?? [0, 0, 0];
    this.painter = quick ? onCard(canvas, points, color, dpr) : onCanvas(canvas, points, color);
  }

  destroy() {
    this.painter?.destroy();
    this.canvas.width = this.canvas.height = 1;
  }

  /** How many steps the leading outline has passed when the ring is `open` so far. */
  passed(open: number) {
    return Math.round(this.of.steps * Math.min(1, (open * WAY) / Math.PI));
  }

  /** Draws it: `open` so far (0: folded, behind the card; 1: a ring), `t` ms after it began to, around the card as it stands; `ink`: fainter than it is. */
  draw(open: number, t: number, p: Pose, ink = 1) {
    const show = open > 0 && ink > 0;
    if (show !== this.shown) this.canvas.style.visibility = (this.shown = show) ? "visible" : "hidden";
    if (!show || !this.painter) return;

    const left = Math.round(p.x - this.half);
    const top = Math.round(p.y - this.half);
    this.canvas.style.transform = `translate(${left}px, ${top}px)`;
    const s = t / 1000;
    const size = p.s * (1 + (this.size - 1) * Math.sin((open * Math.PI) / 2));
    const [sinTurn, cosTurn, sinTip, cosTip] = [Math.sin(p.turn * RAD), Math.cos(p.turn * RAD), Math.sin(p.tip * RAD), Math.cos(p.tip * RAD)];
    if (open > 0.97) this.closed ??= t;
    const since = this.closed === null ? 0 : (t - this.closed) / ROUND;
    const light = LIGHT + (p.turn - 180 - p.tip) * RAD * GLINT + s * LIGHT_PACE + Math.PI * smoother(0, 1, since);
    this.painter.begin({
      x: p.x - left,
      y: p.y - top,
      right: [size * cosTurn, size * sinTurn * sinTip, -size * sinTurn * cosTip],
      down: [0, size * cosTip, size * sinTip],
      eye: this.of.eye,
      from: this.of.eye - p.near,
      light: [Math.cos(light), Math.sin(light)],
      ink: ink * smooth(0, 120, t) * (1 + GLEAM * smooth(0, 0.3, since) * (1 - smooth(0.35, 1, since))),
    });

    const lead = open * WAY;
    // (it turns on slowly as a whole; folded, it is behind the card again)
    const on = open * PACE * Math.max(0, s - 0.5);
    const going = 1 - smooth(0.9, 1, open);
    for (const place of this.places) {
      const lag = Math.min(SOFT, place);
      // (from here on they all are where the leading one is)
      if (lead < place - lag) break;
      const at = lead >= place + lag ? place : lead - (lead - place + lag) ** 2 / (4 * lag);
      this.painter.line(at + on, this.ink * (1 + FRESH * going * Math.exp((place - lead) / TRAIL)), LOW);
    }
    if (going > 0) this.painter.line(Math.min(lead, Math.PI) + on, LEAD * going, LEAD_LOW);
  }
}

/** The card's outline from its middle: a point, and which way the outline runs there, for every `STRIDE - 1` numbers. */
function outline(w: number, h: number, radius: number) {
  const points: number[] = [];
  const [x, y] = [w / 2 - radius, h / 2 - radius];
  for (const [cx, cy, from] of [
    [x, y, 0],
    [-x, y, 90],
    [-x, -y, 180],
    [x, -y, 270],
  ])
    for (let i = 0; i < EACH; i++) {
      const a = (from + (90 * i) / CORNER) * RAD;
      points.push(cx + radius * Math.cos(a), cy + radius * Math.sin(a), -Math.sin(a), Math.cos(a));
    }
  return points;
}

// ── On a 2D canvas ──

/** The parts of the outline that run one way, and are therefore equally strong: the long sides, the short ones, and the corners two by two; each by the points it goes through, and its direction (rad). */
const PARTS: { dir: number; runs: number[][] }[] = (() => {
  const corner = (n: number) => Array.from({ length: EACH }, (_, i) => n * EACH + i);
  const side = (n: number) => [n * EACH + CORNER, ((n + 1) % 4) * EACH];
  return [
    { dir: 0, runs: [side(0), side(2)] },
    { dir: Math.PI / 2, runs: [side(1), side(3)] },
    { dir: (Math.PI * 3) / 4, runs: [corner(0), corner(2)] },
    { dir: Math.PI / 4, runs: [corner(1), corner(3)] },
  ];
})();

function onCanvas(canvas: HTMLCanvasElement, points: number[], color: Rgb): Painter | null {
  const ctx = canvas.getContext("2d");
  if (!ctx) return null;
  const count = points.length / 4;
  const seen = new Float32Array(count * 2);
  const [r, g, b] = color.map((c) => Math.round(c * 255));
  ctx.strokeStyle = `rgb(${r}, ${g}, ${b})`;
  let v: View;
  return {
    begin(view) {
      v = view;
      ctx.clearRect(0, 0, canvas.width, canvas.height);
    },
    line(turn, ink, low) {
      const [cos, sin] = [Math.cos(turn), Math.sin(turn)];
      for (let i = 0; i < count; i++) {
        const x = points[i * 4] * cos - points[i * 4 + 1] * sin;
        const y = points[i * 4] * sin + points[i * 4 + 1] * cos;
        const near = v.eye / (v.from - x * v.right[2] - y * v.down[2]);
        seen[i * 2] = v.x + x * v.right[0] * near;
        seen[i * 2 + 1] = v.y + (x * v.right[1] + y * v.down[1]) * near;
      }
      for (const { dir, runs } of PARTS) {
        const along = Math.cos(turn + dir) * v.light[0] + Math.sin(turn + dir) * v.light[1];
        ctx.globalAlpha = Math.min(1, v.ink * ink * (low + (1 - low) * along * along));
        ctx.beginPath();
        for (const run of runs) run.forEach((i, n) => (n ? ctx.lineTo(seen[i * 2], seen[i * 2 + 1]) : ctx.moveTo(seen[i * 2], seen[i * 2 + 1])));
        ctx.stroke();
      }
    },
    destroy() {},
  };
}

// ── On the graphics card ──

const VERT = `
attribute vec2 a_at;
attribute vec2 a_way;
attribute float a_side;
uniform vec2 u_turn;
uniform vec3 u_right;
uniform vec3 u_down;
uniform vec2 u_eye;
uniform vec2 u_mid;
uniform vec2 u_px;
uniform vec2 u_light;
uniform float u_reach;
uniform float u_ink;
uniform float u_low;
varying float v_off;
varying float v_ink;
vec2 turned(vec2 p) {
  return vec2(p.x * u_turn.x - p.y * u_turn.y, p.x * u_turn.y + p.y * u_turn.x);
}
vec2 seen(vec2 p) {
  vec3 q = p.x * u_right + p.y * u_down;
  return q.xy * u_eye.x / (u_eye.y - q.z);
}
void main() {
  vec2 at = turned(a_at);
  vec2 way = turned(a_way);
  vec2 here = seen(at);
  // a line is as wide on the screen however the card stands
  vec2 along = seen(at + way) - here;
  along /= max(length(along), 0.00001);
  vec2 p = u_mid + here + vec2(-along.y, along.x) * a_side * u_reach;
  gl_Position = vec4(p.x * u_px.x - 1.0, 1.0 - p.y * u_px.y, 0.0, 1.0);
  v_off = a_side;
  float lit = dot(way, u_light);
  v_ink = min(1.0, u_ink * mix(u_low, 1.0, lit * lit));
}`;

const FRAG = `
precision mediump float;
uniform vec3 u_color;
uniform vec2 u_wide;
varying float v_off;
varying float v_ink;
void main() {
  float cover = clamp(u_wide.x + 0.5 - abs(v_off) * u_wide.y, 0.0, 1.0);
  gl_FragColor = vec4(u_color, 1.0) * (cover * v_ink);
}`;

function onCard(canvas: HTMLCanvasElement, points: number[], color: Rgb, dpr: number): Painter | null {
  const gl = canvas.getContext("webgl", { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, stencil: false });
  const program = gl?.createProgram();
  if (!gl || !program) return null;
  for (const [kind, source] of [
    [gl.VERTEX_SHADER, VERT],
    [gl.FRAGMENT_SHADER, FRAG],
  ] as const) {
    const shader = gl.createShader(kind);
    if (!shader) return null;
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
    gl.deleteShader(shader);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return null;
  gl.useProgram(program);

  // The outline as a strip, once around and closed: at every point a corner on either side of the line.
  const count = points.length / 4;
  const strip = new Float32Array((count + 1) * 2 * STRIDE);
  for (let i = 0; i <= count; i++)
    for (const side of [0, 1]) {
      const at = (i % count) * 4;
      strip.set([points[at], points[at + 1], points[at + 2], points[at + 3], side * 2 - 1], (i * 2 + side) * STRIDE);
    }
  const buffer = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
  gl.bufferData(gl.ARRAY_BUFFER, strip, gl.STATIC_DRAW);
  let from = 0;
  for (const [name, size] of [
    ["a_at", 2],
    ["a_way", 2],
    ["a_side", 1],
  ] as const) {
    const loc = gl.getAttribLocation(program, name);
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, size, gl.FLOAT, false, STRIDE * 4, from * 4);
    from += size;
  }

  const u = Object.fromEntries(
    ["turn", "right", "down", "eye", "mid", "px", "light", "reach", "ink", "low", "color", "wide"].map((name) => [name, gl.getUniformLocation(program, `u_${name}`)]),
  );
  // Half a line's width in the screen's pixels, and how far from its middle it is drawn, with its soft edge.
  const wide = Math.max(1, 0.75 * dpr) / 2;
  const reach = wide + 1;
  gl.uniform2f(u.wide, wide, reach);
  gl.uniform1f(u.reach, reach / dpr);
  gl.uniform2f(u.px, (2 * dpr) / canvas.width, (2 * dpr) / canvas.height);
  gl.uniform3f(u.color, ...color);
  gl.viewport(0, 0, canvas.width, canvas.height);
  gl.enable(gl.BLEND);
  gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
  gl.clearColor(0, 0, 0, 0);
  let strength = 1;
  return {
    begin(v) {
      gl.clear(gl.COLOR_BUFFER_BIT);
      gl.uniform3f(u.right, ...v.right);
      gl.uniform3f(u.down, ...v.down);
      gl.uniform2f(u.eye, v.eye, v.from);
      gl.uniform2f(u.mid, v.x, v.y);
      gl.uniform2f(u.light, ...v.light);
      strength = v.ink;
    },
    line(turn, ink, low) {
      gl.uniform2f(u.turn, Math.cos(turn), Math.sin(turn));
      gl.uniform1f(u.ink, strength * ink);
      gl.uniform1f(u.low, low);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, (count + 1) * 2);
    },
    destroy() {
      gl.deleteBuffer(buffer);
      gl.deleteProgram(program);
    },
  };
}

/** Whether a graphics card draws WebGL here. Without one the processor does, and holds the page up while it is at it. (Asked once: it doesn't change.) */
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
