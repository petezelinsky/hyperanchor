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

/** Whether two lists of parts say the same (whatever order their fields come in). */
export const sameParts = (a: Part[] | null | undefined, b: Part[] | null | undefined) =>
  (a?.length ?? 0) === (b?.length ?? 0) &&
  (a ?? []).every((p, i) => {
    const q = b![i];
    return p.id === q.id && p.title === q.title && p.size === q.size && p.done === q.done && !p.withTask === !q.withTask;
  });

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
 * again, as done as it was). Done said on its own: ticking a task ticks the parts still open, marked as ticked along
 * with it, and opening a finished task opens those again (all its parts, when it was finished part by part), so ticking
 * a task and opening it again leaves its parts as they were.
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
  if (change.done) return { done: true, parts: parts.map((p) => (p.done ? p : { ...p, done: true, withTask: true })) };
  if (!parts.every((p) => p.done)) return { done: false };
  const along = parts.some((p) => p.withTask);
  return { done: false, parts: parts.map((p) => (along && !p.withTask ? p : opened(p))) };
}

const opened = ({ withTask: _, ...part }: Part): Part => ({ ...part, done: false });

/**
 * A change to a task's parts made from a copy that may be behind (another tab or device may have changed them since):
 * what turned `base` into `next`, done to the parts the task has `now`. A part this change added, removed or edited is
 * added, removed or edited (only in what it changed); every other part stays as it is now, parts added elsewhere
 * included. The order is this change's where it moved parts, and now's where it didn't. A change sent twice comes to
 * the same parts, and one made from `now` itself is the list it sends.
 */
export function mergeParts(now: Part[] | null, base: Part[] | null, next: Part[] | null): Part[] | null {
  const before = byId(base);
  const after = byId(next);
  const kept = new Map<string, Part>();
  for (const part of now ?? []) {
    const was = before.get(part.id);
    const is = after.get(part.id);
    if (!was) kept.set(part.id, part);
    else if (is) kept.set(part.id, edited(part, was, is));
  }
  for (const part of next ?? []) if (!before.has(part.id) && !kept.has(part.id)) kept.set(part.id, part);

  const ids = (list: Part[] | null) => (list ?? []).map((p) => p.id).filter((id) => kept.has(id));
  const moved = !same(
    (base ?? []).map((p) => p.id).filter((id) => after.has(id)),
    (next ?? []).map((p) => p.id).filter((id) => before.has(id)),
  );
  const order = moved ? weave(ids(next), ids(now)) : weave(ids(now), ids(next));
  const parts = order.slice(0, PARTS_MAX).map((id) => kept.get(id)!);
  return parts.length ? parts : null;
}

const byId = (parts: Part[] | null) => new Map((parts ?? []).map((p) => [p.id, p]));
const same = (a: string[], b: string[]) => a.length === b.length && a.every((id, i) => id === b[i]);

/**
 * A part as it is now, with what the change from `was` to `is` changed in it. A box that changed says itself whether it
 * was ticked along with its task (an Undo ticks it again as it was).
 */
function edited(now: Part, was: Part, is: Part): Part {
  const { withTask: along, ...part } = now;
  const ticked = is.done !== was.done;
  const withTask = ticked ? is.done && is.withTask : along;
  return {
    ...part,
    title: is.title !== was.title ? is.title : now.title,
    size: is.size !== was.size ? is.size : now.size,
    done: ticked ? is.done : now.done,
    ...(withTask ? { withTask } : {}),
  };
}

/** `ids` in their order, with the ones only `other` has put in after the one before them there (first, if none is). */
function weave(ids: string[], other: string[]) {
  const out = [...ids];
  other.forEach((id, i) => {
    if (out.includes(id)) return;
    const prev = other
      .slice(0, i)
      .reverse()
      .find((p) => out.includes(p));
    out.splice(prev === undefined ? 0 : out.indexOf(prev) + 1, 0, id);
  });
  return out;
}
