import type { Sort } from "@/lib/tasks";
import type { Goal, Part, Task } from "@/lib/types";

export type Field = "title" | "description";

export type Editing = { id: string; field: Field; snapshot: Pick<Task, "title" | "description"> };

/**
 * A new task being written on `date`; its text lives in the composer until Enter. A new nonce starts it afresh. New
 * tasks land at the top of the day, in the order they're written: each one after the one added just before (`after`).
 */
export type Composer = { date: string; nonce: number; after?: string };

/**
 * A day's tasks; in the Day view `tasks` holds what's left and `completed` what's done. While the person speaks (and for
 * a moment after), the first `spoken.count` of `tasks` are what they have just said, some of them perhaps for other
 * days; `spoken.waiting`: one more is on its way.
 */
export type Section = { date: string; tasks: Task[]; completed?: Task[]; spoken?: { count: number; waiting: boolean } };

/** Everything a table can ask the app to do. Implemented once in TaskApp. */
export type TableActions = {
  select: (id: string | null) => void;
  startEdit: (id: string, field: Field) => void;
  finishEdit: () => void;
  cancelEdit: () => void;
  change: (id: string, patch: Partial<Pick<Task, "title" | "description">>) => void;
  toggle: (task: Task) => void;
  move: (task: Task, date: string) => void;
  remove: (task: Task) => void;
  /** Ties the task to a goal as one of its steps (null: to none). */
  goal: (task: Task, goalId: string | null) => void;
  /** How big the task is, as the person picked it (0 to 5, XS to XXL). */
  size: (task: Task, size: number) => void;
  /**
   * The task's parts changed (one ticked, sized, renamed, added or taken out): the whole new list, null for none. The
   * task is done once every part is. `undone` is what Undo says when it takes the change back; `toast`, if given, is
   * said at once, with Undo beside it.
   */
  parts: (task: Task, parts: Part[] | null, undone: string, toast?: string) => void;
  /** Claude's offer taken: its parts become the task's. */
  split: (task: Task) => void;
  /** Claude's offer waved away, for good ("Not now"). */
  keepWhole: (task: Task) => void;
  /** Opens the line to write a new part of this task on (null closes it). */
  writePart: (id: string | null) => void;
  /** Shows a goal's card. */
  openGoal: (goalId: string) => void;
  openComposer: (date: string) => void;
  /** What a new task has so far: its words, and its size (the person's pick, or Claude's guess for these words). */
  composerChange: (patch: Partial<Pick<Task, "title" | "description" | "size" | "sizeBy" | "split">>) => void;
  composerSubmit: (keepOpen: boolean) => void;
  composerCancel: () => void;
  sort: (sort: Sort) => void;
};

export type TableState = {
  todayKey: string;
  /** The person's goals: a task names the one it is a step of, and its menu offers the open ones. */
  goals: Goal[];
  selectedId: string | null;
  editing: Editing | null;
  composer: Composer | null;
  sort: Sort;
  /** Claude guesses a new task's size as it is written (the server can, and the person hasn't turned it off). */
  sizing: boolean;
  /** The task whose line for a new part is open, if any. */
  writingPart: string | null;
};
