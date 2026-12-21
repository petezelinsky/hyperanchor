/*
 * Where everything on the Roadmap stands. The page is set like an itinerary: when | the road | what | how far, a line
 * for each thing, today near the foot and the way ahead above it. One perspective holds it together: type, road and
 * turns are big near you and shrink towards the top, as a road does from where you stand.
 *
 * Two layouts: at rest (`atRest`) every goal has a line; opened (`opened`) one goal has all of them, a line for every
 * step of its way. You stand at the same height in both. Only numbers and words here (px from the top left of the page,
 * whole ones for every line, so that its words, its ring and its pills stand on it exactly), measured by the `Measure`
 * handed in: the page draws them, and a test can check them.
 */
import { between, mix, reach, type Width } from "./road";
import { fit, LEAD, loudest, wrap, type Measure, type Setting } from "./type";

export type Frame = {
  W: number;
  /** The height of the window's part that shows the page. */
  H: number;
  phone: boolean;
  /** The margins at the sides; the dates' right edge; the middle of the road; the left edge of the names, and of the last column; the right margin. */
  M: number;
  c1: number;
  X: number;
  c2: number;
  c3: number;
  right: number;
  /** How wide a name may be. */
  room: number;
  /** Everything a little bigger on a big window. */
  k: number;
  /** The radius of the next step's ring, and of the arrow that is you. */
  ring: number;
  /** Where a goal's road ends, just before its name. */
  end: number;
};

/** Narrower than this, the page is a phone's: no column of dates, no last column. */
const PHONE = 700;

export function frameOf(W: number, H: number): Frame {
  if (W < PHONE) {
    const M = 20;
    const X = M + 20;
    const c2 = X + 44;
    return { W, H, phone: true, M, c1: 0, X, c2, c3: c2, right: W - M, room: W - M - c2, k: 1, ring: 19, end: c2 - 12 };
  }
  // A very wide one leaves the rest of it at the sides: a name and what is said about it stay together.
  const inner = Math.round(Math.min(W - 2 * between(W * 0.047, 32, 72), 1320));
  const M = Math.round((W - inner) / 2);
  // A narrow window (a tablet held upright) keeps the columns, closer together.
  const t = between((W - 760) / 400, 0, 1);
  const c1 = Math.round(M + mix(118, between(inner * 0.163, 128, 210), t));
  const X = Math.round(c1 + mix(34, 42, t));
  const c2 = Math.round(X + mix(60, 82, t));
  const c3 = Math.round(W - M - mix(172, between(inner * 0.2815, 190, 380), t));
  const k = between(W / 1192, 0.78, 1.2);
  return { W, H, phone: false, M, c1, X, c2, c3, right: W - M, room: c3 - 28 - c2, k, ring: Math.round(mix(20, 24, between((k - 0.78) / 0.3, 0, 1))), end: c2 - 18 };
}

/** How wide a pill comes out with these words in it. */
export const pillWidth = (F: Frame, label: string, m: Measure) => Math.ceil(m.wide(label, 14, 500) + (F.phone ? 36 : 32));
/** A pill's height: a thumb's on a phone. */
export const pillHeight = (F: Frame) => (F.phone ? 44 : 36);
/** Between two pills. */
const PILLS = 8;
/** How much room pills so wide take side by side. */
const across = (widths: number[]) => widths.reduce((sum, w) => sum + w + PILLS, -PILLS);
/** Where pills so wide go: side by side, or under one another where the room is too narrow for that. Each one's left edge
 *  and how far under the first it is; and how high they are together. */
export function pillsIn(widths: number[], room: number, h: number) {
  let [x, y] = [0, 0];
  const at = widths.map((w) => {
    if (x && x + w > room) [x, y] = [0, y + h + PILLS];
    const spot = { x, y };
    x += w + PILLS;
    return spot;
  });
  return { at, height: widths.length ? y + h : 0 };
}

/** Type sizes go by halves of a px. */
const half = (v: number) => Math.round(v * 2) / 2;

/** The next step, set as big as it goes: on one line if it fits, else on two or three. */
export const loud = (F: Frame, words: string, m: Measure): Setting =>
  loudest(
    words,
    600,
    F.right - F.c2,
    F.phone
      ? [
          { from: 40, to: 34, lines: 1 },
          { from: 38, to: 28, lines: 2 },
          { from: 30, to: 24, lines: 3 },
        ]
      : [
          { from: half(72 * F.k), to: half(54 * F.k), lines: 1 },
          { from: half(56 * F.k), to: half(36 * F.k), lines: 2 },
          { from: half(38 * F.k), to: 26, lines: 3 },
        ],
    m,
  );
/** How far under its first line a text's last line is. */
const under = (s: { size: number; lines: string[] }) => (s.lines.length - 1) * s.size * LEAD;

/** Where a road's middle line ends for its round end to come as near to the name as every other one's. */
export const tip = (end: number, width: number) => end + 3 - width / 2;

/** From the next step's last line down to you. */
const gapOf = (F: Frame) => (F.phone ? 84 : 66);
/** From a week behind you to the one before it. */
export const WEEK = 8;

/* ── At rest: every goal by name ─────────────────────────────────────────────────────────────────────────────────── */

/** A goal as the page names it: how many days off it is (null: no date), its date, and how far it is or what is up with it. */
export type Sign = { name: string; days: number | null; date: string; far: string };
type SignAt = {
  /** The middle of its name's first line. */
  y: number;
  name: Setting;
  date: number;
  far: number;
  /** The band across the page that is this goal's to point at. */
  top: number;
  low: number;
};
export type RestPlan = {
  F: Frame;
  /** The page's height, and how much of it lies above the window when you are in your place (many goals: scroll up to them). */
  height: number;
  above: number;
  big: Setting;
  /** The middle of the next step's first line; the middle of the arrow that is you. */
  yNext: number;
  yYou: number;
  signs: SignAt[];
  /** Behind you: the line of the step done last, the lines of the steps left on their days (none, one for them all, or
   *  that one and one for each). */
  yLast: number | null;
  left: number[];
  /** The first week behind you (this one); the line of each goal reached (the ones reached lately stand over that week, right
   *  behind you); and where the road behind you begins (null: there is none yet). */
  yPast: number;
  won: number[];
  yBack: number | null;
  /** How wide the road is, and how round its turns, at a height; the same behind you. */
  road: Width;
  turn: Width;
  back: Width;
  off: number;
};

export function atRest(
  F: Frame,
  m: Measure,
  {
    signs,
    words,
    behind,
    left,
    weeks,
    won,
  }: {
    /** The goals ahead, the nearest first. */
    signs: Sign[];
    /** The next step's words. */
    words: string;
    /** What stands right behind you, line after line: the step done last, the steps left on their days, and the goals reached
     *  (the first ones of `won`) after one of those. */
    behind: ("last" | "left" | "won")[];
    /** How many lines the steps left behind take. */
    left: number;
    /** How many weeks there are behind you (0: nothing is done yet); and how many weeks ago each goal was reached, the latest first. */
    weeks: number;
    won: number[];
  },
): RestPlan {
  const { phone, k } = F;
  const n = signs.length;
  const big = loud(F, words, m);
  const more = under(big);
  const gap = gapOf(F);
  /** How round the ways off the road behind you turn. */
  const off = phone ? 18 : 24;
  /** The lines behind you: a step done, one left behind (or all of them in one), each one of those; a goal reached, whose
   *  way off the road begins under it. */
  const [doneH, leftH, eachH, wonH] = phone ? [34, 52, 44, 44] : [30, 44, 36, 30];
  const under1 = off + 8 - wonH / 2;
  const later = behind.filter((x) => x === "won").length;
  const past =
    behind.reduce((sum, x) => sum + (x === "last" ? doneH : x === "left" ? leftH : wonH + under1), 0) + Math.max(weeks * WEEK, ...won.slice(later).map((w) => w * WEEK + 20), 24);
  const top = phone ? 36 : 72;
  let height = Math.max(F.H, phone ? 520 : 560);
  let yNext = Math.round(between(height - (phone ? 32 : 48) - Math.min(past, phone ? 140 : 200) - F.ring - 20 - gap - more, height * 0.5, height * (phone ? 0.62 : 0.69)));

  // From the top of the page down to you the type grows in a straight line.
  // (No goal is set bigger than the next step, however long that one is.)
  const cap = big.size * 0.8;
  const small = phone ? 16 : Math.min(between(18 + (5 - n) * 4, 18, 34), cap);
  const least = phone ? 15 : 16;
  const meta = phone ? 20 : 0;
  /** A name on one line, a little smaller when that is all it takes, else on two. */
  const named = (text: string, size: number): Setting => {
    const s = fit(text, size, 600, F.room, m, Math.max(least, size * 0.84));
    const one = m.wide(text, s, 600) <= F.room;
    return { text, size: one ? s : size, weight: 600, lines: one ? [text] : wrap(text, size, 600, F.room, 2, m) };
  };
  /** How far above the next step every goal stands: by its time, and never nearer to the one before than the type allows. */
  const spread = (s0: number, air: number, up: number) => {
    let last = 0;
    let clear = big.size * 0.5 + (phone ? 20 : 28);
    return signs.map((g, i) => {
      const want = g.days === null ? 0 : reach(g.days) * up;
      let y = Math.max(last + clear, want);
      let name: Setting = { text: g.name, size: least, weight: 600, lines: [g.name] };
      let size = 0;
      for (let j = 0; j < 5; j++) {
        const was = size;
        size = half(Math.max(least, mix(small, s0, 1 - y / (yNext - top))));
        if (size === was) break;
        name = named(g.name, size);
        y = Math.max(last + clear + size * 0.55 * air + under(name) + meta, want);
      }
      last = y;
      // The goals with no date stand a little apart from those that have one.
      clear = name.size * 0.55 * air * (g.days !== null && signs[i + 1]?.days === null ? 1.5 : 1);
      return { up: y, name };
    });
  };
  const roomy = { s: Math.min(phone ? 34 : 56 * k, cap), air: phone ? 1.5 : 1.9 };
  const tight = { s: Math.min(phone ? 24 : 40 * k, cap), air: phone ? 1.14 : 1.2 };
  const room = yNext - top;
  const fits = (list: { up: number }[]) => (list.at(-1)?.up ?? 0) <= room;
  /** The largest share (0 to 1) that still fits. */
  const most = (ok: (t: number) => boolean) => {
    if (ok(1)) return 1;
    let [a, b] = [0, 1];
    for (let i = 0; i < 7; i++) {
      const t = (a + b) / 2;
      if (ok(t)) a = t;
      else b = t;
    }
    return a;
  };
  const ease = most((t) => fits(spread(mix(tight.s, roomy.s, t), mix(tight.air, roomy.air, t), 0)));
  const [s0, air] = [mix(tight.s, roomy.s, ease), mix(tight.air, roomy.air, ease)];
  const full = room * (1.45 + Math.max(0, 4 - n) * 0.22);
  const time = most((t) => fits(spread(s0, air, full * t)));
  const spots = spread(s0, air, full * time);

  // More goals than the window holds: the page grows upwards, and you stay where you are.
  const above = Math.max(0, Math.ceil((spots.at(-1)?.up ?? 0) - room));
  height += above;
  yNext += above;
  const yYou = Math.round(yNext + more + gap);
  const placed: SignAt[] = spots.map((p, i) => {
    const y = Math.round(yNext - p.up);
    const s = p.name.size;
    return {
      y,
      name: p.name,
      date: phone ? 14 : fit(signs[i].date, s, 400, F.c1 - F.M, m),
      far: phone ? 14 : fit(signs[i].far, s, 400, F.right - F.c3, m),
      top: 0,
      low: 0,
    };
  });
  // Each one's band runs half way to the ones beside it (what stands under its first line is its own).
  const foot = (p: SignAt) => p.y + p.name.size * 0.55 + under(p.name) + meta;
  placed.forEach((p, i) => {
    const far = placed[i + 1];
    const near = placed[i - 1];
    p.top = far ? (foot(far) + p.y - p.name.size * 0.55) / 2 : p.y - p.name.size * 1.2;
    p.low = near ? (foot(p) + near.y - near.name.size * 0.55) / 2 : Math.min(foot(p) + p.name.size, yNext - big.size * 0.55 - 6);
  });

  // Behind you, line after line.
  let low = yYou + F.ring + (phone ? 10 : 8);
  const lineOf = (h: number) => {
    low += h;
    return low - h / 2;
  };
  let yLast: number | null = null;
  const lefts: number[] = [];
  const rows: number[] = [];
  for (const x of behind) {
    if (x === "last") yLast = lineOf(doneH);
    else if (x === "left") for (let i = 0; i < left; i++) lefts.push(lineOf(i ? eachH : leftH));
    else {
      rows.push(lineOf(wonH));
      low += under1;
    }
  }
  const yPast = Math.round(low + (behind.length ? 24 : 16));
  // The other goals reached stand by their weeks, as near to them as the lines allow.
  for (const w of won.slice(later)) rows.push(Math.max(yPast + w * WEEK, rows.length > later ? rows[rows.length - 1] + wonH : 0));
  const end = rows.at(-1) ?? -Infinity;
  // The road behind you goes back to the first week there is, and at least to the last way off it.
  const back = [lefts.at(-1), yLast, weeks ? yPast + (weeks - 1) * WEEK : null, rows.length ? end + off + 2 : null].filter((y) => typeof y === "number");
  const yBack = back.length ? Math.max(...back) : null;
  // The page grows for it only when it takes more than the foot the window leaves anyway.
  const ends = Math.max((yBack ?? 0) + 32, end + 36);
  if (ends > height + 20) height = ends;

  const deep = (y: number) => between((y - above - top) / (yNext - above - top), 0, 1);
  const [thin, wide] = phone ? [5, 12] : [6, 16 * Math.min(1, k)];
  const road = (y: number) => mix(thin, wide, deep(y));
  // (A window lower than the page can be opens on you, and the next step over you; never in the middle of a line.)
  let opens = Math.max(above, Math.ceil(yYou + F.ring + 24 - F.H));
  const torn = placed.find((p) => p.top < opens && p.low > opens);
  if (torn) opens = Math.ceil(torn.low);
  return {
    F,
    height: Math.max(height, opens + F.H),
    above: opens,
    big,
    yNext,
    yYou,
    signs: placed,
    yLast,
    left: lefts,
    yPast,
    won: rows,
    yBack,
    road,
    turn: (y) => Math.min(mix(phone ? 16 : 26, phone ? 32 : 76, deep(y)), tip(F.end, road(y)) - F.X),
    back: (y) => mix(wide, thin, between((y - yYou) / 420, 0, 1)),
    off,
  };
}

/* ── Opened: the way to one goal, a line for every step of it ───────────────────────────────────────────────────── */

/** What stands on the way ahead, over the next step. `days`: how far off it is (null: no date, after everything).
 *  `pills`: how wide each of its pills is; they stand in the last column (on a phone, under its words). */
export type Mark =
  | { kind: "step"; days: number; title: string; date: string }
  /** A step Claude suggests. */
  | { kind: "idea"; days: number; title: string; date: string; pills: number[] }
  /** Days with nothing planned: what is said about them. */
  | { kind: "gap"; days: number; title: string; pills: number[] }
  /** Something in the way: what, why, and what Claude suggests. */
  | { kind: "snag"; days: number; title: string; date: string; why: string; idea: string; pills: number[] }
  /** Another goal, whose road leaves here. */
  | { kind: "other"; days: number | null; title: string; date: string }
  /** The goal itself: what there is to know about it, thing by thing (its pills stand under its words everywhere). */
  | { kind: "goal"; days: number | null; title: string; date: string; facts: string[]; note: string; pills: number[] };
export type MarkAt = {
  y: number;
  title: Setting;
  /** The size of its date. */
  date: number;
  /** Where its title's last line ends; what comes under it, line by line. */
  low: number;
  why: string[];
  idea: string[];
  facts: string[][];
  note: string[];
};
export type OpenPlan = {
  F: Frame;
  height: number;
  above: number;
  big: Setting;
  yNext: number;
  yYou: number;
  marks: MarkAt[];
  /** The lines behind you that are shown: which one, the middle of its first line, and its words. */
  behind: { i: number; y: number; title: Setting }[];
  /** The line that says how many more there are before those (null: they are all shown). */
  yMore: number | null;
  /** The whole way is in the window, from the goal's name down to you. */
  fits: boolean;
  road: Width;
  /** The turn at the goal. */
  turn: number;
};

/** The size of the small lines, and from one to the next; between two things on one of them. */
export const SMALL = 15;
export const SMALL_LEAD = 21;
export const SMALL_GAP = 16;
/** The size of a date on a phone, where it stands at the right end of its line. */
export const DATE = 14;

/** Short things side by side, on as many lines as they take. */
function flow(items: string[], max: number, m: Measure): string[][] {
  const out: string[][] = [];
  let x = Infinity;
  for (const t of items) {
    const w = m.wide(t, SMALL, 400);
    if (x + w > max) {
      out.push([]);
      x = 0;
    }
    out[out.length - 1].push(t);
    x += w + SMALL_GAP;
  }
  return out;
}

export function opened(
  F0: Frame,
  m: Measure,
  {
    marks,
    first = 0,
    next = 0,
    words,
    behind,
    most,
    you,
    lead = [],
    foot: behindYou = 0,
  }: {
    /** What is ahead, the nearest first; the goal is among them. */
    marks: Mark[];
    /** How many of the marks come before the next step (they stand between you and it), and how many days off it is. */
    first?: number;
    next?: number;
    /** The next step's words. */
    words: string;
    /** What is behind you, the latest first. */
    behind: { title: string; date: string; missed: boolean }[];
    /** The steps left behind (`missed`) always show; of the ones done, as many as there is room for, two at least and
     *  this many at most (Infinity: all of them, and the page grows). */
    most: number;
    /** Where you stand in the window at rest: you stay there if the way fits over you, and step down for it if not. */
    you: number;
    /** The pills of the next step, when it is one Claude suggests: beside you, in the last column (on a phone, under its words). */
    lead?: number[];
    /** Room for something more right behind you. */
    foot?: number;
  },
): OpenPlan {
  const { phone, k } = F0;
  // The last column makes room for the widest pills in it.
  const c3 = phone ? F0.c2 : Math.min(F0.c3, F0.right - Math.max(across(lead), ...marks.map((x) => ("pills" in x && x.kind !== "goal" ? across(x.pills) : 0))));
  const F: Frame = { ...F0, c3, room: phone ? F0.room : c3 - 28 - F0.c2 };
  const all = F.right - F.c2;
  const pill = pillHeight(F);
  const big = loud(F, words, m);
  const more = under(big);
  const below = phone && lead.length ? pillsIn(lead, all, pill).height + 14 : 0;
  /** How wide a line's words may be: a phone has its date at their right. */
  const roomOf = (x: Mark) => F.room - (phone && "date" in x ? m.wide(x.date, DATE, 400) + 14 : 0);

  const set = (text: string, size: number, weight: number, max: number, most: number): Setting => ({ text, size, weight, lines: wrap(text, size, weight, max, most, m) });
  const small = (text: string, max: number, most: number) => (text ? wrap(text, SMALL, 400, max, most, m, false) : []);

  /** How much room each one takes over its line and under it. */
  const sized = marks.map((x) => {
    const none = { why: [] as string[], idea: [] as string[], facts: [] as string[][], note: [] as string[] };
    if (x.kind === "step" || x.kind === "idea") {
      const size = half(phone ? between(22 - reach(x.days) * 12, 18, 21) : between(28 - reach(x.days) * 26, 20, 28) * Math.min(1, k + 0.1));
      const title = set(x.title, size, 500, roomOf(x), 2);
      // The nearest of Claude's steps has the pills for all of them, and says whose idea they are.
      const asks = x.kind === "idea" && x.pills.length > 0;
      // (On a phone, a thumb's height for each.)
      const half0 = phone ? 22 : size * 0.82;
      const down = half0 + under(title);
      const taken = !asks ? { up: half0, down } : phone ? { up: half0, down: down + SMALL_LEAD + pillsIn(x.pills, all, pill).height + 20 } : { up: 46, down: Math.max(down, pill / 2 + 2) };
      return { title, ...taken, ...none };
    }
    if (x.kind === "gap") {
      const title = set(x.title, phone ? 17 : 20, 400, F.room, 2);
      return { title, up: 24, down: under(title) + (phone && x.pills.length ? 20 + pill + 14 : 24), ...none };
    }
    if (x.kind === "snag") {
      const title = set(x.title, phone ? 18 : 20, 500, roomOf(x), 2);
      const why = small(x.why, F.room, 3);
      const idea = small(x.idea, F.room, 3);
      return { title, up: phone ? 20 : 24, down: title.size * 0.55 + under(title) + 5 + (why.length + idea.length) * SMALL_LEAD + (phone && x.pills.length ? pill + 22 : 14), ...none, why, idea };
    }
    if (x.kind === "goal") {
      const max = phone ? all : all - 72;
      let size = phone ? 32 : half(48 * k);
      while (size > (phone ? 26 : 36 * k) && wrap(x.title, size, 600, max, 9, m).length > 1) size -= 1;
      const title = set(x.title, size, 600, max, 3);
      const facts = flow(x.facts, all, m);
      const note = small(x.note, phone ? all : Math.min(all, 640), 2);
      return {
        title,
        up: size * 0.55 + 16,
        down: size * 0.55 + under(title) + 6 + (facts.length + note.length) * SMALL_LEAD + (x.pills.length ? pillsIn(x.pills, all, pill).height + 14 : 0) + (phone ? 14 : 18),
        ...none,
        facts,
        note,
      };
    }
    return { title: set(x.title, 16, 400, F.room, 1), up: 13, down: 13, ...none };
  });

  // From you up to the farthest line, as close as they can stand: what comes before the next step, the next step itself
  // (right over you, when nothing does), what comes after it.
  let sum = phone ? 34 : 30;
  const stack = (x: { up: number; down: number }) => {
    const at = sum + x.down;
    sum = at + x.up;
    return at;
  };
  const before = sized.slice(0, first).map(stack);
  const toNext = (first ? sum + big.size * 0.55 + (phone ? 46 : 14) : gapOf(F)) + below + more;
  sum = toNext + big.size * 0.5 + (phone ? 14 : 20);
  const ups = [...before, ...sized.slice(first).map(stack)];
  const top = (sized.at(-1)?.title.size ?? 0) > 30 ? 60 : 46;
  const need = top + (ups.at(-1) ?? toNext);
  // You step down for the goal's name to be in the window: a little, or to its very foot if that is all it takes.
  const step = Math.max(you, F.H - F.ring - (phone ? 92 : 100));
  const foot = F.H - F.ring - (phone ? 24 : 28) - behindYou;
  const yYou = Math.ceil(Math.max(you, need));
  let above = yYou - (need <= foot ? Math.max(you, need) : step);
  // What the window has over goes between the lines, more where more time lies between them.
  const spare = yYou - need;
  const time = (from: number, to: number | null) => (to === null ? 0.02 : Math.max(0.012, reach(to) - reach(from)));
  let day = 0;
  const weight = marks.map((x, i) => {
    // The next step stands right over you when nothing comes before it, whatever its day.
    if (i === first) day = next;
    const w = time(day, x.days);
    day = x.days ?? day;
    return w;
  });
  const wait = first ? time(marks[first - 1].days ?? 0, next) : 0;
  const total = weight.reduce((a, b) => a + b, wait) || 1;
  let extra = 0;
  let yNext = Math.round(yYou - toNext);
  const placed: MarkAt[] = sized.map((s, i) => {
    if (i === first) {
      extra += (spare * wait) / total;
      yNext = Math.round(yYou - toNext - extra);
    }
    extra += (spare * weight[i]) / total;
    const y = Math.round(yYou - ups[i] - extra);
    const x = marks[i];
    return {
      y,
      title: s.title,
      date: "date" in x && !phone ? fit(x.date, x.kind === "goal" ? half(46 * k) : s.title.size, 400, F.c1 - F.M, m) : DATE,
      low: y + s.title.size * 0.55 + under(s.title),
      why: s.why,
      idea: s.idea,
      facts: s.facts,
      note: s.note,
    };
  });

  // A way longer than the window opens between two lines, not in the middle of one.
  const torn = placed.findIndex((p, i) => p.y - sized[i].up < above && p.y + sized[i].down > above);
  if (torn >= 0) above = Math.ceil(placed[torn].y + sized[torn].down);

  // Behind you, in the order of their days: every step left behind, and as many of those done as the window has room for.
  const foot0 = phone ? 28 : 32;
  const line = phone ? 34 : 30;
  const lines = behind.map(({ title, date, missed }, i) => {
    // A phone has a step left behind over its pill, so its words may take two lines.
    const s = () => set(title, phone ? 16 : 17, 400, phone ? F.room - m.wide(date, DATE, 400) - 14 : F.room, phone && missed ? 2 : 1);
    const text = missed ? s() : null;
    return { i, missed, set: text ? () => text : s, h: text ? (phone ? 92 + under(text) : 44) : line };
  });
  const from = yYou + F.ring + 14 + behindYou;
  let room = above + F.H - foot0 - from - lines.reduce((a, l) => a + (l.missed ? l.h : 0), 0);
  let shown = 0;
  const kept = lines.filter((l) => {
    if (l.missed) return true;
    // (Room for the line that says how many more there are, too.)
    if (shown >= most || (shown >= 2 && most !== Infinity && room < line * 2)) return false;
    shown++;
    room -= line;
    return true;
  });
  let y = from;
  const rows = kept.map(({ i, missed, set, h }) => {
    const at = Math.round(missed && phone ? y + 20 : y + h / 2);
    y += h;
    return { i, y: at, title: set() };
  });
  const yMore = kept.length < lines.length ? Math.round(y + line / 2) : null;
  if (yMore !== null) y += line;

  const goal = placed[marks.findIndex((x) => x.kind === "goal")];
  const near = phone ? 12 : 16 * Math.min(1, k);
  const farEnd = phone ? 9 : 11;
  return {
    F,
    height: Math.max(above + F.H, Math.ceil(y + foot0)),
    above,
    big,
    yNext,
    yYou,
    marks: placed,
    behind: rows,
    yMore,
    fits: need <= step,
    road: (v) => mix(farEnd, near, between((v - goal.y) / (yNext - goal.y), 0, 1)),
    turn: Math.min(phone ? 32 : 60, tip(F.end, farEnd) - F.X),
  };
}
