import type { Wish } from "./agent";
import { sameTitle, SIZES } from "./sizes";
import { dayNumber, habitKey, median, usualDay, type Past } from "./suggest";
import type { DueKind } from "./types";
import { clip, plain } from "./validate";

/*
 * What the agent knows about a person before it plans a day of theirs: everything they have done here, however long ago,
 * boiled down by plain code to about a page of text that Claude reads with the wish. What each coming day holds already,
 * how much such a day of theirs usually takes and what is due on it; what they left open; what they keep doing; their
 * goals; their last days as they were; and whatever else in the whole history speaks of the same things as the wish. No
 * AI here, and nothing is kept: it is worked out afresh for each wish, so it is always as things are now.
 */

/** A task as the agent reads it. */
export type Row = { id: string; title: string; date: string; done: boolean; size: number | null; by: "me" | "ai" | null; goalId: string | null };
/** An open goal, and a step on offer for one. */
export type GoalRow = { id: string; title: string; note: string; due: string | null; dueKind: DueKind | null };
export type StepRow = { id: string; goalId: string; title: string; day: string };

/** Everything there is to go by: every task that was read (oldest first, the days ahead included), and the whole count. */
export type History = {
  notes: string;
  past: Row[];
  goals: GoalRow[];
  steps: StepRow[];
  count: { total: number; done: number; since: string | null };
};

/** What the agent goes by for one wish: the page Claude reads, and what the numbers on it stand for. */
export type Known = {
  text: string;
  today: string;
  /** The open tasks the page numbers, in order: [1] is the first. */
  tasks: Row[];
  /** The goals it numbers, in order, and the steps on offer for them. */
  goals: GoalRow[];
  steps: StepRow[];
  past: Row[];
  /** The tasks it moved after an earlier wish, and the day each came from: one may go back there, past day or not. */
  from: ReadonlyMap<string, string>;
};

/** How many days ahead are shown one by one: whatever today is, all of next week is among them. */
export const AHEAD_DAYS = 14;
/** The most of each thing it tells about: a page stays a page, whoever's history it is. */
const NUMBERED_MAX = 100;
const DAY_MAX = 20;
const DUE_MAX = 10;
const LATER_MAX = 15;
const OPEN_MAX = 12;
const OPEN_DAYS = 60;
const KEEPS_MAX = 24;
/** Of these, the most that aren't due soon: things they come back to now and then. */
const NOW_AND_THEN = 8;
const GOALS_MAX = 8;
const LAST_DAYS = 14;
const LAST_TITLES = 70;
const LIKE_MAX = 10;

export const dayKey = (n: number) => new Date(n * 86_400_000).toISOString().slice(0, 10);
/** 0 is Sunday (January 1, 1970 was a Thursday). */
const weekday = (n: number) => (((n + 4) % 7) + 7) % 7;
const SHORT = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const LONG = ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"];
/** A day as the page writes it, its weekday with it: the model never has to work one out. */
const named = (n: number) => `${SHORT[weekday(n)]} ${dayKey(n)}`;

/** One line, no longer than `max`. */
const cut = (s: string, max: number) => {
  const line = plain(s).replace(/\s+/g, " ").trim();
  return line.length > max ? `${clip(line, max - 1)}…` : line;
};

// ── How much a day of theirs holds ──

/**
 * How many tasks each weekday of theirs usually holds (0 is Sunday): the middle one of its last ten that had any. For a
 * weekday with fewer than three such days it is what any day of theirs holds; null when there is too little to go by.
 */
export function usualWeek(today: string, past: Past[]): (number | null)[] {
  const now = dayNumber(today);
  const per = new Map<number, number>();
  for (const t of past) {
    const d = dayNumber(t.date);
    if (d < now && d >= now - 70) per.set(d, (per.get(d) ?? 0) + 1);
  }
  const any = usualDay(today, past) || null;
  return Array.from({ length: 7 }, (_, w) => {
    const counts = [...per].filter(([d]) => weekday(d) === w).map(([, n]) => n);
    return counts.length >= 3 ? Math.round(median(counts)) : any;
  });
}

// ── What they keep doing ──

/** Something they do again and again: its latest words, on how many days they had it, in what rhythm, and the last one. */
export type Keeps = { title: string; times: number; rhythm: string; last: string };

/** When something comes round: on weekdays of its own, once a month (the day it falls on next), or every so many days. */
type Rhythm = { weekdays: number[] } | { monthly: number } | { every: number };

/** How far back a rhythm of the week is read (weeks); a rhythm not kept for longer than this (days) is over. */
const RHYTHM_WEEKS = 6;
const RHYTHM_OVER = 15;

/** The same day a month on (the 31st is a shorter month's last day). */
function monthOn(day: number) {
  const at = new Date(day * 86_400_000);
  const end = new Date(Date.UTC(at.getUTCFullYear(), at.getUTCMonth() + 2, 0)).getUTCDate();
  return Date.UTC(at.getUTCFullYear(), at.getUTCMonth() + 1, Math.min(at.getUTCDate(), end)) / 86_400_000;
}

/** The rhythm of something done on these days (in order, none after `now`), as it is lately; null when there is none. */
function rhythmOf(days: number[], now: number): Rhythm | null {
  if (days.length < 2) return null;
  const last = days[days.length - 1];
  const gaps = days.slice(-8).flatMap((d, i, of) => (i ? [d - of[i - 1]] : []));
  const near = (gap: number, usual: number) => Math.abs(gap - usual) <= Math.max(1, usual * 0.3);
  if (gaps.slice(-3).every((g) => g >= 26 && g <= 35)) return now - last <= 40 ? { monthly: monthOn(last) } : null;

  // The weekdays it was on in at least half of the last weeks (of its own weeks, for something newer), twice or more;
  // and most of its days are among them.
  if (now - last <= RHYTHM_OVER) {
    const lately = days.filter((d) => d > now - RHYTHM_WEEKS * 7);
    const weeks = Math.min(RHYTHM_WEEKS, Math.ceil((now - lately[0] + 1) / 7));
    const on = Array(7).fill(0) as number[];
    for (const d of lately) on[weekday(d)]++;
    const own = on.flatMap((n, w) => (n >= 2 && n * 2 >= weeks ? [w] : []));
    if (own.length && own.reduce((n, w) => n + on[w], 0) >= lately.length * 0.6) return { weekdays: own };
  }
  // Every so many days, steadily (the rarer it is, the more times it takes to tell), and not let go of since.
  const usual = Math.round(median(gaps));
  const steady = gaps.length >= (usual > 10 ? 3 : 2) && usual >= 2 && usual <= 31 && gaps.filter((g) => near(g, usual)).length >= gaps.length * 0.6;
  return steady && now - last <= usual * 1.5 + 1 ? { every: usual } : null;
}

/** A rhythm in words. */
function inWords(r: Rhythm | null) {
  if (!r) return "now and then";
  if ("monthly" in r) return "about once a month";
  if ("every" in r) return `every ${r.every} days or so`;
  const w = r.weekdays;
  if (w.length === 7) return "every day";
  if (w.join() === "1,2,3,4,5") return "on working days";
  return w.length > 4 ? "most days" : `on ${w.map((d) => LONG[d]).join(", ")}`;
}

/** The days of `days` (numbers, in order) something falls on, given the days it is on already, planned ones included. */
function dueOn(r: Rhythm, days: number[], has: ReadonlySet<number>): number[] {
  const now = days[0];
  if ("weekdays" in r)
    return days.filter((d) => {
      if (!r.weekdays.includes(weekday(d)) || has.has(d)) return false;
      // Something of one to three days a week that stands on another day close by was moved there from this one.
      return r.weekdays.length > 3 || ![-2, -1, 1, 2].some((k) => d + k >= now && has.has(d + k) && !r.weekdays.includes(weekday(d + k)));
    });
  const out: number[] = [];
  const latest = Math.max(...has);
  // (a few days late still counts: it is due today then)
  if ("monthly" in r) return latest < now && days.includes(Math.max(r.monthly, now)) ? [Math.max(r.monthly, now)] : [];
  for (let d = Math.max(latest + r.every, now); d <= days[days.length - 1]; d += r.every) if (!has.has(d)) out.push(d);
  return out;
}

/**
 * What they keep doing, across the whole history (`keeps`: what is due soon first, then what they did most often), and
 * what falls on each of the coming `days` (`due`, by day). Never what they put down again and again and seldom do.
 */
export function keepsDoing(today: string, days: string[], past: Past[]): { keeps: Keeps[]; due: Map<string, string[]> } {
  const now = dayNumber(today);
  const coming = days.map(dayNumber);
  type Seen = { days: Set<number>; done: Set<number>; title: string; at: number };
  const seen = new Map<string, Seen>();
  for (const t of past) {
    const key = habitKey(t.title);
    // (a few letters at least: a lone number or a letter doesn't say what it was)
    if (key.length < 3) continue;
    const d = dayNumber(t.date);
    let s = seen.get(key);
    if (!s) seen.set(key, (s = { days: new Set(), done: new Set(), title: "", at: d }));
    s.days.add(d);
    if (t.done) s.done.add(d);
    if (d >= s.at) Object.assign(s, { title: t.title.replace(/\s+/g, " ").trim(), at: d });
  }

  const due = new Map<string, string[]>(days.map((day) => [day, []]));
  const kept: (Keeps & { soon: boolean; at: number })[] = [];
  for (const s of seen.values()) {
    const on = [...s.days].filter((d) => d <= now).sort((a, b) => a - b);
    if (on.length < 2 || (on.length >= 3 && s.done.size * 3 < on.length)) continue;
    const r = rhythmOf(on, now);
    const falls = r ? dueOn(r, coming, s.days) : [];
    for (const d of falls) due.get(dayKey(d))?.push(s.title);
    const last = on[on.length - 1];
    if (falls.length || on.length >= 3) kept.push({ title: s.title, times: on.length, rhythm: inWords(r), last: dayKey(last), soon: falls.length > 0, at: last });
  }
  kept.sort((a, b) => b.times - a.times || b.at - a.at);
  const keeps = [...kept.filter((k) => k.soon), ...kept.filter((k) => !k.soon).slice(0, NOW_AND_THEN)]
    .slice(0, KEEPS_MAX)
    .map(({ title, times, rhythm, last }) => ({ title, times, rhythm, last }));
  return { keeps, due };
}

// ── What else in the history speaks of the wish ──

// The words of asking for a plan say nothing of what the day is about (English, Russian, Polish, Belarusian).
const ASKING = new RegExp(
  `^(?:${[
    "plan|planning|planned|day|days|week|weeks|weekend|weekends|month|today|tomorrow|tonight|morning|evening|task|tasks|make|give|add|write|create|generate|please|light|lighter|easy|usual|like|last|next|this|that|these|those|rest|some|something|more|less|with|without|from|into|only|just|need|want|would|could|should|have|what|when|then|them|they|your|mine|also|about|after|before|instead|every|each|the|and|for|not|but",
    "mondays?|tuesdays?|wednesdays?|thursdays?|fridays?|saturdays?|sundays?",
    "план\\p{L}*|сплан\\p{L}*|заплан\\p{L}*|распл\\p{L}*|день|дня|дней|дни|недел\\p{L}*|месяц\\p{L}*|сегодня\\p{L}*|завтра\\p{L}*|послезавтра|утр\\p{L}*|вечер\\p{L}*|задач\\p{L}*|дела?|сдела\\p{L}*|дай|добав\\p{L}*|напиш\\p{L}*|созда\\p{L}*|сгенер\\p{L}*|накид\\p{L}*|пожалуйста|слушай|легк\\p{L}*|лёгк\\p{L}*|полегч\\p{L}*|обычн\\p{L}*|прошл\\p{L}*|следующ\\p{L}*|этот|эту|эти|этой|мне|мои|меня|чтобы|что|нибудь|только|хочу|нужн\\p{L}*|надо|можно|можешь|давай|ещё|еще|больше|меньше|вместо|кажд\\p{L}*|потом|после|перед|для|как|без|или",
    "понедельн\\p{L}*|вторн\\p{L}*|сред[аеуы]|четверг\\p{L}*|пятниц\\p{L}*|суббот\\p{L}*|воскресен\\p{L}*",
    "zaplanuj\\p{L}*|dzień|dnia|dni|tydzień|tygodni\\p{L}*|miesiąc\\p{L}*|dziś|dzisiaj|jutro|pojutrze|rano|wieczor\\p{L}*|wieczór|zada\\p{L}*|zrób|dodaj|napisz|stwórz|wygeneruj|proszę|lekk\\p{L}*|lżej\\p{L}*|zwykł\\p{L}*|zwykle|ostatni\\p{L}*|następn\\p{L}*|tylko|chcę|więcej|mniej|zamiast|każd\\p{L}*|jak|dla|bez",
    "poniedział\\p{L}*|wtor\\p{L}*|środ\\p{L}*|czwart\\p{L}*|piąt\\p{L}*|sobot\\p{L}*|niedziel\\p{L}*",
    "дзень|дзён|дні|тыдзен\\p{L}*|тыдні\\p{L}*|сёння|заўтра\\p{L}*|раніц\\p{L}*|вечар\\p{L}*|зрабі|дадай|напішы|звычайн\\p{L}*|мінул\\p{L}*|наступн\\p{L}*|толькі|хачу|трэба|больш|менш|замест|кожн\\p{L}*|што|каб",
    "панядзел\\p{L}*|аўтор\\p{L}*|серад\\p{L}*|чацв\\p{L}*|пятніц\\p{L}*|субот\\p{L}*|нядзел\\p{L}*",
  ].join("|")})$`,
  "u",
);

/** The start of a word its other forms share ("тренировка", "тренировку"; "runs", "run"). A short word stands as it is. */
const stem = (w: string) => (w.length <= 3 ? w : w.slice(0, w.length - (w.length <= 5 ? 1 : w.length <= 8 ? 2 : 3)));

/** What a wish is about, as the starts of its words. */
export const topicsOf = (words: string) => [...new Set(sameTitle(words).split(" ").filter((w) => w.length > 2 && !ASKING.test(w)).map(stem))];

/** The tasks that speak of what the wish is about, the closest and the latest first, each title once. */
export function likeWish(words: string, past: Row[], most = LIKE_MAX): Row[] {
  const topics = topicsOf(words);
  if (!topics.length) return [];
  const found: { t: Row; score: number }[] = [];
  for (const t of past) {
    const has = sameTitle(t.title).split(" ");
    const score = topics.filter((s) => has.some((w) => (s.length <= 3 ? w === s : w.startsWith(s)))).length;
    if (score) found.push({ t, score });
  }
  found.sort((a, b) => b.score - a.score || (a.t.date < b.t.date ? 1 : a.t.date > b.t.date ? -1 : 0));
  const seen = new Set<string>();
  const out: Row[] = [];
  for (const { t } of found) {
    const title = sameTitle(t.title);
    if (seen.has(title)) continue;
    seen.add(title);
    if (out.push(t) >= most) break;
  }
  return out;
}

// ── The page Claude reads ──

const deadline = (g: GoalRow) =>
  !g.due ? "no deadline" : g.dueKind === "year" ? `sometime in ${g.due.slice(0, 4)}` : g.dueKind === "month" ? `around ${g.due.slice(0, 7)}` : `by ${g.due}`;

/** The page for a wish. Every date on it is written out with its weekday, and every open task has a number to call it by. */
export function knownFor(wish: Wish, { notes, past, goals, steps, count }: History): Known {
  const { today } = wish;
  const now = dayNumber(today);
  const days = Array.from({ length: AHEAD_DAYS }, (_, i) => dayKey(now + i));
  const end = days[days.length - 1];
  const usual = usualWeek(today, past);
  const { keeps, due } = keepsDoing(today, days, past);

  const byDay = new Map<string, Row[]>();
  for (const t of past) {
    const on = byDay.get(t.date);
    if (on) on.push(t);
    else byDay.set(t.date, [t]);
  }

  const tasks: Row[] = [];
  const numbers = new Map<string, number>();
  /** An open task's number, given to it the first time it comes up (none, once the page is full). */
  const numberOf = (t: Row) => {
    if (!numbers.has(t.id) && tasks.length < NUMBERED_MAX) numbers.set(t.id, tasks.push(t));
    const n = numbers.get(t.id);
    return n ? `[${n}]` : "";
  };
  const line = (t: Row) => [numberOf(t), cut(t.title, 80), t.size === null ? "" : `(${SIZES[t.size]})`].filter(Boolean).join(" ");
  const on = (t: Row) => named(dayNumber(t.date));

  // Each day ahead: what is on it, and what is due.
  const ahead = days.map((day, i) => {
    const n = now + i;
    const all = byDay.get(day) ?? [];
    const open = all.filter((t) => !t.done);
    const done = all.filter((t) => t.done);
    const about = [i === 0 ? "today" : i === 1 ? "tomorrow" : "", usual[weekday(n)] ? `usually ${usual[weekday(n)]}` : ""].filter(Boolean).join(", ");
    const has = [
      ...open.slice(0, DAY_MAX).map(line),
      ...(open.length > DAY_MAX ? [`and ${open.length - DAY_MAX} more`] : []),
      ...(done.length ? [`done already: ${done.slice(0, DAY_MAX).map((t) => cut(t.title, 60)).join(", ")}`] : []),
    ];
    const falls = (due.get(day) ?? []).slice(0, DUE_MAX).map((title) => cut(title, 80));
    return `${named(n)}${about ? ` (${about})` : ""}: ${has.length ? has.join("; ") : "nothing yet"}${falls.length ? ` | due, not there yet: ${falls.join("; ")}` : ""}`;
  });
  const weeks = Array.from({ length: 4 }, (_, i) => `${named(now + AHEAD_DAYS + i * 7)} to ${named(now + AHEAD_DAYS + i * 7 + 6)}`);

  // What was left open and still waits: each thing once, the latest first, and not what was done since on another day.
  const later = new Set<string>();
  const waiting: Row[] = [];
  for (const t of past.filter((t) => t.date < today && dayNumber(t.date) >= now - OPEN_DAYS).reverse()) {
    const thing = habitKey(t.title) || sameTitle(t.title);
    if (!t.done && !later.has(thing)) waiting.push(t);
    later.add(thing);
  }
  const open = waiting.slice(0, OPEN_MAX).map((t) => `${line(t)}, since ${on(t)}`);
  if (waiting.length > OPEN_MAX) open.push(`and ${waiting.length - OPEN_MAX} older ones`);
  const further = past
    .filter((t) => !t.done && t.date > end)
    .slice(0, LATER_MAX)
    .map((t) => `${on(t)}: ${line(t)}`);

  // The last days as they were, the latest first, until there is enough of them.
  const last: string[] = [];
  let titles = 0;
  let oldest = now;
  for (let n = now - 1; n >= now - OPEN_DAYS && last.length < LAST_DAYS && titles < LAST_TITLES; n--) {
    const all = byDay.get(dayKey(n));
    if (!all) continue;
    const list = (of: Row[]) => of.slice(0, DAY_MAX).map((t) => cut(t.title, 70)).join("; ");
    const did = all.filter((t) => t.done);
    const left = all.filter((t) => !t.done);
    last.push(`${named(n)}: ${[did.length ? list(did) : "", left.length ? `not done: ${list(left)}` : ""].filter(Boolean).join("; ")}`);
    titles += all.length;
    oldest = n;
  }

  // The nearest deadline first; the goals without one after, as they were written down.
  const near = [...goals].sort((a, b) => ((a.due ?? "9999") < (b.due ?? "9999") ? -1 : (a.due ?? "9999") > (b.due ?? "9999") ? 1 : 0)).slice(0, GOALS_MAX);
  const aims = near.map((g, i) => {
    const own = past.filter((t) => t.goalId === g.id);
    const did = own.filter((t) => t.done);
    const next = own.filter((t) => numbers.has(t.id));
    const offered = steps.filter((s) => s.goalId === g.id);
    const latest = did.slice(-3).reverse();
    return [
      `${i + 1}. ${cut(g.title, 140)} (${deadline(g)})`,
      g.note ? `their note: ${cut(g.note, 200)}` : "",
      did.length ? `${did.length} ${did.length === 1 ? "step" : "steps"} done, the latest: ${latest.map((t) => `${cut(t.title, 60)} (${t.date})`).join(", ")}` : "no steps done yet",
      next.length ? `open steps: ${next.map(numberOf).join(" ")}` : "",
      offered.length ? `steps on offer: ${offered.map((s) => `${cut(s.title, 80)} (${s.day})`).join(", ")}` : "",
    ]
      .filter(Boolean)
      .join("; ");
  });

  // What speaks of the wish on the days this page doesn't show. (An open one gets a number: it can be brought back.)
  const like = likeWish(
    wish.words,
    past.filter((t) => (dayNumber(t.date) < oldest || t.date > end) && !numbers.has(t.id)),
  ).map((t) => `${on(t)}: ${t.done ? cut(t.title, 80) : line(t)}`);

  // What it did for the wishes before: the tasks that are still there and still open.
  const stands = new Map(past.filter((t) => !t.done).map((t) => [t.id, t]));
  const called = (ids: string[]) =>
    ids
      .map((id) => stands.get(id))
      .map((t) => (t ? numberOf(t) : ""))
      .filter(Boolean);
  const before = wish.before.map((b) => {
    const added = called(b.added);
    const moved = b.moved.flatMap((m) => called([m.id]).map((n) => `${n} from ${named(dayNumber(m.from))}`));
    return [
      `They asked: “${cut(b.words, 300)}”`,
      b.said ? `You said: “${cut(b.said, 300)}”` : "",
      added.length ? `You added ${added.join(" ")}` : "",
      moved.length ? `You moved ${moved.join(", ")}` : "",
    ]
      .filter(Boolean)
      .join("\n");
  });

  const part = (name: string, lines: string[]) => (lines.length ? `<${name}>\n${lines.join("\n")}\n</${name}>` : "");
  const kept = count.total
    ? `They have written ${count.total} ${count.total === 1 ? "task" : "tasks"} here${count.since ? ` since ${count.since}` : ""} and done ${count.done} of them.`
    : "They have written no tasks here yet.";
  const text = [
    `Now: ${named(now)}${wish.time ? `, ${wish.time}` : ""}. Their week starts on ${wish.weekStart === 0 ? "Sunday" : "Monday"}. ${kept}`,
    part("days_ahead", [...ahead, `The weeks after: ${weeks.join(", ")}`]),
    part("further_ahead", further),
    part("open_from_earlier_days", open),
    part("keeps_doing", keeps.map((k) => `- ${cut(k.title, 80)}: ${k.times} times, ${k.rhythm}, last ${named(dayNumber(k.last))}`)),
    part("goals", aims),
    part("last_days", last),
    part("same_words_in_the_history", like),
    part("told_you_to_remember", notes ? [cut(notes, 300)] : []),
    part("just_before", before),
    `<request>\n${wish.words}\n</request>`,
  ]
    .filter(Boolean)
    .join("\n\n");

  // (moved twice: the day it was on at first)
  const from = new Map(wish.before.flatMap((b) => b.moved.map((m) => [m.id, m.from] as const)).reverse());
  return { text, today, tasks, goals: near, steps, past, from };
}
