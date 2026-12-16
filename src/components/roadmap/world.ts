/*
 * The Roadmap's model: every goal as a line of its own, from the day it was set to the day it is likely to be reached.
 * Behind today a line is what got done for its goal; ahead of it, the steps planned, the stretch where the plan runs out,
 * and what Claude sees coming in the way. A goal reached keeps its line behind today, ending where it was reached.
 *
 * Days are whole numbers here (days since 1 January 1970 on the calendar, no hours or time zones), so a moment can be a
 * fraction of one: 20.5 is the middle of day 20.
 */
import { dowIndex, ymd } from "@/lib/dates";
import { isSize, minutesToSize, sameTitle } from "@/lib/sizes";
import { placeOf } from "@/lib/tasks";
import type { Goal, Obstacle, Task } from "@/lib/types";

export const clamp = (v: number, a: number, b: number) => (v < a ? a : v > b ? b : v);

const DAY = 864e5;
const pad = (n: number) => String(n).padStart(2, "0");

/** "2026-12-07" → its day number. */
export const dayNum = (key: string) => {
  const [y, m, d] = key.split("-").map(Number);
  return Math.round(Date.UTC(y, m - 1, d) / DAY);
};
/** A day number → "2026-12-07". */
export const dayKey = (n: number) => {
  const d = new Date(Math.floor(n) * DAY);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
};
/** A day number → the local Date the date words in dates.ts take. */
export const dayDate = (n: number) => {
  const d = new Date(Math.floor(n) * DAY);
  return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
};
/** A day number → its year, month (1–12) and day of the month. */
export const ymdOf = (n: number) => {
  const d = new Date(Math.floor(n) * DAY);
  return { y: d.getUTCFullYear(), m: d.getUTCMonth() + 1, d: d.getUTCDate() };
};
/** The first day of a month (1–12; 13 is January of the next year). */
export const monthStart = (y: number, m: number) => Math.round(Date.UTC(y, m - 1, 1) / DAY);
/** The first day of the week a day is in (Monday or Sunday, as chosen in Settings). */
export const weekOf = (n: number) => Math.floor(n) - dowIndex(dayDate(n));
/** The day a moment (an ISO time) fell on, here. */
const dayOfTime = (iso: string) => dayNum(ymd(new Date(iso)));

/** What a task took, for the road behind you: its size (XS counts 0, XXL 5); one nobody sized counts as S. */
const effortOf = (t: Task) => (isSize(t.size) ? t.size : 1);

/** A step on the way to a goal: a task tied to it, or one Claude suggests (`task` null) for the stretch with no plan. */
export type Step = { key: string; title: string; n: number; size: number | null; done: boolean; task: Task | null };
/** What Claude sees coming on the way to a goal, at the day it is likely to start; `fix` is the task for its step, once there is one. */
export type Hurdle = { id: string; n: number; o: Obstacle; fix: Task | null };
/** A step Claude suggests for where a goal's plan runs out, as the server sends it. */
export type Idea = { title: string; day: string; minutes: number };

/**
 * A goal ahead. Its line runs from `made` (the day it was set, or its first step when that came before) to `end`, the
 * day it is likely to be reached: its date, or later when its plan runs past it (`late` days). A goal without a date
 * ends a couple of weeks past its last step, after the goals that have one.
 */
export type Ahead = {
  kind: "goal";
  id: string;
  goal: Goal;
  made: number;
  /** The day it is due; null for "no rush". */
  due: number | null;
  /** The day after it is due (a day or two ahead of today when that has passed). */
  tip: number;
  late: number;
  end: number;
  /** When it is likely to be reached, for a goal with a date. */
  eta: number | null;
  /** Its steps done, oldest first, and those ahead (today's open ones first), soonest first. */
  done: Step[];
  ahead: Step[];
  /** The stretch with nothing planned starts after this day (the last step, or today), when it is longer than a week. */
  gapFrom: number | null;
  hurdles: Hurdle[];
  /** Claude's steps for that stretch, while they are on offer. */
  ideas: Step[];
};
/** A goal reached: its line ends behind today, at the day it was reached (`n`). */
export type Reached = { kind: "reached"; id: string; goal: Goal; made: number; n: number; done: Step[] };
export type Line = Ahead | Reached;

/** A goal's line on the map, from `a` to `b`, in its column (`slot` 0 is the first to leave, at the right). */
export type Lane = { id: string; a: number; b: number; reached: boolean; slot: number };

/** A step ahead with its goal: the queue the next step comes from. */
export type Next = { step: Step; goal: Ahead };

export type World = {
  NOW: number;
  /** Where you stand: the middle of today. */
  nowT: number;
  /** Where the map's past begins, and where its future ends. */
  T0: number;
  END: number;
  /** The goals ahead, in the order of their lines: those with a date by date, then the rest by when they were set. */
  goals: Ahead[];
  /** The goals reached, the first reached first. */
  reached: Reached[];
  by: Map<string, Line>;
  lanes: Lane[];
  slots: number;
  /** Every step ahead, soonest first: the next one is first. */
  queue: Next[];
  /** What got done on a day (any task), in the day's order. */
  doneOn: (n: number) => Task[];
  /** What got done on a day and in a week (its first day), by size; and the fullest days and weeks, near enough. */
  dayEffort: (n: number) => number;
  weekEffort: (a: number) => number;
  ref: { day: number; week: number };
  /** A goal's steps done, week by week: from afar a line shows a dot a week. */
  weekly: (id: string) => { a: number; c: number }[];
};

const byDay = (p: Step, q: Step) => p.n - q.n || (p.task && q.task ? placeOf(p.task) - placeOf(q.task) : 0);

/** A number near the top of a list (the 95th in a hundred): what a full week or day is, without one odd one deciding. */
const top = (list: number[]) => {
  const s = list.filter((v) => v > 0).sort((p, q) => p - q);
  return s[Math.floor(s.length * 0.95)] || 1;
};

export function buildWorld({
  tasks,
  goals,
  obstacles,
  ideas,
  todayKey,
}: {
  tasks: Record<string, Task>;
  goals: Goal[];
  obstacles: Obstacle[];
  /** Claude's steps on offer for goals whose plan runs out, by goal. */
  ideas: ReadonlyMap<string, Idea[]>;
  todayKey: string;
}): World {
  const NOW = dayNum(todayKey);
  const nowT = NOW + 0.5;
  const done = new Map<number, Task[]>();
  const own = new Map<string, Task[]>();
  for (const t of Object.values(tasks)) {
    const n = dayNum(t.date);
    if (t.done && n <= NOW) done.set(n, [...(done.get(n) ?? []), t]);
    if (t.goalId) own.set(t.goalId, [...(own.get(t.goalId) ?? []), t]);
  }
  for (const list of done.values()) list.sort((p, q) => placeOf(p) - placeOf(q));

  // A step done ahead of its day counts as done today: what is done lies behind you.
  const step = (t: Task): Step => ({
    key: t.id,
    title: t.title,
    n: t.done ? Math.min(dayNum(t.date), NOW) : dayNum(t.date),
    size: isSize(t.size) ? t.size : null,
    done: t.done,
    task: t,
  });
  const stepsOf = (g: Goal) => {
    const list = own.get(g.id) ?? [];
    return {
      list,
      done: list.filter((t) => t.done).map(step).sort(byDay),
      // Open steps left on a day behind you belong to that day, not to the way ahead.
      ahead: list.filter((t) => !t.done && dayNum(t.date) >= NOW).map(step).sort(byDay),
    };
  };
  const madeOf = (g: Goal, first: Step | undefined) => Math.min(dayOfTime(g.createdAt), first?.n ?? Infinity, NOW);

  const open = goals.filter((g) => !g.reachedAt);
  const dated = open.filter((g) => g.due).sort((p, q) => dayNum(p.due!) - dayNum(q.due!) || p.createdAt.localeCompare(q.createdAt));
  const undated = open.filter((g) => !g.due).sort((p, q) => p.createdAt.localeCompare(q.createdAt));

  const make = (g: Goal, s: ReturnType<typeof stepsOf>, tip: number, due: number | null): Ahead => {
    const last = s.ahead.length ? s.ahead[s.ahead.length - 1].n : null;
    const from = last ?? NOW;
    // The plan stops more than a week before the goal: the rest of the way is open.
    const gapFrom = tip - 1 - from > 7 ? from : null;
    // Likely reached with its last step: on its date, unless the plan runs past it (or the date has passed already).
    const eta = due === null ? null : Math.max(due, last ?? due, due < NOW ? NOW : due);
    const hurdles = obstacles
      .filter((o) => o.goalId === g.id)
      .map((o) => {
        const want = sameTitle(o.step);
        return { id: o.id, n: dayNum(o.day), o, fix: (want && s.list.find((t) => sameTitle(t.title) === want)) || null };
      })
      .filter((h) => h.n > NOW && h.n < tip)
      .sort((p, q) => p.n - q.n);
    const offer = gapFrom === null ? [] : (ideas.get(g.id) ?? []);
    return {
      kind: "goal",
      id: g.id,
      goal: g,
      made: madeOf(g, s.done[0]),
      due,
      tip,
      late: due === null || eta === null ? 0 : eta - due,
      end: eta === null ? tip : Math.max(tip, eta + 1),
      eta,
      done: s.done,
      ahead: s.ahead,
      gapFrom,
      hurdles,
      ideas: offer.map((p, i) => ({ key: `idea:${i}`, title: p.title, n: dayNum(p.day), size: minutesToSize(p.minutes), done: false, task: null })),
    };
  };

  const ahead: Ahead[] = [];
  let prevEnd = nowT;
  for (const g of dated) {
    const due = dayNum(g.due!);
    const a = make(g, stepsOf(g), Math.max(due + 1, NOW + 2), due);
    ahead.push(a);
    prevEnd = Math.max(prevEnd, a.end);
  }
  for (const g of undated) {
    const s = stepsOf(g);
    const last = s.ahead.length ? s.ahead[s.ahead.length - 1].n : NOW;
    const a = make(g, s, Math.max(prevEnd + 14, last + 14), null);
    ahead.push(a);
    prevEnd = a.tip;
  }

  const reached: Reached[] = goals
    .filter((g) => g.reachedAt)
    .map((g) => {
      const n = Math.min(dayOfTime(g.reachedAt!), NOW);
      const list = stepsOf(g).done.filter((s) => s.n <= n);
      return { kind: "reached" as const, id: g.id, goal: g, made: Math.min(madeOf(g, list[0]), n), n, done: list };
    })
    .sort((p, q) => p.n - q.n || p.goal.reachedAt!.localeCompare(q.goal.reachedAt!));

  const by = new Map<string, Line>();
  for (const l of [...ahead, ...reached]) by.set(l.id, l);

  // A line for every goal, from the day it was set to the day it leaves the map. They stand side by side: the one that
  // leaves first at the right (slot 0), so a line turns off to its goal without crossing another. A line that starts
  // after another has left can stand in its place.
  const lanes: Lane[] = [
    ...reached.map((r) => ({ id: r.id, a: r.made, b: r.n + 0.5, reached: true, slot: 0 })),
    ...ahead.map((g) => ({ id: g.id, a: g.made, b: g.end, reached: false, slot: 0 })),
  ].sort((p, q) => p.b - q.b || p.a - q.a);
  let slots = 0;
  lanes.forEach((l, i) => {
    for (let j = 0; j < i; j++) if (lanes[j].b >= l.a) l.slot = Math.max(l.slot, lanes[j].slot + 1);
    slots = Math.max(slots, l.slot + 1);
  });

  const queue: Next[] = ahead.flatMap((g) => g.ahead.map((s) => ({ step: s, goal: g }))).sort((p, q) => byDay(p.step, q.step));

  // What the days behind you took, by size: for the marks beside the calendar.
  const dayEffort = new Map<number, number>();
  const weekEffort = new Map<number, number>();
  let first = NOW;
  for (const [n, list] of done) {
    const e = list.reduce((sum, t) => sum + effortOf(t), 0);
    dayEffort.set(n, e);
    weekEffort.set(weekOf(n), (weekEffort.get(weekOf(n)) ?? 0) + e);
    first = Math.min(first, n);
  }

  const weeks = new Map<string, { a: number; c: number }[]>();
  const weekly = (id: string) => {
    const kept = weeks.get(id);
    if (kept) return kept;
    const out: { a: number; c: number }[] = [];
    for (const s of by.get(id)?.done ?? []) {
      const a = weekOf(s.n);
      const last = out[out.length - 1];
      if (last && last.a === a) last.c++;
      else out.push({ a, c: 1 });
    }
    weeks.set(id, out);
    return out;
  };

  return {
    NOW,
    nowT,
    T0: Math.min(first, NOW - 7, ...lanes.map((l) => l.a)),
    END: prevEnd + 42,
    goals: ahead,
    reached,
    by,
    lanes,
    slots,
    queue,
    doneOn: (n) => done.get(n) ?? [],
    dayEffort: (n) => dayEffort.get(n) ?? 0,
    weekEffort: (a) => weekEffort.get(a) ?? 0,
    ref: { day: top([...dayEffort.values()]), week: top([...weekEffort.values()]) },
    weekly,
  };
}
