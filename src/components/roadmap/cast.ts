/*
 * What stands on the road, in words and in its order: ahead of you the next step, every other one, what is in the
 * way and the goals themselves; behind you, what got done, what was left on its day and the goals reached. Where
 * each of them stands is for layout.ts.
 */
import { tr, trn } from "@/lib/i18n";
import { SIZE_TIMES, sizeOf } from "@/lib/sizes";
import type { Task } from "@/lib/types";
import type { Cast } from "./layout";
import { addWords, arrival, dateOf, farOf, forecast, lineDay, midDay, planWords, snagWords } from "./words";
import { justBehind, weekOf, type Ahead, type Reached, type Step, type World } from "./world";

/** How many weeks before this one a day's is. */
export const weeksAgo = (n: number, NOW: number) => Math.max(0, Math.round((weekOf(NOW) - weekOf(n)) / 7));

/** A week behind you: its first day, what got done in it (the last one first), and how many of those were steps to goals. */
export type Week = { first: number; tasks: Task[]; steps: number };

/** What got done in the week that begins on that day, the last one first. */
export function weekAt(W: World, first: number): Week {
  const tasks: Task[] = [];
  for (let n = Math.min(first + 6, W.NOW); n >= first; n--) tasks.push(...W.doneOn(n));
  return { first, tasks, steps: tasks.filter((t) => t.goalId && W.by.has(t.goalId)).length };
}
/** The weeks behind you, this one first, back to the first one with something done. */
export function weeksOf(W: World): Week[] {
  const out: Week[] = [];
  const last = weekOf(W.first);
  for (let first = weekOf(W.NOW); first >= last; first -= 7) out.push(weekAt(W, first));
  // Nothing before the first week with something done: the way begins there.
  while (out.length && !out[out.length - 1].tasks.length) out.pop();
  return out;
}

/** The way you are on: the next step and its goal, else the nearest goal (it has no step yet), else none at all. */
export function leadOf(W: World): { step: Step | null; goal: Ahead | null } {
  const q = W.queue[0];
  return { step: q?.step ?? null, goal: q?.goal ?? W.goals[0] ?? null };
}

/** A step's own facts: its goal, and about how long it takes. */
export function stepFacts(s: Step, goal: string): string {
  const size = s.task ? sizeOf(s.task) : null;
  return [goal, size === null ? "" : tr(SIZE_TIMES[size])].filter(Boolean).join(" · ");
}
/** A goal's: how far it is and when it is likely to be reached; how far its plan goes. */
export function goalFacts(g: Ahead, NOW: number): string[] {
  const plan = planWords(g, NOW);
  // (A goal with no date and no step says so in place of how far it is.)
  return [[farOf(g, NOW).text, forecast(g, NOW)].filter(Boolean).join(" · "), (g.due !== null || g.ahead.length > 0) && plan].filter((x): x is string => !!x);
}
/** How a goal reached went: by its date, and in how many steps. */
export const reachedFacts = (r: Reached) => [arrival(r), r.count > 0 && trn(r.count, "{n} step done", "{n} steps done")].filter((x) => !!x).join(" · ");

export type CastOf = { ahead: Cast[]; behind: Cast[]; lines: ReturnType<typeof justBehind>; last: string | null; weeks: number };

/**
 * Everything on the road, for the page to place. With a goal open (`only`) it is that goal's own road: its next step, its
 * steps and what is in their way, what got done for it and what it left behind. Of the others only the goals themselves
 * stay, to go on to; a goal reached has them behind you, one ahead has them ahead.
 */
export function castOf(W: World, weeks: number, only: string | null = null): CastOf {
  const { NOW } = W;
  const open = (only && W.by.get(only)) || null;
  const mine = open?.kind === "goal" ? open : null;
  const { step: first, goal: lead } = mine ? { step: mine.ahead[0] ?? null, goal: mine } : leadOf(W);
  const of = (g: Ahead, list: Step[]) => list.map((step) => ({ step, goal: g }));
  /** The steps after the next one, the ones left on their day, and the one done last. */
  const rest = mine ? of(mine, mine.ahead.slice(1)) : open ? [] : W.queue.slice(1);
  const missed = mine ? of(mine, [...mine.missed]) : open ? [] : W.missed;
  const latest = mine ? (of(mine, mine.done.slice(-1))[0] ?? null) : open ? null : W.last;
  const reached = mine ? [] : W.reached;
  /** Whose step it is, unless the page is all about that goal. */
  const whose = (l: Ahead | Reached) => (l === open ? "" : l.goal.title);

  /** A thing ahead with the day it is placed by. */
  type Row = Cast & { n: number; rank: number };
  /** Whatever is on the way to a goal stands before it, also what comes after its date. */
  const by = (g: Ahead, n: number) => (g.due === null ? n : Math.min(n, Math.max(g.due, NOW)));
  const rows: Row[] = [];
  const says = new Map<string, number>();
  for (const { step, goal } of rest) {
    rows.push({ key: step.key, kind: "step", goal: goal.id, days: by(goal, step.n) - NOW, n: step.n, rank: 1, title: step.title || tr("Untitled"), date: "", more: [stepFacts(step, whose(goal))].filter(Boolean) });
    says.set(step.key, step.n);
  }
  for (const g of W.goals) {
    for (const h of open && g !== open ? [] : g.hurdles)
      // (One with a step planned for it is taken care of; one that is here already has no place ahead.)
      if (!h.fix && h.n > NOW) {
        const { title, why } = snagWords(h, NOW);
        rows.push({ key: h.id, kind: "snag", goal: g.id, days: by(g, h.n) - NOW, n: h.n, rank: 0, title, date: "", more: [why, h.remedy?.do === "add" ? tr("Claude suggests: {step}", { step: h.remedy.title }) : ""].filter(Boolean) });
        says.set(h.id, h.n);
      }
    for (const s of open && g !== open ? [] : g.ideas) {
      rows.push({ key: s.key, kind: "idea", goal: g.id, days: by(g, s.n) - NOW, n: s.n, rank: 1, title: s.title, date: "", more: [tr("Claude suggests")] });
      says.set(s.key, s.n);
    }
    rows.push({ key: g.id, kind: "goal", goal: g.id, days: g.due === null ? null : Math.max(0, g.due - NOW), n: Infinity, rank: 2, title: g.goal.title, date: dateOf(g, NOW), more: goalFacts(g, NOW) });
  }
  rows.sort((p, q) => (p.days ?? Infinity) - (q.days ?? Infinity) || p.rank - q.rank || p.n - q.n || 0);
  // The next step is the nearest thing there is, but for something in the way before it.
  const near = first ? first.n - NOW : 0;
  const split = rows.findIndex((r) => !(r.kind === "snag" && r.n - NOW < near));
  const next: Row = {
    key: first?.key ?? "next",
    kind: "next",
    goal: lead?.id ?? null,
    days: near,
    n: NOW + near,
    rank: 1,
    title: first ? first.title || tr("Untitled") : lead ? addWords(lead) : W.reached.length ? tr("Set the next goal") : tr("Set your first goal"),
    date: "",
    more: first && lead ? [stepFacts(first, whose(lead))].filter(Boolean) : [],
  };
  says.set(next.key, next.n);
  const ahead: Row[] = split < 0 ? [...rows, next] : [...rows.slice(0, split), next, ...rows.slice(split)];
  // A day says itself once: at the first thing on it (today's stands at you).
  let day = NOW;
  for (const r of ahead) {
    const n = says.get(r.key);
    if (n !== undefined && n !== day) r.date = lineDay((day = n), NOW);
  }

  /** What is behind you, with the moment it was. */
  type Gone = Cast & { n: number; at: string };
  const gone: Gone[] = [];
  const last = latest?.step.key ?? null;
  for (const l of W.by.values()) {
    for (const s of open && l !== open ? [] : l.done)
      gone.push({ key: s.key, kind: "done", goal: l.id, days: s.n - NOW, n: s.n, at: s.task!.updatedAt, title: s.title || tr("Untitled"), date: "", more: [whose(l)].filter(Boolean), week: weeksAgo(s.n, NOW) });
    if (l.kind === "reached" && !mine)
      gone.push({ key: l.id, kind: "won", goal: l.id, days: l.n - NOW, n: l.n, at: l.goal.reachedAt!, title: l.goal.title, date: lineDay(l.n, NOW), more: [reachedFacts(l)].filter(Boolean), week: weeksAgo(l.n, NOW) });
  }
  // (A step left on its day has no hour: whatever was done that day came before it.)
  for (const { step: s, goal } of missed) gone.push({ key: s.key, kind: "late", goal: goal.id, days: s.n - NOW, n: s.n, at: "~", title: s.title || tr("Untitled"), date: "", more: [whose(goal)].filter(Boolean), week: weeksAgo(s.n, NOW) });
  gone.sort((p, q) => q.n - p.n || (q.at < p.at ? -1 : q.at > p.at ? 1 : 0));
  day = NOW;
  for (const r of gone) {
    if (r.n === day && r.key !== last && r.kind !== "won") continue;
    if (r.n !== NOW || r.kind === "won") r.date = lineDay(r.n, NOW);
    day = r.n;
  }
  // Several steps left behind are one line, from afar.
  const late = missed.length;
  if (late > 1) {
    const i = gone.findIndex((r) => r.kind === "late");
    const oldest = missed[late - 1].step.n;
    gone.splice(i, 0, {
      ...gone[i],
      key: "left",
      kind: "fold",
      goal: null,
      title: trn(late, "{n} step left behind", "{n} steps left behind"),
      date: oldest === NOW - 1 ? lineDay(oldest, NOW) : tr("Since {date}", { date: midDay(oldest, NOW) }),
      more: [],
    });
  }

  const bare = ({ key, kind, goal, days, title, date, more, week, n }: Cast & { n: number }): Cast => ({ key, kind, goal, days, title, date, more, week, real: Number.isFinite(n) ? n - NOW : undefined });
  return { ahead: ahead.map(bare), behind: gone.map(bare), lines: justBehind({ last: latest, missed, reached }), last, weeks };
}
