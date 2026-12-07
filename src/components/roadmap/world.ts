/*
 * The Roadmap's model: your days as one road. Ahead it runs up from where you stand, a strand for every goal, and each strand
 * leaves for its goal in turn. Behind you is what the days took: the road is as wide as the effort of what got done there
 * (a task's size, XS to XXL; a task nobody sized counts as S).
 *
 * Days are whole numbers here (days since 1 January 1970 on the calendar, no hours or time zones), so a moment can be a
 * fraction of one: 20.5 is the middle of day 20.
 */
import { dowIndex } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import { isSize } from "@/lib/sizes";
import { placeOf } from "@/lib/tasks";
import type { Goal, GoalStep, Task } from "@/lib/types";
import { dueShort, reachedOn } from "../goals/words";

export const clamp = (v: number, a: number, b: number) => (v < a ? a : v > b ? b : v);
/** 0 below a, 1 above b, and an S between. */
export const smooth = (a: number, b: number, x: number) => {
  const k = clamp((x - a) / (b - a), 0, 1);
  return k * k * (3 - 2 * k);
};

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

/** What became of a task: done; still open today; left open on a day behind you; planned for a day ahead. */
export type Kind = "done" | "open" | "left" | "plan";
export type Item = { task: Task; k: Kind; g: string | null; size: number | null; e: number; n: number };
export type Day = { n: number; list: Item[]; done: number; open: number; left: number; plan: number; E: number };

/** A goal ahead: its strand ends at `tip`, the end of its due day (or a little ahead of you, when that has passed). */
export type Strand = { g: string; name: string; tip: number; due: number | null; sub: string; late: boolean };
/** A goal reached: a disc on the road behind you, at the day it was reached. */
export type Reached = { g: string; name: string; tip: number; sub: string };
/** The next thing to do that leads to a goal: a task, or else a step Claude suggested. */
export type Next = { kind: "task"; item: Item } | { kind: "step"; step: GoalStep; n: number };
export type Stats = { done: number; open: number; left: number; plan: number; eff: number };

export type World = {
  T0: number;
  NOW: number;
  END: number;
  /** The end of the last goal ahead (or two months ahead when there is none). */
  last: number;
  /** Where you stand inside today: what is done lies behind you, what is left ahead. */
  nowT: number;
  day: (n: number) => Day;
  strands: Strand[];
  reached: Reached[];
  goals: Map<string, Goal>;
  next: Next | null;
  /** The nearest goal with a date still ahead. */
  dest: Strand | null;
  stats: (a: number, b: number) => Stats;
  /** What is planned for a goal, nearest first (open today, then ahead). */
  todo: (g: string, cap: number) => Item[];
  /** What was done for a goal, latest first. */
  steps: (g: string, cap: number) => Item[];
  count: (g: string) => { done: number; todo: number };
  /** Spread effort, cached per width of the spread (see draw.ts). */
  cache: Map<number, { e: Float64Array; ref: number }>;
};

const EMPTY_DAY = (n: number): Day => ({ n, list: [], done: 0, open: 0, left: 0, plan: 0, E: 0 });

export type WorldInput = { tasks: Record<string, Task>; goals: Goal[]; steps: GoalStep[]; todayKey: string };

export function buildWorld({ tasks, goals, steps, todayKey }: WorldInput): World {
  const NOW = dayNum(todayKey);
  const byId = new Map(goals.map((g) => [g.id, g] as const));
  const open = goals.filter((g) => !g.reachedAt);

  // ── the tasks, day by day
  const at = new Map<number, Task[]>();
  let first = NOW;
  for (const t of Object.values(tasks)) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(t.date)) continue;
    const n = dayNum(t.date);
    if (!Number.isFinite(n)) continue;
    let l = at.get(n);
    if (!l) at.set(n, (l = []));
    l.push(t);
    if (n < first) first = n;
  }

  // ── the goals you reached: on the road behind you, at their day
  const reachedDay = (g: Goal) => dayNum(localKey(g.reachedAt as string));
  const reachedGoals = goals.filter((g) => g.reachedAt).sort((a, b) => ((a.reachedAt as string) < (b.reachedAt as string) ? 1 : -1));
  for (const g of reachedGoals) first = Math.min(first, reachedDay(g));
  // The road starts with the first thing on it, at most two years back.
  const T0 = clamp(first, NOW - 730, NOW);

  // ── where you stand inside today: what is done lies behind you, what is left ahead, and both need room
  const todayTasks = at.get(NOW) ?? [];
  const tDone = todayTasks.filter((t) => t.done).length;
  const tOpen = todayTasks.length - tDone;
  const nowT = NOW + clamp((11 * tDone + 19) / (11 * (tDone + tOpen) + 38), 0.1, 0.9);

  // ── the goals ahead, nearest first. A goal whose day has passed stands just ahead of you; one with no date ("no rush")
  //    after the dated ones, two weeks apart, straight ahead at the end.
  const dated = open.filter((g) => g.due).sort((a, b) => ((a.due as string) < (b.due as string) ? -1 : a.due === b.due ? (a.createdAt < b.createdAt ? -1 : 1) : 1));
  const free = open.filter((g) => !g.due).sort((a, b) => (a.createdAt < b.createdAt ? -1 : 1));
  const strands: Strand[] = [];
  let prev = nowT + 1.5;
  for (const g of dated) {
    const due = dayNum(g.due as string);
    const tip = Math.max(due + 1, nowT + 2, prev + 0.5);
    const left = due - NOW;
    const when = left > 0 ? trn(left, "{n} day", "{n} days") : left === 0 ? tr("Today") : tr("Overdue");
    strands.push({ g: g.id, name: g.title, tip, due, sub: `${dueShort(g, todayKey)} · ${when}`, late: left < 0 });
    prev = tip;
  }
  let far = Math.max(prev, nowT + 21);
  for (const g of free) {
    far += 14;
    strands.push({ g: g.id, name: g.title, tip: far, due: null, sub: tr("No rush"), late: false });
  }
  const reached: Reached[] = reachedGoals.map((g) => ({
    g: g.id,
    name: g.title,
    tip: Math.min(reachedDay(g) + 1, nowT),
    sub: tr("Reached {date}", { date: reachedOn(g.reachedAt as string, todayKey) }),
  }));
  const last = strands.length ? Math.ceil(strands[strands.length - 1].tip) : NOW + 60;
  const END = last + 28;

  // ── the days from the start to the end, each with what it held
  const days: Day[] = [];
  for (let n = T0; n < END; n++) {
    const list: Item[] = (at.get(n) ?? [])
      .slice()
      .sort((a, b) => placeOf(a) - placeOf(b))
      .map((task) => {
        const size = isSize(task.size) ? task.size : null;
        const k: Kind = task.done ? "done" : n > NOW ? "plan" : n === NOW ? "open" : "left";
        return { task, k, g: task.goalId && byId.has(task.goalId) ? task.goalId : null, size, e: size ?? 1, n };
      });
    const o: Day = { n, list, done: 0, open: 0, left: 0, plan: 0, E: 0 };
    for (const t of list) {
      o[t.k]++;
      if (t.k === "done") o.E += t.e;
    }
    days.push(o);
  }
  const day = (n: number) => days[Math.floor(n) - T0] ?? EMPTY_DAY(Math.floor(n));

  const stats = (a: number, b: number): Stats => {
    const q: Stats = { done: 0, open: 0, left: 0, plan: 0, eff: 0 };
    for (let n = Math.max(Math.floor(a), T0); n < Math.min(b, END); n++) {
      const x = day(n);
      q.done += x.done;
      q.open += x.open;
      q.left += x.left;
      q.plan += x.plan;
      q.eff += x.E;
    }
    return q;
  };
  const todo = (g: string, cap: number) => {
    const out: Item[] = [];
    for (let n = NOW; n < END && out.length < cap; n++) for (const t of day(n).list) if (t.g === g && (t.k === "open" || t.k === "plan") && out.length < cap) out.push(t);
    return out;
  };
  const stepsOf = (g: string, cap: number) => {
    const out: Item[] = [];
    for (let n = END - 1; n >= T0 && out.length < cap; n--) {
      const l = day(n).list;
      for (let i = l.length - 1; i >= 0 && out.length < cap; i--) if (l[i].g === g && l[i].k === "done") out.push(l[i]);
    }
    return out;
  };
  const counts = new Map<string, { done: number; todo: number }>();
  for (const d of days)
    for (const t of d.list) {
      if (!t.g) continue;
      let c = counts.get(t.g);
      if (!c) counts.set(t.g, (c = { done: 0, todo: 0 }));
      if (t.k === "done") c.done++;
      else if (t.k !== "left") c.todo++;
    }
  const count = (g: string) => counts.get(g) ?? { done: 0, todo: 0 };

  // ── the next step: the nearest task ahead that leads to a goal still open; else the nearest step Claude suggested for one
  const openIds = new Set(open.map((g) => g.id));
  let next: Next | null = null;
  for (let n = NOW; n < END && !next; n++)
    for (const t of day(n).list)
      if (t.g && openIds.has(t.g) && (t.k === "open" || t.k === "plan")) {
        next = { kind: "task", item: t };
        break;
      }
  if (!next) {
    const s = steps
      .filter((x) => x.state === "new" && openIds.has(x.goalId) && /^\d{4}-\d{2}-\d{2}$/.test(x.day) && dayNum(x.day) >= NOW)
      .sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : 0))[0];
    if (s) next = { kind: "step", step: s, n: dayNum(s.day) };
  }

  return {
    T0,
    NOW,
    END,
    last,
    nowT,
    day,
    strands,
    reached,
    goals: byId,
    next,
    dest: strands.find((s) => s.due !== null && s.due > NOW) ?? null,
    stats,
    todo,
    steps: stepsOf,
    count,
    cache: new Map(),
  };
}

/** A moment in time (an ISO timestamp) → the day it fell on here. */
const localKey = (iso: string) => {
  const d = new Date(iso);
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
};

/* The day you are in takes the room its tasks need: close up it is taller than the other days, so today is never the
   crowded one. warp: how much taller, in days. S: a moment → its place on the stretched scale. back: the other way. */
export function warp(W: World, z: number) {
  const td = W.day(W.NOW);
  const n = td.done + td.open;
  return clamp((17 * (n + 38 / 11) + 14) / z - 1, 0, 1.2) * smooth(68, 88, z);
}
export const S = (W: World, t: number, e: number) => (!e || t <= W.NOW ? t : t >= W.NOW + 1 ? t + e : W.NOW + (t - W.NOW) * (1 + e));
export const back = (W: World, s: number, e: number) => (!e || s <= W.NOW ? s : s >= W.NOW + 1 + e ? s - e : W.NOW + (s - W.NOW) / (1 + e));
