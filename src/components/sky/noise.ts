/** The sky's arithmetic: easing, a star's own constants, and a soft noise for the clouds. Pure functions, no DOM. */

export const TAU = Math.PI * 2;

export const clamp = (x: number, a: number, b: number) => (x < a ? a : x > b ? b : x);

/** 0 up to `a`, 1 from `b` on, an S-curve between. */
export function smooth(a: number, b: number, x: number) {
  const t = clamp((x - a) / (b - a), 0, 1);
  return t * t * (3 - 2 * t);
}

/** The same with a softer start and end (no kink where it leaves 0 or reaches 1). */
export function smoother(a: number, b: number, x: number) {
  const t = clamp((x - a) / (b - a), 0, 1);
  return t * t * t * (t * (t * 6 - 15) + 10);
}

/** A CSS cubic-bezier easing as a function of progress 0…1. */
export function bezier(x1: number, y1: number, x2: number, y2: number) {
  const cx = 3 * x1;
  const bx = 3 * (x2 - x1) - cx;
  const ax = 1 - cx - bx;
  const cy = 3 * y1;
  const by = 3 * (y2 - y1) - cy;
  const ay = 1 - cy - by;
  return (x: number) => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    let u = x;
    for (let i = 0; i < 8; i++) {
      const d = (3 * ax * u + 2 * bx) * u + cx;
      if (Math.abs(d) < 1e-6) break;
      u -= (((ax * u + bx) * u + cx) * u - x) / d;
    }
    return ((ay * u + by) * u + cy) * u;
  };
}

/** 0…1, always the same for the same three whole numbers: what makes each star its own. */
export function hash3(i: number, j: number, k: number) {
  let h = Math.imul((i + 11) * 374761393 + (j + 7) * 668265263 + (k + 3) * 1442695041, 1274126177);
  h ^= h >>> 13;
  h = Math.imul(h, 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}

/** A seeded random sequence, 0…1. */
export function rng(seed: number) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const PERM = (() => {
  const p = new Uint8Array(512);
  const r = rng(20261);
  for (let i = 0; i < 256; i++) p[i] = i;
  for (let i = 255; i > 0; i--) {
    const j = (r() * (i + 1)) | 0;
    const x = p[i];
    p[i] = p[j];
    p[j] = x;
  }
  for (let i = 0; i < 256; i++) p[256 + i] = p[i];
  return p;
})();

function grad(hash: number, x: number, y: number, z: number) {
  const h = hash & 15;
  const u = h < 8 ? x : y;
  const v = h < 4 ? y : h === 12 || h === 14 ? x : z;
  return ((h & 1) === 0 ? u : -u) + ((h & 2) === 0 ? v : -v);
}

/** Soft noise in x, y and time, about −1…1, with no grain of its own (Perlin's): what the clouds are drawn with. */
export function gnoise(x: number, y: number, z: number) {
  let X = Math.floor(x);
  let Y = Math.floor(y);
  let Z = Math.floor(z);
  x -= X;
  y -= Y;
  z -= Z;
  X &= 255;
  Y &= 255;
  Z &= 255;
  const P = PERM;
  const u = x * x * x * (x * (x * 6 - 15) + 10);
  const v = y * y * y * (y * (y * 6 - 15) + 10);
  const w = z * z * z * (z * (z * 6 - 15) + 10);
  const A = P[X] + Y;
  const AA = P[A] + Z;
  const AB = P[A + 1] + Z;
  const B = P[X + 1] + Y;
  const BA = P[B] + Z;
  const BB = P[B + 1] + Z;
  const a0 = grad(P[AA], x, y, z);
  const a1 = grad(P[BA], x - 1, y, z);
  const a2 = grad(P[AB], x, y - 1, z);
  const a3 = grad(P[BB], x - 1, y - 1, z);
  const b0 = grad(P[AA + 1], x, y, z - 1);
  const b1 = grad(P[BA + 1], x - 1, y, z - 1);
  const b2 = grad(P[AB + 1], x, y - 1, z - 1);
  const b3 = grad(P[BB + 1], x - 1, y - 1, z - 1);
  const c0 = a0 + (a1 - a0) * u;
  const c1 = a2 + (a3 - a2) * u;
  const c2 = b0 + (b1 - b0) * u;
  const c3 = b2 + (b3 - b2) * u;
  const d0 = c0 + (c1 - c0) * v;
  const d1 = c2 + (c3 - c2) * v;
  return d0 + (d1 - d0) * w;
}
