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

/** What is on the list already (sizes index SIZES). */
export const THERE = [
  { title: "Call the bank", size: 0 },
  { title: "Gym, 45 minutes", size: 2 },
];

export const SPEAK = {
  /** The sky listens a moment before the voice begins. */
  listen: 400,
  /** When the voice is heard, a phrase at a time… */
  phrases: [
    [910, 2110],
    [2950, 3650],
    [4450, 5390],
  ],
  /** …and when each of its words is written down. */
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
    /** How many of the words are written under the sky. */
    heard: reached(SPEAK.words, t),
    /** How many tasks have their place in the list, and how many are in it. */
    coming: reached(SPEAK.coming, t),
    landed: reached(SPEAK.landed, t),
    talking: SPEAK.phrases.some(([from, to]) => t >= from && t < to),
    press: during(t, SPEAK.press, PRESS),
    added: t >= SPEAK.added,
  };
}

// ── 2 · A size on every task: one is typed, Claude guesses its size, Enter puts it on the list, one more gets done ──

export const TYPED = "Write the About page";
/** Its size as Claude guesses it (an index of SIZES: XL, "Hard"). */
export const GUESS = 4;
/** When each letter is typed: unevenly, the way a person types. */
const KEYS: number[] = [];
for (let k = 0, at = 650; k < TYPED.length; k++) KEYS.push((at += 45 + (k % 4) * 18));

export const SIZING = { think: 2240, guess: 3540, added: 4940, tick: 6290, end: 7800 };

/** Today's list under it (sizes index SIZES); `TICKED` gets done. */
export const LIST = [
  { title: "Send the proposal to Dana", goal: "Studio site", size: 1 },
  { title: "Gym, 45 minutes", goal: "Half marathon", size: 2 },
  { title: "Call the bank", goal: "", size: 0 },
  { title: "Pick up flowers for Sam", goal: "", size: 0 },
  { title: "Reply to Marta", goal: "", size: 1 },
];
export const TICKED = 2;

export function tasksAt(t: number) {
  const typed = reached(KEYS, t);
  const added = t >= SIZING.added;
  const typing = typed > 0 && !added;
  const ticked = t >= SIZING.tick;
  return {
    typed: typing ? TYPED.slice(0, typed) : "",
    typing,
    guess: !typing || t < SIZING.think ? "off" : t < SIZING.guess ? "wait" : "on",
    added,
    /** The new task stands out for a moment once it is on the list. */
    lit: added && t < SIZING.added + 1500,
    ticked,
    done: ticked ? 3 : 2,
    total: added ? 8 : 7,
  };
}

// ── 3 · The Roadmap: the roads draw themselves, the next step is ticked off, Claude plans the part with no steps yet ──

export const ROAD = { draw: 250, tick: 2400, next: 2950, think: 3900, found: 5100, press: 6300, fill: 6500, end: 8800 };

/** The goals ahead, the nearest first (it is the one you are on the way to): the farther off, the smaller its name. */
export const GOALS = [
  { name: "Portfolio site", date: "Jan 20", size: 23 },
  { name: "Lisbon fund", date: "March", size: 18 },
  { name: "Half-marathon", date: "Apr 18", size: 15 },
];
/** The steps of the nearest one: one done before, the next, and the one after it, in the lines a narrow card needs. */
export const STEPS = { before: "Choose a template", now: ["Write the", "About page"], next: ["Pick six", "projects"] };

export function roadAt(t: number) {
  return {
    drawn: t >= ROAD.draw,
    ticked: t >= ROAD.tick,
    /** The step ticked off passes behind you, and the next one takes its place. */
    next: t >= ROAD.next,
    tip: t >= ROAD.fill + 150 ? "gone" : t >= ROAD.found ? "on" : t >= ROAD.think ? "wait" : "off",
    press: during(t, ROAD.press, PRESS),
    filled: t >= ROAD.fill,
  };
}

/**
 * Where everything stands in a card `width` wide: the middle of the road, where a goal's way ends just before its name,
 * the names' left edge and the dates' right one, and the heights. The next step is the biggest there is room for, on
 * one line; a narrow card sets it on two, and moves what is above it up.
 */
export function roadMap(width: number) {
  const names = 76;
  const right = width - 20;
  const one = (right - names) / 10.6;
  const wide = one >= 28;
  return {
    x: 34,
    end: 62,
    names,
    right,
    wide,
    big: wide ? Math.min(33, one) : 28,
    goals: wide ? [132, 78, 34] : [116, 70, 32],
    tip: wide ? 184 : 161,
    next: wide ? 238 : 206,
    you: wide ? 292 : 284,
    past: wide ? [326, 350] : [322, 348],
  };
}

// ── 4 · Analytics: the week counts up, a star a day comes out, Claude writes a line about it ─────────────────────

export const WEEK = { come: 250, ask: 2700, think: 2900, written: 4400, end: 8400 };
export const WEEK_DONE = 41;

export function weekAt(t: number) {
  const q = Math.min(1, Math.max(0, (t - WEEK.come) / 900));
  return {
    shown: t >= WEEK.come,
    count: Math.round(WEEK_DONE * (1 - (1 - q) ** 3)),
    stars: t >= WEEK.come + 400,
    press: during(t, WEEK.ask, PRESS),
    summary: t >= WEEK.written ? "on" : t >= WEEK.think ? "wait" : "idle",
  };
}

/** The last sixteen weeks, a star a day from Monday down: 0 (nothing done) to 4 (the fullest days). */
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
  "3434234",
  "4122231",
];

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
