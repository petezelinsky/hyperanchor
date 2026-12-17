/**
 * The sky's dots on the graphics card: every dot of a frame in a single draw, each a point the shader makes round with
 * a soft edge (as smooth as a canvas draws one). A 2D canvas needs a path per dot or per batch, thousands of shapes a
 * frame, and some browsers (Firefox above all) fill those slowly enough to hold the whole page up; here the frame costs
 * one upload and one draw, whatever the browser. Null when WebGL isn't there (or can't draw dots this large): the
 * engine draws on a 2D canvas instead.
 */

const VERT = `
attribute vec2 a_at;
attribute float a_r;
attribute vec4 a_color;
uniform vec2 u_px;
uniform float u_dpr;
varying vec4 v_color;
varying float v_r;
varying float v_side;
void main() {
  float r = a_r * u_dpr;
  // a dot under a pixel wide is drawn that wide and as much fainter as it is smaller, about as a canvas would
  float k = r < 0.7 ? (r / 0.7) * (r / 0.7) : 1.0;
  r = max(r, 0.7);
  v_r = r;
  v_side = 2.0 * ceil(r + 1.0);
  v_color = vec4(a_color.rgb * a_color.a * k, a_color.a * k);
  gl_PointSize = v_side;
  gl_Position = vec4(a_at.x * u_px.x - 1.0, 1.0 - a_at.y * u_px.y, 0.0, 1.0);
}`;

const FRAG = `
precision mediump float;
varying vec4 v_color;
varying float v_r;
varying float v_side;
void main() {
  float d = length((gl_PointCoord - 0.5) * v_side);
  float cover = clamp(v_r + 0.5 - d, 0.0, 1.0);
  if (cover <= 0.0) discard;
  gl_FragColor = v_color * cover;
}`;

/** Floats per dot: where (x, y), how large (r), its color (r, g, b) and strength. */
const STRIDE = 7;
/** The largest dot it must draw, in device pixels across (with its soft edge): smaller limits draw on a 2D canvas. */
const LARGEST = 32;

/** A canvas let go of: its context is freed a moment later, unless the same canvas is taken up again first (React
 *  mounts a component twice in development). */
const letGo = new WeakMap<HTMLCanvasElement, number>();

export class SkyGl {
  private readonly canvas: HTMLCanvasElement;
  private readonly gl: WebGLRenderingContext;
  private program: WebGLProgram | null = null;
  private buffer: WebGLBuffer | null = null;
  private loc = { at: -1, r: -1, color: -1, px: null as WebGLUniformLocation | null, dpr: null as WebGLUniformLocation | null };
  private data = new Float32Array(0);
  private n = 0;
  private rgb: Float32Array = new Float32Array(3);
  private lost = false;
  private readonly off: (() => void)[] = [];

  /** WebGL on this canvas, or null. `restored` is called when a context the browser took away comes back. */
  static attach(canvas: HTMLCanvasElement, restored: () => void): SkyGl | null {
    const pending = letGo.get(canvas);
    if (pending !== undefined) {
      clearTimeout(pending);
      letGo.delete(canvas);
    }
    let gl: WebGLRenderingContext | null = null;
    try {
      gl = canvas.getContext("webgl", {
        alpha: true,
        premultipliedAlpha: true,
        antialias: false,
        depth: false,
        stencil: false,
        preserveDrawingBuffer: false,
        powerPreference: "low-power",
      });
    } catch {
      gl = null;
    }
    if (!gl || gl.isContextLost()) return null;
    const range = gl.getParameter(gl.ALIASED_POINT_SIZE_RANGE) as Float32Array | null;
    if (!range || range[1] < LARGEST) return null;
    const sky = new SkyGl(canvas, gl, restored);
    return sky.setUp() ? sky : null;
  }

  private constructor(canvas: HTMLCanvasElement, gl: WebGLRenderingContext, restored: () => void) {
    this.canvas = canvas;
    this.gl = gl;
    const onLost = (e: Event) => {
      e.preventDefault();
      this.lost = true;
    };
    const onRestored = () => {
      this.lost = !this.setUp();
      restored();
    };
    canvas.addEventListener("webglcontextlost", onLost);
    canvas.addEventListener("webglcontextrestored", onRestored);
    this.off.push(() => {
      canvas.removeEventListener("webglcontextlost", onLost);
      canvas.removeEventListener("webglcontextrestored", onRestored);
    });
  }

  private setUp(): boolean {
    const gl = this.gl;
    const shader = (kind: number, source: string) => {
      const s = gl.createShader(kind);
      if (!s) return null;
      gl.shaderSource(s, source);
      gl.compileShader(s);
      return gl.getShaderParameter(s, gl.COMPILE_STATUS) ? s : null;
    };
    const vs = shader(gl.VERTEX_SHADER, VERT);
    const fs = shader(gl.FRAGMENT_SHADER, FRAG);
    const program = gl.createProgram();
    if (!vs || !fs || !program) return false;
    gl.attachShader(program, vs);
    gl.attachShader(program, fs);
    gl.linkProgram(program);
    gl.deleteShader(vs);
    gl.deleteShader(fs);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return false;
    this.program = program;
    this.buffer = gl.createBuffer();
    this.loc = {
      at: gl.getAttribLocation(program, "a_at"),
      r: gl.getAttribLocation(program, "a_r"),
      color: gl.getAttribLocation(program, "a_color"),
      px: gl.getUniformLocation(program, "u_px"),
      dpr: gl.getUniformLocation(program, "u_dpr"),
    };
    gl.useProgram(program);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.buffer);
    const f = 4;
    gl.enableVertexAttribArray(this.loc.at);
    gl.vertexAttribPointer(this.loc.at, 2, gl.FLOAT, false, STRIDE * f, 0);
    gl.enableVertexAttribArray(this.loc.r);
    gl.vertexAttribPointer(this.loc.r, 1, gl.FLOAT, false, STRIDE * f, 2 * f);
    gl.enableVertexAttribArray(this.loc.color);
    gl.vertexAttribPointer(this.loc.color, 4, gl.FLOAT, false, STRIDE * f, 3 * f);
    gl.disable(gl.DEPTH_TEST);
    gl.enable(gl.BLEND);
    // the colors come premultiplied: a dot over the canvas as a 2D canvas lays one over another
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.clearColor(0, 0, 0, 0);
    return true;
  }

  /** The colors a dot can take (sRGB 0…1, three to a color), by the index `dot` is given. */
  colors(rgb: Float32Array) {
    this.rgb = rgb;
  }

  /** Room for this many dots a frame. */
  room(dots: number) {
    if (this.data.length < dots * STRIDE) this.data = new Float32Array(dots * STRIDE);
  }

  /** A frame begins: nothing on it yet. */
  begin() {
    this.n = 0;
  }

  /** A dot at (x, y) of radius r (CSS pixels), in color `color` at strength a (0…1). */
  dot(x: number, y: number, r: number, color: number, a: number) {
    const i = this.n * STRIDE;
    if (i + STRIDE > this.data.length) return;
    const d = this.data;
    const c = color * 3;
    d[i] = x;
    d[i + 1] = y;
    d[i + 2] = r;
    d[i + 3] = this.rgb[c];
    d[i + 4] = this.rgb[c + 1];
    d[i + 5] = this.rgb[c + 2];
    d[i + 6] = a;
    this.n++;
  }

  /** Clears the canvas and draws the frame's dots; the canvas is `dpr` device pixels to a CSS pixel. */
  end(dpr: number) {
    const gl = this.gl;
    if (this.lost || !this.program) return;
    const W = this.canvas.width;
    const H = this.canvas.height;
    gl.viewport(0, 0, W, H);
    gl.clear(gl.COLOR_BUFFER_BIT);
    if (!this.n) return;
    gl.useProgram(this.program);
    gl.uniform2f(this.loc.px, (2 * dpr) / W, (2 * dpr) / H);
    gl.uniform1f(this.loc.dpr, dpr);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.buffer);
    gl.bufferData(gl.ARRAY_BUFFER, this.data.subarray(0, this.n * STRIDE), gl.DYNAMIC_DRAW);
    gl.drawArrays(gl.POINTS, 0, this.n);
  }

  /** Nothing on the canvas. */
  clear() {
    if (this.lost) return;
    const gl = this.gl;
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.clear(gl.COLOR_BUFFER_BIT);
  }

  /** Lets the context go (a moment later, so a canvas taken up again at once keeps it). */
  release() {
    for (const f of this.off) f();
    this.off.length = 0;
    const gl = this.gl;
    if (!this.lost) {
      gl.deleteBuffer(this.buffer);
      gl.deleteProgram(this.program);
    }
    this.buffer = null;
    this.program = null;
    const canvas = this.canvas;
    letGo.set(
      canvas,
      window.setTimeout(() => {
        letGo.delete(canvas);
        gl.getExtension("WEBGL_lose_context")?.loseContext();
      }, 0),
    );
  }
}
