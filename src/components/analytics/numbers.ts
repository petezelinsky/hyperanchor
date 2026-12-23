import { addDays, dayDiff, parseYmd, startOfWeek, ymd } from "@/lib/dates";
import { SIZES, sizeOf } from "@/lib/sizes";
import { periodBounds, type Period } from "@/lib/stats";
import type { Task } from "@/lib/types";

/**
 * The numbers of the Analytics page, worked out from the tasks alone (no words: the page writes those). A period is a
 * week, a month or a year; its bars are its days, or a year's months. Days before the person's first task are not
 * theirs to be measured on ("before you started"), and a day still running (today) is not a result yet: what it already
 * has counts, what it doesn't have yet is not held against it.
 */

/** What some days hold. */
export type Tally = {
  /** Tasks done. */
  done: number;
  /** Not done, on days up to today: left open (still open, today). */
  open: number;
  /** Not done, on days after today: planned. */
  planned: number;
  /** The sizes of the done tasks that have one, added up (XS counts 0, XXL 5). */
  effort: number;
  /** Done tasks that have a size, and how many of each, XS to XXL. */
  sized: number;
  levels: number[];
  /** Days gone by since the first one (today among them once something is done on it), and those with something done. */
  days: number;
  active: number;
};

/** Where some days stand: over before the person's first one, gone by, running now (today is among them), or ahead. */
export type When = "before" | "past" | "now" | "ahead";

/** A bar of the chart: a day, or a month of the year. */
export type Unit = {
  /** The first day. */
  key: string;
  start: Date;
  end: Date;
  when: When;
  tally: Tally;
};

/** A day in the rhythm: 0 (nothing done) to 4 (8 tasks or more); null when it is ahead or before the first one. */
export type Star = Unit & { level: number | null };

/**
 * How the period compares with the one before it: over before the first day ("early"), the person's first one, or their
 * first whole one (the first day is somewhere in the one before it), only just begun ("new": nothing to hold against each
 * other yet), or so many tasks more or fewer: against the same days of the last one while it runs ("now"), against the
 * whole of it once it is over ("before").
 */
export type Versus = { kind: "early" | "first" | "whole" | "new" } | { kind: "now" | "before"; diff: number };

export type Page = {
  view: Period;
  start: Date;
  end: Date;
  /** The period on screen is the one running now. */
  current: boolean;
  total: Tally;
  /** What the period before it holds. */
  previous: Tally;
  versus: Versus;
  /** Done per bar (a day; a month, for a year) over the bars gone by, the one still running aside; null: none has yet. */
  pace: number | null;
  /** Tasks left open on the days gone by (today aside). */
  leftOpen: number;
  units: Unit[];
  /** The chart's scale: what its full height stands for, and the step between its lines. */
  scale: { top: number; step: number };
  /** Sixteen weeks, a star a day; the week a month begins in carries its number (0 to 11). */
  rhythm: { month: number | null; days: Star[] }[];
};

/** Tasks done in a day → a star's step: none, 1–2, 3–4, 5–7, 8 or more. */
const STEPS = [0, 1, 3, 5, 8];
export const RHYTHM_WEEKS = 16;

const empty = (): Tally => ({ done: 0, open: 0, planned: 0, effort: 0, sized: 0, levels: SIZES.map(() => 0), days: 0, active: 0 });

function add(to: Tally, t: Tally) {
  to.done += t.done;
  to.open += t.open;
  to.planned += t.planned;
  to.effort += t.effort;
  to.sized += t.sized;
  for (let i = 0; i < to.levels.length; i++) to.levels[i] += t.levels[i];
  to.days += t.days;
  to.active += t.active;
}

/**
 * The chart's scale: the fullest bar stands as tall as the chart (a day of one or two tasks doesn't), and the step
 * between the lines leaves four of them at most.
 */
export function chartScale(most: number) {
  const top = Math.max(4, most);
  const steps = [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000];
  return { top, step: steps.find((s) => top / s <= 4) ?? 10 ** Math.ceil(Math.log10(top / 4)) };
}

/** Days `from` to `to` (both included), one by one; none when `to` comes first. */
export function* days(from: Date, to: Date) {
  for (let d = from; d <= to; d = addDays(d, 1)) yield d;
}

const earlier = (a: Date, b: Date) => (a < b ? a : b);

/** The first of the sixteen weeks of the rhythm: they end with the period, or with today while it runs. */
const rhythmStart = (end: Date, today: Date) => addDays(startOfWeek(earlier(end, today)), -7 * (RHYTHM_WEEKS - 1));

/** What Analytics needs loaded for a period: itself, the one before it, and the rhythm's sixteen whole weeks. */
export function analyticsRange(view: Period, offset: number, todayKey: string): [string, string] {
  const { end } = periodBounds(view, offset, todayKey);
  const prev = periodBounds(view, offset - 1, todayKey);
  const from = rhythmStart(end, parseYmd(todayKey));
  const last = addDays(from, 7 * RHYTHM_WEEKS - 1);
  return [ymd(earlier(from, prev.start)), ymd(last > end ? last : end)];
}

/**
 * Reads a person's tasks into numbers, a day at a time (each day once). `firstDay` is their first day with a task (null:
 * none yet, so today is their first); `byDate` gives a day's tasks.
 */
export function reading(todayKey: string, firstDay: string | null, byDate: (key: string) => Task[]) {
  const joined = firstDay && firstDay < todayKey ? firstDay : todayKey;
  const first = parseYmd(joined);
  const today = parseYmd(todayKey);

  const memo = new Map<string, Tally>();
  const day = (d: Date): Tally => {
    const key = ymd(d);
    const had = memo.get(key);
    if (had) return had;
    const t = empty();
    for (const task of byDate(key)) {
      if (task.done) {
        t.done += 1;
        const size = sizeOf(task);
        if (size !== null) {
          t.effort += size;
          t.sized += 1;
          t.levels[size] += 1;
        }
      } else if (key > todayKey) t.planned += 1;
      else t.open += 1;
    }
    if (key >= joined && (key < todayKey || (key === todayKey && t.done > 0))) {
      t.days = 1;
      if (t.done) t.active = 1;
    }
    memo.set(key, t);
    return t;
  };
  const count = (from: Date, to: Date) => {
    const t = empty();
    for (const d of days(from, to)) add(t, day(d));
    return t;
  };
  const unit = (start: Date, end = start): Unit => ({
    key: ymd(start),
    start,
    end,
    when: end < first ? "before" : end < today ? "past" : start <= today ? "now" : "ahead",
    tally: count(start, end),
  });
  const star = (d: Date): Star => {
    const u = unit(d);
    return { ...u, level: u.when === "before" || u.when === "ahead" ? null : STEPS.findLastIndex((n) => u.tally.done >= n) };
  };
  return { first, today, day, count, unit, star };
}

/** The done tasks of some days that are of one size, the latest first. */
export function doneOfSize(size: number, from: Date, to: Date, byDate: (key: string) => Task[]): Task[] {
  return Array.from(days(from, to), (d) => byDate(ymd(d)).filter((t) => t.done && sizeOf(t) === size))
    .reverse()
    .flat();
}

/**
 * The page's numbers for a period. `firstDay` is the person's first day with a task (null: none yet, so today is their
 * first); `byDate` gives a day's tasks.
 */
export function analytics(view: Period, offset: number, todayKey: string, firstDay: string | null, byDate: (key: string) => Task[]): Page {
  const { first, today, day, count, unit, star } = reading(todayKey, firstDay, byDate);
  const yesterday = addDays(today, -1);

  const b = periodBounds(view, offset, todayKey);
  const prev = periodBounds(view, offset - 1, todayKey);
  const current = b.start <= today && today <= b.end;
  const total = count(b.start, b.end);
  const previous = count(prev.start, prev.end);

  // One plain comparison. While the period runs, its days gone by stand against the same days of the last one, and today
  // counts only once it is ahead of its own day there (still running, it isn't behind yet). Over, whole against whole.
  let versus: Versus;
  if (b.end < first) versus = { kind: "early" };
  else if (prev.end < first) versus = { kind: "first" };
  else if (prev.start < first) versus = { kind: "whole" };
  else if (current) {
    const same = addDays(prev.start, dayDiff(today, b.start));
    const gone = count(b.start, yesterday).done - count(prev.start, earlier(addDays(same, -1), prev.end)).done;
    const lead = day(today).done - (same <= prev.end ? day(same).done : 0);
    versus = same <= prev.start && lead < 0 ? { kind: "new" } : { kind: "now", diff: gone + Math.max(0, lead) };
  } else versus = { kind: "before", diff: total.done - previous.done };

  // The bars: the days of a week or a month, the months of a year.
  const year = b.start.getFullYear();
  const units =
    view === "year" ? Array.from({ length: 12 }, (_, m) => unit(new Date(year, m, 1), new Date(year, m + 1, 0))) : Array.from(days(b.start, b.end), (d) => unit(d));
  const past = units.filter((u) => u.when === "past");
  // (A first month of a few days says little of what a month is: it is left out once there are whole ones.)
  const whole = past.filter((u) => u.start >= first);
  const paced = whole.length ? whole : past;
  const pace = paced.length ? paced.reduce((n, u) => n + u.tally.done, 0) / paced.length : null;
  const most = Math.max(...units.map(({ tally: t }) => t.done + t.open + t.planned));

  // The rhythm. The week a month begins in carries its name; the first week, its own month's (unless a name follows
  // too closely).
  const from = rhythmStart(b.end, today);
  const rhythm = Array.from({ length: RHYTHM_WEEKS }, (_, w) => {
    const start = addDays(from, 7 * w);
    const last = addDays(start, 6);
    return {
      month: last.getDate() <= 7 ? last.getMonth() : w === 0 ? start.getMonth() : null,
      days: Array.from(days(start, last), star),
    };
  });
  if (rhythm[1].month !== null || rhythm[2].month !== null) rhythm[0].month = null;

  return {
    view,
    start: b.start,
    end: b.end,
    current,
    total,
    previous,
    versus,
    pace,
    leftOpen: count(b.start, earlier(b.end, yesterday)).open,
    units,
    scale: chartScale(most),
    rhythm,
  };
}
