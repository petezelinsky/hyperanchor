"use client";

import { getFontEmbedCSS, toCanvas } from "html-to-image";
import { reducedMotion } from "./motion";

/**
 * The liquid lens (Zelinsky liquid lens): a press drops a single ring of liquid glass onto the page, and it rolls out
 * from the exact point that was pressed. It bends what is under it like a lens, softens it at the crest and splits only
 * the shapes it bends into a thin red and cyan fringe; empty background stays clean. A quick press gives a light ring;
 * holding presses a dent under the finger and lets a deeper ring go on release.
 *
 * A shader can't bend live DOM, so the ring rolls over a picture of the page taken when a press is near (`prepare`), and
 * uncovers the page itself behind it: whatever the press has changed is seen as the ring passes. The picture is good for
 * as long as nothing it shows changes, moves or scrolls. Without one (no WebGL2, reduced motion, a page that changed)
 * nothing plays, and the press works all the same.
 *
 * Taking the picture holds the page up for a moment, longer the more there is on it. Where that is felt (SLOW_MS), it
 * is the last one until the page is loaded again.
 */

const VERT = `#version 300 es
void main(){vec2 p=vec2(gl_VertexID<<1&2,gl_VertexID&2);gl_Position=vec4(p*2.-1.,0.,1.);}`;

const FRAG = `#version 300 es
precision highp float;
uniform sampler2D uTex;
uniform vec2 uSize;
uniform float uDpr;
uniform vec2 uOrigin;
uniform float uT;
uniform float uPress;
uniform float uAmp;
uniform float uWidth;
uniform float uSpeed;
uniform float uChroma;
out vec4 outColor;

vec3 tap(vec2 p) { return texture(uTex, clamp(p / uSize, vec2(0.0), vec2(1.0))).rgb; }
float wave(float u) { float k = u / max(uWidth, 1.0); return exp(-k * k * 2.0); }

void main() {
  vec2 p = vec2(gl_FragCoord.x, uSize.y * uDpr - gl_FragCoord.y) / uDpr;
  vec2 rel = p - uOrigin;
  float d = length(rel);
  vec2 dir = rel / max(d, 1e-3);
  float u = d - uT * uSpeed;
  // The picture ahead of the ring and under it; behind it, the page.
  float seen = uT < 0.0 ? 1.0 : smoothstep(-2.2 * uWidth, -1.4 * uWidth, u);
  if (seen <= 0.0) { outColor = vec4(0.0); return; }
  float life = exp(-uT * 1.4) * smoothstep(0.0, 0.05, uT) * smoothstep(0.0, 40.0, d + 20.0);
  float h = wave(u) * life;
  float slope = (wave(u + 1.0) - wave(u - 1.0)) * 0.5 * uWidth * life;
  float dent = uPress * (0.012 + 0.05 * exp(-d * d / 4900.0));
  vec2 q = uOrigin + rel * (1.0 + dent) - dir * h * uAmp * 0.12;
  vec2 disp = dir * slope * uAmp;
  vec3 col;
  col.r = tap(q - disp * (1.0 + uChroma)).r;
  col.gb = tap(q - disp * (1.0 - uChroma)).gb;
  float blur = max(h, 0.0) * 2.0;
  if (blur > 0.1) {
    vec2 sp = q - disp;
    vec3 acc = col * 2.0;
    acc += tap(sp + vec2(blur, 0.0)) + tap(sp - vec2(blur, 0.0));
    acc += tap(sp + vec2(0.0, blur)) + tap(sp - vec2(0.0, blur));
    col = acc / 6.0;
  }
  outColor = vec4(clamp(col, 0.0, 1.0) * seen, seen);
}`;

/** The levers, at the skill's defaults: a subtle ring. */
const STRENGTH = 12;
const RING = 64;
const SPEED = 520;
const CHROMA = 0.6;
const BOOST = 1.5;
const CHARGE = 0.8;
/** On a large page the ring dies down before it reaches the far side: this long (s), and the rest of the picture goes. */
const LONGEST = 1.3;
const FADE = 240;
const SLOW_MS = 400;

/**
 * What a picture copies of each element's style: all that is drawn or laid out with here, a sixth of what a browser
 * computes. ("Font-Size", so written, reaches the picture as it is: under its usual name the library rounds it down.)
 */
const STYLE = [
  "display position top right bottom left z-index box-sizing width height min-width min-height max-width max-height",
  "margin-top margin-right margin-bottom margin-left padding-top padding-right padding-bottom padding-left",
  "border-top-width border-right-width border-bottom-width border-left-width border-top-style border-right-style border-bottom-style border-left-style",
  "border-top-color border-right-color border-bottom-color border-left-color",
  "border-top-left-radius border-top-right-radius border-bottom-right-radius border-bottom-left-radius",
  "background-color background-image background-size background-position background-repeat background-clip box-shadow",
  "color opacity visibility overflow-x overflow-y clip-path transform transform-origin translate rotate scale",
  "flex-direction flex-wrap flex-grow flex-shrink flex-basis order align-items align-content align-self justify-content justify-items justify-self row-gap column-gap",
  "grid-template-columns grid-template-rows grid-auto-flow grid-row-start grid-row-end grid-column-start grid-column-end",
  "font-family Font-Size font-weight font-style font-variant-numeric font-feature-settings letter-spacing line-height",
  "text-align text-transform text-overflow text-wrap-mode text-wrap-style white-space-collapse vertical-align",
  "text-decoration-line text-decoration-color text-decoration-thickness text-underline-offset list-style-type content",
  "fill stroke stroke-width stroke-dasharray stroke-linecap stroke-linejoin vector-effect",
  "mask-image mask-size mask-position mask-repeat mask-composite mask-clip",
]
  .join(" ")
  .split(" ");

/** Over the page, and over a sheet that lies on it. */
const LAYER = "115";

let slow = false;
/** The page's fonts, written into each picture: read once. */
let fonts: Promise<string> | null = null;

/** Where the picture was taken: it is played there, on the same background, or not at all. */
type Picture = { x: number; y: number; w: number; h: number; back: string };
/** A ring in the picture: a dent from `since` on while it is held, rolling out from then on once it is let go. */
type Ring = { x: number; y: number; far: number; since: number; rolling: boolean; depth: number; frame: number; leaving: boolean; moved: AbortController };

const eased = (c: number) => 1 - (1 - c) * (1 - c);

/** The background an element is seen on: its own, or that of the nearest one around it that has any. */
function backOf(el: HTMLElement): string {
  const color = getComputedStyle(el).backgroundColor;
  return color === "rgba(0, 0, 0, 0)" && el.parentElement ? backOf(el.parentElement) : color;
}

export class LiquidLens {
  private gl: WebGL2RenderingContext | null | undefined;
  private at: Record<string, WebGLUniformLocation | null> = {};
  private picture: Picture | null = null;
  private watching: AbortController | null = null;
  private taking = false;
  private ring: Ring | null = null;

  /** `scene`: the part of the page the ring rolls over; `unseen`: what in it can't be seen, and needs no copying. */
  constructor(
    private readonly scene: () => HTMLElement | null,
    private readonly unseen: string,
  ) {}

  /** Takes the picture ahead of a press that is near, unless there is a good one already. */
  async prepare() {
    const scene = this.scene();
    if (!scene || slow || this.picture || this.taking || this.ring || reducedMotion()) return;
    const gl = this.glass();
    // (A picture shows everything unscrolled.)
    if (!gl || Array.from(scene.querySelectorAll("*")).some((el) => el.scrollTop > 1)) return;
    this.taking = true;
    try {
      fonts ??= document.fonts.ready.then(() => getFontEmbedCSS(scene)).catch(() => "");
      const fontEmbedCSS = await fonts;
      const spoilt = this.watch(scene);
      const { left: x, top: y, width: w, height: h } = scene.getBoundingClientRect();
      const back = backOf(scene);
      const began = performance.now();
      const taken = await toCanvas(scene, {
        width: w,
        height: h,
        pixelRatio: Math.min(window.devicePixelRatio, 2, gl.getParameter(gl.MAX_TEXTURE_SIZE) / Math.max(w, h)),
        backgroundColor: back,
        fontEmbedCSS,
        includeStyleProperties: STYLE,
        filter: (node) => !(node instanceof Element && node.matches(this.unseen)),
        style: { margin: "0" },
      });
      slow = performance.now() - began > SLOW_MS;
      if (spoilt.aborted) return;
      gl.canvas.width = taken.width;
      gl.canvas.height = taken.height;
      gl.viewport(0, 0, taken.width, taken.height);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, taken);
      gl.uniform2f(this.at.uSize, w, h);
      gl.uniform1f(this.at.uDpr, taken.width / w);
      // (Drawn once out of sight: the graphics card gets ready for the ring now, not under the press.)
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      this.picture = { x, y, w, h, back };
    } catch {
      this.forget();
    } finally {
      this.taking = false;
    }
  }

  /** A press at (x, y) on the screen: a dent there for as long as it is held. */
  press(x: number, y: number) {
    const { picture: p, gl } = this;
    const scene = this.scene();
    // Used once: from here on the page may change, and that is what the ring uncovers.
    this.forget();
    if (!p || !gl || !scene) return;
    const now = scene.getBoundingClientRect();
    if (now.left !== p.x || now.top !== p.y || now.width !== p.w || now.height !== p.h || backOf(scene) !== p.back) return;
    const moved = new AbortController();
    for (const event of ["scroll", "resize"]) window.addEventListener(event, () => this.end(FADE / 2), { capture: true, passive: true, signal: moved.signal });
    const [left, top] = [x - p.x, y - p.y];
    const far = Math.hypot(Math.max(left, p.w - left), Math.max(top, p.h - top));
    this.ring = { x: left, y: top, far, since: performance.now(), rolling: false, depth: 0, frame: 0, leaving: false, moved };
    const view = gl.canvas as HTMLCanvasElement;
    Object.assign(view.style, { left: `${p.x}px`, top: `${p.y}px`, width: `${p.w}px`, height: `${p.h}px`, borderRadius: getComputedStyle(scene).borderRadius });
    // (Drawn before it is there to be seen.)
    this.draw(this.ring.since);
    document.body.append(view);
  }

  held() {
    return !!this.ring && !this.ring.rolling && !this.ring.leaving;
  }

  /** The press counts: the ring rolls out, deeper the longer it was held. */
  release() {
    const ring = this.ring;
    if (!ring || ring.rolling || ring.leaving) return;
    const now = performance.now();
    ring.depth = eased(Math.min(1, (now - ring.since) / 1000 / CHARGE));
    ring.since = now;
    ring.rolling = true;
  }

  /** The press was taken back (let go beside the button): the dent goes, and no ring comes. */
  drop() {
    if (this.held()) this.end(FADE / 2);
  }

  /** A press with no finger or pointer held on it: a light ring from (x, y). */
  tap(x: number, y: number) {
    this.press(x, y);
    this.release();
  }

  /** What the ring rolls over is going away: so does the ring. */
  cancel() {
    this.forget();
    this.end(FADE / 2);
  }

  destroy() {
    this.forget();
    this.gone();
    this.gl?.getExtension("WEBGL_lose_context")?.loseContext();
    this.gl = null;
  }

  /** The glass: a canvas over the page, made the first time it is needed (null: this browser can't). */
  private glass() {
    if (this.gl !== undefined) return this.gl;
    this.gl = null;
    const view = document.createElement("canvas");
    view.setAttribute("aria-hidden", "true");
    Object.assign(view.style, { position: "fixed", zIndex: LAYER, pointerEvents: "none" });
    const gl = view.getContext("webgl2", { antialias: false, failIfMajorPerformanceCaveat: true });
    if (!gl) return null;
    const program = gl.createProgram();
    for (const [kind, source] of [
      [gl.VERTEX_SHADER, VERT],
      [gl.FRAGMENT_SHADER, FRAG],
    ] as const) {
      const shader = gl.createShader(kind)!;
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
    }
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return null;
    gl.useProgram(program);
    for (const name of ["uSize", "uDpr", "uOrigin", "uT", "uPress", "uAmp", "uWidth", "uSpeed", "uChroma"]) this.at[name] = gl.getUniformLocation(program, name);
    gl.uniform1f(this.at.uSpeed, SPEED);
    gl.uniform1f(this.at.uChroma, CHROMA);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    for (const [name, value] of [
      [gl.TEXTURE_MIN_FILTER, gl.LINEAR],
      [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
      [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE],
      [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE],
    ])
      gl.texParameteri(gl.TEXTURE_2D, name, value);
    return (this.gl = gl);
  }

  /** The picture is good until something in the scene changes, or anything scrolls or is resized. */
  private watch(scene: HTMLElement) {
    this.watching = new AbortController();
    const { signal } = this.watching;
    const spoil = () => this.forget();
    const changes = new MutationObserver(spoil);
    changes.observe(scene, { subtree: true, childList: true, characterData: true, attributes: true });
    signal.addEventListener("abort", () => changes.disconnect());
    for (const event of ["scroll", "resize"]) window.addEventListener(event, spoil, { capture: true, passive: true, signal });
    return signal;
  }

  private forget() {
    this.picture = null;
    this.watching?.abort();
    this.watching = null;
  }

  private draw = (now: number) => {
    const { gl, at, ring } = this;
    if (!gl || !ring) return;
    const t = (now - ring.since) / 1000;
    const c = ring.rolling ? ring.depth : eased(Math.min(1, t / CHARGE));
    const width = RING * (1 + 0.4 * ring.depth);
    gl.uniform2f(at.uOrigin, ring.x, ring.y);
    gl.uniform1f(at.uT, ring.rolling ? t : -1);
    gl.uniform1f(at.uPress, ring.rolling ? c * Math.exp(-t * 9) + Math.sin(Math.PI * Math.min(1, t / 0.45)) * 0.5 * (1 - c) : c);
    gl.uniform1f(at.uAmp, ring.rolling ? STRENGTH * (1 + BOOST * c) : 0);
    gl.uniform1f(at.uWidth, width);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    ring.frame = requestAnimationFrame(this.draw);
    if (ring.rolling && t > Math.min(LONGEST, (ring.far + 2.2 * width) / SPEED)) this.end(FADE);
  };

  /** What is left of the picture fades into the page. */
  private end(ms: number) {
    const ring = this.ring;
    if (!ring || ring.leaving) return;
    ring.leaving = true;
    (this.gl!.canvas as HTMLCanvasElement).animate({ opacity: [1, 0] }, ms).onfinish = () => this.gone();
  }

  private gone() {
    if (!this.ring) return;
    this.ring.moved.abort();
    cancelAnimationFrame(this.ring.frame);
    this.ring = null;
    (this.gl!.canvas as HTMLCanvasElement).remove();
  }
}
