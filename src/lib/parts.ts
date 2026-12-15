import type { Part, SplitPart, Task } from "./types";

/*
 * A big task in parts. The parts live inside their task, on the task itself (every client still shows one task): each
 * has its own words, its own size and its own box, and the task is done when its last part is. Claude offers the parts
 * of a big task once, as it guesses the size (`split`); by hand, any task can be split. Shared by the server and the page.
 */

/** From XL up a task may be several different jobs: only those are offered parts. */
export const SPLIT_FROM = 4;
/** Claude offers 3 to 5 parts, each one sitting at most (L). */
export const OFFER_MIN = 3;
export const OFFER_MAX = 5;
export const PART_SIZE_MAX = 3;
/** By hand there is no real limit: only a guard against runaway scripts, far past what anyone writes. */
export const PARTS_MAX = 50;
export const PART_TITLE_MAX = 200;

/** A new part's id: short, random, and the part's for good. */
export const partId = () => crypto.randomUUID().slice(0, 8);

/** How many of a task's parts are done, and how many it has. */
export const tally = (parts: Part[]) => ({ got: parts.filter((p) => p.done).length, of: parts.length });

/** How far along a task in parts is (0 to 1); undefined for a task in one piece. */
export function progressOf(task: Pick<Task, "parts">) {
  if (!task.parts?.length) return undefined;
  const { got, of } = tally(task.parts);
  return got / of;
}

/** Claude's offer, while there is one to show: on an open task that is still big (the person may say otherwise) and in one piece. */
export const offerOf = (task: Pick<Task, "done" | "parts" | "split" | "size">) =>
  !task.done && !task.parts?.length && (task.size ?? -1) >= SPLIT_FROM && task.split?.length ? task.split : null;

/** The offer taken: its parts become the task's, each still to do. */
export const partsFrom = (split: SplitPart[]): Part[] => split.map((p) => ({ id: partId(), title: p.title, size: p.size, done: false }));

/**
 * Whether a task is done and its parts go together, whoever changes either: what `change` comes to for a task that is
 * `was`. New parts decide: the task is done once every part is (and with no parts at all it is a task in one piece
 * again, as done as it was). Done said on its own: ticking a task ticks all its parts, and opening a finished one opens
 * them all again.
 */
export function settleParts(
  was: Pick<Task, "done" | "parts">,
  change: { done?: boolean; parts?: Part[] | null },
): { done?: boolean; parts?: Part[] | null } {
  if (change.parts !== undefined) {
    const parts = change.parts?.length ? change.parts : null;
    if (parts) return { parts, done: parts.every((p) => p.done) };
    return change.done === undefined ? { parts: null } : { parts: null, done: change.done };
  }
  if (change.done === undefined) return {};
  const parts = was.parts?.length ? was.parts : null;
  if (!parts) return { done: change.done };
  if (change.done) return { done: true, parts: parts.map((p) => (p.done ? p : { ...p, done: true })) };
  return parts.every((p) => p.done) ? { done: false, parts: parts.map((p) => ({ ...p, done: false })) } : { done: false };
}
