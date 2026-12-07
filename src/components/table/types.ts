import type { Sort } from "@/lib/tasks";
import type { Goal, Task } from "@/lib/types";

export type Field = "title" | "description";

export type Editing = { id: string; field: Field; snapshot: Pick<Task, "title" | "description"> };

/**
 * A new task being written on `date`; its text lives in the composer until Enter. A new nonce starts it afresh. New
 * tasks land at the top of the day, in the order they're written: each one after the one added just before (`after`).
 */
export type Composer = { date: string; nonce: number; after?: string };

/** A day's tasks; in the Day view `tasks` holds what's left and `completed` what's done. */
export type Section = { date: string; tasks: Task[]; completed?: Task[] };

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
  /** Shows a goal's card. */
  openGoal: (goalId: string) => void;
  openComposer: (date: string) => void;
  /** What a new task has so far: its words, and its size (the person's pick, or Claude's guess for these words). */
  composerChange: (patch: Partial<Pick<Task, "title" | "description" | "size" | "sizeBy">>) => void;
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
};
