/*
 * What the panel says about what is open: a goal ahead (when it is likely to be reached, then what needs you: where its
 * plan runs out, what is ahead by date with anything in the way, and what is done), a goal reached, or a week behind you.
 */
import { formatLong } from "@/lib/dates";
import { num, tr, trn } from "@/lib/i18n";
import { sizeOf } from "@/lib/sizes";
import { dueLong } from "../goals/words";
import type { Sel } from "./geometry";
import type { Plan } from "./usePlans";
import { foreOf, goalName, relDay, shortDay, weekOfWork, weekSpan } from "./words";
import { dayDate, dayNum, weekOf, type Ahead, type Hurdle, type Line, type Step, type World } from "./world";

/** A row of the list: a heading, a task (a step), something in the way, or the rest of a long list. */
export type Row =
  | { kind: "head"; key: string; t: string; n: string }
  | { kind: "task"; key: string; t: string; meta: string; done: boolean; size: number | null }
  | { kind: "obstacle"; key: string; h: Hurdle; when: string; fix: string }
  | { kind: "more"; key: string; t: string };

/** A week of a goal: the steps done and planned in it, whether it is this week, open, or has something in the way. */
export type Bar = { a: number; d: number; p: number; now: boolean; gap: boolean; ob: boolean };

/** Where a goal's plan runs out, and Claude's steps for it while they are on offer. */
export type Gap = { t: string; sub: string; ideas: Extract<Row, { kind: "task" }>[] };

export type PanelWords = {
  over: string;
  title: string;
  sum: string;
  /** When a goal with a date is likely to be reached. */
  fore: { t: string; late: boolean } | null;
  why: string;
  strip: { bars: Bar[]; from: string; mid: string; to: string } | null;
  gap: Gap | null;
  rows: Row[];
  empty: string;
  /** The arrows' names: from goal to goal, or from week to week. */
  prev: string;
  next: string;
};

const DONE_SHOWN = 6;
const REACHED_SHOWN = 12;

const taskRow = (s: Step, meta: string): Extract<Row, { kind: "task" }> => ({
  kind: "task",
  key: `s:${s.key}`,
  t: s.title || tr("Untitled"),
  meta,
  done: s.done,
  size: s.size,
});

/** Done, the newest first: a few, and how many more. */
function doneRows(list: Step[], shown: number, NOW: number): Row[] {
  if (!list.length) return [];
  const rows: Row[] = [{ kind: "head", key: "h:done", t: tr("Done"), n: num(list.length) }];
  for (const s of list.slice(-shown).reverse()) rows.push(taskRow(s, shortDay(s.n, NOW)));
  if (list.length > shown) rows.push({ kind: "more", key: "more", t: trn(list.length - shown, "and {n} more", "and {n} more") });
  return rows;
}

/** The goal week by week, from the week it was set to the week it ends. */
function bars(W: World, line: Line, to: number): Bar[] {
  const out: Bar[] = [];
  const g = line.kind === "goal" ? line : null;
  const count = (list: { n: number }[], a: number) => list.reduce((c, s) => c + (s.n >= a && s.n < a + 7 ? 1 : 0), 0);
  for (let a = weekOf(line.made); a <= to; a += 7) {
    const p = g ? count(g.ahead, a) : 0;
    out.push({
      a,
      d: count(line.done, a),
      p,
      now: W.NOW >= a && W.NOW < a + 7,
      gap: !!g && g.gapFrom !== null && a + 6 > g.gapFrom && a + 6 >= W.NOW && !p,
      ob: !!g && count(g.hurdles, a) > 0,
    });
  }
  return out;
}

/** The stretch with nothing planned: since when, and what Claude has to say about it. */
function gapOf(g: Ahead, NOW: number, plan: Plan | undefined): Gap | null {
  if (g.gapFrom === null) return null;
  const t = g.ahead.length ? tr("Nothing planned after {date}", { date: shortDay(g.gapFrom, NOW) }) : tr("Nothing planned yet");
  if (plan?.phase === "offer" && g.ideas.length)
    return {
      t,
      sub:
        g.due === null
          ? trn(g.ideas.length, "Claude suggests {n} step for the next weeks", "Claude suggests {n} steps for the next weeks")
          : trn(g.ideas.length, "Claude suggests {n} step for the last weeks", "Claude suggests {n} steps for the last weeks"),
      ideas: g.ideas.map((s) => taskRow(s, relDay(s.n, NOW))),
    };
  if (plan?.phase === "error") return { t, sub: tr(plan.problem), ideas: [] };
  const weeks = Math.max(1, Math.round((g.tip - 1 - g.gapFrom) / 7));
  return {
    t,
    sub: g.due === null ? tr("No date, so no rush. A few steps keep it moving.") : trn(weeks, "{n} week left without a step", "{n} weeks left without a step"),
    ideas: [],
  };
}

/** What is due, in words: "By January 20 · 36 days left", "Around June · 197 days left", "No date · no rush". */
function dueSum(g: Ahead, todayKey: string, NOW: number) {
  if (g.due === null) return `${tr("No date")} · ${tr("no rush")}`;
  const left = g.due - NOW;
  return `${dueLong(g.goal, todayKey)} · ${left > 0 ? trn(left, "{n} day left", "{n} days left") : left === 0 ? tr("Due today") : tr("Overdue")}`;
}

/** The order the arrows go in: the goals ahead, then the goals reached, the latest first. */
export const goalOrder = (W: World) => [...W.goals, ...[...W.reached].reverse()].map((l) => l.id);

/** Everything the panel says about what is open (null when it is gone). */
export function panelOf(W: World, sel: Sel, todayKey: string, plan: Plan | undefined): PanelWords | null {
  const NOW = W.NOW;
  if (sel.kind === "week") {
    const q = weekOfWork(W, sel.a);
    const rows: Row[] = [];
    for (const d of q.days) {
      rows.push({ kind: "head", key: `h:${d.n}`, t: formatLong(dayDate(d.n)), n: num(d.tasks.length) });
      for (const t of d.tasks)
        rows.push({ kind: "task", key: `s:${t.id}`, t: t.title || tr("Untitled"), meta: goalName(W, t.goalId), done: true, size: sizeOf(t) });
    }
    return {
      over: tr("Week"),
      title: weekSpan(sel.a, NOW),
      sum: `${trn(q.all.length, "{n} task done", "{n} tasks done")}${q.steps.length ? ` · ${trn(q.steps.length, "{n} step toward goals", "{n} steps toward goals")}` : ""}`,
      fore: null,
      why: "",
      strip: null,
      gap: null,
      rows,
      empty: q.all.length ? "" : sel.a === weekOf(NOW) ? tr("Nothing done yet this week.") : tr("Nothing was done that week."),
      prev: tr("Previous week"),
      next: tr("Next week"),
    };
  }
  const line = W.by.get(sel.id);
  if (!line) return null;
  const why = line.goal.description.trim();
  if (line.kind === "reached")
    return {
      over: tr("Goal reached"),
      title: line.goal.title,
      sum: `${tr("Reached · {date}", { date: shortDay(line.n, NOW) })} · ${trn(line.done.length, "{n} step done", "{n} steps done")}`,
      fore: null,
      why,
      strip: { bars: bars(W, line, line.n), from: shortDay(line.made, NOW), mid: trn(line.done.length, "{n} step done", "{n} steps done"), to: shortDay(line.n, NOW) },
      gap: null,
      rows: doneRows(line.done, REACHED_SHOWN, NOW),
      empty: line.done.length ? "" : tr("No steps were tied to it."),
      prev: tr("Previous goal"),
      next: tr("Next goal"),
    };

  const g = line;
  const fc = foreOf(g, NOW, todayKey);
  // Ahead, by date: the steps planned, and what stands in the way between them.
  const ahead: Row[] = [];
  const list = [...g.ahead.map((s) => ({ n: s.n, s, h: null })), ...g.hurdles.map((h) => ({ n: h.n - 0.1, s: null, h }))].sort((p, q) => p.n - q.n);
  if (list.length) ahead.push({ kind: "head", key: "h:ahead", t: tr("Ahead"), n: g.ahead.length ? trn(g.ahead.length, "{n} step", "{n} steps") : "" });
  for (const x of list) {
    if (x.s) ahead.push(taskRow(x.s, relDay(x.s.n, NOW)));
    else if (x.h) ahead.push({ kind: "obstacle", key: `o:${x.h.id}`, h: x.h, when: shortDay(x.h.n, NOW), fix: x.h.fix ? `${x.h.fix.title} · ${shortDay(dayNum(x.h.fix.date), NOW)}` : "" });
  }
  const gap = gapOf(g, NOW, plan);
  const rows = [...ahead, ...doneRows(g.done, DONE_SHOWN, NOW)];
  const order = W.goals.indexOf(g);
  return {
    over: tr("Goal {i} of {n}", { i: num(order + 1), n: num(W.goals.length) }),
    title: g.goal.title,
    sum: dueSum(g, todayKey, NOW),
    fore: g.due === null ? null : { t: fc.late ? tr("About {date} · {late}", { date: fc.when, late: fc.fore }) : tr("On time"), late: fc.late },
    why,
    strip: {
      bars: bars(W, g, Math.max(g.end - 1, NOW)),
      from: shortDay(g.made, NOW),
      // Where it takes two lines, the dot stays at the end of the first.
      mid: `${trn(g.done.length, "{n} step done", "{n} steps done")}\u00a0· ${trn(g.ahead.length, "{n} planned", "{n} planned")}`,
      to: g.due === null ? tr("No date") : shortDay(g.due, NOW),
    },
    gap,
    rows,
    empty: rows.length || gap ? "" : tr("Nothing planned yet"),
    prev: tr("Previous goal"),
    next: tr("Next goal"),
  };
}
