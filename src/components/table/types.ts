import type { Goal, Part, SizeBy, SplitPart, Task } from "@/lib/types";

/** The task whose title is being edited, and the title it had. */
export type Editing = { id: string; was: string };

/**
 * A new task as it is written: its words, its size (the person's pick, or Claude's guess for these words), and the parts
 * Claude offers for these words, which it keeps if it is big.
 */
export type Draft = { title: string; size: number | null; sizeBy: SizeBy | null; split: SplitPart[] | null };

/**
 * A new task being written on `date`. Typing changes its `draft` in place, so a key press draws the line it is written
 * on again and nothing else, and the words are still there when the page is laid out anew around it. A new nonce starts
 * it afresh. New tasks land at the top of the day, in the order they're written: each one after the one added just
 * before (`after`).
 */
export type Composer = { date: string; nonce: number; after?: string; draft: Draft };

/**
 * A day's tasks: what's left, and what's done. `spoken`: the first of those left are what the person has just said
 * (Speak), some of them perhaps for other days, or it is on its way.
 */
export type Section = { date: string; tasks: Task[]; completed: Task[]; spoken?: boolean };

/** Everything a table can ask the app to do. Implemented once in TaskApp. */
export type TableActions = {
  select: (id: string | null) => void;
  startEdit: (id: string) => void;
  finishEdit: () => void;
  cancelEdit: () => void;
  /** The title so far, as it is edited. */
  rename: (id: string, title: string) => void;
  /** Ticks the task or opens it again. `byKeys`: ticked from the keyboard, the pick goes on to the next one left. */
  toggle: (task: Task, byKeys?: boolean) => void;
  move: (task: Task, date: string) => void;
  remove: (task: Task) => void;
  /** Ties the task to a goal as one of its steps (null: to none). */
  goal: (task: Task, goalId: string | null) => void;
  /** How big the task is, as the person picked it (0 to 5, XS to XXL). */
  size: (task: Task, size: number) => void;
  /**
   * The task's parts changed (one ticked, sized, renamed or added): the whole new list, null for none. The task is done
   * once every part is. `undone` is what Undo says when it takes the change back.
   */
  parts: (task: Task, parts: Part[] | null, undone: string) => void;
  /** Takes a part out: says so, with the way back. */
  dropPart: (task: Task, part: Part) => void;
  /** Claude's offer taken: its parts become the task's. */
  split: (task: Task) => void;
  /** Claude's offer turned down, for good ("Keep as one"). */
  keepWhole: (task: Task) => void;
  /** Opens the line to write a new part of this task on (null closes it). */
  writePart: (id: string | null) => void;
  /** Shows a goal's card. */
  openGoal: (goalId: string) => void;
  /** Starts a new task on a day; one being written there already goes on. */
  openComposer: (date: string) => void;
  /** What a new task has so far. */
  composerChange: (patch: Partial<Draft>) => void;
  composerSubmit: (keepOpen: boolean) => void;
  composerCancel: () => void;
};

export type TableState = {
  todayKey: string;
  /** The person's goals: a task names the one it is a step of, and its menu offers the open ones. */
  goals: Goal[];
  selectedId: string | null;
  editing: Editing | null;
  composer: Composer | null;
  /** Claude guesses a new task's size as it is written (the server can, and the person hasn't turned it off). */
  sizing: boolean;
  /** The task whose line for a new part is open, if any. */
  writingPart: string | null;
  /**
   * Phones: a new task is written in the bar at the foot of the page (PhoneBar), for this day, and the lists hold no line
   * of their own for it. `writing`: the field has the keys, and the day keeps the task's place open under its open ones.
   */
  bar: { date: string; writing: boolean } | null;
};
