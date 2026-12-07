/** Marks a sentence for the word lists without pulling the lists in (the server reads this file too). */
const mark = (text: string) => text;

/**
 * How big a task is: six sizes, XS to XXL, kept as 0 to 5 (`Task.size`). The person picks one, or Claude guesses it
 * from the title (`Task.sizeBy`). A size is effort, not a timer: the times are only a feel for each step.
 */
export const SIZES = ["XS", "S", "M", "L", "XL", "XXL"] as const;

/** What each size feels like, in a word or two (English: the key for tr()). */
export const SIZE_WORDS = [mark("A minute"), mark("Light|size"), mark("Some effort"), mark("Real work"), mark("Hard"), mark("A big push")] as const;

/** About how long each size takes (English: the key for tr()). */
export const SIZE_TIMES = [mark("under 5 min"), mark("under 30 min"), mark("about an hour"), mark("a few hours"), mark("half a day"), mark("a day or more")] as const;

/** The largest size, 5 (XXL). */
export const SIZE_MAX = SIZES.length - 1;

/** A size, 0 to 5. */
export const isSize = (v: unknown): v is number => Number.isInteger(v) && (v as number) >= 0 && (v as number) <= SIZE_MAX;

/** A task's size, or null when nobody has said (or what's stored isn't one). */
export const sizeOf = (t: { size?: number | null }): number | null => (isSize(t.size) ? t.size : null);

/** The size for a number of minutes (a step the AI suggested for a goal comes with its minutes). */
export function minutesToSize(minutes: number): number {
  if (!Number.isFinite(minutes) || minutes <= 5) return 0;
  if (minutes <= 30) return 1;
  if (minutes <= 90) return 2;
  if (minutes <= 240) return 3;
  if (minutes <= 480) return 4;
  return 5;
}

/** "XS" to "XXL" for 0 to 5. */
export const sizeName = (size: number) => SIZES[Math.max(0, Math.min(SIZE_MAX, Math.round(size)))];

/** The most tasks sized in one request (and one call to Claude). */
export const SIZE_BATCH = 40;

/** A title, the way two writings of it are told to be the same: case, spaces and punctuation aside. */
export const sameTitle = (s: string) => s.normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();
