/*
 * The shapes of the road: it goes straight up from where you are, and the way to a goal leaves it as a slip road does, in
 * a turn that tightens and opens again. Every road is one flat shape with a width of its own at every height (wide near
 * you, narrow far off) and round ends. Only numbers here: px from the top left of the drawing, and path data out.
 */

export type Point = readonly [number, number];
/** How wide a road is at a height. */
export type Width = (y: number) => number;

const r2 = (v: number) => Math.round(v * 100) / 100;
export const between = (v: number, a: number, b: number) => Math.max(a, Math.min(b, v));
export const mix = (a: number, b: number, t: number) => a + (b - a) * t;

/** The turn, in a unit box: from (0, 0) heading up to (1, -1) heading right; a spiral in, an arc, a spiral out. */
const TURN: Point[] = (() => {
  const n = 40;
  const ramp = 0.42;
  const k = (t: number) => Math.min(1, t / ramp, (1 - t) / ramp);
  let sum = 0;
  for (let i = 0; i < n; i++) sum += k((i + 0.5) / n);
  const pts: [number, number][] = [[0, 0]];
  let [a, x, y] = [0, 0, 0];
  for (let i = 0; i < n; i++) {
    const d = ((k((i + 0.5) / n) / sum) * Math.PI) / 2;
    x += Math.sin(a + d / 2);
    y -= Math.cos(a + d / 2);
    a += d;
    pts.push([x, y]);
  }
  return pts.map(([px, py]): Point => [px / x, py / -y]);
})();

/** A straight piece has a point this often: its width changes slowly, and the road is drawn anew at every step of a zoom. */
const STEP = 24;

/** The way to a goal: up the road at `x` from `from`, then its turn (`r` high and wide), then on to `end` at the height `y`. */
export function way(x: number, from: number, y: number, end: number, r: number): Point[] {
  const p: Point[] = [];
  for (let v = from; v > y + r; v -= STEP) p.push([x, v]);
  for (const [a, b] of TURN) p.push([x + a * r, y + r + b * r]);
  if (end > x + r) p.push([end, y]);
  return p;
}

/** Straight up, from one height to another. */
export function straight(x: number, from: number, to: number): Point[] {
  const p: Point[] = [];
  for (let v = from; v > to; v -= STEP) p.push([x, v]);
  p.push([x, to]);
  return p;
}

/** How far along the line each of its points is. */
export function lengths(p: Point[]): number[] {
  let sum = 0;
  return p.map((q, i) => (i ? (sum += Math.hypot(q[0] - p[i - 1][0], q[1] - p[i - 1][1])) : 0));
}
/** The point so far along the line. */
export function spot(p: Point[], len: number[], at: number): Point {
  const i = between(
    len.findIndex((v) => v >= at),
    1,
    p.length - 1,
  );
  const t = between((at - len[i - 1]) / (len[i] - len[i - 1] || 1), 0, 1);
  return [mix(p[i - 1][0], p[i][0], t), mix(p[i - 1][1], p[i][1], t)];
}
/** The line's beginning, so far along it. */
export function cut(p: Point[], to: number): Point[] {
  const len = lengths(p);
  return [...p.filter((_, i) => len[i] < to), spot(p, len, to)];
}

/** A line with a width at every point, as one shape with round ends. */
export function ribbon(p: Point[], width: Width): string {
  const n = p.length;
  if (n < 2) return "";
  const half = (i: number) => Math.max(0.1, width(p[i][1]) / 2);
  const at = (q: Point) => `${r2(q[0])} ${r2(q[1])}`;
  const left: Point[] = [];
  const right: Point[] = [];
  for (let i = 0; i < n; i++) {
    const a = p[Math.max(0, i - 1)];
    const b = p[Math.min(n - 1, i + 1)];
    const l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
    const [nx, ny] = [(-(b[1] - a[1]) / l) * half(i), ((b[0] - a[0]) / l) * half(i)];
    left.push([p[i][0] - nx, p[i][1] - ny]);
    right.push([p[i][0] + nx, p[i][1] + ny]);
  }
  const [ra, rb] = [r2(half(0)), r2(half(n - 1))];
  return `M${at(left[0])}L${left.slice(1).map(at).join("L")}A${rb} ${rb} 0 0 1 ${at(right[n - 1])}L${right.slice(0, -1).reverse().map(at).join("L")}A${ra} ${ra} 0 0 1 ${at(left[0])}Z`;
}

/** Near is long, far is short, as a road looks from where you stand: this many days off, it is half way to the horizon. */
const HALF = 117;
/** How far up the page a day stands, 0 at today and nearing 1 at the horizon. */
export const reach = (days: number) => 1 - 1 / (1 + Math.max(0, days) / HALF);
