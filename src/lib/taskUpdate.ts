import type postgres from "postgres";
import { TASK_COLUMNS } from "./api";
import { sql } from "./db";
import { mergeParts, settleParts } from "./parts";
import type { Task } from "./types";
import { taskColumns, type TaskPatch } from "./validate";

type Db = postgres.ISql;
type Change = Omit<TaskPatch, "partsBase">;
type Columns = Record<string, string | number | boolean | null | undefined | ReturnType<typeof sql.json>>;

/** The task's columns for `change`: the plain ones, and the parts and the offer as JSON (null stays a plain null). */
const columnsOf = (change: Change): Columns => ({
  ...taskColumns(change),
  ...(change.parts === undefined ? {} : { parts: change.parts && sql.json(change.parts) }),
  ...(change.split === undefined ? {} : { split: change.split && sql.json(change.split) }),
});

/**
 * Changes one of the person's tasks; null when there is no such task. Whether it is done and its parts go together
 * (parts.ts): a change to either is worked out against the parts the task has now, with the row held until it is
 * written, so the two never disagree whichever client sent it (the iPhone app knows nothing of parts and only says
 * done). Parts sent with the list they were made from are merged into the parts the task has now, so a tab or a device
 * that is behind changes only what it changed. With `guess`, the size is Claude's guess, which never takes the place of
 * a size the person picked: the rest of the change goes through either way, and the size only where the person hasn't
 * picked one. Anything else (words, day, place, goal, a size) is one statement.
 */
export async function updateTask(userId: string, id: string, patch: TaskPatch, { guess = false } = {}): Promise<Task | null> {
  const { partsBase, ...change } = patch;
  if (change.parts === undefined && change.done === undefined && !guess) return write(sql, userId, id, change);
  return sql.begin(async (tx) => {
    let settled = change;
    if (change.parts !== undefined || change.done !== undefined) {
      const [was] = await tx<Pick<Task, "done" | "parts">[]>`select done, parts from tasks where id = ${id} and user_id = ${userId} for update`;
      if (!was) return null;
      const parts = change.parts === undefined ? undefined : mergeParts(was.parts ?? null, partsBase === undefined ? (was.parts ?? null) : partsBase, change.parts);
      settled = { ...change, ...settleParts(was, { done: change.done, parts }) };
    }
    return guess ? writeGuess(tx, userId, id, settled) : write(tx, userId, id, settled);
  });
}

async function write(db: Db, userId: string, id: string, change: Change): Promise<Task | null> {
  const columns = columnsOf(change);
  const [task] = await db<Task[]>`
    update tasks set ${db(columns, Object.keys(columns))}, updated_at = now()
    where id = ${id} and user_id = ${userId}
    returning ${db.unsafe(TASK_COLUMNS)}`;
  return task ?? null;
}

/** A change whose size is Claude's guess: everything but the size goes in, the size only where the person picked none. */
async function writeGuess(db: Db, userId: string, id: string, change: Change): Promise<Task | null> {
  const columns = columnsOf(change);
  const keys = Object.keys(columns);
  const rest = keys.filter((k) => k !== "size" && k !== "size_by");
  if (rest.length) await db`update tasks set ${db(columns, rest)}, updated_at = now() where id = ${id} and user_id = ${userId}`;
  const [task] = await db<Task[]>`
    update tasks set ${db(columns, keys)}, updated_at = now()
    where id = ${id} and user_id = ${userId} and size_by is distinct from 'me'
    returning ${db.unsafe(TASK_COLUMNS)}`;
  if (task) return task;
  const [kept] = await db<Task[]>`select ${db.unsafe(TASK_COLUMNS)} from tasks where id = ${id} and user_id = ${userId}`;
  return kept ?? null;
}
