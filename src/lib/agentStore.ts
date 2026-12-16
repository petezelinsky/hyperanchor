import { started } from "./agent";
import { NOTE_READ, type AgentTask, type Made } from "./agentWork";
import { sql } from "./db";
import { sameTitle } from "./sizes";
import type { AgentBody, AgentItem, AgentRun } from "./types";

/*
 * What the agent keeps (db/schema.sql): its settings on the person's profile, its morning for each day (agent_runs), and
 * what it made for each task (agent_items, gone with the task). Every read and write is the person's own: by user id.
 */

/** The agent's settings, and the name it signs letters with (the one the person chose, or the one from their account). */
export async function settingsOf(userId: string) {
  const [row] = await sql<{ auto: boolean; notes: string; name: string }[]>`
    select agent_auto as auto, agent_notes as notes, coalesce(nullif(chosen_name, ''), name) as name from users where id = ${userId}`;
  return row ?? { auto: false, notes: "", name: "" };
}

/**
 * Changes the settings. Null when there is no such person (every sign-in adds them, on the web and on the iPhone, so the
 * account was just deleted, maybe on another device): a profile is never made again here.
 */
export async function saveSettings(userId: string, change: { auto?: boolean; notes?: string }) {
  const [row] = await sql<{ auto: boolean; notes: string }[]>`
    update users set
      agent_auto = coalesce(${change.auto ?? null}::boolean, agent_auto),
      agent_notes = coalesce(${change.notes ?? null}::text, agent_notes)
    where id = ${userId}
    returning agent_auto as auto, agent_notes as notes`;
  return row ?? null;
}

// A request going through the tasks lasts a minute at most (the route's maxDuration), and says it is still at work with
// each task it keeps: past this, nobody is working.
const RUN_COLUMNS = `day::text as day, started_at as "startedAt", ended_at as "endedAt",
  coalesce(working_at > now() - interval '90 seconds', false) as working, seen, started, tokens`;

type RunRow = Omit<AgentRun, "startedAt" | "endedAt"> & { startedAt: Date; endedAt: Date | null };
const toRun = (r: RunRow): AgentRun => ({ ...r, startedAt: r.startedAt.toISOString(), endedAt: r.endedAt?.toISOString() ?? null });

export async function runOf(userId: string, day: string): Promise<AgentRun | null> {
  const [row] = await sql<RunRow[]>`select ${sql.unsafe(RUN_COLUMNS)} from agent_runs where user_id = ${userId} and day = ${day}`;
  return row ? toRun(row) : null;
}

/**
 * Takes the day's morning for one request, by its `claim` (a fresh id): a new morning, or one that stopped half way. Null
 * when the morning is done, or another request is going through it right now.
 */
export async function claimRun(userId: string, day: string, claim: string): Promise<AgentRun | null> {
  const [row] = await sql<RunRow[]>`
    insert into agent_runs (user_id, day, working_at, claim) values (${userId}, ${day}, now(), ${claim})
    on conflict (user_id, day) do update set working_at = now(), claim = excluded.claim
      where agent_runs.ended_at is null and (agent_runs.working_at is null or agent_runs.working_at < now() - interval '90 seconds')
    returning ${sql.unsafe(RUN_COLUMNS)}`;
  return row ? toRun(row) : null;
}

/**
 * What the morning made for a task, kept and counted (as started when the agent made something the person can use), by
 * the request that holds the morning: each one tells the others it is still at work. Null when there is nothing to keep
 * it for: the task was deleted meanwhile, or the agent was given it meanwhile and has something for it already. "lost"
 * when the morning isn't this request's any more.
 */
export async function keepMorning(userId: string, day: string, claim: string, taskId: string, made: Made): Promise<StoredItem | null | "lost"> {
  return sql.begin(async (tx) => {
    const [held] = await tx`
      update agent_runs set working_at = now() where user_id = ${userId} and day = ${day} and claim = ${claim} and ended_at is null
      returning 1 as held`;
    if (!held) return "lost" as const;
    const [row] = await tx<ItemRow[]>`
      insert into agent_items (task_id, user_id, kind, question, body)
      select id, user_id, ${made.kind}, ${made.question}, ${sql.json(made.body)} from tasks where id = ${taskId} and user_id = ${userId}
      on conflict (task_id) do nothing
      returning ${sql.unsafe(ITEM_COLUMNS)}`;
    if (!row) return null;
    await tx`
      update agent_runs set seen = seen + 1, started = started + ${started(made.kind) ? 1 : 0}
      where user_id = ${userId} and day = ${day}`;
    return toItem(row);
  });
}

/**
 * The request going through the morning is over: what it cost is added, and while the morning is still its own, it lets
 * go of it (with `ended`, the morning is done).
 */
export async function stopRun(userId: string, day: string, claim: string, tokens: number, ended: boolean): Promise<AgentRun | null> {
  const [row] = await sql<RunRow[]>`
    update agent_runs set
      tokens = tokens + ${tokens},
      ended_at = case when claim = ${claim} and ${ended}::boolean then now() else ended_at end,
      working_at = case when claim = ${claim} then null else working_at end,
      claim = case when claim = ${claim} then null else claim end
    where user_id = ${userId} and day = ${day}
    returning ${sql.unsafe(RUN_COLUMNS)}`;
  return row ? toRun(row) : null;
}

/** A task of the day's, as the agent reads it, with its id and whether it is done. */
export type DayTask = AgentTask & { id: string; date: string; done: boolean };

// Only the start of a description: the agent reads a few lines of it (twice as many characters, for the spaces it folds).
const TASK_FIELDS = `id, date::text as date, title, left(description, ${NOTE_READ * 2}) as description, done,
  case when jsonb_typeof(parts) = 'array' then jsonb_array_length(parts) > 0 else false end as "inParts"`;

export async function taskOf(userId: string, id: string): Promise<DayTask | null> {
  const [row] = await sql<DayTask[]>`select ${sql.unsafe(TASK_FIELDS)} from tasks where id = ${id} and user_id = ${userId}`;
  return row ?? null;
}

/** The first `limit` of the day's tasks the agent hasn't seen yet and that are still open, in the person's own order. */
export async function unseenTasks(userId: string, day: string, limit: number): Promise<DayTask[]> {
  return sql<DayTask[]>`
    select ${sql.unsafe(TASK_FIELDS)} from tasks t
    where user_id = ${userId} and date = ${day} and not done and not exists (select 1 from agent_items i where i.task_id = t.id)
    order by coalesce("position", extract(epoch from created_at) * 1000), created_at, id
    limit ${limit}`;
}

/** All the day's tasks, oldest first (to find one by its words: see sameTitle). */
export async function tasksOn(userId: string, day: string): Promise<DayTask[]> {
  return sql<DayTask[]>`select ${sql.unsafe(TASK_FIELDS)} from tasks where user_id = ${userId} and date = ${day} order by created_at`;
}

// A request about one item lasts a minute at most (the routes' maxDuration): past this, nobody is on it.
const ITEM_COLUMNS = `task_id as "taskId", kind, question, body, answer, ticks, opened_at as "openedAt",
  jsonb_array_length(versions) as undo, jsonb_array_length(redo) as redo, created_at as "createdAt",
  coalesce(working_at > now() - interval '75 seconds', false) as working`;

/** An item as it is kept: the routes add what one more request about it needs (agentWork.ts, itemNeed). */
export type StoredItem = Omit<AgentItem, "need">;

type ItemRow = Omit<StoredItem, "openedAt" | "createdAt"> & { openedAt: Date | null; createdAt: Date };
const toItem = (r: ItemRow): StoredItem => ({ ...r, openedAt: r.openedAt?.toISOString() ?? null, createdAt: r.createdAt.toISOString() });

/** What the agent made for the day's tasks, oldest first. */
export async function itemsOn(userId: string, day: string): Promise<StoredItem[]> {
  const rows = await sql<ItemRow[]>`
    select ${sql.unsafe(ITEM_COLUMNS)} from agent_items
    where user_id = ${userId} and task_id in (select id from tasks where user_id = ${userId} and date = ${day})
    order by created_at, task_id`;
  return rows.map(toItem);
}

/**
 * The person's answers that wait for tokens (kept with the agent's question when there were too few), whatever day their
 * task is on: the oldest `limit` of open tasks that no request is on, each with its task as the agent reads it.
 */
export async function waitingAnswers(userId: string, limit: number): Promise<{ item: StoredItem; task: DayTask }[]> {
  const rows = await sql<ItemRow[]>`
    select ${sql.unsafe(ITEM_COLUMNS)} from agent_items i
    where user_id = ${userId} and kind = 'ask' and answer is not null and (working_at is null or working_at < now() - interval '75 seconds')
      and exists (select 1 from tasks t where t.id = i.task_id and t.user_id = ${userId} and not t.done)
    order by updated_at, task_id
    limit ${limit}`;
  if (!rows.length) return [];
  const tasks = await sql<DayTask[]>`select ${sql.unsafe(TASK_FIELDS)} from tasks where user_id = ${userId} and id in ${sql(rows.map((r) => r.taskId))}`;
  const byId = new Map(tasks.map((t) => [t.id, t]));
  return rows.flatMap((r) => {
    const task = byId.get(r.taskId);
    return task ? [{ item: toItem(r), task }] : [];
  });
}

export async function itemOf(userId: string, taskId: string): Promise<StoredItem | null> {
  const [row] = await sql<ItemRow[]>`select ${sql.unsafe(ITEM_COLUMNS)} from agent_items where task_id = ${taskId} and user_id = ${userId}`;
  return row ? toItem(row) : null;
}

/*
 * One request about an item at a time: an answer, a change or a task given to the agent takes the item (by a fresh id,
 * its `claim`) before it calls Claude, and what it made is kept only while the item is still its own. The claim goes
 * stale with the request; the request lets go of it when it is over.
 */

/** Takes a task's item for one request. Null when there is no item, or another request is on it right now. */
export async function holdItem(userId: string, taskId: string, claim: string): Promise<StoredItem | null> {
  const [row] = await sql<ItemRow[]>`
    update agent_items set working_at = now(), claim = ${claim}
    where task_id = ${taskId} and user_id = ${userId} and (working_at is null or working_at < now() - interval '75 seconds')
    returning ${sql.unsafe(ITEM_COLUMNS)}`;
  return row ? toItem(row) : null;
}

/** The request is over: the item is free again (unless the request went stale and another one has it). */
export async function letGo(userId: string, taskId: string, claim: string) {
  await sql`update agent_items set working_at = null, claim = null where task_id = ${taskId} and user_id = ${userId} and claim = ${claim}`;
}

/**
 * What the agent made with the person's answer, in place of its question, by the request holding the item: the question
 * and the answer stay with it (left to the person, too, when Claude wouldn't help). Null when the item is gone.
 */
export async function saveAnswer(userId: string, taskId: string, claim: string, answer: string, made: Made): Promise<StoredItem | null> {
  const [row] = await sql<ItemRow[]>`
    update agent_items set
      kind = ${made.kind}, body = ${sql.json(made.body)}, answer = ${answer},
      versions = '[]', redo = '[]', ticks = '[]', opened_at = null, updated_at = now(), working_at = null, claim = null
    where task_id = ${taskId} and user_id = ${userId} and claim = ${claim} and kind = 'ask'
    returning ${sql.unsafe(ITEM_COLUMNS)}`;
  return row ? toItem(row) : null;
}

/**
 * The question still waits, by the request holding the item: with the person's answer kept for when there are tokens
 * again (the page sends it then), or with none (`answer` null).
 */
export async function keepAnswer(userId: string, taskId: string, claim: string, answer: string | null): Promise<StoredItem | null> {
  const [row] = await sql<ItemRow[]>`
    update agent_items set answer = ${answer}, updated_at = now(), working_at = null, claim = null
    where task_id = ${taskId} and user_id = ${userId} and claim = ${claim} and kind = 'ask'
    returning ${sql.unsafe(ITEM_COLUMNS)}`;
  return row ? toItem(row) : null;
}

/** What a request found for a task given to the agent (see takeGiven). */
export type Given =
  | { done: true }
  | { exists: true }
  | { taskId: string; item: StoredItem; held: false }
  | { taskId: string; item: StoredItem; held: true; fresh: boolean };

/**
 * A task given to the agent (`title`, and `id` for a new one), found among the day's or added at its end, with its item
 * taken for this request: all under a lock on the day's task by these words, so that a second give of the same words, or
 * the same give sent again, finds the first one's. `done`: the day has it, done; `exists`: the id is another task's; not
 * `held`: the agent made something for it already, or another request is on it (`item.working`); `held`: the item is
 * this request's, made for it just now (`fresh`, as yet left to the person) or one the agent had left.
 */
export async function takeGiven(userId: string, day: string, title: string, id: string, claim: string): Promise<Given> {
  const words = sameTitle(title);
  return sql.begin(async (tx) => {
    await tx`select pg_advisory_xact_lock(hashtextextended(${`agent-give:${userId}:${day}:${words}`}, 0))`;
    const ofDay = await tx<{ id: string; title: string; done: boolean }[]>`
      select id, title, done from tasks where user_id = ${userId} and date = ${day} order by created_at`;
    const same = ofDay.find((t) => sameTitle(t.title) === words);
    if (same?.done) return { done: true as const };
    let taskId = same?.id;
    if (!taskId) {
      const [added] = await tx<{ id: string }[]>`
        insert into tasks (id, user_id, date, title) values (${id}, ${userId}, ${day}, ${title})
        on conflict (id) do nothing
        returning id`;
      if (!added) return { exists: true as const };
      taskId = added.id;
    }
    const [had] = await tx<ItemRow[]>`select ${sql.unsafe(ITEM_COLUMNS)} from agent_items where task_id = ${taskId} and user_id = ${userId}`;
    if (had && (had.kind !== "none" || had.working)) return { taskId, item: toItem(had), held: false as const };
    const [row] = had
      ? await tx<ItemRow[]>`
          update agent_items set working_at = now(), claim = ${claim} where task_id = ${taskId} and user_id = ${userId}
          returning ${sql.unsafe(ITEM_COLUMNS)}`
      : await tx<ItemRow[]>`
          insert into agent_items (task_id, user_id, kind, working_at, claim) values (${taskId}, ${userId}, 'none', now(), ${claim})
          returning ${sql.unsafe(ITEM_COLUMNS)}`;
    return { taskId, item: toItem(row), held: true as const, fresh: !had };
  });
}

/**
 * What the agent made for a task given to it, by the request holding its item: the task starts over, at the end of the
 * page. Null when the item is gone.
 */
export async function saveGiven(userId: string, taskId: string, claim: string, made: Made): Promise<StoredItem | null> {
  const [row] = await sql<ItemRow[]>`
    update agent_items set
      kind = ${made.kind}, question = ${made.question}, body = ${sql.json(made.body)}, answer = null,
      versions = '[]', redo = '[]', ticks = '[]', opened_at = null, created_at = now(), updated_at = now(), working_at = null, claim = null
    where task_id = ${taskId} and user_id = ${userId} and claim = ${claim}
    returning ${sql.unsafe(ITEM_COLUMNS)}`;
  return row ? toItem(row) : null;
}

/** A task given to the agent that it couldn't go through: the item made for the request goes again, as if never seen. */
export async function dropGiven(userId: string, taskId: string, claim: string) {
  await sql`delete from agent_items where task_id = ${taskId} and user_id = ${userId} and claim = ${claim} and kind = 'none'`;
}

/** Earlier results kept for Undo after changes: the last few. */
const VERSIONS_MAX = 10;

/**
 * A change made, by the request holding the item, while the result is still the one it changed (`from`): the result is
 * replaced, and the one before can be brought back (Undo); Redo starts over. Null otherwise (changed meanwhile, or gone).
 */
export async function changeItem(userId: string, taskId: string, claim: string, from: AgentBody, body: AgentBody): Promise<StoredItem | null> {
  const [row] = await sql<ItemRow[]>`
    update agent_items set
      versions = (case when jsonb_array_length(versions) >= ${VERSIONS_MAX} then versions - 0 else versions end) || jsonb_build_array(body),
      redo = '[]', body = ${sql.json(body)}, updated_at = now(), working_at = null, claim = null
    where task_id = ${taskId} and user_id = ${userId} and claim = ${claim} and body = ${sql.json(from)}
    returning ${sql.unsafe(ITEM_COLUMNS)}`;
  return row ? toItem(row) : null;
}

/** Undo brings back the result before the last change, Redo the change again. Null when there is nothing to bring back. */
export async function stepItem(userId: string, taskId: string, step: "undo" | "redo"): Promise<StoredItem | null> {
  const [row] =
    step === "undo"
      ? await sql<ItemRow[]>`
          update agent_items set redo = redo || jsonb_build_array(body), body = versions -> -1, versions = versions - (-1), updated_at = now()
          where task_id = ${taskId} and user_id = ${userId} and jsonb_array_length(versions) > 0
          returning ${sql.unsafe(ITEM_COLUMNS)}`
      : await sql<ItemRow[]>`
          update agent_items set versions = versions || jsonb_build_array(body), body = redo -> -1, redo = redo - (-1), updated_at = now()
          where task_id = ${taskId} and user_id = ${userId} and jsonb_array_length(redo) > 0
          returning ${sql.unsafe(ITEM_COLUMNS)}`;
  return row ? toItem(row) : null;
}

/** What the person did with a result: its words edited, a call's questions ticked, the web prompt opened in Claude. */
export async function editItem(userId: string, taskId: string, change: { body?: AgentBody; ticks?: string[]; opened?: true }) {
  const [row] = await sql<ItemRow[]>`
    update agent_items set
      body = ${change.body ? sql.json(change.body) : sql`body`},
      ticks = ${change.ticks ? sql.json(change.ticks) : sql`ticks`},
      opened_at = ${change.opened ? sql`coalesce(opened_at, now())` : sql`opened_at`},
      updated_at = now()
    where task_id = ${taskId} and user_id = ${userId}
    returning ${sql.unsafe(ITEM_COLUMNS)}`;
  return row ? toItem(row) : null;
}
