import type { WeekStart } from "./dates";
import type { Task } from "./types";
import { isDate, isUuid, plain } from "./validate";

/*
 * The agent (the Agent page): the person writes in their own words what they want planned ("Tasks for Friday, a light
 * day"), and it writes the tasks, going by everything they have done here. The server reads the history and asks Claude
 * (agentHistory.ts, agentPlan.ts); the page carries out what comes back the way it saves any other change, so Undo and
 * working offline are the app's own. What both sides keep to is here.
 */

/** The most a wish can say, and the most the agent is told to remember. */
export const WISH_MAX = 2000;
export const NOTES_MAX = 300;
/** How many wishes before this one it is reminded of, for "lighter" or "not the gym" to make sense. */
export const BEFORE_MAX = 3;
/** The most tasks one answer writes or changes. */
export const OPS_MAX = 120;
/** Its sentence about the plan. */
export const SAY_MAX = 300;
/** The most tasks that are asked for on one day at once, by hand or in words. */
export const MORE_MAX = 20;

/** From this hour on (the person's own) today is nearly over: what names no day begins with tomorrow. */
export const EVENING = 18;

/** A day the person fills by hand: how many tasks they want on it, besides those that are there. */
export type Fill = { day: string; more: number };

/**
 * How many tasks to put on a day that holds `have` of them: `plan`, up to a usual day of theirs, and a few in any case
 * (they asked for it); `more`, when they want a lot of it: up to a busy day of theirs, and some more even then, for no day
 * is ever full; `light`, up to half of a usual one. `often` is what such a day usually holds (0: they leave it empty as a
 * rule; null: not known), `busy` what their busy ones did (0: not known). `evening`: it is today, and nearly over, so what
 * is left of it is short.
 */
export function roomOn(have: number, often: number | null, busy: number, evening = false) {
  const usual = often ?? 4;
  const upTo = (n: number, least: number, most = MORE_MAX) => Math.min(most, Math.max(least, Math.round(n) - have));
  return {
    plan: upTo(usual, often === 1 ? 2 : 3, evening ? 2 : MORE_MAX),
    more: upTo(Math.max(busy, usual + 3), 4, evening ? 4 : MORE_MAX),
    light: upTo(usual / 2, 1, evening ? 1 : MORE_MAX),
  };
}

/**
 * A wish before this one, and what came of it: what the agent said, the tasks it added, and those it moved, with the day
 * each came from.
 */
export type Earlier = { words: string; said: string; added: string[]; moved: { id: string; from: string }[] };

/**
 * What the person asks for, on their own day and time (`time` is "HH:MM"; null when not known), and the day they filled by
 * hand, if they did.
 */
export type Wish = {
  words: string;
  today: string;
  time: string | null;
  weekStart: WeekStart;
  before: Earlier[];
  fill?: Fill;
};

/** The Agent page as it opens: whether this server can plan, what it goes by, and what is left of its tokens today. */
export type AgentPage = {
  ready: boolean;
  /** How many tasks and open goals of the person's it reads. */
  tasks: number;
  goals: number;
  /** What the person told it to remember. */
  notes: string;
  /** How many tasks each weekday of theirs usually holds (0 is Sunday; null: not known), and a busy day of theirs. */
  usual: (number | null)[];
  busy: number;
  /** Its tokens left today, and the least a wish takes: with fewer there is no use in asking. */
  left: number;
  need: number;
};

/** A task as the agent writes it (all of it is in the title: a note wouldn't be seen on the web). */
export type NewTask = Pick<Task, "title" | "description" | "date"> & { size: number | null; goalId: string | null };

/**
 * What a wish streams back, a line of JSON each: a day as it is begun, with how many tasks are to come to it, and each task
 * as soon as it is decided (a new one, with the goal's step it takes, if any; one moved, changed or removed, as the task is
 * right now); then its sentence and what it now remembers. `done` ends it, with the tokens left today; so does `error` (the
 * words of the other AI requests: see claude.ts), and what came before it stands.
 */
export type AgentEvent =
  | { type: "day"; day: string; count: number }
  | { type: "add"; task: NewTask; stepId?: string }
  | { type: "move"; task: Task; date: string }
  | { type: "change"; task: Task; title?: string; size?: number }
  | { type: "remove"; task: Task }
  | { type: "say"; text: string }
  | { type: "notes"; notes: string }
  | { type: "done"; left: number }
  | { type: "error"; error: string; left?: number };

/** A day the person may be on now: their own date is never more than a day from the server's (UTC). */
export function nearToday(day: string, now = new Date()) {
  const utc = Date.parse(`${now.toISOString().slice(0, 10)}T00:00:00Z`);
  return Math.abs(Date.parse(`${day}T00:00:00Z`) - utc) <= 86_400_000;
}

/** The person's words, with their lines; null when there are too many (or none were sent at all). */
export function wordsOf(v: unknown, max: number) {
  if (typeof v !== "string") return null;
  const s = plain(v).replace(/\r\n?/g, "\n").trim();
  return s.length > max ? null : s;
}

/** The wishes before this one, as sent; null when they aren't that. */
function earlierOf(v: unknown): Earlier[] | null {
  if (v === undefined) return [];
  if (!Array.isArray(v) || v.length > BEFORE_MAX) return null;
  const out: Earlier[] = [];
  for (const item of v) {
    const { words, said, added, moved } = (item && typeof item === "object" ? item : {}) as Record<string, unknown>;
    const asked = wordsOf(words, WISH_MAX);
    const answered = wordsOf(said, SAY_MAX);
    if (!asked || answered === null) return null;
    if (!Array.isArray(added) || added.length > OPS_MAX || !added.every(isUuid)) return null;
    if (!Array.isArray(moved) || moved.length > OPS_MAX || !moved.every((m) => isUuid(m?.id) && isDate(m?.from))) return null;
    out.push({ words: asked, said: answered, added, moved: moved.map((m) => ({ id: m.id, from: m.from })) });
  }
  return out;
}

/** The day filled by hand, as sent: from their today to a year on. Null when it isn't that. */
function fillOf(v: unknown, today: string): Fill | null {
  const { day, more } = (v && typeof v === "object" ? v : {}) as Record<string, unknown>;
  if (!isDate(day) || day < today || Date.parse(day) - Date.parse(today) > 366 * 86_400_000) return null;
  return typeof more === "number" && Number.isInteger(more) && more >= 1 && more <= MORE_MAX ? { day, more } : null;
}

/** A wish as sent: `{ words, today, time?, weekStart?, before?, fill? }`. Returns an error message or the wish. */
export function parseWish(body: unknown, now = new Date()): { wish: Wish } | { error: string } {
  if (!body || typeof body !== "object") return { error: "Invalid body" };
  const { words, today, time, weekStart, before, fill } = body as Record<string, unknown>;
  const asked = wordsOf(words, WISH_MAX);
  if (!asked) return { error: "Invalid words" };
  if (!isDate(today) || !nearToday(today, now)) return { error: "Invalid date" };
  if (time !== undefined && !(typeof time === "string" && /^([01]\d|2[0-3]):[0-5]\d$/.test(time))) return { error: "Invalid time" };
  const earlier = earlierOf(before);
  if (!earlier) return { error: "Invalid before" };
  const filled = fill === undefined ? undefined : fillOf(fill, today);
  if (filled === null) return { error: "Invalid fill" };
  const wish = { words: asked, today, time: time ?? null, weekStart: weekStart === 0 ? 0 : 1, before: earlier } as const;
  return { wish: { ...wish, ...(filled ? { fill: filled } : {}) } };
}
