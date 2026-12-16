import type { Lang } from "./i18n";
import type { AgentItem, AgentKind, AgentRun } from "./types";
import { plain } from "./validate";

/*
 * The agent (the Agent page): every morning it goes through the person's tasks for the day and starts the ones it can.
 * It drafts the letter, suggests parts for a big task, lists what to ask on a call; for a task that needs the web it
 * writes what to ask Claude, which has the web. When it knows too little it asks one question. It never sends, buys or
 * books anything. The rules both sides keep, shared by the server and the page.
 */

export const AGENT_KINDS: readonly AgentKind[] = ["ask", "letter", "parts", "questions", "web", "none"];
export const isAgentKind = (v: unknown): v is AgentKind => typeof v === "string" && (AGENT_KINDS as readonly string[]).includes(v);

/** The kinds where the agent started the task: it made something the person can use. */
export const started = (kind: AgentKind) => kind === "letter" || kind === "parts" || kind === "questions";

/** What a few words of the person's can change: what the agent started, but not parts already taken (the task's own). */
export const changeable = (kind: AgentKind, inParts: boolean) => started(kind) && !(kind === "parts" && inParts);

/** What the person writes: what the agent should know, an answer to its question, the change they want. */
export const NOTES_MAX = 300;
export const ANSWER_MAX = 500;
export const WORDS_MAX = 300;
/** A letter or a prompt for Claude, as the agent writes it or the person edits it. */
export const TEXT_MAX = 4000;
/** The agent's question, and the things to ask on a call (at most CALL_MAX, each a line). */
export const QUESTION_MAX = 300;
export const CALL_MAX = 8;
export const CALL_LINE_MAX = 200;

/**
 * What the agent typically takes, in tokens, for the words that say so (the Agent page, its settings, Usage): a morning
 * of some six tasks, and an answer, a change or a task given to it (a short letter). Before each request the most it can
 * take is set aside, and the page offers only what today's tokens cover (AgentDay's `need`).
 */
export const MORNING_ABOUT = 1100;
export const REQUEST_ABOUT = 800;

/** The most a link to Claude carries of what it asks, encoded: a longer address may be turned away on the way (414). */
const LINK_ASK_MAX = 6000;

/**
 * Claude on the web, asked `prompt`: it has the web, and with Hyperanchor connected it can tick the task off. A prompt
 * too long for an address is cut at a whole character (`cut`), and the page offers to copy all of it.
 */
export function claudeLink(prompt: string): { href: string; cut: boolean } {
  const whole = plain(prompt);
  let ask = encodeURIComponent(whole);
  const cut = ask.length > LINK_ASK_MAX;
  if (cut) {
    ask = "";
    for (const ch of whole) {
      const one = encodeURIComponent(ch);
      if (ask.length + one.length > LINK_ASK_MAX) break;
      ask += one;
    }
  }
  return { href: `https://claude.ai/new?q=${ask}`, cut };
}

/**
 * What the morning's request streams back, a line of JSON each: the tasks it goes through (in order), what it made for
 * each as soon as it is written, and how it ended: done, with the morning and the tokens left today, or stopped half
 * way (`error`: what went wrong, as the other AI requests say it).
 */
export type RunEvent =
  | { type: "start"; tasks: string[] }
  | { type: "item"; item: AgentItem }
  | { type: "done"; run: AgentRun; left: number }
  | { type: "error"; error: string };

/** A day the person may be on now: their own date is never more than a day from the server's (UTC). */
export function nearToday(day: string, now = new Date()) {
  const utc = Date.parse(`${now.toISOString().slice(0, 10)}T00:00:00Z`);
  return Math.abs(Date.parse(`${day}T00:00:00Z`) - utc) <= 86_400_000;
}

/** The language the app is in: what the agent writes in when a task's own language is unclear. */
export const langOf = (v: unknown): Lang => (v === "ru" || v === "pl" || v === "be" ? v : "en");

/** One line of the person's words; "" when there are none, null when there are too many. */
export function oneLine(v: unknown, max: number) {
  if (typeof v !== "string") return null;
  const s = plain(v).replace(/\s+/g, " ").trim();
  return s.length > max ? null : s;
}

/** Words that keep their lines (a letter, a prompt, the notes); null when there are too many. */
export function lines(v: unknown, max: number) {
  if (typeof v !== "string") return null;
  const s = plain(v).replace(/\r\n?/g, "\n").trim();
  return s.length > max ? null : s;
}

/** The settings as sent: `{ auto?, notes? }`. Returns an error message or the change. */
export function parseSettings(body: unknown): { change: { auto?: boolean; notes?: string } } | { error: string } {
  if (!body || typeof body !== "object") return { error: "Invalid body" };
  const { auto, notes } = body as Record<string, unknown>;
  const change: { auto?: boolean; notes?: string } = {};
  if (auto !== undefined) {
    if (typeof auto !== "boolean") return { error: "Invalid auto" };
    change.auto = auto;
  }
  if (notes !== undefined) {
    const n = lines(notes, NOTES_MAX);
    if (n === null) return { error: "Invalid notes" };
    change.notes = n;
  }
  if (!Object.keys(change).length) return { error: "Nothing to update" };
  return { change };
}

/** What the person did with a result. */
export type ItemChange = { text?: string; ticks?: string[]; step?: "undo" | "redo"; opened?: true };

/**
 * A change to what the agent made, as sent: `{ text }` (the letter or the prompt, edited), `{ ticks }` (the call's
 * questions ticked off, by their words), `{ step: "undo" | "redo" }`, `{ opened: true }` (the prompt went to Claude).
 */
export function parseItemChange(body: unknown): { change: ItemChange } | { error: string } {
  if (!body || typeof body !== "object") return { error: "Invalid body" };
  const { text, ticks, step, opened } = body as Record<string, unknown>;
  const change: ItemChange = {};
  if (text !== undefined) {
    const t = lines(text, TEXT_MAX);
    if (!t) return { error: "Invalid text" };
    change.text = t;
  }
  if (ticks !== undefined) {
    // Words ticked in an earlier version stay, so Undo brings its ticks back: a few dozen at most.
    if (!Array.isArray(ticks) || ticks.length > CALL_MAX * 5) return { error: "Invalid ticks" };
    const words = ticks.map((x) => oneLine(x, CALL_LINE_MAX));
    if (words.some((w) => !w)) return { error: "Invalid ticks" };
    change.ticks = [...new Set(words as string[])];
  }
  if (step !== undefined) {
    if (step !== "undo" && step !== "redo") return { error: "Invalid step" };
    change.step = step;
  }
  if (opened !== undefined) {
    if (opened !== true) return { error: "Invalid opened" };
    change.opened = true;
  }
  if (!Object.keys(change).length) return { error: "Nothing to update" };
  return { change };
}
