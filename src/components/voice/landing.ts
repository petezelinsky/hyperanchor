/**
 * Speak on a computer: the words said become the tasks. Each new task's title flies from where its words were said to
 * its row, and its day from the word that named it; what can't be traced back fades in. `landings` works out where each
 * task came from (pure); `land` plays it.
 */

/** A word as it is compared: lower case, letters and digits only. */
const key = (w: string) => w.toLocaleLowerCase().replace(/[^\p{L}\p{N}]+/gu, "");
/** The same word, or the same stem of a longer one ("dentist" and "dentist's"). */
const same = (a: string, b: string) => a === b || (a.length >= 5 && b.length >= 5 && a.slice(0, 5) === b.slice(0, 5));

/** Where a task came from: the spoken words its title was said as (`words`), the first of them (`from`) and where it
 *  starts in the title (`at`, characters); the spoken word that named its day. */
type Landing = { title: { from: number; at: number; words: number[] } | null; day: number | null };

/**
 * For each task, in order, the words it came from. Tasks are looked for one after another (each after the words of the
 * one before, then anywhere), and a word said once is used once.
 */
function landings(spoken: string[], tasks: { title: string; day: string }[]): Landing[] {
  const keys = spoken.map(key);
  const used = new Uint8Array(keys.length);
  let cursor = 0;
  const find = (k: string, from: number) => {
    for (let i = from; i < keys.length; i++) if (!used[i] && same(keys[i], k)) return i;
    for (let i = 0; i < Math.min(from, keys.length); i++) if (!used[i] && same(keys[i], k)) return i;
    return -1;
  };
  return tasks.map(({ title, day }) => {
    const parts = Array.from(title.matchAll(/\S+/g), (m) => ({ k: key(m[0]), at: m.index ?? 0 }));
    const words: number[] = [];
    let lead = -1;
    let last = -1;
    parts.forEach((p, j) => {
      // a lone letter ("a") is too common to place a title by
      if (!p.k || (p.k.length < 2 && lead < 0)) return;
      const at = find(p.k, last >= 0 ? last + 1 : cursor);
      if (at < 0) return;
      used[at] = 1;
      words.push(at);
      if (lead < 0) lead = j;
      last = Math.max(last, at);
    });
    // the title starts earlier if the words before it were said right before it too ("a" in "a gift for Mia")
    let first = lead >= 0 ? words[0] : -1;
    for (let j = lead - 1; j >= 0 && first > 0 && parts[j].k && !used[first - 1] && same(keys[first - 1], parts[j].k); j--) {
      used[--first] = 1;
      words.push(first);
      lead = j;
    }
    // its day: a word near the title's that the day's label begins with ("Tue" in "Tuesday", "Today"), after it first
    const label = key(day.split(/[\s,]+/)[0] ?? "");
    let dayAt: number | null = null;
    if (label.length >= 2) {
      const after = last >= 0 ? last + 1 : cursor;
      const near = [...Array.from({ length: 8 }, (_, i) => after + i), ...Array.from({ length: 4 }, (_, i) => (first >= 0 ? first : after) - 1 - i)];
      const hit = near.find((i) => i >= 0 && i < keys.length && !used[i] && keys[i].startsWith(label));
      if (hit !== undefined) {
        used[hit] = 1;
        dayAt = hit;
      }
    }
    cursor = Math.max(cursor, last + 1, dayAt !== null ? dayAt + 1 : 0);
    return { title: lead >= 0 ? { from: first, at: parts[lead].at, words } : null, day: dayAt };
  });
}

/** A row that has just come: its row, card, title and day (and the day it says), and anything else in it. */
export type Arrival = { row: HTMLElement; card: HTMLElement; title: HTMLElement; day: HTMLElement; label: string; rest: Element[] };

const FLY_MS = 780;
const FLY_EASE = "cubic-bezier(.62,0,.18,1)";

/**
 * Flies `el` in from the spoken word `from`: its point `x, y` (px from its corner, at its own size) starts where the word
 * starts, on the word's line, grown to the word's size; or, when it says something else (`width`: how wide its text is),
 * only as far as fits on the word, so it never covers the words beside it.
 */
function fly(el: HTMLElement, from: HTMLElement, x: number, y: number, delay: number, width = 0) {
  const a = from.getBoundingClientRect();
  const b = el.getBoundingClientRect();
  const color = getComputedStyle(el).color;
  let sc = (parseFloat(getComputedStyle(from).fontSize) || 22) / (parseFloat(getComputedStyle(el).fontSize) || 15);
  if (width > 0) sc = Math.min(sc, a.width / width);
  const dx = a.left - b.left - x * sc;
  const dy = a.top + a.height / 2 - b.top - y * sc;
  el.animate(
    [
      { transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) scale(${sc.toFixed(4)})`, transformOrigin: "0 0", color: getComputedStyle(from).color },
      { transform: "none", transformOrigin: "0 0", color },
    ],
    { duration: FLY_MS, delay, easing: FLY_EASE, fill: "backwards" },
  );
}

const fade = (el: Element, delay: number, ms = 400) => el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: ms, delay, easing: "ease", fill: "backwards" });

/** How wide an element's own text is (not its padding, not its icons). */
function textWidth(el: HTMLElement) {
  const text = Array.from(el.childNodes).find((n) => n.nodeType === Node.TEXT_NODE && n.textContent?.trim());
  if (!text) return 0;
  const range = document.createRange();
  range.selectNodeContents(text);
  return range.getBoundingClientRect().width;
}

// What a stand-in takes from the title to set the same text in the same place.
const LOOK = [
  "font-family",
  "font-size",
  "font-weight",
  "font-style",
  "font-feature-settings",
  "font-variation-settings",
  "line-height",
  "letter-spacing",
  "word-spacing",
  "text-align",
  "direction",
  "color",
  "padding-top",
  "padding-right",
  "padding-bottom",
  "padding-left",
];

/**
 * A title's words fly in from where they were said (`from`, its word at `at`), as a stand-in for the title: the same text
 * in the same place, its words before `at` held back until the row settles (`settle`), then shown. Once all of it is in
 * place, the title itself takes over.
 */
function flyTitle(field: HTMLElement, from: HTMLElement, at: number, delay: number, settle: number) {
  const words = field.textContent ?? "";
  const cs = getComputedStyle(field);
  const ghost = document.createElement("div");
  ghost.setAttribute("aria-hidden", "true");
  for (const p of LOOK) ghost.style.setProperty(p, cs.getPropertyValue(p));
  Object.assign(ghost.style, {
    position: "absolute",
    left: `${field.offsetLeft}px`,
    top: `${field.offsetTop}px`,
    width: `${field.offsetWidth}px`,
    whiteSpace: "pre-wrap",
    overflowWrap: "break-word",
    pointerEvents: "none",
  });
  const before = document.createElement("span");
  before.textContent = words.slice(0, at);
  const said = document.createElement("span");
  said.textContent = words.slice(at);
  ghost.append(before, said);
  field.after(ghost);
  const g = ghost.getBoundingClientRect();
  const w = said.getClientRects()[0] ?? g;
  fly(ghost, from, w.left - g.left, w.top + w.height / 2 - g.top, delay);
  before.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 350, delay: settle, easing: "ease", fill: "both" });
  const hold = field.animate([{ opacity: 0 }, { opacity: 0 }], { duration: Math.max(delay + FLY_MS, settle + 350), fill: "forwards" });
  hold.onfinish = () => {
    hold.cancel();
    ghost.remove();
  };
  hold.oncancel = () => ghost.remove();
}

/**
 * Plays the rows' arrival. With the words said (`spoken`, the elements of the words in order, still where they were
 * said), each title flies from its words, which leave at once, and each day from the word that named it, and the rows'
 * cards settle in around them, with the rows from before (`before`) as they do; the other words are left to the caller
 * to fade. Without them (typed), the new rows come into focus one by one.
 */
export function land(rows: Arrival[], spoken: HTMLElement[], visible: (el: HTMLElement) => boolean, before: HTMLElement[] = []) {
  if (!spoken.length) {
    rows.forEach((r, i) =>
      r.row.animate(
        [
          { opacity: 0, filter: "blur(8px)", transform: "translateY(8px)" },
          { opacity: 1, filter: "blur(0)", transform: "none" },
        ],
        { duration: 620, delay: 120 + i * 70, easing: "cubic-bezier(.2,.8,.2,1)", fill: "backwards" },
      ),
    );
    return;
  }
  const plan = landings(
    spoken.map((el) => el.textContent ?? ""),
    rows.map((r) => ({ title: r.title.textContent ?? "", day: r.label })),
  );
  for (const row of before) fade(row, 560);
  rows.forEach((r, i) => {
    const { title, day } = plan[i];
    const settle = 640 + i * 90;
    fade(r.card, settle);
    for (const el of r.rest) fade(el, settle + 80, 350);
    const said = title && spoken[title.from];
    if (said && visible(said)) {
      for (const w of title.words) spoken[w].style.visibility = "hidden";
      flyTitle(r.title, said, title.at, i * 90, settle + 80);
    } else fade(r.title, settle + 80, 350);
    // the day says it another way ("Tue, Dec 22" for "Tuesday"): it comes out of the word as the word fades with the rest
    const named = day !== null ? spoken[day] : null;
    if (named && visible(named)) {
      fly(r.day, named, parseFloat(getComputedStyle(r.day).paddingLeft) || 0, r.day.offsetHeight / 2, i * 90 + 50, textWidth(r.day));
      fade(r.day, i * 90 + 50, 300);
    } else fade(r.day, settle + 80, 350);
  });
}
