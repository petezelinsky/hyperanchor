/**
 * The sky's colors, mixed in OKLab so a dot's color runs from its quiet ink through the light without going muddy.
 * Pure functions, no DOM.
 */

/** sRGB, 0…1 each. */
export type Rgb = [number, number, number];

/** Steps from a quiet star's ink to the light, and from the light's cool color to its hot one. */
export const TAKE_STEPS = 12;
export const HEAT_STEPS = 32;

/** A color as a canvas reads it back ("#rrggbb" or "rgba(r, g, b, a)"); null when it is neither. */
export function parseColor(css: string): Rgb | null {
  const hex = /^#([0-9a-f]{6})$/i.exec(css.trim());
  if (hex) {
    const n = parseInt(hex[1], 16);
    return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
  }
  const fn = /^rgba?\(([^)]+)\)$/i.exec(css.trim());
  if (!fn) return null;
  const [r, g, b] = fn[1].split(/[\s,/]+/).map(Number);
  return [r, g, b].every(Number.isFinite) ? [r / 255, g / 255, b / 255] : null;
}

const toLinear = (c: number) => (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
const toGamma = (c: number) => (c <= 0.0031308 ? 12.92 * c : 1.055 * Math.pow(c, 1 / 2.4) - 0.055);
const byte = (c: number) => Math.round(255 * toGamma(c < 0 ? 0 : c > 1 ? 1 : c));

/** sRGB to OKLab: lightness 0…1 and two color axes. */
export function oklab([r8, g8, b8]: Rgb): Rgb {
  const r = toLinear(r8);
  const g = toLinear(g8);
  const b = toLinear(b8);
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
}

/** OKLab back to a CSS color. */
function css(L: number, A: number, B: number) {
  const l = (L + 0.3963377774 * A + 0.2158037573 * B) ** 3;
  const m = (L - 0.1055613458 * A - 0.0638541728 * B) ** 3;
  const s = (L - 0.0894841775 * A - 1.291485548 * B) ** 3;
  const r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
  const g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
  const b = -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s;
  return `rgb(${byte(r)},${byte(g)},${byte(b)})`;
}

/**
 * Every color a lit dot can take, as CSS: TAKE_STEPS rows from the quiet ink to the light (how much of it the dot has
 * taken), each HEAT_STEPS long from the light's cool color to its hot one. Row 0 is the ink itself.
 */
export function palette(ink: Rgb, cool: Rgb, hot: Rgb): string[] {
  const i = oklab(ink);
  const a = oklab(cool);
  const b = oklab(hot);
  const out: string[] = [];
  for (let q = 0; q < TAKE_STEPS; q++) {
    const k = q / (TAKE_STEPS - 1);
    for (let h = 0; h < HEAT_STEPS; h++) {
      const v = h / (HEAT_STEPS - 1);
      const L = a[0] + (b[0] - a[0]) * v;
      const A = a[1] + (b[1] - a[1]) * v;
      const B = a[2] + (b[2] - a[2]) * v;
      out.push(css(i[0] + (L - i[0]) * k, i[1] + (A - i[1]) * k, i[2] + (B - i[2]) * k));
    }
  }
  return out;
}
