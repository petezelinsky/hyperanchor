import { addDays, dayDiff, parseYmd, startOfWeek, ymd, type WeekStart } from "./dates";
import type { DueKind, Goal, GoalStep, Task } from "./types";

/*
 * Goals, counted the same way everywhere: a goal moves by its steps (the tasks tied to it), a week at a time. Three
 * steps done make a full week; the AI, when asked to plan, fills a week up to that. A goal's card looks twelve weeks
 * back.
 */

/** A week with this many steps done is a full one. */
export const WEEK_STEPS = 3;
/** How many weeks a goal's card and its history look back. */
export const GOAL_WEEKS = 12;

/**
 * The first day of the week containing `day`, for weeks that start on `weekStart`. The server has no setting of its own,
 * so it is told; pages use `startOfWeek` from dates.ts, which follows the person's setting.
 */
export function weekOf(day: string, weekStart: WeekStart) {
  const d = parseYmd(day);
  return ymd(addDays(d, -((d.getDay() - weekStart + 7) % 7)));
}

/**
 * Whether a goal planned in `plannedWeek` is due a new plan in `week`. Weeks are told apart by six days, not seven, so
 * changing the day weeks start on (Sunday for Monday, a day's difference) never plans the same days twice.
 */
export function needsPlan(plannedWeek: string | null | undefined, week: string) {
  return !plannedWeek || plannedWeek <= ymd(addDays(parseYmd(week), -6));
}

/** The first day of the earliest week a goal's card draws: the page loads a goal's steps from here on. */
export const goalsFrom = (todayKey: string) => ymd(addDays(startOfWeek(parseYmd(todayKey)), -(GOAL_WEEKS - 1) * 7));

// ── By when ──

/** A deadline: none ("no rush"), or a day and how exactly it is meant. */
export type Due = { due: string | null; dueKind: DueKind | null };

const monthEnd = (y: number, m: number) => ymd(new Date(y, m + 1, 0));

/**
 * The stops of the "By when" slider, soonest first: no rush; around each of the months one, two, three, four and six
 * ahead; sometime next year. A month is kept as its last day, a year as its last day.
 */
export function dueStops(todayKey: string): Due[] {
  const t = parseYmd(todayKey);
  const y = t.getFullYear();
  const m = t.getMonth();
  return [
    { due: null, dueKind: null },
    ...[1, 2, 3, 4, 6].map((n) => ({ due: monthEnd(y, m + n), dueKind: "month" as const })),
    { due: `${y + 1}-12-31`, dueKind: "year" as const },
  ];
}

/** Where the slider stands for a deadline: its own stop, or (a day picked in the calendar, an older month) the first stop at or after it. */
export function stopOf(d: Due, todayKey: string) {
  if (!d.due) return 0;
  const stops = dueStops(todayKey);
  const own = stops.findIndex((s) => s.due === d.due && s.dueKind === d.dueKind);
  if (own >= 0) return own;
  if (d.dueKind === "year") return stops.length - 1;
  const at = stops.findIndex((s, i) => i > 0 && (s.due ?? "") >= (d.due ?? ""));
  return at < 0 ? stops.length - 1 : at;
}

// ── In what order ──

/**
 * Goals in progress, the most pressing first: by deadline, the soonest first (so the most overdue lead), then the ones
 * with no rush, as they were added. One rule, so a goal moves only when its deadline does. The Roadmap lays the road out
 * in the same order.
 */
export function byPriority(a: Goal, b: Goal) {
  if (a.due !== b.due) {
    if (!a.due) return 1;
    if (!b.due) return -1;
    return a.due < b.due ? -1 : 1;
  }
  return a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : a.id < b.id ? -1 : 1;
}

// ── Progress ──

export type GoalWeek = { start: string; done: number };

export type GoalProgress = {
  /** The weeks the goal has been going (twelve at most), oldest first, this week last, with the steps done in each. */
  weeks: GoalWeek[];
  /** Steps done in those weeks, and in all. */
  inWeeks: number;
  total: number;
  /** The steps done in those weeks, newest first. */
  done: Task[];
  /** The steps still to do, soonest first (ones left open on earlier days lead). */
  open: Task[];
};

const weekStartOf = (key: string) => startOfWeek(parseYmd(key));

/**
 * How a goal is going, from its steps (`steps`: every task tied to it that is loaded; the page loads them from
 * `goalsFrom(todayKey)` on, and `goal.doneBefore` counts the ones done before that).
 */
export function goalProgress(goal: Goal, steps: Task[], todayKey: string): GoalProgress {
  const thisWeek = weekStartOf(todayKey);
  const from = goalsFrom(todayKey);
  const done = steps
    .filter((t) => t.done && t.date >= from)
    .sort((a, b) => (a.date !== b.date ? (a.date < b.date ? 1 : -1) : a.updatedAt < b.updatedAt ? 1 : a.updatedAt > b.updatedAt ? -1 : 0));
  // The goal's first week: the one it was written down in, or that of its first step if that came earlier.
  const born = ymd(startOfWeek(new Date(goal.createdAt)));
  let start = born < from ? from : born;
  for (const t of done) {
    const w = ymd(weekStartOf(t.date));
    if (w < start) start = w;
  }
  const count = Math.min(GOAL_WEEKS, Math.max(1, Math.round(dayDiff(thisWeek, parseYmd(start)) / 7) + 1));
  const weeks: GoalWeek[] = Array.from({ length: count }, (_, i) => ({ start: ymd(addDays(thisWeek, (i - count + 1) * 7)), done: 0 }));
  for (const t of done) {
    // A step ticked ahead of its day counts now, in this week.
    const back = Math.round(dayDiff(thisWeek, weekStartOf(t.date)) / 7);
    weeks[Math.min(count - 1, Math.max(0, count - 1 - back))].done++;
  }
  const open = steps
    .filter((t) => !t.done)
    .sort((a, b) => (a.date !== b.date ? (a.date < b.date ? -1 : 1) : a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0));
  return { weeks, inWeeks: done.length, total: (goal.doneBefore ?? 0) + done.length, done, open };
}

/** What a day of this week holds for a goal: a step done, one planned, one the AI suggests, or nothing yet. */
export type DayMark = "done" | "plan" | "sug" | "";

/** This week, day by day, for a goal's steps and what the AI suggests for it. */
export function weekMarks(steps: Task[], suggested: GoalStep[], todayKey: string): { day: string; mark: DayMark; today: boolean }[] {
  const start = weekStartOf(todayKey);
  return Array.from({ length: 7 }, (_, i) => {
    const day = ymd(addDays(start, i));
    const mark: DayMark = steps.some((t) => t.date === day && t.done)
      ? "done"
      : steps.some((t) => t.date === day && !t.done)
        ? "plan"
        : suggested.some((s) => s.day === day)
          ? "sug"
          : "";
    return { day, mark, today: day === todayKey };
  });
}

/**
 * What a day's page offers from the goals: one step for a goal, never the whole week at once. Today that is the goal's
 * step for today; with none for today, the latest one from the days gone by that wasn't taken (it is for today now);
 * with none of those either, the nearest one ahead (it goes to its own day). Earlier ones no longer come up. A goal
 * whose step was added or waved away today rests until tomorrow (`rested`). A day ahead offers its own steps; a day
 * gone by offers none.
 */
export function stepsToOffer(steps: GoalStep[], selected: string, todayKey: string, rested: ReadonlySet<string>): GoalStep[] {
  if (selected < todayKey) return [];
  const pick = new Map<string, GoalStep>();
  for (const s of [...steps].sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0))) {
    const had = pick.get(s.goalId);
    if (selected > todayKey) {
      if (s.day === selected && !had) pick.set(s.goalId, s);
    } else if (rested.has(s.goalId)) {
      continue;
    } else if (s.day <= todayKey) {
      // The days go in order: each later step of the days gone by replaces the one before, and today's replaces those.
      if (!had || had.day < todayKey) pick.set(s.goalId, s);
    } else if (!had) {
      pick.set(s.goalId, s);
    }
  }
  return [...pick.values()].sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0));
}
