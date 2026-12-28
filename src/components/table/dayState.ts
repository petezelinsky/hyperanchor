import { dayDiff, dayName, formatShort, parseYmd, relativeDay } from "@/lib/dates";
import type { Task } from "@/lib/types";
import type { DropTarget } from "../drag";
import type { MenuState } from "./TaskMenu";
import type { Section, TableState } from "./types";

/** A day as short as it can be said: "Tomorrow", "Friday" within the week ahead, "Dec 30". */
export function shortDay(date: string, todayKey: string) {
  const d = parseYmd(date);
  const ahead = dayDiff(d, parseYmd(todayKey));
  return relativeDay(date, todayKey) ?? (ahead > 0 && ahead < 7 ? dayName(d) : formatShort(d));
}

/** How a day stands among the others of its week, the same on the board and in the list. */
export function dayState(s: Section, state: TableState, menu: MenuState, dragging: Task | null, target: DropTarget | null) {
  const past = s.date < state.todayKey;
  const composing = state.composer?.date === s.date;
  // The day a task from another one would land in lights up (within its own day the line is enough).
  const hot = target?.zone === "list" && target.date === s.date && dragging?.date !== s.date;
  // A day gone by is quieter (`day-gone` in globals.css), unless the person is at work in it.
  const held = (t: Task) => t.id === state.selectedId || t.id === menu?.task.id || t.id === state.editing?.id || t.id === state.writingPart;
  return {
    day: parseYmd(s.date),
    today: s.date === state.todayKey,
    past,
    composing,
    hot,
    quiet: past && !hot && !composing && !s.tasks.some(held) && !s.completed.some(held),
    total: s.tasks.length + s.completed.length,
    // (one just ticked is still among what's left while its tick plays)
    done: s.completed.length + s.tasks.filter((t) => t.done).length,
  };
}
