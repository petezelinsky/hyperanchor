import { addDays, dayDiff, parseYmd, startOfWeek, ymd } from "@/lib/dates";
import { SIZES, sizeOf } from "@/lib/sizes";
import { periodBounds, type Period } from "@/lib/stats";
import type { Task } from "@/lib/types";

/**
 * The numbers of the Analytics page, worked out from the tasks alone (no words: the page writes those). A period is a
 * week, a month or a year; its bars are its days, or a year's months. Days before the person's first task are not
 * theirs to be measured on ("before you started"), and a day still running (today) is not a result yet.
 */

/** The periods Analytics shows. */
export type View = "week" | "month" | "year";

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
  /** Done tasks that have a size. */
  sized: number;
  /** Of those, the ones Claude sized. */
  byAi: number;
  /** Done tasks per size, XS to XXL. */
  levels: number[];
  /** Days gone by (from the first day, through today), and those with something done. */
  days: number;
  active: number;
};

export type Unit = {
  /** The first day (a year's bar: the month's first day). */
  key: string;
  start: Date;
  end: Date;
  /** Today is in it. */
  now: boolean;
  /** Over before today. */
  past: boolean;
  /** Not begun yet. */
  future: boolean;
  /** Over before the person's first day. */
  before: boolean;
  tally: Tally;
};

export type Cell = {
  key: string;
  date: Date;
  done: number;
  /** 0 (nothing done) to 4 (8 or more); null for a day still ahead or before the first one. */
  level: number | null;
  /** Ahead (null level), or before the first day. */
  ahead: boolean;
  today: boolean;
};

/** How the period compares: over before the first day ("early"), the first period, or against the one before. */
export type Versus = { kind: "early" } | { kind: "first" } | { kind: "now" | "before"; diff: number };

export type Page = {
  view: View;
  start: Date;
  end: Date;
  /** The period on screen is the one running now. */
  current: boolean;
  total: Tally;
  versus: Versus;
  /** Done per day (a year: per week) over the days gone by, today aside while it runs; null: no day to count yet. */
  pace: number | null;
  /** Tasks left open on the days gone by (today aside). */
  leftOpen: number;
  units: Unit[];
  /** The chart's scale: its top line and the step between lines. */
  scale: { top: number; step: number };
  /** Done per bar over the bars gone by; 0: none gone by yet. */
  avg: number;
  rhythm: { weeks: { month: number | null; cells: Cell[] }[] };
};

/** Tasks done in a day → a step of gray: none, 1–2, 3–4, 5–7, 8 or more. */
const SHADE = [0, 1, 3, 5, 8];
export const RHYTHM_WEEKS = 16;

const empty = (): Tally => ({ done: 0, open: 0, planned: 0, effort: 0, sized: 0, byAi: 0, levels: SIZES.map(() => 0), days: 0, active: 0 });

function add(to: Tally, t: Tally) {
  to.done += t.done;
  to.open += t.open;
  to.planned += t.planned;
  to.effort += t.effort;
  to.sized += t.sized;
  to.byAi += t.byAi;
  for (let i = 0; i < to.levels.length; i++) to.levels[i] += t.levels[i];
  to.days += t.days;
  to.active += t.active;
}

/** A top for the scale and a step: three or four lines. */
export function niceScale(most: number) {
  const steps = [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000];
  for (const s of steps) if (Math.ceil(most / s) <= 4) return { top: Math.max(s, Math.ceil(most / s) * s), step: s };
  const s = Math.pow(10, Math.ceil(Math.log10(most / 4)));
  return { top: Math.ceil(most / s) * s, step: s };
}

/** The first day of the period `d` is in. */
function periodStart(view: View, d: Date) {
  if (view === "week") return startOfWeek(d);
  if (view === "month") return new Date(d.getFullYear(), d.getMonth(), 1);
  return new Date(d.getFullYear(), 0, 1);
}

/** Days `from` to `to` (both included), one by one. */
function* days(from: Date, to: Date) {
  for (let d = from; d <= to; d = addDays(d, 1)) yield d;
}

/** What Analytics needs loaded for a period: the rhythm's sixteen weeks before it, through the end of the period. */
export function analyticsRange(period: Period, offset: number, todayKey: string): [string, string] {
  const view: View = period === "day" ? "week" : period;
  const b = periodBounds(view, offset, todayKey);
  const prev = periodBounds(view, offset - 1, todayKey);
  const today = parseYmd(todayKey);
  const end = b.end < today ? b.end : today;
  const first = addDays(startOfWeek(end), -7 * (RHYTHM_WEEKS - 1));
  return [ymd(first < prev.start ? first : prev.start), ymd(b.end)];
}

/**
 * The page's numbers for a period. `firstDay` is the person's first day with a task (null: none yet, so today is their
 * first); `byDate` gives a day's tasks.
 */
export function analytics(view: View, offset: number, todayKey: string, firstDay: string | null, byDate: (key: string) => Task[]): Page {
  const joined = firstDay && firstDay < todayKey ? firstDay : todayKey;
  const memo = new Map<string, Tally>();

  const day = (d: Date): Tally => {
    const key = ymd(d);
    const had = memo.get(key);
    if (had) return had;
    const t = empty();
    if (key <= todayKey && key >= joined) t.days = 1;
    for (const task of byDate(key)) {
      if (task.done) {
        t.done += 1;
        const s = sizeOf(task);
        if (s !== null) {
          t.effort += s;
          t.sized += 1;
          t.levels[s] += 1;
          if (task.sizeBy === "ai") t.byAi += 1;
        }
      } else if (key > todayKey) t.planned += 1;
      else t.open += 1;
    }
    if (t.days && t.done) t.active = 1;
    memo.set(key, t);
    return t;
  };
  const count = (from: Date, to: Date) => {
    const t = empty();
    for (const d of days(from, to)) add(t, day(d));
    return t;
  };

  const today = parseYmd(todayKey);
  const yesterday = addDays(today, -1);
  const b = periodBounds(view, offset, todayKey);
  const current = b.start <= today && today <= b.end;
  const total = count(b.start, b.end);

  // One plain comparison: as far into the previous period as today is into this one, or the whole of it.
  const prev = periodBounds(view, offset - 1, todayKey);
  const first = parseYmd(joined);
  let versus: Versus;
  if (b.end < first) versus = { kind: "early" };
  else if (prev.start < periodStart(view, first)) versus = { kind: "first" };
  else if (current) {
    const same = addDays(prev.start, dayDiff(today, b.start));
    versus = { kind: "now", diff: total.done - count(prev.start, same < prev.end ? same : prev.end).done };
  } else versus = { kind: "before", diff: total.done - count(prev.start, prev.end).done };

  // The pace, the days left open: over the days gone by, today aside while it runs.
  const settled = current ? (b.start <= yesterday ? count(b.start, yesterday) : empty()) : total;
  const pace = !settled.days ? null : view === "year" ? settled.done / Math.max(1, settled.days / 7) : settled.done / settled.days;
  const leftOpen = b.start > yesterday ? 0 : current ? settled.open : count(b.start, b.end < yesterday ? b.end : yesterday).open;

  // The bars: the days of a week or a month, the months of a year.
  const spans: [Date, Date][] =
    view === "year"
      ? Array.from({ length: 12 }, (_, m) => [new Date(b.start.getFullYear(), m, 1), new Date(b.start.getFullYear(), m + 1, 0)])
      : [...days(b.start, b.end)].map((d) => [d, d]);
  const units: Unit[] = spans.map(([start, end]) => ({
    key: ymd(start),
    start,
    end,
    now: start <= today && today <= end,
    past: end < today,
    future: start > today,
    before: end < first,
    tally: count(start, end),
  }));
  const most = Math.max(0, ...units.map((u) => u.tally.done + u.tally.open + u.tally.planned));
  const gone = units.filter((u) => u.past && !u.before);
  const avg = gone.length ? gone.reduce((n, u) => n + u.tally.done, 0) / gone.length : 0;

  // The rhythm: the sixteen weeks up to the end of the period (or today), a square a day.
  const until = b.end < today ? b.end : today;
  const from = addDays(startOfWeek(until), -7 * (RHYTHM_WEEKS - 1));
  const weeks: Page["rhythm"]["weeks"] = [];
  for (let w = 0; w < RHYTHM_WEEKS; w++) {
    const start = addDays(from, 7 * w);
    const last = addDays(start, 6);
    // The week a month begins in carries its name; the first week, its own month's (unless a name follows too closely).
    const month = w === 0 ? start.getMonth() : last.getDate() <= 7 ? last.getMonth() : null;
    if (w > 0 && w <= 2 && month !== null) weeks[0].month = null;
    const cells: Cell[] = [...days(start, last)].map((d) => {
      const key = ymd(d);
      const ahead = key > todayKey || key < joined;
      const done = ahead ? 0 : day(d).done;
      const level = SHADE.reduce((l, min, i) => (done >= min ? i : l), 0);
      return { key, date: d, done, level: ahead ? null : level, ahead, today: key === todayKey };
    });
    weeks.push({ month, cells });
  }

  return { view, start: b.start, end: b.end, current, total, versus, pace, leftOpen, units, scale: niceScale(most), avg, rhythm: { weeks } };
}
