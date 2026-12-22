/*
 * What is in the way to a goal by the person's own plan: a day with far more on it than they get done, steps after the
 * goal's date, more steps than there is time for, a goal nothing was done for in weeks. Nothing is asked of Claude here.
 * Each is counted from the tasks and says what was counted, has one way round it, and is gone once it is no longer so.
 */
import { placeOf } from "@/lib/tasks";
import type { Goal, Obstacle, Task } from "@/lib/types";
import type { Step } from "./world";

/** The one thing to do about it: a step to add, a step to move, or another date for the goal. */
export type Remedy = { do: "add"; title: string; n: number } | { do: "move"; task: Task; n: number } | { do: "due"; n: number };

export type Snag =
  /** Claude saw it coming. */
  | { by: "claude"; o: Obstacle }
  /** So many tasks on one day, and so many are done on a usual one. */
  | { by: "full"; count: number; usual: number }
  /** So many steps after the goal's date. */
  | { by: "past"; count: number }
  /** So many steps left, and so many done in the last four weeks. */
  | { by: "pace"; left: number; done: number }
  /** Nothing done since that day, and the next step only on that one. */
  | { by: "quiet"; last: number; next: number };

/** Something in the way, at the day it is likely to start (`NOW`: it is here already, so it has no place ahead). `step`:
 *  the one it is about; `fix`: the one that takes care of it, once it is planned. */
export type Hurdle = { id: string; n: number; what: Snag; step: Step | null; fix: Step | null; remedy: Remedy | null };

/** How far back a person's own pace is read, in days. */
const BACK = 28;

/** How many tasks a person gets done on a day they do any (null: there is too little to tell by). */
export function usualDay(done: ReadonlyMap<number, Task[]>, NOW: number): number | null {
  const counts: number[] = [];
  for (let n = NOW - BACK; n < NOW; n++) {
    const list = done.get(n);
    if (list?.length) counts.push(list.length);
  }
  if (counts.length < 5) return null;
  counts.sort((a, b) => a - b);
  return counts[Math.floor(counts.length / 2)];
}

/** Far more than usual: not one or two over. */
const tooMany = (count: number, usual: number) => count >= 5 && count >= Math.max(usual + 3, Math.ceil(usual * 1.7));
/** How far ahead days are looked at: later ones will still change. */
const SOON = 21;

/**
 * The days ahead with far more on them than usual. Each is said once, by the goal whose step comes last that day: that
 * one can move, to the nearest day with room for it (not past its goal's date).
 */
export function fullDays(open: ReadonlyMap<number, Task[]>, usual: number | null, goals: ReadonlyMap<string, Goal>, NOW: number, dayNum: (key: string) => number): Map<string, Hurdle> {
  const out = new Map<string, Hurdle>();
  if (usual === null) return out;
  const on = (n: number) => open.get(n)?.length ?? 0;
  for (let n = NOW + 1; n <= NOW + SOON; n++) {
    const list = open.get(n);
    if (!list || !tooMany(list.length, usual)) continue;
    const task = [...list].sort((p, q) => placeOf(q) - placeOf(p)).find((t) => t.goalId && goals.has(t.goalId) && !out.has(t.goalId));
    if (!task) continue;
    const due = goals.get(task.goalId!)!.due;
    const last = due ? dayNum(due) : Infinity;
    const to = [1, -1, 2, -2, 3, -3, 4, 5, 6].map((d) => n + d).find((d) => d > NOW && d <= last && on(d) + 1 <= Math.max(usual, 1));
    if (to === undefined) continue;
    out.set(task.goalId!, {
      id: `own:full:${task.goalId}:${task.date}`,
      n,
      what: { by: "full", count: list.length, usual },
      step: { key: task.id, title: task.title, n, done: false, task },
      fix: null,
      remedy: { do: "move", task, n: to },
    });
  }
  return out;
}

/** What a goal's own steps say. `since`: the day it was set. */
export function ownSnags(g: { id: string; due: number | null; since: number; done: Step[]; ahead: Step[]; missed: Step[] }, NOW: number): Hurdle[] {
  const { id, due, since, done, ahead, missed } = g;
  const out: Hurdle[] = [];
  const own = (by: string, at: number, n: number, what: Snag, remedy: Remedy | null, step: Step | null = null) => out.push({ id: `own:${by}:${id}:${at}`, n, what, step, fix: null, remedy });

  if (due !== null && due > NOW) {
    const past = ahead.filter((s) => s.n > due);
    const lately = done.filter((s) => s.n > NOW - BACK).length;
    const span = Math.min(BACK, NOW - since);
    const left = ahead.length + missed.length;
    // At the pace of the last weeks: said only when the date is clearly out of reach, by a week at least.
    const need = lately ? Math.ceil((left * span) / lately) : 0;
    if (past.length) own("past", due, due, { by: "past", count: past.length }, { do: "due", n: past[past.length - 1].n });
    else if (left >= 3 && lately >= 2 && span >= 14 && need > (due - NOW) * 1.35 && need - (due - NOW) >= 7) own("pace", due, due, { by: "pace", left, done: lately }, { do: "due", n: NOW + need });
  }

  const last = done.at(-1);
  const next = ahead[0];
  if (last && next && NOW - last.n >= 14 && next.n - NOW >= 4) own("quiet", last.n, NOW, { by: "quiet", last: last.n, next: next.n }, { do: "move", task: next.task!, n: NOW }, next);
  return out;
}

/** The most a goal has at once: more would only be noise. */
const MOST = 3;
/** What counts most comes first: the goal's date, then the nearest day, then what Claude sees. */
const WEIGHT = { past: 0, pace: 0, full: 1, claude: 2, quiet: 3 };

/** The ones worth showing, soonest first; those with a step planned for them don't count. */
export function worthSaying(list: Hurdle[]): Hurdle[] {
  const open = list.filter((h) => !h.fix).sort((p, q) => WEIGHT[p.what.by] - WEIGHT[q.what.by] || p.n - q.n);
  const kept = new Set(open.slice(0, MOST));
  return list.filter((h) => h.fix || kept.has(h)).sort((p, q) => p.n - q.n);
}
