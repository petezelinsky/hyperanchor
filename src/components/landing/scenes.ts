/*
 * The showcase's four scenes, from the app's pages: Speak, a size on every task, the Roadmap, the week in Analytics.
 * Each is drawn from its own clock `t` (ms since the scene began), and this works out what a scene shows at any `t`, so
 * a scene can be replayed, frozen where it is, or shown finished (reduced motion) just by choosing `t`. The words are
 * the scenes' own: the sign-in page is in English.
 */
import type { SkyMode } from "../sky/engine";

/** The clock ticks in steps this long (ms). */
export const STEP = 50;
/** A button in a scene stays pressed this long. */
const PRESS = 250;

const during = (t: number, from: number, ms: number) => t >= from && t < from + ms;
/** How far along something is that began at `from` and takes `ms`: 0 before it, 1 after it. */
const along = (t: number, from: number, ms: number) => Math.min(1, Math.max(0, (t - from) / ms));
const reached = (times: readonly number[], t: number) => times.filter((at) => t >= at).length;

// ── 1 · Speak: a day said out loud; at every pause what was said falls out of the stars into today's list ──────────

/** What is said, a line a phrase. */
export const SAID = [
  ["Email", "Dana", "the", "slides", "today,"],
  ["dentist", "on", "Tuesday,"],
  ["plan", "next", "week", "on", "Monday."],
];

/** The task each phrase becomes, and its day (none: today, whose list it is). */
export const FOUND = [
  { title: "Email Dana the slides", day: "" },
  { title: "Book the dentist", day: "Tuesday" },
  { title: "Plan next week", day: "Monday" },
];

/** What is on the list already: the next scene's tasks (sizes index SIZES). */
export const THERE = [
  { title: "Gym, 45 minutes", size: 2 },
  { title: "Call the bank", size: 0 },
];

export const SPEAK = {
  /** The sky listens a moment before the voice begins. */
  listen: 400,
  /** When each word is written down: three phrases, and a pause after each. */
  words: [1265, 1527, 1654, 1927, 2204, 3323, 3450, 3744, 4679, 4861, 5054, 5199, 5487],
  /** The first pause: the sky moves up, smaller, and the list comes into sight under it. */
  list: 2600,
  /** At each pause the list keeps a place for what was said, and a moment later the task falls into it. */
  coming: [2600, 4100, 5850],
  landed: [3700, 5200, 6900],
  /** Done is pressed; the last task is still on its way. */
  press: 6000,
  done: 6200,
  added: 7150,
  end: 9700,
};
/** How small the sky gets over the list (it moves up too, see landing.css). */
export const SKY_SMALL = 0.5;

type SpeakPhase = "listen" | "list" | "done";

export function speakAt(t: number) {
  const phase: SpeakPhase = t < SPEAK.list ? "listen" : t < SPEAK.done ? "list" : "done";
  const sky: SkyMode = t >= SPEAK.listen && t < SPEAK.done ? "voice" : "rest";
  return {
    phase,
    sky,
    /** What it is doing shows until the first word is about to come. */
    hint: t < SPEAK.words[0] - 150,
    /** How many of the words are written under the sky. */
    heard: reached(SPEAK.words, t),
    /** How many tasks have their place in the list, and how many are in it. */
    coming: reached(SPEAK.coming, t),
    landed: reached(SPEAK.landed, t),
    press: during(t, SPEAK.press, PRESS),
    added: t >= SPEAK.added,
  };
}

// ── 2 · A size on every task: one is typed, Claude guesses its size, Enter puts it on the list, one more gets done ──

export const TYPED = "Write the About page";
/** Its size as Claude guesses it (an index of SIZES: XL, "Hard"). */
export const GUESS = 4;

export const SIZING = {
  /** The list is there to be read a moment; then a new task's line opens, its caret waiting. */
  open: 850,
  type: 1200,
  /** Claude reads the words, and guesses. */
  think: 2750,
  guess: 3800,
  /** Enter: the line goes onto the list as the task it has become. */
  added: 5300,
  tick: 6700,
  end: 8300,
};

/** When each letter is typed: unevenly, the way a person types. */
const KEYS: number[] = [];
for (let k = 0, at = SIZING.type; k < TYPED.length; k++) KEYS.push((at += 45 + (k % 4) * 18));

/** Today's list under it (sizes index SIZES), the task just said out loud at its top; `TICKED` gets done. */
export const LIST = [
  { title: "Email Dana the slides", goal: "", size: 0 },
  { title: "Gym, 45 minutes", goal: "Half-marathon", size: 2 },
  { title: "Call the bank", goal: "", size: 0 },
  { title: "Pick up flowers for Sam", goal: "", size: 1 },
  { title: "Reply to Marta", goal: "", size: 1 },
];
export const TICKED = 2;

export function tasksAt(t: number) {
  const added = t >= SIZING.added;
  const ticked = t >= SIZING.tick;
  return {
    /** The new task's line: not there yet, being written, on the list. */
    line: added ? "added" : t >= SIZING.open ? "writing" : "off",
    typed: TYPED.slice(0, reached(KEYS, t)),
    guess: t < SIZING.think ? "off" : t < SIZING.guess ? "wait" : "on",
    /** The new task stands out for a moment as it lands on the list, and Today counts it. */
    lit: t >= SIZING.added + 200 && t < SIZING.added + 900,
    total: t >= SIZING.added + 300 ? 8 : 7,
    ticked,
    done: ticked ? 3 : 2,
  };
}

// ── 3 · The Roadmap: the map draws itself, the next step is ticked off, Claude plans the part with no steps yet ────

export const ROAD = {
  /** The lanes draw themselves (all of them stand within `drawn` ms). */
  draw: 350,
  drawn: 1500,
  tick: 2300,
  next: 2850,
  think: 3500,
  /** Claude's three steps show on the lane as ideas, with the button that adds them. */
  found: 4700,
  press: 6000,
  fill: 6250,
  end: 8900,
};
/** How long the lane takes to fill with the steps that are added (ms). */
export const FILL_MS = 900;

export function roadAt(t: number) {
  return {
    on: t >= ROAD.draw,
    drawn: t >= ROAD.draw + ROAD.drawn,
    /** The step in the chip is ticked, and the next one takes its place. */
    ticked: t >= ROAD.tick,
    next: t >= ROAD.next,
    /** It leaves its dot on the road behind you: fresh, then one of the others. */
    dot: t < ROAD.tick + 150 ? "off" : t < ROAD.next + 250 ? "new" : "old",
    tip: t >= ROAD.fill ? "gone" : t >= ROAD.found ? "on" : t >= ROAD.think ? "wait" : "off",
    press: during(t, ROAD.press, PRESS),
    steps: t >= ROAD.fill ? "on" : t >= ROAD.found ? "idea" : "off",
    /** The line has come to the goal, and it answers. */
    arrived: during(t, ROAD.fill + 750, 150),
  };
}

/** Where today is on the map, and up to where the goal you are heading for has its steps planned. */
export const TODAY = 280;
export const PLANNED = 242;
/** The height that goal stands at. */
export const GOAL = 204;
/** A lane turns to its goal in a quarter circle this big. */
const TURN = 8;

/**
 * The map in a card `width` wide: five lanes come up side by side and turn to their goals, whose rings stand in a column
 * (at most 268 in). On a small phone's card the lanes stand closer, so that the way across has room, and closer still on
 * a folded phone's.
 */
export function roadMap(width: number) {
  const [first, apart, names, gap] = width < 262 ? [62, 9, 101, 13] : width < 290 ? [66, 11, 112, 14] : [84, 14, 118, 16];
  const x = (lane: number) => first + lane * apart;
  const ring = Math.min(268, width - names);
  // (it ends under its ring)
  const end = ring - 4.5;
  const lead = x(3);
  /** How long lane `i` is from `from` to its goal at `y`. */
  const length = (i: number, from: number, y: number) => from - y - TURN + (TURN * Math.PI) / 2 + end - x(i) - TURN;
  const across = (part: number) => lead + 1 + (end - lead) * part;
  return {
    x,
    ring,
    /** Where a goal's name starts. */
    name: ring + gap,
    lane: (i: number, from: number, y: number) => `M${x(i)} ${from}V${y + TURN}a${TURN} ${TURN} 0 0 1 ${TURN} ${-TURN}H${end}`,
    /** What part of its time lane `i` takes to come within `short` px of its goal. */
    reach: (i: number, from: number, y: number, short: number) => timeTo(1 - short / length(i, from, y)),
    /** The three steps Claude suggests, on the part after the planned one: where each stands, and what part of the
     *  line's time it takes to get there. */
    steps: [
      [lead, 222, PLANNED - 222],
      [across(1 / 3), GOAL, 0],
      [across(2 / 3), GOAL, 0],
    ].map(([cx, cy, up]) => ({ x: cx, y: cy, at: timeTo((up || length(3, PLANNED, GOAL) - (end - cx)) / length(3, PLANNED, GOAL)) })),
  };
}

/** The curve the lines draw themselves on is cubic-bezier(.45, 0, .2, 1) (landing.css): what part of its time a line
 *  takes to come `part` of its way. */
function timeTo(part: number) {
  const s = 0.5 - Math.sin(Math.asin(1 - 2 * Math.min(1, Math.max(0, part))) / 3);
  return 3 * s * (1 - s) ** 2 * 0.45 + 3 * s ** 2 * (1 - s) * 0.2 + s ** 3;
}

// ── 4 · Analytics: the week counts up, a star a day comes out, Claude writes a line about it ─────────────────────

export const WEEK = { come: 500, ask: 2700, think: 2900, written: 4500, end: 8400 };

/** This week, a bar a day: the tasks done, and those left open. */
export const BARS = [
  [7, 0],
  [8, 0],
  [8, 0],
  [8, 0],
  [5, 3],
  [3, 0],
  [2, 1],
];
export const WEEK_DONE = BARS.reduce((n, [done]) => n + done, 0);
/** The days rise one after another: this much later each, over so long (ms; landing.css). */
export const RISE = { next: 55, ms: 620 };

export function weekAt(t: number) {
  return {
    shown: t >= WEEK.come,
    /** What the bars add up to while they rise. */
    count: Math.round(BARS.reduce((n, [done], c) => n + done * (1 - (1 - along(t, WEEK.come + c * RISE.next, RISE.ms)) ** 4), 0)),
    stars: t >= WEEK.come + 400,
    /** How it compares, once the week is all but counted. */
    compared: t >= WEEK.come + 900,
    press: during(t, WEEK.ask, PRESS),
    summary: t >= WEEK.written ? "on" : t >= WEEK.think ? "wait" : "idle",
  };
}

/** The last sixteen weeks, a star a day from Monday down: 0 (nothing done) to 4 (the fullest days, 8 tasks or more). The
 *  last one is the week in `BARS`, and the one before it has the 21 tasks that make this one "20 more". */
export const RHYTHM = [
  "2334000",
  "2213010",
  "2322102",
  "3433100",
  "3444102",
  "3113410",
  "3413111",
  "2131300",
  "2233412",
  "1444400",
  "2240221",
  "1234213",
  "2424121",
  "1333211",
  "2332111",
  "3444321",
];
