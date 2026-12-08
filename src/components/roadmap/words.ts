/*
 * What the Roadmap says: the panel for a goal, an obstacle or a stretch of days, the card under the pointer, and the days
 * in view as the bar names them.
 */
import { MONTHS, MONTHS_SHORT, dowIndex, formatLong, formatMedium, formatShort, midSentence, relativeDay, shortRange, weekdayNames, yearAfter } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import type { Obstacle } from "@/lib/types";
import type { Mark, Stretch } from "./draw";
import { dueShort, reachedOn } from "../goals/words";
import { clamp, dayDate, dayKey, monthStart, ymdOf, type Hurdle, type Item, type Stats, type World } from "./world";

const BAR_H = 84;

export type Row =
  | { kind: "head"; key: string; t: string; n: string; now: boolean }
  | { kind: "task"; key: string; item: Item; t: string; st: "done" | "left" | "todo"; tag: string; note: string }
  | { kind: "obstacle"; key: string; id: string; t: string; note: string };
export type Bar = { key: string; n: number; now: boolean; label: string; tip: string; hO: number; hD: number; dTop: boolean; empty: boolean; edge: "" | "l" | "r"; tipY: number };
export type Panel = {
  over: string;
  title: string;
  sum: string;
  why: string;
  kind: Mark["kind"];
  rows: Row[];
  bars: Bar[];
  /** How far along: the bar (none when there is nothing to measure against) and the words under it. */
  meter: { pct: number | null; m0: string; m1: string } | null;
  empty: string;
  /** Where the rest of it lives: the day in Tasks, or the goal in Goals. */
  link: { day: string } | { goal: string } | null;
  /** An obstacle's way through: the step to take ahead of time, and the day it goes to in Tasks; `planned` says where it
   *  already is, once it is there. */
  todo: { step: string; goal: string; date: string; add: string; planned: string } | null;
  /** The obstacle this panel is for (the person can take it off the Roadmap). */
  obstacle: Obstacle | null;
};

/** "Today", "Tomorrow", "Yesterday", "In 3 days", "3 days ago". */
export function relDay(n: number, NOW: number) {
  const d = n - NOW;
  if (d === 0) return tr("Today");
  if (d === 1) return tr("Tomorrow");
  if (d === -1) return tr("Yesterday");
  return d > 0 ? trn(d, "In {n} day", "In {n} days") : trn(-d, "{n} day ago", "{n} days ago");
}

/** How far ahead, roughly: "Tomorrow", "In 5 days", "In 3 weeks", "In 4 months". */
export function aheadIn(n: number, NOW: number) {
  const d = n - NOW;
  if (d <= 13) return relDay(n, NOW);
  if (d < 63) return trn(Math.round(d / 7), "In {n} week", "In {n} weeks");
  return trn(Math.round(d / 30.44), "In {n} month", "In {n} months");
}

/** A day as it stands inside a sentence: "today", "tomorrow", "Thu, Jan 7". */
const dayIn = (n: number, NOW: number) => relativeDay(dayKey(n), dayKey(NOW))?.toLowerCase() ?? midSentence(formatMedium(dayDate(n)));

/** A day with its year when it isn't this one: "Thursday, December 3" / "Thursday, December 3, 2025". */
const longDay = (n: number, NOW: number) => {
  const y = ymdOf(n).y;
  return formatLong(dayDate(n)) + (y !== ymdOf(NOW).y ? yearAfter(y) : "");
};
const shortDay = (n: number, NOW: number) => {
  const y = ymdOf(n).y;
  return formatShort(dayDate(n)) + (y !== ymdOf(NOW).y ? yearAfter(y) : "");
};

/** The ISO number of a week, by its Thursday. */
function weekNo(a: number) {
  let th = a;
  while (new Date(th * 864e5).getUTCDay() !== 4) th++;
  const { y } = ymdOf(th);
  return Math.floor((th - monthStart(y, 1)) / 7) + 1;
}

/** The days in view, as the bar says them: "Dec 1 – 14", "Aug – Dec 2026", "Aug 2026 – Jul 2027". */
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

/** A stretch in a few words: "19 done · effort 37 · 17 to go · 2 left open", "A quiet week". */
export function sumOf(W: World, q: Stats, kind: Mark["kind"], a: number) {
  const parts: string[] = [];
  const togo = q.open + q.plan;
  if (kind === "day" && a === W.NOW) {
    parts.push(tr("{done} of {total} done", { done: q.done, total: q.done + q.open }));
    if (q.eff) parts.push(tr("effort {n}", { n: q.eff }));
  } else if (a > W.NOW) {
    if (q.plan) parts.push(trn(q.plan, "{n} planned", "{n} planned"));
  } else {
    if (q.done) parts.push(trn(q.done, "{n} done", "{n} done"));
    if (q.eff) parts.push(tr("effort {n}", { n: q.eff }));
    if (togo) parts.push(trn(togo, "{n} to go", "{n} to go"));
  }
  if (q.left) parts.push(trn(q.left, "{n} left open", "{n} left open"));
  if (parts.length) return parts.join(" · ");
  if (a > W.NOW) return kind === "day" ? tr("A free day") : kind === "week" ? tr("A free week") : tr("A free month");
  return kind === "day" ? tr("A day off") : kind === "week" ? tr("A quiet week") : tr("A quiet month");
}

/** The over-line and title of a stretch: "Today" over "Monday, December 7"; "Week 49 · this week" over "Dec 1 – 7". */
function heading(W: World, m: Stretch) {
  if (m.kind === "day") return { over: relDay(m.a, W.NOW), title: longDay(m.a, W.NOW) };
  const now = m.a <= W.NOW && W.NOW < m.b;
  if (m.kind === "week")
    return { over: tr("Week {n}", { n: weekNo(m.a) }) + (now ? ` · ${tr("this week|now")}` : ""), title: shortRange(dayDate(m.a), dayDate(m.b - 1), ymdOf(W.NOW).y) };
  const { y, m: mo } = ymdOf(m.a);
  return { over: String(y) + (now ? ` · ${tr("this month|now")}` : ""), title: MONTHS[mo - 1] };
}

/** "Obstacle ahead · In 3 weeks" */
const obstacleOver = (W: World, h: Hurdle) => `${tr("Obstacle ahead")} · ${aheadIn(h.n, W.NOW)}`;

/** The card under the pointer, for an obstacle (what it is, why, and what to do) or a stretch of days. */
export function cardOf(W: World, m: Exclude<Mark, { kind: "goal" }>): { over: string; title: string; sum: string; step: string } | null {
  if (m.kind === "obstacle") {
    const h = W.hurdles.find((x) => x.id === m.id);
    return h ? { over: obstacleOver(W, h), title: h.o.title, sum: h.o.why, step: h.o.step } : null;
  }
  return { ...heading(W, m), sum: sumOf(W, W.stats(m.a, m.b), m.kind, m.a), step: "" };
}

/** The day the step for an obstacle goes to: a week before it, or today when that is sooner. */
const stepDay = (W: World, h: Hurdle) => Math.max(W.NOW, h.n - 7);

/** Where an obstacle's step already is in Tasks, tied to its goal: done, or the day it is planned for. */
function stepAt(W: World, h: Hurdle) {
  const want = h.o.step.trim().toLowerCase();
  if (!want) return "";
  for (let n = W.NOW; n < W.END; n++) for (const t of W.day(n).list) if (t.g === h.g && t.task.title.trim().toLowerCase() === want) return t.k === "done" ? tr("Done") : tr("Planned for {day}", { day: dayIn(n, W.NOW) });
  for (let n = W.NOW - 1; n >= W.T0; n--) for (const t of W.day(n).list) if (t.g === h.g && t.k === "done" && t.task.title.trim().toLowerCase() === want) return tr("Done");
  return "";
}

/** An obstacle as a row of a list: its name, and when. */
const obstacleRow = (W: World, h: Hurdle): Row => ({ kind: "obstacle", key: `o${h.id}`, id: h.id, t: h.o.title, note: `${aheadIn(h.n, W.NOW)} · ${shortDay(h.n, W.NOW)}` });

/** A goal's line when it is due: "Due Apr 30 · 148 days left", "Due today", "No rush", "Reached Nov 24". */
export function dueLine(W: World, id: string, todayKey: string) {
  const g = W.goals.get(id);
  if (!g) return "";
  if (g.reachedAt) return tr("Reached {date}", { date: reachedOn(g.reachedAt, todayKey) });
  const s = W.strands.find((x) => x.g === id);
  if (!g.due || !s || s.due === null) return tr("No rush");
  const left = s.due - W.NOW;
  const date = dueShort(g, todayKey);
  if (left > 0) return `${tr("Due {date}", { date })} · ${trn(left, "{n} day left", "{n} days left")}`;
  return left === 0 ? tr("Due today") : `${tr("Due {date}", { date })} · ${tr("Overdue")}`;
}

function row(W: World, t: Item, note: string, withGoal: boolean): Row {
  const g = withGoal && t.g ? (W.goals.get(t.g)?.title ?? "") : "";
  return {
    kind: "task",
    key: t.task.id,
    item: t,
    t: t.task.title || tr("Untitled"),
    st: t.k === "done" ? "done" : t.k === "left" ? "left" : "todo",
    tag: g,
    note,
  };
}

/** Everything the panel shows for a goal or a stretch of days. */
export function panelOf(W: World, sel: Mark, todayKey: string): Panel {
  const d: Panel = { over: "", title: "", sum: "", why: "", kind: sel.kind, rows: [], bars: [], meter: null, empty: "", link: null, todo: null, obstacle: null };
  if (sel.kind === "obstacle") {
    const h = W.hurdles.find((x) => x.id === sel.id);
    if (!h) return d;
    d.over = obstacleOver(W, h);
    d.title = h.o.title;
    d.sum = `${tr("Around {date}", { date: shortDay(h.n, W.NOW) })} · ${h.goal}`;
    d.why = h.o.why;
    d.link = { goal: h.g };
    d.obstacle = h.o;
    if (h.o.step) {
      const n = stepDay(W, h);
      d.todo = { step: h.o.step, goal: h.g, date: dayKey(n), add: n === W.NOW ? tr("Add to today") : tr("Add for {day}", { day: dayIn(n, W.NOW) }), planned: stepAt(W, h) };
    }
    return d;
  }
  if (sel.kind === "goal") {
    const g = W.goals.get(sel.goal);
    if (!g) return d;
    const todo = W.todo(g.id, 60);
    const done = W.steps(g.id, 40);
    const c = W.count(g.id);
    d.over = g.reachedAt ? tr("Goal reached") : tr("Goal");
    d.title = g.title;
    d.why = g.description.trim();
    d.sum = dueLine(W, g.id, todayKey);
    d.link = { goal: g.id };
    // how far along: the steps taken against the ones still planned. With nothing planned there is nothing to measure
    // against, and a full bar would read as "finished", so only the words stay.
    if (c.done + c.todo > 0)
      d.meter = {
        pct: g.reachedAt ? 100 : c.todo ? (100 * c.done) / (c.done + c.todo) : null,
        m0: trn(c.done, "{n} step done", "{n} steps done"),
        m1: g.reachedAt ? "" : c.todo ? trn(c.todo, "{n} planned", "{n} planned") : tr("Nothing planned yet"),
      };
    // the obstacles on the way first: knowing them is what the map is for
    const obs = W.hurdles.filter((h) => h.g === g.id);
    if (obs.length) {
      d.rows.push({ kind: "head", key: "obs", t: tr("Obstacles ahead"), n: "", now: false });
      for (const h of obs) d.rows.push(obstacleRow(W, h));
    }
    if (todo.length) {
      d.rows.push({ kind: "head", key: "next", t: tr("Next"), n: trn(c.todo, "{n} step", "{n} steps"), now: false });
      for (const t of todo) d.rows.push(row(W, t, relDay(t.n, W.NOW), false));
    }
    if (done.length) {
      d.rows.push({ kind: "head", key: "done", t: tr("Done"), n: done.length >= 40 ? tr("The last 40") : trn(done.length, "{n} step", "{n} steps"), now: false });
      for (const t of done) d.rows.push(row(W, t, shortDay(t.n, W.NOW), false));
    }
    if (!d.rows.length) d.empty = tr("No steps yet");
    return d;
  }
  const q = W.stats(sel.a, sel.b);
  const all = q.done + q.open + q.left + q.plan;
  Object.assign(d, heading(W, sel));
  d.sum = sumOf(W, q, sel.kind, sel.a);
  if (sel.kind === "day") {
    d.link = { day: dayKeyOf(sel.a) };
    if (all > 0) d.meter = { pct: (100 * q.done) / Math.max(1, all), m0: "", m1: "" };
  } else d.bars = bars(W, sel);
  const obs = W.hurdles.filter((h) => h.n >= sel.a && h.n < sel.b);
  if (obs.length) {
    d.rows.push({ kind: "head", key: "obs", t: tr("Obstacles ahead"), n: "", now: false });
    for (const h of obs) d.rows.push(obstacleRow(W, h));
  }
  for (let n = Math.max(sel.a, W.T0); n < Math.min(sel.b, W.END); n++) {
    const x = W.day(n);
    if (!x.list.length) continue;
    if (sel.kind !== "day" || obs.length)
      d.rows.push({
        kind: "head",
        key: `h${n}`,
        t: n === W.NOW ? tr("Today") : formatMedium(dayDate(n)),
        n: n === W.NOW ? tr("{done} of {total}", { done: x.done, total: x.done + x.open }) : n < W.NOW ? (x.done ? trn(x.done, "{n} done", "{n} done") : "") : trn(x.plan, "{n} task", "{n} tasks"),
        now: n === W.NOW,
      });
    // today: what is still to do first
    const list = n === W.NOW ? x.list.filter((t) => t.k !== "done").concat(x.list.filter((t) => t.k === "done")) : x.list;
    for (const t of list) d.rows.push(row(W, t, t.k === "left" ? tr("Left open") : "", true));
  }
  if (!d.rows.some((r) => r.kind === "task")) d.empty = sel.a > W.NOW ? tr("Nothing planned here yet.") : tr("Nothing here: a rest.");
  return d;
}

const dayKeyOf = (n: number) => {
  const d = dayDate(n);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

/* A week or a month as bars: one for a day, as tall as the day had tasks. The dark part is what got done, the light part
   what did not, or not yet. A bar opens its day. */
function bars(W: World, sel: Stretch): Bar[] {
  const out: Bar[] = [];
  const cnt = sel.b - sel.a;
  const wk = sel.kind === "week";
  const has = sel.a <= W.NOW && W.NOW < sel.b;
  const letters = weekdayNames("letter");
  let most = 1;
  for (let n = sel.a; n < sel.b; n++) most = Math.max(most, W.day(n).list.length);
  for (let n = sel.a; n < sel.b; n++) {
    const i = n - sel.a;
    const x = W.day(n);
    const tot = x.list.length;
    const dn = x.done;
    const rest = tot - dn;
    const hT = tot ? Math.max(wk ? 8 : 5, Math.round((tot / most) * BAR_H)) : 0;
    let hD = tot ? Math.round((hT * dn) / tot) : 0;
    let hO: number;
    if (dn && rest) {
      hD = clamp(hD, 3, hT - 5);
      hO = hT - hD - 2; // two parts: a gap of the ground between them
    } else hO = rest ? hT : 0;
    const c = (i + 0.5) / cnt;
    const name = n === W.NOW ? tr("Today") : formatMedium(dayDate(n));
    const what = !tot
      ? n > W.NOW
        ? tr("nothing planned")
        : n === W.NOW
          ? tr("nothing today")
          : tr("a day off")
      : n === W.NOW
        ? tr("{done} of {total} done", { done: dn, total: tot })
        : n < W.NOW
          ? trn(dn, "{n} done", "{n} done") + (rest ? `, ${trn(rest, "{n} left open", "{n} left open")}` : "")
          : trn(tot, "{n} task planned", "{n} tasks planned");
    const tip = `${name} · ${what}${x.E && n <= W.NOW ? ` · ${tr("effort {n}", { n: x.E })}` : ""}`;
    const label = wk ? letters[dowIndex(dayDate(n))] : n === W.NOW || (dowIndex(dayDate(n)) === 0 && !(has && Math.abs(n - W.NOW) < 3)) ? String(ymdOf(n).d) : "";
    out.push({ key: String(n), n, now: n === W.NOW, label, tip, hO: tot ? hO : 2, hD, dTop: hO <= 0, empty: !tot, edge: c < 0.24 ? "l" : c > 0.76 ? "r" : "", tipY: (tot ? hT : 2) + 8 });
  }
  return out;
}

/** The goals in the order the panel's arrows walk them: reached (oldest first), then ahead (nearest first). */
const goalOrder = (W: World) => W.reached.slice().reverse().map((x) => x.g).concat(W.strands.map((x) => x.g));

/** The goal, obstacle or stretch before or after an open one; null at either end. */
export function shifted(W: World, s: Mark, dir: -1 | 1): Mark | null {
  if (s.kind === "obstacle") {
    const at = W.hurdles.findIndex((h) => h.id === s.id);
    const i = at + dir;
    return at >= 0 && i >= 0 && i < W.hurdles.length ? { kind: "obstacle", id: W.hurdles[i].id } : null;
  }
  if (s.kind === "goal") {
    const ids = goalOrder(W);
    const i = ids.indexOf(s.goal) + dir;
    return i >= 0 && i < ids.length ? { kind: "goal", goal: ids[i] } : null;
  }
  let n: Mark;
  if (s.kind === "month") {
    const { y, m } = ymdOf(s.a);
    n = { kind: "month", a: monthStart(y, m + dir), b: monthStart(y, m + dir + 1) };
  } else {
    const d = s.kind === "week" ? 7 : 1;
    n = { kind: s.kind, a: s.a + dir * d, b: s.b + dir * d };
  }
  return n.b <= W.T0 || n.a >= W.END ? null : n;
}
