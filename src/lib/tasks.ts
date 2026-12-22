import type { Task } from "./types";

/*
 * The order of a day's tasks: the person's own. A new one goes where it was added, and from then on they move it by hand.
 */

/** Where a task stands in its day: its position once it was given one, the moment it was added until then. */
export const placeOf = (t: Task) => t.position ?? Date.parse(t.createdAt);

/** Tasks in their order (a sorted copy). Two in the same place stand as they were added, so rows never shuffle. */
export const sortTasks = (tasks: Task[]): Task[] =>
  [...tasks].sort((a, b) => placeOf(a) - placeOf(b) || a.createdAt.localeCompare(b.createdAt) || a.id.localeCompare(b.id));

/** A position that puts a task between `before` and `after` (either may be missing) in their order. */
export function placeBetween(before: Task | undefined, after: Task | undefined): number {
  if (before && after) return (placeOf(before) + placeOf(after)) / 2;
  if (before) return placeOf(before) + 1000;
  if (after) return placeOf(after) - 1000;
  return Date.now();
}
