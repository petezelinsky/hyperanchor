/*
 * The Roadmap's model: every goal with its way, from the day it was set to the day it is likely to be reached. Behind
 * today is what got done for it; ahead, the steps planned, the stretches with nothing planned, the steps left on a day
 * gone by, and what is in the way. A goal reached stays behind, on the day it was reached.
 *
 * Days are whole numbers here (days since 1 January 1970 on the calendar, no hours or time zones).
 */
import { dowIndex, ymd } from "@/lib/dates";
import { goalsFrom } from "@/lib/goals";
import { sameTitle } from "@/lib/sizes";
import { placeOf } from "@/lib/tasks";
import type { Goal, Obstacle, Task } from "@/lib/types";
import { fullDays, ownSnags, usualDay, worthSaying, type Hurdle } from "./snags";

const DAY = 864e5;
const pad = (n: number) => String(n).padStart(2, "0");

/** "2026-12-07" → its day number. */
export const dayNum = (key: string) => {
  const [y, m, d] = key.split("-").map(Number);
  return Math.round(Date.UTC(y, m - 1, d) / DAY);
};
/** A day number → "2026-12-07". */
export const dayKey = (n: number) => {
  const d = new Date(n * DAY);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
};
/** A day number → the local Date the date words in dates.ts take. */
export const dayDate = (n: number) => {
  const d = new Date(n * DAY);
  return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
};
/** The first day of the week a day is in (Monday or Sunday, as chosen in Settings). */
export const weekOf = (n: number) => n - dowIndex(dayDate(n));
/** The day a moment (an ISO time) fell on, here. */
const dayOfTime = (iso: string) => dayNum(ymd(new Date(iso)));
/** The day a task counts on. One done ahead of its day was done on the day it was ticked, and stays there when its own day
 *  comes: what is done lies behind you, as it happened. */
const dayOf = (t: Task, NOW: number) => {
  const n = dayNum(t.date);
  return t.done ? Math.min(n, NOW, dayOfTime(t.updatedAt || t.createdAt)) : n;
};

/** A step on the way to a goal: a task tied to it, or one Claude suggests (`task` null) where nothing is planned. */
export type Step = { key: string; title: string; n: number; done: boolean; task: Task | null };
/** A step Claude suggests where a goal has nothing planned, as the server sends it. */
export type Idea = { title: string; day: string; minutes: number };
/** Days in a row with nothing planned for a goal, the first and the last. `end` null: a goal with no date, so no end. */
export type Stretch = { from: number; to: number | null };

/** A goal ahead, with everything known about the way to it. */
export type Ahead = {
  kind: "goal";
  id: string;
  goal: Goal;
  /** The day it is due; null for "no rush". */
  due: number | null;
  /** When it is likely to be reached: on its date, or later when its plan runs past it or the date has passed. */
  eta: number | null;
  /** How many days late that is (0: on time). */
  late: number;
  /** How many of its steps are done in all, also before the year that is loaded. */
  count: number;
  /** Its steps done, oldest first; those ahead (today's open ones too), soonest first; and the ones left on a day gone
   *  by, the latest first. */
  done: Step[];
  ahead: Step[];
  missed: Step[];
  /** The stretches of the way ahead with nothing planned, the nearest first: that one is the one to plan. */
  empty: Stretch[];
  /** What is in the way, soonest first: what Claude sees coming, and what the plan itself says (snags.ts). */
  hurdles: Hurdle[];
  /** Claude's steps for the nearest of them, while they are on offer. */
  ideas: (Step & { minutes: number })[];
};
/** A goal reached, on the day it was (`n`): its steps done, oldest first, and how many in all; and how many days after its
 *  date that was (less than 0: before it; null: it had none). */
export type Reached = { kind: "reached"; id: string; goal: Goal; n: number; done: Step[]; count: number; late: number | null };
export type Line = Ahead | Reached;

/** A step ahead with its goal: the queue the next step comes from. */
export type Next = { step: Step; goal: Ahead };

export type World = {
  /** Today. */
  NOW: number;
  /** The goals ahead, by their dates, the soonest first (one whose date has passed before them all); those with no date
   *  after them, by when they were set. */
  goals: Ahead[];
  /** The goals reached, the latest first. */
  reached: Reached[];
  by: Map<string, Line>;
  /** Every step ahead, soonest first: the next one is first. */
  queue: Next[];
  /** Every step left on a day gone by, the latest first. */
  missed: Next[];
  /** The step done last towards any goal ahead. */
  last: Next | null;
  /** The first day anything is known of. */
  first: number;
  /** What got done on a day (any task). */
  doneOn: (n: number) => Task[];
};

/** Days in a row without a step that make a stretch with nothing planned: two weeks between two steps, over a week from
 *  the last one to the goal's date. */
const BETWEEN = 14;
const LAST = 8;

/**
 * The stretches of a way with nothing planned, from tomorrow to its date (`due`; null: no date, the way goes on), given
 * the days its steps are on, in order: none past that date, though a step may stand later. (Once the date itself has
 * passed, up to the last step.) A goal with no step at all is empty from tomorrow on (today, when that is all there is),
 * and one whose date has passed gets a week.
 */
export function stretches(days: number[], NOW: number, due: number | null): Stretch[] {
  if (!days.length) {
    if (due === null) return [{ from: NOW + 1, to: null }];
    if (due === NOW) return [{ from: NOW, to: NOW }];
    return [{ from: NOW + 1, to: due < NOW ? NOW + 7 : due }];
  }
  const out: Stretch[] = [];
  let last = NOW;
  for (const n of days) {
    // (The one its date falls in ends there: below.)
    if (due !== null && due >= NOW && n > due) break;
    if (n - last - 1 >= BETWEEN) out.push({ from: last + 1, to: n - 1 });
    last = Math.max(last, n);
  }
  if (due === null) out.push({ from: last + 1, to: null });
  else if (due - last >= LAST) out.push({ from: last + 1, to: due });
  return out;
}

/** The days Claude is asked to plan: the nearest stretch with nothing planned, three weeks of it at most. */
export function daysToPlan(g: Ahead): { from: number; to: number } | null {
  const s = g.empty[0];
  return s ? { from: s.from, to: Math.min(s.to ?? Infinity, s.from + 20) } : null;
}

const NONE: ReadonlySet<string> = new Set();
/** No date: after every goal that has one. */
const FAR = Number.MAX_SAFE_INTEGER;
const byDay = (p: Step, q: Step) => p.n - q.n || (p.task && q.task ? placeOf(p.task) - placeOf(q.task) : 0);
/** Steps done, in the order they were: on one day, the one ticked last comes last. */
const byDone = (p: Step, q: Step) => p.n - q.n || p.task!.updatedAt.localeCompare(q.task!.updatedAt) || byDay(p, q);

export function buildWorld({
  tasks,
  goals,
  obstacles,
  ideas,
  todayKey,
  own: signs = false,
  hidden = NONE,
}: {
  tasks: Record<string, Task>;
  goals: Goal[];
  obstacles: Obstacle[];
  /** Claude's steps on offer, by goal. */
  ideas: ReadonlyMap<string, Idea[]>;
  todayKey: string;
  /** Whether what the plan itself says is in the way is looked for, and which of those the person waved away. */
  own?: boolean;
  hidden?: ReadonlySet<string>;
}): World {
  const NOW = dayNum(todayKey);
  const counted = goalsFrom(todayKey);
  const done = new Map<number, Task[]>();
  const open = new Map<number, Task[]>();
  const own = new Map<string, Task[]>();
  for (const t of Object.values(tasks)) {
    const n = dayOf(t, NOW);
    const days = t.done ? done : open;
    const day = days.get(n);
    if (day) day.push(t);
    else days.set(n, [t]);
    if (t.goalId) {
      const list = own.get(t.goalId);
      if (list) list.push(t);
      else own.set(t.goalId, [t]);
    }
  }

  const step = (t: Task): Step => ({
    key: t.id,
    title: t.title,
    n: dayOf(t, NOW),
    done: t.done,
    task: t,
  });

  /** A goal's steps done, oldest first, and how many in all, also before the year that is loaded. */
  const doneFor = (g: Goal) => {
    const list = (own.get(g.id) ?? []).filter((t) => t.done);
    return { done: list.map(step).sort(byDone), count: Math.max(list.length, (g.doneBefore ?? 0) + list.filter((t) => t.date >= counted).length) };
  };

  const full = signs ? fullDays(open, usualDay(done, NOW), new Map(goals.filter((g) => !g.reachedAt).map((g) => [g.id, g])), NOW, dayNum) : null;

  const make = (g: Goal): Ahead => {
    const list = own.get(g.id) ?? [];
    const open = list.filter((t) => !t.done).map(step).sort(byDay);
    const ahead = open.filter((s) => s.n >= NOW);
    const due = g.due ? dayNum(g.due) : null;
    const last = ahead.at(-1)?.n ?? null;
    // Likely reached with its last step: on its date, unless the plan runs past it (or the date has passed already).
    const eta = due === null ? null : Math.max(due, last ?? due, due < NOW ? NOW : due);
    const empty = stretches(
      ahead.map((s) => s.n),
      NOW,
      due,
    );
    // A step stays on offer until its day has gone by, or has one of the goal's own by now, or the goal's date comes before it.
    const taken = new Set(ahead.map((s) => s.n));
    const free = (n: number) => n >= NOW && (due === null || due < NOW || n <= due) && !taken.has(n);
    const offer = (ideas.get(g.id) ?? []).map((p) => ({ ...p, n: dayNum(p.day) })).filter((p) => free(p.n));
    const past = doneFor(g);
    const missed = open.filter((s) => s.n < NOW).reverse();
    // What Claude sees coming goes with the step it is about, to whatever day that is moved; once that step is done, or
    // the one that takes care of it, it is behind you.
    const seen = obstacles
      .filter((o) => o.goalId === g.id)
      .map((o): Hurdle => {
        const want = sameTitle(o.step);
        const about = (o.taskId && list.find((t) => t.id === o.taskId)) || null;
        const fix = (want && list.find((t) => sameTitle(t.title) === want)) || null;
        const n = about && !about.done ? dayNum(about.date) : dayNum(o.day);
        return {
          id: o.id,
          n,
          what: { by: "claude", o },
          step: about && step(about),
          fix: fix && step(fix),
          // The step round it comes a week before it.
          remedy: o.step ? { do: "add", title: o.step, n: Math.max(NOW, n - 7) } : null,
        };
      })
      .filter((h) => h.n > NOW && (eta === null || h.n <= eta) && !h.step?.done && !h.fix?.done);
    const plain = signs ? [...ownSnags({ id: g.id, due, since: dayOfTime(g.createdAt), done: past.done, ahead, missed }, NOW), ...(full?.has(g.id) ? [full.get(g.id)!] : [])].filter((h) => !hidden.has(h.id)) : [];
    return {
      kind: "goal",
      id: g.id,
      goal: g,
      due,
      eta,
      late: due === null || eta === null ? 0 : eta - due,
      ...past,
      ahead,
      missed,
      empty,
      hurdles: worthSaying([...plain, ...seen]),
      ideas: offer.map((p) => ({ key: `idea:${p.day}:${p.title}`, title: p.title, n: p.n, minutes: p.minutes, done: false, task: null })),
    };
  };

  const ahead = goals
    .filter((g) => !g.reachedAt)
    .map(make)
    .sort((p, q) => (p.due ?? FAR) - (q.due ?? FAR) || p.goal.createdAt.localeCompare(q.goal.createdAt) || (p.id < q.id ? -1 : 1));

  const reached: Reached[] = goals
    .filter((g) => g.reachedAt)
    .map((g): Reached => {
      const n = Math.min(dayOfTime(g.reachedAt!), NOW);
      return { kind: "reached", id: g.id, goal: g, n, ...doneFor(g), late: g.due ? n - dayNum(g.due) : null };
    })
    .sort((p, q) => q.n - p.n || q.goal.reachedAt!.localeCompare(p.goal.reachedAt!) || (p.id < q.id ? -1 : 1));

  const by = new Map<string, Line>();
  for (const l of [...ahead, ...reached]) by.set(l.id, l);

  const pairs = (of: (g: Ahead) => Step[]): Next[] => ahead.flatMap((g) => of(g).map((s) => ({ step: s, goal: g })));

  return {
    NOW,
    goals: ahead,
    reached,
    by,
    queue: pairs((g) => g.ahead).sort((p, q) => byDay(p.step, q.step)),
    missed: pairs((g) => g.missed).sort((p, q) => byDay(q.step, p.step)),
    last: pairs((g) => g.done.slice(-1)).sort((p, q) => byDone(q.step, p.step))[0] ?? null,
    first: Math.min(NOW, ...done.keys(), ...reached.map((r) => r.n)),
    doneOn: (n) => done.get(n) ?? [],
  };
}

/** What stands right behind you, line after line, the latest first: the step done last, the steps left on their days, and
 *  every goal reached later than one of those (the others stand by the weeks they were reached in). */
export function justBehind({ last, missed, reached }: Pick<World, "last" | "missed" | "reached">) {
  const lines: { what: "last" | "left"; n: number; at: string }[] = [];
  if (last) lines.push({ what: "last", n: last.step.n, at: last.step.task!.updatedAt });
  // (A step left on its day has no hour: whatever was reached that day comes after it.)
  if (missed.length) lines.push({ what: "left", n: missed[0].step.n, at: "~" });
  lines.sort((p, q) => q.n - p.n);
  let i = 0;
  return lines.flatMap(({ what, n, at }) => {
    const out: ("last" | "left" | "won")[] = [];
    for (; i < reached.length && (reached[i].n > n || (reached[i].n === n && reached[i].goal.reachedAt! > at)); i++) out.push("won");
    return [...out, what];
  });
}
