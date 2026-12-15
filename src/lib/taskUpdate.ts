import { TASK_COLUMNS } from "./api";
import { sql } from "./db";
import { settleParts } from "./parts";
import type { Task } from "./types";
import { taskColumns, type TaskPatch } from "./validate";

type Columns = Record<string, string | number | boolean | null | undefined | ReturnType<typeof sql.json>>;

/** The task's columns for `patch`: the plain ones, and the parts and the offer as JSON (null stays a plain null). */
const columnsOf = (patch: TaskPatch): Columns => ({
  ...taskColumns(patch),
  ...(patch.parts === undefined ? {} : { parts: patch.parts && sql.json(patch.parts) }),
  ...(patch.split === undefined ? {} : { split: patch.split && sql.json(patch.split) }),
});

/**
 * Changes one of the person's tasks; null when there is no such task. Whether it is done and its parts go together
 * (parts.ts): a change to either is worked out against the parts the task has now, in one transaction, so the two
 * never disagree whichever client sent it (the iPhone app knows nothing of parts and only says done). With `guess`, the
 * size is Claude's guess, which never takes the place of a size the person picked: the rest of the change goes through
 * either way, and the size only where the person hasn't picked one.
 */
export async function updateTask(userId: string, id: string, patch: TaskPatch, { guess = false } = {}): Promise<Task | null> {
  return sql.begin(async (tx) => {
    let change = patch;
    if (patch.parts !== undefined || patch.done !== undefined) {
      const [was] = await tx<Pick<Task, "done" | "parts">[]>`select done, parts from tasks where id = ${id} and user_id = ${userId} for update`;
      if (!was) return null;
      change = { ...patch, ...settleParts(was, patch) };
    }
    const columns = columnsOf(change);
    const keys = Object.keys(columns);
    if (guess) {
      const rest = keys.filter((k) => k !== "size" && k !== "size_by");
      if (rest.length) await tx`update tasks set ${tx(columns, rest)}, updated_at = now() where id = ${id} and user_id = ${userId}`;
    }
    const [task] = await tx<Task[]>`
      update tasks set ${tx(columns, keys)}, updated_at = now()
      where id = ${id} and user_id = ${userId} ${guess ? tx`and size_by is distinct from 'me'` : tx``}
      returning ${tx.unsafe(TASK_COLUMNS)}`;
    if (task || !guess) return task ?? null;
    const [kept] = await tx<Task[]>`select ${tx.unsafe(TASK_COLUMNS)} from tasks where id = ${id} and user_id = ${userId}`;
    return kept ?? null;
  });
}
