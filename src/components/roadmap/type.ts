/*
 * The Roadmap's words are set by hand, as on a sign: how big each is depends on how near it is, so the page has to know
 * how wide they come out before it can place anything. Everything here works from one question, "how wide is this?"
 * (`Measure`), which the page answers with the fonts it really has and a test may guess at.
 */

export type Measure = {
  /** How wide a line comes out, in px. */
  wide: (text: string, size: number, weight: number) => number;
  /** How far its first letter stands off its left edge (big letters carry air of their own). */
  bearing: (text: string, size: number, weight: number) => number;
  /** From the top of a line down to the middle of its capitals (a browser sets every line on a whole px, each its own way). */
  mid: (size: number, weight: number) => number;
};

/** From one line of a wrapped text to the next, by its size. */
export const LEAD = 1.12;

/** Big type is set a little closer than small type, in em. */
export const tracking = (size: number) => (size >= 22 ? -(0.006 + ((Math.min(size, 72) - 22) / 50) * 0.015) : size >= 17 ? -0.011 : size >= 15 ? -0.005 : 0);

/** A text at a size, in the lines it takes. */
export type Setting = { text: string; size: number; weight: number; lines: string[] };

/** The words of a text (what a no-break space joins is one word, as a date). */
const wordsOf = (text: string) => text.split(/[^\S\u00a0]+/).filter(Boolean);

/** Words that fill a line, then the next: a word wider than a whole line is broken where it has to be. Past `most`
 *  lines it stops (there are too many, however many). */
function fill(text: string, size: number, weight: number, max: number, m: Measure, most: number): string[] {
  const out: string[] = [];
  let line = "";
  for (const word of wordsOf(text)) {
    if (out.length > most) return out;
    const next = line ? `${line} ${word}` : word;
    if (m.wide(next, size, weight) <= max) {
      line = next;
      continue;
    }
    if (line) out.push(line);
    line = word;
    while (out.length <= most && line.length > 1 && m.wide(line, size, weight) > max) {
      // As many of its letters as fit (never half of one that takes two, as an emoji does).
      let [n, b] = [1, line.length - 1];
      while (n < b) {
        const at = (n + b + 1) >> 1;
        if (m.wide(line.slice(0, at), size, weight) <= max) n = at;
        else b = at - 1;
      }
      if (n > 1 && /[\uD800-\uDBFF]/.test(line[n - 1])) n--;
      out.push(line.slice(0, n));
      line = line.slice(n);
    }
  }
  if (line) out.push(line);
  return out.length ? out : [""];
}

/**
 * A text in the fewest lines `max` px allows, `most` at the most (what doesn't fit then ends in "…"). `even`: in lines of
 * about the same length; else each is filled to its end. Either way no word is left alone on the last one.
 */
export function wrap(text: string, size: number, weight: number, max: number, most: number, m: Measure, even = true): string[] {
  const lines = fill(text, size, weight, max, m, most);
  if (lines.length > most) {
    const kept = lines.slice(0, most);
    let last = kept[most - 1];
    while (last.length > 1 && m.wide(`${last}…`, size, weight) > max) last = last.slice(0, -1);
    kept[most - 1] = `${last.trimEnd()}…`;
    return kept;
  }
  if (lines.length === 1) return lines;
  if (!even) {
    // (The word before it comes along.)
    const [line, end] = lines.slice(-2);
    const cut = line.lastIndexOf(" ");
    const both = `${line.slice(cut + 1)} ${end}`;
    return cut < 0 || end.includes(" ") || m.wide(both, size, weight) > max ? lines : [...lines.slice(0, -2), line.slice(0, cut), both];
  }
  // (Never narrower than its longest word: that one would be broken.)
  const longest = Math.max(...wordsOf(text).map((word) => m.wide(word, size, weight)));
  let [a, b] = [Math.min(max, Math.max(longest, max / lines.length)), max];
  const at = (w: number) => fill(text, size, weight, w, m, lines.length);
  if (at(a).length <= lines.length) return at(a);
  for (let i = 0; i < 9; i++) {
    const w = (a + b) / 2;
    if (at(w).length > lines.length) a = w;
    else b = w;
  }
  return at(b);
}

/** One line, as big as `size` when it fits in `max` px, else smaller, down to `least`. */
export function fit(text: string, size: number, weight: number, max: number, m: Measure, least = 13): number {
  let s = size;
  while (s > least && m.wide(text, s, weight) > max) s -= 0.5;
  return Math.max(s, Math.min(size, least));
}

/** The biggest setting there is room for, going through the choices: this big at most, this small at least, in so many lines. */
export function loudest(text: string, weight: number, max: number, choices: { from: number; to: number; lines: number }[], m: Measure): Setting {
  for (const c of choices)
    for (let s = c.from; s >= c.to; s -= 1) if (fill(text, s, weight, max, m, c.lines).length <= c.lines) return { text, size: s, weight, lines: wrap(text, s, weight, max, c.lines, m) };
  const last = choices[choices.length - 1];
  return { text, size: last.to, weight, lines: wrap(text, last.to, weight, max, last.lines, m) };
}

/** Measures with a page's own fonts. `family` is the one big type and small type are set in, as the page computes it;
 *  `at`: something out of sight on the page, to set a line in. */
export function measureWith(family: { big: string; small: string }, at: HTMLElement): Measure {
  const pen = document.createElement("canvas").getContext("2d")!;
  const known = new Map<string, number>();
  const fontOf = (size: number, weight: number, lead = "") => `${weight} ${size}px${lead} ${size >= 22 ? family.big : family.small}`;
  const set = (size: number, weight: number) => {
    const font = fontOf(size, weight);
    if (pen.font !== font) pen.font = font;
  };
  return {
    wide: (text, size, weight) => {
      const key = `${size}|${weight}|${text}`;
      const was = known.get(key);
      if (was !== undefined) return was;
      set(size, weight);
      const w = pen.measureText(text).width + tracking(size) * size * text.length;
      if (known.size > 4000) known.clear();
      known.set(key, w);
      return w;
    },
    bearing: (text, size, weight) => {
      if (size < 20 || !text) return 0;
      const key = `b${size}|${weight}|${text[0]}`;
      const was = known.get(key);
      if (was !== undefined) return was;
      set(size, weight);
      const w = Math.max(-0.12 * size, Math.min(0.02 * size, pen.measureText(text[0]).actualBoundingBoxLeft));
      known.set(key, w);
      return w;
    },
    mid: (size, weight) => {
      const key = `m${size}|${weight}`;
      const was = known.get(key);
      if (was !== undefined) return was;
      const el = document.createElement("span");
      el.style.cssText = `position:absolute;white-space:pre;font:${fontOf(size, weight, `/${LEAD}`)}`;
      // Nothing, standing on the line.
      const foot = document.createElement("i");
      foot.style.cssText = "display:inline-block;width:0;height:0";
      el.append("H", foot);
      at.append(el);
      const line = foot.getBoundingClientRect().bottom - el.getBoundingClientRect().top;
      el.remove();
      set(size, weight);
      const y = line - pen.measureText("H").actualBoundingBoxAscent / 2;
      known.set(key, y);
      return y;
    },
  };
}
