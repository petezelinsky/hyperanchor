import { SKY_BANDS } from "./engine";
import { smooth } from "./noise";

const hash = (n: number) => {
  const v = Math.sin(n * 127.1 + 311.7) * 43758.5453;
  return v - Math.floor(v);
};
const bell = (x: number, at: number, width: number) => {
  const d = (x - at) / width;
  return Math.exp(-0.5 * d * d);
};

/** Its syllables a second. */
export const MURMUR_PACE = 4.3;

/**
 * A voice acted out, for the sky to hear where there is no microphone to read (or a page that plays a script): about
 * four syllables a second, some louder than others, each with low, middle and high sounds of its own and now and then a
 * hiss to start with. Fills `out` (SKY_BANDS values 0…1) for the moment `t`, in seconds. The caller decides when it
 * talks and when it pauses.
 */
export function murmur(t: number, out: Float32Array) {
  const x = t * MURMUR_PACE;
  const n = Math.floor(x);
  const f = x - n;
  const amp = hash(n) < 0.14 ? 0.25 : 0.5 + 0.5 * hash(n + 0.5);
  // a quick rise and a slower fall
  const v = amp * (f < 0.22 ? 0.5 - 0.5 * Math.cos((f / 0.22) * Math.PI) : Math.exp(-(f - 0.22) * 2.8));
  const low = 2 + 2.5 * hash(n + 0.1);
  const mid = 5.5 + 3 * hash(n + 0.2);
  const high = 9.5 + 3.5 * hash(n + 0.3);
  const hiss = hash(n + 0.4) < 0.25 && f < 0.15 ? amp * 0.8 * Math.sin((Math.PI * f) / 0.15) : 0;
  for (let b = 0; b < SKY_BANDS; b++) {
    const voice = v * (0.9 * bell(b, low, 1.45) + bell(b, mid, 1) + 0.78 * bell(b, high, 1.05));
    out[b] = Math.min(1, (voice + hiss * smooth(8, 12.5, b)) * 0.86);
  }
  return out;
}
