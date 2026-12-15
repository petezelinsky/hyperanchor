/*
 * What the Roadmap says, in the language on screen: the days and spans, when a goal is likely to be reached, and the
 * card beside what is pointed at.
 */
import { dayName, formatLong, formatMedium, formatShort, MONTHS, MONTHS_SHORT, relativeDay, shortRange, yearAfter } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import { SIZE_TIMES, SIZES } from "@/lib/sizes";
import type { Task } from "@/lib/types";
import { dueShort } from "../goals/words";
import type { Mark } from "./draw";
import { dayDate, dayKey, ymdOf, type Ahead, type World } from "./world";

const yearIf = (n: number, NOW: number) => (ymdOf(n).y !== ymdOf(NOW).y ? yearAfter(ymdOf(n).y) : "");

/** "Dec 10", with the year when it isn't this one. */
export const shortDay = (n: number, NOW: number) => formatShort(dayDate(n)) + yearIf(n, NOW);
/** "Thursday, December 10", with the year when it isn't this one. */
const longDay = (n: number, NOW: number) => formatLong(dayDate(n)) + yearIf(n, NOW);

/** A day as a step says it: "Today", "Tomorrow", "Yesterday", the weekday within the week ahead, else "Thu, Dec 10". */
export function relDay(n: number, NOW: number) {
  const rel = relativeDay(dayKey(n), dayKey(NOW));
  if (rel) return rel;
  if (n > NOW && n - NOW < 7) return dayName(dayDate(n));
  return formatMedium(dayDate(n)) + yearIf(n, NOW);
}

/** The days in view, as the bar says them: "Nov 18 – Dec 26", "Aug – Dec 2026", "May 2026 – Sep 2027". */
export function spanLabel(a: number, b: number, NOW: number) {
  if (!(b > a)) return "";
  const f = Math.floor(a);
  const l = Math.ceil(b) - 1;
  const x = ymdOf(f);
  const y = ymdOf(l);
  if (b - a <= 45) return shortRange(dayDate(f), dayDate(l), ymdOf(NOW).y);
  if (x.y === y.y) return `${x.m === y.m ? MONTHS[x.m - 1] : `${MONTHS_SHORT[x.m - 1]} – ${MONTHS_SHORT[y.m - 1]}`} ${x.y}`;
  return `${MONTHS_SHORT[x.m - 1]} ${x.y} – ${MONTHS_SHORT[y.m - 1]} ${y.y}`;
}

/** A week by its days: "Nov 30 – Dec 6". */
export const weekSpan = (a: number, NOW: number) => shortRange(dayDate(a), dayDate(a + 6), ymdOf(NOW).y);

/** A size in words: "XL, half a day". */
const sizeWords = (size: number) => `${SIZES[size]}, ${tr(SIZE_TIMES[size])}`;

/** How late a goal is likely to be: "5 days late", "3 weeks late", "a month late", "2 months late". */
function lateWords(d: number) {
  if (d < 14) return trn(d, "{n} day late", "{n} days late");
  if (d < 28) return trn(Math.round(d / 7), "{n} week late", "{n} weeks late");
  if (d < 45) return tr("a month late");
  return trn(Math.round(d / 30), "{n} month late", "{n} months late");
}

/** When a goal is likely to be reached, and whether that is on time: "~ Jun · on time", "Jul 15 · 3 weeks late", "No date · no rush". */
export function foreOf(g: Ahead, NOW: number, todayKey: string) {
  if (g.due === null) return { when: tr("No date"), fore: tr("no rush"), late: false };
  if (g.late && g.eta !== null) return { when: shortDay(g.eta, NOW), fore: lateWords(g.late), late: true };
  return { when: dueShort(g.goal, todayKey), fore: tr("on time"), late: false };
}

/** How far the plan reaches: "Planned all the way · 7 steps", "Planned to May 20, then open", "Nothing planned yet". */
function planLine(g: Ahead, NOW: number) {
  if (!g.ahead.length) return g.gapFrom !== null ? tr("Nothing planned yet") : "";
  if (g.gapFrom === null) return `${tr("Planned all the way")} · ${trn(g.ahead.length, "{n} step", "{n} steps")}`;
  return tr("Planned to {date}, then open", { date: shortDay(g.ahead[g.ahead.length - 1].n, NOW) });
}

/** What got done in a week (its first day `a`), the newest day first; and the goals' steps among it. */
export function weekOfWork(W: World, a: number) {
  const days: { n: number; tasks: Task[] }[] = [];
  for (let n = Math.min(a + 6, W.NOW); n >= a; n--) if (W.doneOn(n).length) days.push({ n, tasks: W.doneOn(n) });
  const all = days.flatMap((d) => d.tasks);
  return { days, all, steps: all.filter((t) => t.goalId && W.by.has(t.goalId)) };
}

/** A goal's name, for a task tied to it. */
export const goalName = (W: World, id: string | null | undefined) => (id ? (W.by.get(id)?.goal.title ?? "") : "");

/** A row of a card: a step (`s`), one done (`d`), something in the way (`ob`), or what Claude suggests (`fix`). */
export type CardRow = { k: "s" | "d" | "ob" | "fix"; t: string; n: string };
export type CardWords = { over: string; title: string; fc: { when: string; fore: string; late: boolean } | null; sum: string; rows: CardRow[] };

/** What the card beside a thing pointed at says. */
export function cardOf(W: World, m: Mark, todayKey: string): CardWords | null {
  const NOW = W.NOW;
  if (m.kind === "week") {
    const q = weekOfWork(W, m.a);
    return {
      over: `${tr("Week")} · ${weekSpan(m.a, NOW)}`,
      title: trn(q.all.length, "{n} task done", "{n} tasks done"),
      fc: null,
      sum: q.steps.length ? trn(q.steps.length, "{n} step toward goals", "{n} steps toward goals") : tr("No goal steps that week"),
      rows: q.steps.slice(0, 3).map((t) => ({ k: "d", t: t.title || tr("Untitled"), n: goalName(W, t.goalId) })),
    };
  }
  const line = W.by.get(m.g);
  if (!line) return null;
  const title = line.goal.title;
  if (m.kind === "step") {
    const s = m.s;
    const idea = !s.task;
    return {
      over: idea ? tr("Suggested · {date}", { date: longDay(s.n, NOW) }) : s.done ? tr("Done · {date}", { date: longDay(s.n, NOW) }) : longDay(s.n, NOW),
      title: s.title || tr("Untitled"),
      fc: null,
      sum: idea ? tr("Not on your plan yet") : s.size === null ? title : `${title} · ${sizeWords(s.size)}`,
      rows: [],
    };
  }
  if (m.kind === "obstacle") {
    const { o, fix } = m.h;
    return {
      over: tr("On the way · {date}", { date: longDay(m.h.n, NOW) }),
      title: o.title,
      fc: null,
      sum: o.why,
      rows: fix ? [{ k: "s", t: tr("Planned: {step}", { step: fix.title }), n: "" }] : o.step ? [{ k: "fix", t: tr("Claude suggests: {step}", { step: o.step }), n: "" }] : [],
    };
  }
  if (line.kind === "reached")
    return { over: tr("Reached · {date}", { date: shortDay(line.n, NOW) }), title, fc: null, sum: trn(line.done.length, "{n} step done", "{n} steps done"), rows: [] };
  // A goal ahead: what happened, when it is likely to be reached, what is next, and what Claude sees or suggests.
  const g = line;
  const rows: CardRow[] = [];
  const ob = g.hurdles.find((h) => !h.fix);
  for (const s of g.ahead.slice(0, ob ? 2 : 3)) rows.push({ k: "s", t: s.title || tr("Untitled"), n: relDay(s.n, NOW) });
  if (ob) {
    rows.push({ k: "ob", t: ob.o.title, n: shortDay(ob.n, NOW) });
    if (ob.o.step) rows.push({ k: "fix", t: tr("Claude suggests: {step}", { step: ob.o.step }), n: "" });
  } else if (g.ideas.length)
    rows.push({ k: "fix", t: trn(g.ideas.length, "Claude suggests {n} step for the weeks with no plan", "Claude suggests {n} steps for the weeks with no plan"), n: "" });
  return {
    over: `${tr("Since {date}", { date: shortDay(g.made, NOW) })} · ${trn(g.done.length, "{n} step done", "{n} steps done")}`,
    title,
    fc: foreOf(g, NOW, todayKey),
    sum: planLine(g, NOW),
    rows,
  };
}

/** The map's name for screen readers, and how to use it. */
export const mapLabel = () =>
  tr(
    "Your roadmap: a line for every goal, from the day you set it to the day you reach it. Under today’s line is what got done, over it what is planned and when each goal is likely to be reached. Drag or use the up and down arrows to move along it, scroll with Ctrl or press + and − to zoom, and use the left and right arrows to go from goal to goal. Click a goal, a step or a week to open it.",
  );
