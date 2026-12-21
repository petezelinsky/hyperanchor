import type { Wish } from "./agent";
import { sameTitle, SIZES } from "./sizes";
import { dayNumber, habitKey, median, usualDay, type Past } from "./suggest";
import type { DueKind } from "./types";
import { clip, plain } from "./validate";

/*
 * What the agent knows about a person before it plans a day of theirs: everything they have done here, however long ago,
 * boiled down by plain code to about a page of text that Claude reads with the wish. What each coming day holds already,
 * how much such a day of theirs usually takes, the room that leaves and what is due on it; what they left open; what they
 * keep doing; their goals; their last days as they were; and whatever else in the whole history speaks of the same things
 * as the wish. No AI here, and nothing is kept: it is worked out afresh for each wish, so it is always as things are now.
 */

/** A task as the agent reads it. */
export type Row = { id: string; title: string; date: string; done: boolean; size: number | null; by: "me" | "ai" | null; goalId: string | null };
/** An open goal, and a step on offer for one. */
export type GoalRow = { id: string; title: string; note: string; due: string | null; dueKind: DueKind | null };
export type StepRow = { id: string; goalId: string; title: string; day: string };

/** Everything there is to go by: every task that was read (oldest first, the days ahead included), and the whole count. */
export type History = {
  notes: string;
  past: Row[];
  goals: GoalRow[];
  steps: StepRow[];
  count: { total: number; done: number; since: string | null };
};

/** What the agent goes by for one wish: the page Claude reads, and what the numbers on it stand for. */
export type Known = {
  text: string;
  today: string;
  /** The open tasks it may touch, as the page numbers them: [1] is the first. */
  tasks: Row[];
  /** What was left open on earlier days and still waits, each thing once, the latest first (the page may not show it all). */
  waiting: Row[];
  /** What the wish is about (`topicsOf`). */
  topics: string[];
  /** The goals it numbers, in order, and the steps on offer for them. */
  goals: GoalRow[];
  steps: StepRow[];
  past: Row[];
  /** The tasks it moved after an earlier wish, and the day each came from: one may go back there, past day or not. */
  from: ReadonlyMap<string, string>;
};

/** From this time on (the person's own) today is nearly over: plans begin with tomorrow, and today takes a thing or two when asked. */
export const EVENING = "18:00";
const EVENING_ROOM = 2;
/** How many days ahead are shown one by one: whatever today is, all of next week is among them. */
export const AHEAD_DAYS = 14;
/** The most tasks one plan is about, so that it is there within half a minute: more days than hold them are planned in parts. */
const PLAN_TASKS = 90;
/** The most of each thing it tells about: a page stays a page, whoever's history it is. */
const NUMBERED_MAX = 200;
const DAY_MAX = 20;
const DUE_MAX = 10;
const LATER_MAX = 80;
const OPEN_MAX = 30;
const OPEN_DAYS = 60;
const KEEPS_MAX = 24;
/** Of these, the most that aren't due soon: things they come back to now and then. */
const NOW_AND_THEN = 8;
/** The goals told about in full (the nearest deadlines), and how many are named at all. */
const GOALS_MAX = 8;
const GOALS_NAMED = 40;
const LAST_DAYS = 14;
const LAST_TITLES = 70;
const LIKE_MAX = 10;

export const dayKey = (n: number) => new Date(n * 86_400_000).toISOString().slice(0, 10);
/** 0 is Sunday (January 1, 1970 was a Thursday). */
const weekday = (n: number) => (((n + 4) % 7) + 7) % 7;
const SHORT = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const LONG = ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"];
/** A day as the page writes it, its weekday with it: the model never has to work one out. */
const named = (n: number) => `${SHORT[weekday(n)]} ${dayKey(n)}`;

/** One line, no longer than `max`. */
const cut = (s: string, max: number) => {
  const line = plain(s).replace(/\s+/g, " ").trim();
  return line.length > max ? `${clip(line, max - 1)}…` : line;
};

// ── Time away ──

/** The most weeks away that are looked past: after more than that a person starts anew. */
const AWAY_MAX = 13;

/**
 * Some weeks away (a holiday, or the app left alone for a while) don't end what a person keeps doing. Weeks with nothing in
 * them, or next to nothing (two things at the most), two or more in a row, are left out: gives the day a day gone by would
 * be on, had what came before them gone on till now, on the same weekday.
 */
function sinceAway(now: number, past: Past[]): (day: number) => number {
  const weeks: number[] = [];
  for (const t of past) {
    const d = dayNumber(t.date);
    if (d < now) {
      const w = Math.floor((now - 1 - d) / 7);
      weeks[w] = (weeks[w] ?? 0) + 1;
    }
  }
  const usual = median(weeks.slice(0, 26).filter((n) => n > 0));
  const quiet = (w: number) => (weeks[w] ?? 0) <= 2 && (weeks[w] ?? 0) * 4 < usual;
  /** The weeks left out after each week, counted from now back. */
  const away: number[] = [];
  let n = 0;
  for (let w = 0; w < weeks.length; ) {
    let end = w;
    while (end < weeks.length && quiet(end)) end++;
    // (more than a month of weeks that nearly all have something is a quieter life, not time away)
    const gone = end - w > 1 && (end - w <= 5 || weeks.slice(w, end).filter(Boolean).length * 2 <= end - w);
    do {
      away[w] = n;
      if (gone && n < AWAY_MAX) n++;
    } while (++w < end);
  }
  return (day) => (day < now ? day + 7 * away[Math.floor((now - 1 - day) / 7)] : day);
}

// ── How much a day of theirs holds ──

/**
 * How many tasks each weekday of theirs usually holds (0 is Sunday): the middle one of its last ten that had any, when there
 * are three of those and half of them come close to it. 0 for a weekday they leave empty: hardly one had anything in six
 * weeks or more, while three others or more have something as a rule; and for the weekend of someone newer, who has
 * something on the working days and never then. Other weekdays hold what any day of theirs does lately; null when there is
 * too little to go by.
 */
export function usualWeek(today: string, past: Past[]): (number | null)[] {
  const now = dayNumber(today);
  const at = sinceAway(now, past);
  const gone = past.filter((t) => t.date < today).map((t) => ({ ...t, date: dayKey(at(dayNumber(t.date))) }));
  const per = new Map<number, number>();
  for (const t of gone) {
    const d = dayNumber(t.date);
    if (d >= now - 70) per.set(d, (per.get(d) ?? 0) + 1);
  }
  const weeks = new Set([...per.keys()].map((d) => Math.floor((now - 1 - d) / 7))).size;
  const each = Array.from({ length: 7 }, (_, w) => [...per].filter(([d]) => weekday(d) === w).map(([, n]) => n));
  const often = (counts: number[]) => counts.length * 2 >= weeks;
  const regular = weeks >= 6 && each.filter(often).length >= 3;
  const works = weeks >= 2 && !each[0].length && !each[6].length && each.filter(often).length >= 4;
  const any = usualDay(today, gone) || null;
  return each.map((counts, w) => {
    if ((regular && counts.length * 4 < weeks) || (works && w % 6 === 0)) return 0;
    if (counts.length < 3) return any;
    const own = median(counts);
    const close = counts.filter((n) => Math.abs(n - own) <= Math.max(1, own * 0.3)).length;
    return close * 2 >= counts.length ? Math.round(own) : (any ?? Math.round(own));
  });
}

// ── What they keep doing ──

/**
 * Something they do again and again: its latest words, on how many days they had it, in what rhythm, and the last one. When
 * a number in it grows from one time to the next (or comes down), the last few of them.
 */
export type Keeps = { title: string; times: number; rhythm: string; last: string; grows?: string[] };

/** When something comes round: on weekdays of its own, once a month (the day it falls on next), or every so many days. */
type Rhythm = { weekdays: number[] } | { monthly: number } | { every: number };

/** How far back a rhythm of the week is read (weeks); a rhythm not kept for longer than this (days) is over. */
const RHYTHM_WEEKS = 6;
const RHYTHM_OVER = 15;
/** What began less than this ago (days), or was taken up again, is read day by day: week by week there is too little of it. */
const RHYTHM_NEW = 14;

/** The same day a month on (the 31st is a shorter month's last day). */
function monthOn(day: number) {
  const at = new Date(day * 86_400_000);
  const end = new Date(Date.UTC(at.getUTCFullYear(), at.getUTCMonth() + 2, 0)).getUTCDate();
  return Date.UTC(at.getUTCFullYear(), at.getUTCMonth() + 1, Math.min(at.getUTCDate(), end)) / 86_400_000;
}

const gapsOf = (days: number[]) => days.slice(-8).flatMap((d, i, of) => (i ? [d - of[i - 1]] : []));

/**
 * The rhythm of something done on these days (`real`, in order, none after `now`), as it is lately; null when there is none.
 * Time away is looked past (`at`: see sinceAway), but for what goes by the date.
 */
function rhythmOf(real: number[], now: number, at: (day: number) => number): Rhythm | null {
  if (real.length < 2) return null;
  // (after two times only when it was the same date: a month between two things done once says nothing)
  if (gapsOf(real).slice(-3).every((g) => g >= 26 && g <= 35) && (real.length > 2 || monthOn(real[0]) === real[1]))
    return now - real[real.length - 1] <= 40 ? { monthly: monthOn(real[real.length - 1]) } : null;
  const days = [...new Set(real.map(at))].sort((a, b) => a - b);
  const last = days[days.length - 1];
  const gaps = gapsOf(days);
  const near = (gap: number, usual: number) => Math.abs(gap - usual) <= Math.max(1, usual * 0.3);
  // Every other week: told apart first, as half of the weeks would do for a weekly thing.
  const fortnights = gaps.slice(-4).filter((g) => g >= 12 && g <= 16).length;
  if (gaps.length >= 3 && fortnights * 2 > Math.min(gaps.length, 4)) return now - last <= 22 ? { every: 14 } : null;

  const lately = days.filter((d) => d > now - RHYTHM_WEEKS * 7);
  // New, and on most days since: an everyday thing, or one of the working days when the weekends went by without it.
  if (lately.length >= 4 && now - lately[0] < RHYTHM_NEW && now - last <= 3) {
    const since = Array.from({ length: now - lately[0] }, (_, i) => lately[0] + i);
    const free = since.filter((d) => weekday(d) % 6 === 0);
    const most = (of: number[]) => of.filter((d) => lately.includes(d)).length >= of.length * 0.7;
    if (free.length > 1 && !free.some((d) => lately.includes(d)) && most(since.filter((d) => !free.includes(d)))) return { weekdays: [1, 2, 3, 4, 5] };
    if (most(since)) return { weekdays: [0, 1, 2, 3, 4, 5, 6] };
  }
  // Every so many days, steadily (the rarer it is, the more times it takes to tell), and not let go of since.
  const usual = Math.round(median(gaps));
  const steady = gaps.length >= (usual > 10 ? 3 : 2) && usual >= 2 && usual <= 31 && gaps.filter((g) => near(g, usual)).length >= gaps.length * 0.6;
  const every = steady && now - last <= usual * 1.5 + 1 ? { every: usual } : null;
  // The weekdays it was on in at least half of the last weeks (of its own weeks, for something newer), twice or more;
  // and most of its days are among them.
  if (now - last <= RHYTHM_OVER) {
    const before = days[days.length - lately.length - 1];
    const weeks = lately[0] - before <= 28 ? RHYTHM_WEEKS : Math.min(RHYTHM_WEEKS, Math.ceil((now - lately[0] + 1) / 7));
    const on = Array(7).fill(0) as number[];
    for (const d of lately) on[weekday(d)]++;
    const own = on.flatMap((n, w) => (n >= 2 && n * 2 >= weeks ? [w] : []));
    const hits = own.reduce((n, w) => n + on[w], 0);
    // (every other day is on each weekday half of the weeks, too: it goes by what fits better)
    const fits = (2 * hits) / (own.length * weeks + lately.length);
    const even = every && usual % 7 ? gaps.filter((g) => g === usual).length / gaps.length : 0;
    if (own.length && hits >= lately.length * 0.6 && fits >= even) return { weekdays: own };
  }
  return every;
}

/** A rhythm in words. */
function inWords(r: Rhythm | null) {
  if (!r) return "now and then";
  if ("monthly" in r) return "about once a month";
  if ("every" in r) return `every ${r.every} days or so`;
  const w = r.weekdays;
  if (w.length === 7) return "every day";
  if (w.join() === "1,2,3,4,5") return "on working days";
  return w.length > 4 ? "most days" : `on ${w.map((d) => LONG[d]).join(", ")}`;
}

/** The days of `days` (numbers, in order) something falls on, given the days it is on already, planned ones included. */
function dueOn(r: Rhythm, days: number[], has: ReadonlySet<number>): number[] {
  const now = days[0];
  if ("weekdays" in r) {
    const free = (d: number) => r.weekdays.includes(weekday(d)) && !has.has(d) && !moved.has(d);
    // Something of one to three days a week that is on another day close by, done or planned, was moved there from the nearest
    // of its own that is without it: put off as a rule, or else done early.
    const moved = new Set<number>();
    if (r.weekdays.length < 4)
      for (const d of [...has].filter((d) => d >= now - 2 && !r.weekdays.includes(weekday(d))).sort((a, b) => a - b)) {
        const from = [-1, 1, -2, 2].map((k) => d + k).find(free);
        if (from !== undefined) moved.add(from);
      }
    return days.filter(free);
  }
  const out: number[] = [];
  const latest = Math.max(...has);
  // (a few days late still counts: it is due today then)
  if ("monthly" in r) return latest < now && days.includes(Math.max(r.monthly, now)) ? [Math.max(r.monthly, now)] : [];
  for (let d = Math.max(latest + r.every, now); d <= days[days.length - 1]; d += r.every) if (!has.has(d)) out.push(d);
  return out;
}

/** One thing as it was written over time: its titles on each day it was on, the days it was done, and each time it had numbers. */
type Seen = { days: Map<number, string[]>; done: Set<number>; counted: Count[]; title: string; at: number };
/** The numbers in its title that time, in order. */
type Count = { d: number; list: number[]; done: boolean };

/** A number as a title has it: "40", "2,5", "10,000". What tells the time ("8:00") is none, nor is a part of "1.4.2". */
const NUMBER = /(?<![\d:]|\d[.,])(?:[1-9]\d{0,2}(?:[.,]\d{3})+|\d+(?:[.,]\d+)?)(?![\d:]|[.,]\d)/g;
const THOUSANDS = /^[1-9]\d{0,2}(?:[.,]\d{3})+$/;
const numbersIn = (title: string) => (title.match(NUMBER) ?? []).map((n) => Number(THOUSANDS.test(n) ? n.replace(/[.,]/g, "") : n.replace(",", ".")));
/** The Russian "times" goes by the number before it: «41 раз», «42 раза», «2,5 раза». */
export const timesInForm = (title: string) =>
  title.replace(/(\d+(?:[.,]\d+)?)(\s+)раза?(?!\p{L})/gu, (_, n: string, gap: string) => `${n}${gap}${/[.,]/.test(n) || /(?<!1)[234]$/.test(n) ? "раза" : "раз"}`);
/** The title with other numbers in it, written the way they were: "7,5" after "7", "11,000" after "10,000". */
function withNumbers(title: string, list: number[]) {
  let i = 0;
  if (list.length !== numbersIn(title).length) return title;
  return timesInForm(
    title.replace(NUMBER, (was) => {
      const point = was.match(/[.,]/)?.[0] ?? ".";
      const n = String(list[i++]);
      return THOUSANDS.test(was) ? n.replace(/\B(?=(?:\d{3})+$)/g, point) : n.replace(".", point);
    }),
  );
}

const two = (n: number) => String(n).padStart(2, "0");
/** The ways a date is written in a title: in numbers, or with the month's name in one of the app's languages. */
const DATES: ((at: Date) => string)[] = [
  ...["D.M.Y", "D/M/Y", "Y-M-D", "D.M", "D/M", "M.Y", "M/Y"].map(
    (form) => (at: Date) => form.replace("D", two(at.getUTCDate())).replace("M", two(at.getUTCMonth() + 1)).replace("Y", String(at.getUTCFullYear())),
  ),
  ...["en-US", "en-GB", "ru", "pl", "be"].flatMap((of) =>
    (["long", "short"] as const).map((month) => {
      const form = new Intl.DateTimeFormat(of, { day: "numeric", month, timeZone: "UTC" });
      return (at: Date) => form.format(at).replace(/\.$/, "");
    }),
  ),
];
/**
 * When a thing has the date of its day in the title each time ("Journal 18.12", "Report for December 18"; or of a day close
 * by, always as far from it): its title with the date of another day. Null when it has none.
 */
function datedAs({ days, done }: Seen, title: string): ((day: number) => string) | null {
  const last = [...days].filter(([d]) => done.has(d)).sort(([a], [b]) => a - b).slice(-3);
  if (last.length < 2 || !last.every(([, titles]) => titles.length === 1 && /\d/.test(titles[0]))) return null;
  const at = (day: number) => new Date(day * 86_400_000);
  for (const form of DATES)
    for (let k = 0; k < 15; k++) {
      const off = k % 2 ? (k + 1) / 2 : -k / 2;
      const split = ([d, [t]]: [number, string[]]) => t.split(new RegExp(`(?<!\\d)${form(at(d + off)).replace(/[.]/g, "\\.")}(?!\\d)`, "i"));
      const parts = last.map(split);
      if (parts.every((p) => p.length === 2)) return (day) => parts[parts.length - 1].join(form(at(day + off)));
    }
  return null;
}

/** Which of two counts comes first, by the first of their numbers that isn't the same. */
const differ = (a: Count, b: Count) => a.list.map((n, k) => n - (b.list[k] ?? n)).find((x) => x) ?? 0;
/** In the order they came; several on one day in the order they grow. */
function inOrder(counts: Count[]) {
  const list = [...counts].sort((a, b) => a.d - b.d);
  const way = Math.sign(list.length ? differ(list[list.length - 1], list[0]) : 0) || 1;
  return list.sort((a, b) => a.d - b.d || differ(a, b) * way);
}
/** The same way each time: up, or down. */
const oneWay = (list: number[]) => list[1] !== list[0] && list.every((n, i) => !i || Math.sign(n - list[i - 1]) === Math.sign(list[1] - list[0]));

/**
 * What they count is written a little differently from one time to the next ("Push-ups: 39", "40 push-ups in a row"): lately
 * the same words with some more around them are the same thing, when the number goes on from one to the other, and go under
 * the latest way it was put. (A unit and its homework aren't, nor are two kinds of push-ups, or a run and the long one.)
 */
function countedTogether(seen: Map<string, Seen>, now: number) {
  const counted = [...seen]
    .filter(([, s]) => s.at > now - RHYTHM_WEEKS * 7 && s.counted.length >= s.days.size)
    .map(([key, s]) => ({ key, s, words: [...new Set(key.split(" ").map(stem))] }))
    .filter((x) => x.words.length > 1)
    .sort((a, b) => a.words.length - b.words.length);
  const goesOn = (a: Seen, b: Seen) => {
    if ([...b.days.keys()].some((d) => a.days.has(d))) return false;
    const all = inOrder([...a.counted, ...b.counted].filter((c) => c.done));
    // (around the last time the one came after the other)
    const from = Math.min(all.findLastIndex((c) => a.counted.includes(c)), all.findLastIndex((c) => b.counted.includes(c)));
    const list = all.slice(Math.max(0, from - 2), from + 4).map((c) => c.list[0]);
    return from >= 0 && list.length > 2 && oneWay(list);
  };
  for (const [i, { key, s, words }] of counted.entries()) {
    const base = counted.slice(0, i).find((b) => seen.has(b.key) && b.words.every((w) => words.includes(w)) && goesOn(b.s, s))?.s;
    if (!base) continue;
    for (const [d, titles] of s.days) base.days.set(d, titles);
    for (const d of s.done) base.done.add(d);
    base.counted.push(...s.counted);
    if (s.at >= base.at) Object.assign(base, { title: s.title, at: s.at });
    seen.delete(key);
  }
}

/** The last few times something was done, and which of its numbers (by place) went on each time, up or down. Null when none did. */
type Growth = { lists: number[][]; places: number[] };
function growing({ counted }: Seen): Growth | null {
  const lists = inOrder(counted.filter((c) => c.done)).slice(-4).map((c) => c.list);
  if (lists.length < 3 || lists.some((list) => list.length !== lists[0].length)) return null;
  const places = lists[0].flatMap((_, k) => (oneWay(lists.map((list) => list[k])) ? [k] : []));
  return places.length ? { lists, places } : null;
}

/**
 * What a growing thing comes to on each of these days (in order), `times` a day: on by its step from the one before, a
 * planned one included, but not one they didn't get done, nor today's when it is `late` and it isn't there. Null when its
 * last two steps differ: the step can't be told. Nothing on a day after it is over (day 30 of 30, or down to nothing).
 */
function grownOn(days: number[], { counted, title }: Seen, { lists, places }: Growth, times: number, now: number, late: boolean): Map<number, string[]> | null {
  const [a, b, c] = lists.slice(-3);
  const step = c.map((n, k) => (places.includes(k) ? n - b[k] : 0));
  if (places.some((k) => Math.abs(b[k] - a[k] - step[k]) > 1e-6)) return null;
  // The number after "of" is where it ends ("day 29 of 30", «глава 3 из 12», "3/12").
  const parts = title.split(NUMBER);
  const ends = places.filter((k) => /^\s*(?:of|из|z|ze|з|са|\/)\s*$/i.test(parts[k + 1] ?? "") && !places.includes(k + 1));
  let all = inOrder(counted.filter((c) => c.done || c.d >= now));
  const out = new Map<number, string[]>();
  for (const day of days) {
    const titles: string[] = [];
    let list = all.findLast((c) => c.d < day)?.list;
    for (let i = 0; list && i < times; i++) {
      const next: number[] = list.map((n, k) => Math.round((n + (step[k] ?? 0)) * 100) / 100);
      if (places.some((k) => !(next[k] > 0)) || ends.some((k) => next[k] > next[k + 1])) break;
      titles.push(withNumbers(title, next));
      if (!late || day > now) all = [...all, { d: day, list: next, done: false }].sort((x, y) => x.d - y.d);
      list = next;
    }
    out.set(day, titles);
  }
  return out;
}

/**
 * What they keep doing, across the whole history (`keeps`: what is due soon first, then what they did most often), and
 * what falls on each of the coming `days` (`due`, by day: its title, with the number it comes to by then). Never what they
 * put down again and again and seldom do. `late`: the day is nearly over, and what isn't there today won't be.
 */
export function keepsDoing(today: string, days: string[], past: Past[], late = false): { keeps: Keeps[]; due: Map<string, string[]> } {
  const now = dayNumber(today);
  const at = sinceAway(now, past);
  const coming = days.map(dayNumber);
  const seen = new Map<string, Seen>();
  for (const t of past) {
    const key = habitKey(t.title);
    // (a few letters at least: a lone number or a letter doesn't say what it was)
    if (key.length < 3) continue;
    const d = dayNumber(t.date);
    const title = t.title.replace(/\s+/g, " ").trim();
    let s = seen.get(key);
    if (!s) seen.set(key, (s = { days: new Map(), done: new Set(), counted: [], title, at: d }));
    const on = s.days.get(d);
    if (!on) s.days.set(d, [title]);
    else if (!on.includes(title)) on.push(title);
    if (t.done) s.done.add(d);
    const list = numbersIn(title);
    if (list.length) s.counted.push({ d, list, done: t.done });
    if (d >= s.at) Object.assign(s, { title, at: d });
  }
  countedTogether(seen, now);

  const due = new Map<string, string[]>(days.map((day) => [day, []]));
  const kept: (Keeps & { soon: boolean; at: number })[] = [];
  for (const s of seen.values()) {
    const on = [...s.days.keys()].filter((d) => d <= now).sort((a, b) => a - b);
    if (on.length < 2 || (on.length >= 3 && s.done.size * 3 < on.length)) continue;
    const r = rhythmOf(on, now, at);
    const falls = r ? dueOn(r, coming, new Set(s.days.keys())) : [];
    const dated = datedAs(s, s.title);
    const growth = dated ? null : growing(s);
    /** Its titles on the last two of these days, when they are the same ones: the same few times a day, or at the same hour. */
    const same = (of: number[], alike = (a: string[], b: string[]) => a.length === b.length && a.every((x) => b.includes(x))) => {
      const [a, b] = of.slice(-2).map((d) => s.days.get(d)!);
      return b && alike(a, b) ? b : null;
    };
    const times = same(on, (a, b) => a.length === b.length)?.length ?? 1;
    const grown = growth && grownOn(falls, s, growth, times, now, late);
    let soon = false;
    for (const d of falls) {
      // ("Yoga 18:00" on Tuesdays, "Yoga 10:00" on Saturdays; "Pills 9:00" and "Pills 21:00" every day)
      const titles = dated ? [dated(d)] : (grown?.get(d) ?? (growth ? null : (same(on.filter((x) => weekday(x) === weekday(d))) ?? same(on))) ?? [s.title]);
      if (titles.length) soon = true;
      due.get(dayKey(d))?.push(...titles);
    }
    const last = on[on.length - 1];
    const grows = growth?.lists.map((list) => growth.places.map((k) => list[k]).join("–"));
    if (soon || on.length >= 3) kept.push({ title: s.title, times: on.length, rhythm: inWords(r), last: dayKey(last), ...(grows ? { grows } : {}), soon, at: last });
  }
  kept.sort((a, b) => b.times - a.times || b.at - a.at);
  const keeps = [...kept.filter((k) => k.soon), ...kept.filter((k) => !k.soon).slice(0, NOW_AND_THEN)]
    .slice(0, KEEPS_MAX)
    .map(({ soon: _, at: __, ...k }) => k);
  return { keeps, due };
}

// ── What else in the history speaks of the wish ──

/** The days of the week, as they are written in English, Russian, Polish and Belarusian. */
const WEEKDAYS = [
  "mondays?|tuesdays?|wednesdays?|thursdays?|fridays?|saturdays?|sundays?",
  "понедельн\\p{L}*|вторн\\p{L}*|сред[аеуы]|четверг\\p{L}*|пятниц\\p{L}*|суббот\\p{L}*|воскресен\\p{L}*",
  "poniedział\\p{L}*|wtor\\p{L}*|środ\\p{L}*|czwart\\p{L}*|piąt\\p{L}*|sobot\\p{L}*|niedziel\\p{L}*",
  "панядзел\\p{L}*|аўтор\\p{L}*|серад\\p{L}*|чацв\\p{L}*|пятніц\\p{L}*|субот\\p{L}*|нядзел\\p{L}*",
];
// The words of asking for a plan say nothing of what the day is about (in the same languages).
const ASKING = new RegExp(
  `^(?:${[
    ...WEEKDAYS,
    "plan|planning|planned|day|days|week|weeks|weekend|weekends|month|today|tomorrow|tonight|morning|evening|task|tasks|make|give|add|write|create|generate|please|light|lighter|easy|usual|like|last|next|this|that|these|those|rest|some|something|more|less|with|without|from|into|only|just|need|want|would|could|should|have|what|when|then|them|they|your|mine|also|about|after|before|until|till|through|end|whole|hey|hello|instead|every|each|the|and|for|not|but",
    "january|february|march|april|may|june|july|august|september|october|november|december",
    "план\\p{L}*|сплан\\p{L}*|заплан\\p{L}*|распл\\p{L}*|распиш\\p{L}*|день|дня|дней|дни|недел\\p{L}*|месяц\\p{L}*|сегодня\\p{L}*|завтра\\p{L}*|послезавтра|выходны[ехм]|выходными|утр\\p{L}*|вечер\\p{L}*|задач\\p{L}*|дела?|сдела\\p{L}*|дай|добав\\p{L}*|напиш\\p{L}*|созда\\p{L}*|сгенер\\p{L}*|накид\\p{L}*|пожалуйста|слушай|легк\\p{L}*|лёгк\\p{L}*|полегч\\p{L}*|обычн\\p{L}*|прошл\\p{L}*|следующ\\p{L}*|этот|эту|эти|этой|мне|мои|меня|чтобы|что|нибудь|только|хочу|нужн\\p{L}*|надо|можно|можешь|давай|ещё|еще|больше|меньше|вместо|кажд\\p{L}*|потом|после|перед|для|как|без|или|делать|составь\\p{L}*|конца|конце|остат\\p{L}*|остальн\\p{L}*|весь|всю|мой|мою|моей|моих|привет|спасибо",
    "январ[ьяе]|феврал[ьяе]|март[ае]?|апрел[ьяе]|ма[йяе]|июн[ьяе]|июл[ьяе]|август[ае]?|сентябр[ьяе]|октябр[ьяе]|ноябр[ьяе]|декабр[ьяе]",
    "zaplanuj\\p{L}*|dzień|dnia|dni|tydzień|tygodni\\p{L}*|miesiąc\\p{L}*|dziś|dzisiaj|dzisiejsz\\p{L}*|jutro|jutrzejsz\\p{L}*|pojutrze|rano|wieczor\\p{L}*|wieczór|zada\\p{L}*|zrób|dodaj|napisz|stwórz|wygeneruj|proszę|lekk\\p{L}*|lżej\\p{L}*|zwykł\\p{L}*|zwykle|ostatni\\p{L}*|następn\\p{L}*|tylko|chcę|więcej|mniej|zamiast|każd\\p{L}*|jak|dla|bez|rozplanuj\\p{L}*|ułóż|końca|reszt\\p{L}*|przyszł\\p{L}*|cały|całą|mój|moje|cześć",
    "stycze?ń|styczni[au]|luty|lut(?:ego|ym)|marzec|marc[au]|kwiecień|kwietni[au]|maj[au]?|czerwiec|czerwc[au]|lipiec|lipc[au]|sierpień|sierpni[au]|wrzesień|wrze[sś]ni[au]|październik[ua]?|listopad(?:a|zie)?|grudzień|grudni[au]",
    "дзень|дзён|дні|тыдзен\\p{L}*|тыдн\\p{L}*|сёння|сённяшн\\p{L}*|заўтра\\p{L}*|выхадны[яхм]|выхаднымі|раніц\\p{L}*|вечар\\p{L}*|зрабі|дадай|напішы|звычайн\\p{L}*|мінул\\p{L}*|наступн\\p{L}*|толькі|хачу|трэба|больш|менш|замест|кожн\\p{L}*|што|каб|складзі\\p{L}*|накідай|канца|рэшт\\p{L}*|увесь|усю|маіх|прывітанне",
    "студзен[ьяі]|люты|лют(?:ага|ым)|сакавік[аоу]?|красавік[аоу]?|маі|чэрвен[ьяі]|ліпен[ьяі]|жнівень|жніўн[яі]|верасень|верасн[яі]|кастрычнік[аоу]?|лістапад[аоу]?|лістападзе|снежань|снежн[яі]",
  ].join("|")})$`,
  "u",
);

/** The start of a word its other forms share ("тренировка", "тренировку"; "runs", "run"). A short word stands as it is. */
const stem = (w: string) => (w.length <= 3 ? w : w.slice(0, w.length - (w.length <= 5 ? 1 : w.length <= 8 ? 2 : 3)));

/** What a wish is about, as the starts of its words. */
export const topicsOf = (words: string) => [...new Set(sameTitle(words).split(" ").filter((w) => w.length > 2 && !ASKING.test(w)).map(stem))];

// Of those words, the ones that may be about what stands there already: less of it or none, other things instead, or from one
// day to another.
const SPARING =
  /^(?:light|lighter|easy|less|without|only|just|no|not|none|nothing|but|instead|легк\p{L}*|лёгк\p{L}*|полегч\p{L}*|только|меньше|вместо|без|не|нет|ничего|tylko|lekk\p{L}*|lżej\p{L}*|mniej|zamiast|bez|nie|nic|толькі|менш|замест|няма|нічога)$/u;
const FROM = /^(?:from|со?|из|ze?|od|з|са)$/u;

const TODAY = /^(?:today|tonight|сегодня|сегодняшн\p{L}*|dziś|dzisiaj|dzisiejsz\p{L}*|сёння|сённяшн\p{L}*)$/u;
const TOMORROW = /^(?:tomorrow|завтра|завтрашн\p{L}*|послезавтра|jutro|jutrzejsz\p{L}*|pojutrze|заўтра|заўтрашн\p{L}*|паслязаўтра)$/u;
const WEEKDAY = new RegExp(`^(?:${WEEKDAYS.join("|")})$`, "u");
const aDay = (w: string) => TODAY.test(w) || TOMORROW.test(w) || WEEKDAY.test(w);
const THIS_EVENING = /^(?:evening|вечер\p{L}*|wieczor\p{L}*|wieczór|вечар\p{L}*)$/u;
/** What makes a list of two days ("Friday and Saturday"), or one stretch of them ("Monday to Friday"). */
const AND = /^(?:and|or|и|или|і|й|або|i|oraz|lub|albo)$/u;
const TO = /^(?:to|till|until|through|по|до|do|па|да)$/u;
const PLANS = /^(?:plan|распл|сплан|заплан|план|распиш|zaplanuj|rozplanuj|складзі)\p{L}*$/u;
/** The rest: of a stretch of days when it is named, of the tasks when it isn't ("The rest tomorrow"). */
const REST = /^(?:rest|остальн\p{L}*|остат\p{L}*|reszt\p{L}*|рэшт\p{L}*)$/u;
const STRETCH = /^(?:weeks?|weekends?|days?|months?|недел\p{L}*|дня|дней|месяц\p{L}*|tygodni\p{L}*|dnia|dni|miesiąc\p{L}*|тыдн\p{L}*|дзён)$/u;

/** Whether a wish is about today, by its words. */
function namesToday(words: string) {
  const said = sameTitle(words).split(" ");
  return said.some((w) => TODAY.test(w)) || (said.some((w) => THIS_EVENING.test(w)) && !said.some(aDay));
}

/** A wish that only names the days to plan ("Plan next week"): it says nothing of what stands on them. */
export function asksOnly(words: string) {
  const said = sameTitle(words).split(" ");
  if (topicsOf(words).length || said.some((w) => SPARING.test(w))) return false;
  const days = said.flatMap((w, i) => (aDay(w) ? [i] : []));
  if (said.some((w) => REST.test(w)) && !said.some((w) => STRETCH.test(w)) && days.some((i) => !TODAY.test(said[i]))) return false;
  // Two days that are neither a list nor a stretch to plan: what is on the one goes to the other ("Today's tasks tomorrow").
  const plans = said.some((w) => PLANS.test(w));
  let stretch = false;
  for (const [n, i] of days.entries()) {
    const between = n ? said.slice(days[n - 1] + 1, i) : [];
    if (between.length === 1 && TO.test(between[0]) && plans) stretch = true;
    else if (between.length && !between.some((w) => AND.test(w))) return false;
  }
  return stretch || !said.some((w) => FROM.test(w));
}

/** What a title is about, whatever it counts and however the words by it are put ("41 раз", "42 раза"). */
export const thingOf = (title: string) => habitKey(title).split(" ").map(stem).join(" ");

/** How many of a wish's topics a title speaks of. */
export function speaksOf(topics: string[], title: string) {
  const has = sameTitle(title).split(" ");
  return topics.filter((s) => has.some((w) => (s.length <= 3 ? w === s : w.startsWith(s)))).length;
}

/** The tasks that speak of what the wish is about, the closest and the latest first, each title once. */
export function likeWish(words: string, past: Row[], most = LIKE_MAX): Row[] {
  const topics = topicsOf(words);
  if (!topics.length) return [];
  const found: { t: Row; score: number }[] = [];
  for (const t of past) {
    const score = speaksOf(topics, t.title);
    if (score) found.push({ t, score });
  }
  found.sort((a, b) => b.score - a.score || (a.t.date < b.t.date ? 1 : a.t.date > b.t.date ? -1 : 0));
  const seen = new Set<string>();
  const out: Row[] = [];
  for (const { t } of found) {
    const title = sameTitle(t.title);
    if (seen.has(title)) continue;
    seen.add(title);
    if (out.push(t) >= most) break;
  }
  return out;
}

// ── The page Claude reads ──

const deadline = (g: GoalRow) =>
  !g.due ? "no deadline" : g.dueKind === "year" ? `sometime in ${g.due.slice(0, 4)}` : g.dueKind === "month" ? `around ${g.due.slice(0, 7)}` : `by ${g.due}`;

/**
 * The page for a wish. Every date on it is written out with its weekday, and an open task has a number to call it by. (When
 * the wish only asks for a plan, what they put on a day ahead themselves has none: it is there to be seen, not touched.)
 */
export function knownFor(wish: Wish, { notes, past, goals, steps, count }: History): Known {
  const { today } = wish;
  const now = dayNumber(today);
  const days = Array.from({ length: AHEAD_DAYS }, (_, i) => dayKey(now + i));
  const end = days[days.length - 1];
  const usual = usualWeek(today, past);
  const late = !!wish.time && wish.time >= EVENING;
  const over = late && !namesToday(wish.words);
  const { keeps, due } = keepsDoing(today, days, past, over);

  const byDay = new Map<string, Row[]>();
  for (const t of past) {
    const on = byDay.get(t.date);
    if (on) on.push(t);
    else byDay.set(t.date, [t]);
  }

  const tasks: Row[] = [];
  const numbers = new Map<string, number>();
  /** An open task's number, given to it the first time it comes up (none, once the page is full). */
  const numberOf = (t: Row) => {
    if (!numbers.has(t.id) && tasks.length < NUMBERED_MAX) numbers.set(t.id, tasks.push(t));
    const n = numbers.get(t.id);
    return n ? `[${n}]` : "";
  };
  const line = (t: Row, number = true) => [number ? numberOf(t) : "", cut(t.title, 80), t.size === null ? "" : `(${SIZES[t.size]})`].filter(Boolean).join(" ");
  const on = (t: Row) => named(dayNumber(t.date));
  const own = new Set(wish.before.flatMap((b) => [...b.added, ...b.moved.map((m) => m.id)]));
  // (a day alone, after it asked something about what they wanted done, is the answer: "Friday")
  const asked = wish.before.at(-1);
  const only = asksOnly(wish.words) && !(asked?.said.includes("?") && !asksOnly(asked.words));
  /** One that stands on today or ahead. */
  const standing = (t: Row) => line(t, !only || own.has(t.id));

  // Each day ahead: the room it has, what is on it, and what is due.
  const ahead = days.map((day, i) => {
    const n = now + i;
    const all = byDay.get(day) ?? [];
    const open = all.filter((t) => !t.done);
    const done = all.filter((t) => t.done);
    const often = usual[weekday(n)];
    // (a light day is half of a usual one)
    const room = (of: number) => Math.min(Math.max(0, Math.round(of) - all.length), !i && late ? Math.round((EVENING_ROOM * of) / often!) : DAY_MAX);
    const holds = !i && over ? "nearly over" : !often ? "" : room(often) ? `room for ${room(often)}, light ${room(often / 2)}` : "full";
    const about = [i === 0 ? "today" : i === 1 ? "tomorrow" : "", often === null ? "" : often ? `usually ${often}` : "usually nothing", holds].filter(Boolean).join(", ");
    const has = [
      ...open.slice(0, DAY_MAX).map(standing),
      ...(open.length > DAY_MAX ? [`and ${open.length - DAY_MAX} more`] : []),
      ...(done.length ? [`done already: ${done.slice(0, DAY_MAX).map((t) => cut(t.title, 60)).join(", ")}`] : []),
    ];
    const falls = !i && over ? [] : (due.get(day) ?? []).slice(0, DUE_MAX).map((title) => cut(title, 80));
    return `${named(n)}${about ? ` (${about})` : ""}: ${has.length ? has.join("; ") : "nothing yet"}${falls.length ? ` | due, not there yet: ${falls.join("; ")}` : ""}`;
  });
  // Under the weeks as the person would call them, so that "next week" can't be taken for another one.
  const first = now - ((weekday(now) - wish.weekStart + 7) % 7);
  const weeks = ["This week:", "Next week:", "The week after next:"].flatMap((name, w) => {
    const of = ahead.filter((_, i) => Math.floor((now + i - first) / 7) === w);
    return of.length ? [name, ...of] : [];
  });
  const after = Array.from({ length: 4 }, (_, i) => `${named(first + 14 + i * 7)} to ${named(first + 20 + i * 7)}`);
  const inWeek = usual.reduce<number>((n, often) => n + (often ?? 4), 0);
  const atOnce = Math.max(7, Math.min(62, Math.floor((PLAN_TASKS * 7) / Math.max(1, inWeek))));

  // What was left open and still waits: each thing once, the latest first, and not what was done since on another day, or
  // stands on one from today on. (Told apart to the number: an invoice or a chapter done isn't the one before it.)
  const at = sinceAway(now, past);
  const later = new Set(past.filter((t) => t.date >= today).map((t) => sameTitle(t.title) || t.title));
  const waiting: Row[] = [];
  for (const t of past.filter((t) => t.date < today && at(dayNumber(t.date)) >= now - OPEN_DAYS).reverse()) {
    const thing = sameTitle(t.title) || t.title;
    if (!t.done && !later.has(thing)) waiting.push(t);
    later.add(thing);
  }
  const open = waiting.slice(0, OPEN_MAX).map((t) => `${line(t)}, since ${on(t)}`);
  if (waiting.length > OPEN_MAX) open.push(`and ${waiting.length - OPEN_MAX} older ones`);
  // What stands on the days after these, day by day.
  const beyond = past.filter((t) => !t.done && t.date > end);
  const further: string[] = [];
  beyond.slice(0, LATER_MAX).forEach((t, i) => {
    if (i && beyond[i - 1].date === t.date) further[further.length - 1] += `; ${standing(t)}`;
    else further.push(`${on(t)}: ${standing(t)}`);
  });
  if (beyond.length > LATER_MAX) further.push(`and ${beyond.length - LATER_MAX} more, up to ${on(beyond[beyond.length - 1])}`);

  // The last days that had anything, as they were, the latest first, until there is enough of them.
  const last: string[] = [];
  let titles = 0;
  let oldest = now;
  for (const day of [...byDay.keys()].filter((d) => d < today).reverse()) {
    if (last.length >= LAST_DAYS || titles >= LAST_TITLES) break;
    const all = byDay.get(day)!;
    const list = (of: Row[]) => of.slice(0, DAY_MAX).map((t) => cut(t.title, 70)).join("; ");
    const did = all.filter((t) => t.done);
    const left = all.filter((t) => !t.done);
    oldest = dayNumber(day);
    last.push(`${named(oldest)}: ${[did.length ? list(did) : "", left.length ? `not done: ${list(left)}` : ""].filter(Boolean).join("; ")}`);
    titles += all.length;
  }

  // The nearest deadline first; the goals without one after, as they were written down. (After the first few, only named.)
  const near = [...goals].sort((a, b) => ((a.due ?? "9999") < (b.due ?? "9999") ? -1 : (a.due ?? "9999") > (b.due ?? "9999") ? 1 : 0)).slice(0, GOALS_NAMED);
  const aims = near.map((g, i) => {
    if (i >= GOALS_MAX) return `${i + 1}. ${cut(g.title, 140)} (${deadline(g)})`;
    const all = past.filter((t) => t.goalId === g.id);
    const did = all.filter((t) => t.done);
    const next = all.filter((t) => !t.done && (t.date >= today || numbers.has(t.id))).slice(0, DAY_MAX);
    const offered = steps.filter((s) => s.goalId === g.id);
    const latest = did.slice(-3).reverse();
    return [
      `${i + 1}. ${cut(g.title, 140)} (${deadline(g)})`,
      g.note ? `their note: ${cut(g.note, 200)}` : "",
      did.length ? `${did.length} ${did.length === 1 ? "step" : "steps"} done, the latest: ${latest.map((t) => `${cut(t.title, 60)} (${t.date})`).join(", ")}` : "no steps done yet",
      next.length ? `open steps: ${next.map((t) => (numbers.has(t.id) ? numberOf(t) : `${cut(t.title, 60)} (${t.date})`)).join(", ")}` : "",
      offered.length ? `steps on offer: ${offered.map((s) => `${cut(s.title, 80)} (${s.day})`).join(", ")}` : "",
    ]
      .filter(Boolean)
      .join("; ");
  });

  // What speaks of the wish on the days this page doesn't show. (An open one gets a number: it can be brought back.)
  const like = likeWish(
    wish.words,
    past.filter((t) => (dayNumber(t.date) < oldest || t.date > end) && !numbers.has(t.id)),
  ).map((t) => `${on(t)}: ${t.done ? cut(t.title, 80) : line(t)}`);

  // What it did for the wishes before: the tasks that are still there and still open.
  const stands = new Map(past.filter((t) => !t.done).map((t) => [t.id, t]));
  const called = (ids: string[]) =>
    ids
      .map((id) => stands.get(id))
      .map((t) => (t ? numberOf(t) : ""))
      .filter(Boolean);
  const before = wish.before.map((b) => {
    const added = called(b.added);
    const moved = b.moved.flatMap((m) => called([m.id]).map((n) => `${n} from ${named(dayNumber(m.from))}`));
    return [
      `They asked: “${cut(b.words, 300)}”`,
      b.said ? `You said: “${cut(b.said, 300)}”` : "",
      added.length ? `You added ${added.join(" ")}` : "",
      moved.length ? `You moved ${moved.join(", ")}` : "",
    ]
      .filter(Boolean)
      .join("\n");
  });

  const part = (name: string, lines: string[]) => (lines.length ? `<${name}>\n${lines.join("\n")}\n</${name}>` : "");
  const kept = count.total
    ? `They have written ${count.total} ${count.total === 1 ? "task" : "tasks"} here${count.since ? ` since ${count.since}` : ""} and done ${count.done} of them.`
    : "They have written no tasks here yet.";
  const text = [
    `Now: ${named(now)}${wish.time ? `, ${wish.time}` : ""}. Their week starts on ${wish.weekStart === 0 ? "Sunday" : "Monday"}. ${kept}`,
    part("keeps_doing", keeps.map((k) => `- ${cut(k.title, 80)}: ${k.times} times, ${k.rhythm}, last ${named(dayNumber(k.last))}${k.grows ? `; its number, one time after another: ${k.grows.join(", ")}` : ""}`)),
    part("goals", aims),
    part("last_days", last),
    part("same_words_in_the_history", like),
    // (the days it fills come next to the wish: what is copied from them is copied right)
    part("open_from_earlier_days", open),
    part("days_ahead", [...weeks, `The weeks after next week: ${after.join(", ")}`, `One plan holds up to ${atOnce} days of theirs.`]),
    part("further_ahead", further),
    part("told_you_to_remember", notes ? [cut(notes, 300)] : []),
    part("just_before", before),
    `<request>\n${wish.words}\n</request>`,
  ]
    .filter(Boolean)
    .join("\n\n");

  // (moved twice: the day it was on at first)
  const from = new Map(wish.before.flatMap((b) => b.moved.map((m) => [m.id, m.from] as const)).reverse());
  return { text, today, tasks, waiting, topics: topicsOf(wish.words), goals: near, steps, past, from };
}
