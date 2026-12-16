import { randomUUID } from "node:crypto";
import { sql } from "./db";
import { SIZES } from "./sizes";
import { updateTask } from "./taskUpdate";
import type { Part } from "./types";
import { GOALS_MAX, isDate, isUuid, parseGoal, parsePatch } from "./validate";

/**
 * The tools the connector (/mcp) offers an app such as Claude: the person's tasks and goals, read and changed the way
 * the web and the iOS app change them (the same tables, the same checks), so what Claude adds shows up everywhere.
 *
 * Dates are the person's own calendar days (YYYY-MM-DD): the server doesn't know their time zone, so every tool that
 * needs a day is told it.
 */

type Args = Record<string, unknown>;

/** A problem with what the app asked for, said so that it can put it right (shown to the model, not a crash). */
export class ToolError extends Error {}

export type Tool = {
  name: string;
  title: string;
  description: string;
  inputSchema: Record<string, unknown>;
  annotations: { title: string; readOnlyHint: boolean; destructiveHint: boolean; idempotentHint: boolean; openWorldHint: boolean };
  run: (userId: string, args: Args) => Promise<unknown>;
};

export const INSTRUCTIONS = [
  "Hyperanchor is the person's day planner. Every task belongs to one day (a date, YYYY-MM-DD, in the person's own calendar) and is done or not.",
  "Goals are things the person wants to reach, with an optional deadline; a task can be a step towards one goal (goal_id).",
  "A task's size (XS, S, M, L, XL, XXL) is how much effort it takes, from a minute to a day or more.",
  "Dates are never guessed by the server: use the person's current date when they say today, tomorrow or this week.",
].join(" ");

// ── Shapes ──

const DATE = { type: "string", pattern: "^\\d{4}-\\d{2}-\\d{2}$" };
const ID = { type: "string", format: "uuid" };

type TaskRow = {
  id: string;
  date: string;
  title: string;
  description: string;
  done: boolean;
  size: number | null;
  parts: Part[] | null;
  goalId: string | null;
  goalTitle: string | null;
};

/** A part of a task as the tools show it: its words, whether it is done, and its size if it has one. */
const partOut = (p: Part) => ({ title: p.title, done: p.done, ...(p.size === null ? {} : { size: SIZES[p.size] }) });

/** A task as the tools show it: empty and unknown fields left out, so answers stay short. */
const taskOut = (t: TaskRow) => ({
  id: t.id,
  date: t.date,
  title: t.title,
  ...(t.description ? { description: t.description } : {}),
  done: t.done,
  ...(t.size === null ? {} : { size: SIZES[t.size] }),
  ...(t.parts?.length ? { parts: t.parts.map(partOut) } : {}),
  ...(t.goalId ? { goal: { id: t.goalId, title: t.goalTitle ?? "(deleted goal)" } } : {}),
});

const taskSelect = () => sql`
  select t.id, t.date::text as date, t.title, t.description, t.done, t.size, t.parts, t.goal_id as "goalId", g.title as "goalTitle"
  from tasks t left join goals g on g.id = t.goal_id and g.user_id = t.user_id`;

/** Whether one of a task's parts has `like` in its words (the task in `t`). */
const partsMatch = (like: string) => sql`exists (select 1 from jsonb_array_elements(t.parts) p where p->>'title' ilike ${like})`;

/** A day's tasks in the person's own order (as dragged; until then, as added). */
const taskOrder = () => sql`t.date, coalesce(t."position", extract(epoch from t.created_at) * 1000), t.created_at, t.id`;

async function oneTask(userId: string, id: string) {
  const [t] = await sql<TaskRow[]>`${taskSelect()} where t.user_id = ${userId} and t.id = ${id}`;
  return t ? taskOut(t) : null;
}

type GoalRow = { id: string; title: string; description: string; due: string | null; dueKind: string | null; reachedAt: Date | null; done: number; open: number };

const goalOut = (g: GoalRow) => ({
  id: g.id,
  title: g.title,
  ...(g.description ? { description: g.description } : {}),
  ...(g.due ? { due: g.due, due_kind: g.dueKind } : {}),
  reached: g.reachedAt !== null,
  ...(g.reachedAt ? { reached_at: g.reachedAt.toISOString() } : {}),
  tasks_done: g.done,
  tasks_open: g.open,
});

async function goalsOf(userId: string, where = sql``) {
  return sql<GoalRow[]>`
    select g.id, g.title, g.description, g.due::text as due, g.due_kind as "dueKind", g.reached_at as "reachedAt",
      (select count(*)::int from tasks t where t.user_id = g.user_id and t.goal_id = g.id and t.done) as done,
      (select count(*)::int from tasks t where t.user_id = g.user_id and t.goal_id = g.id and not t.done) as open
    from goals g
    where g.user_id = ${userId} ${where}
    order by (g.reached_at is not null), g.created_at, g.id`;
}

// ── Reading what was asked ──

function text(args: Args, key: string, { required = false, max = 500 } = {}): string | undefined {
  const v = args[key];
  if (v === undefined || v === null) {
    if (required) throw new ToolError(`${key} is required.`);
    return undefined;
  }
  if (typeof v !== "string") throw new ToolError(`${key} must be a string.`);
  if (required && !v.trim()) throw new ToolError(`${key} must not be empty.`);
  if (v.length > max) throw new ToolError(`${key} is too long (at most ${max} characters).`);
  return v;
}

function date(args: Args, key: string, required = false): string | undefined {
  const v = args[key];
  if (v === undefined || v === null) {
    if (required) throw new ToolError(`${key} is required: a date like 2026-12-10.`);
    return undefined;
  }
  if (!isDate(v)) throw new ToolError(`${key} must be a real date written YYYY-MM-DD, like 2026-12-10.`);
  return v;
}

function id(args: Args, key: string): string {
  const v = args[key];
  if (!isUuid(v)) throw new ToolError(`${key} must be an id from Hyperanchor (a UUID).`);
  return v.toLowerCase();
}

function bool(args: Args, key: string): boolean | undefined {
  const v = args[key];
  if (v === undefined || v === null) return undefined;
  if (typeof v !== "boolean") throw new ToolError(`${key} must be true or false.`);
  return v;
}

function only(args: Args, allowed: string[]) {
  const extra = Object.keys(args).filter((k) => !allowed.includes(k));
  if (extra.length) throw new ToolError(`Unknown field${extra.length > 1 ? "s" : ""}: ${extra.join(", ")}. Allowed: ${allowed.join(", ")}.`);
}

/** A goal id that is this person's, or an error saying it isn't one. */
async function ownGoal(userId: string, goalId: string) {
  const [g] = await sql<{ title: string }[]>`select title from goals where id = ${goalId} and user_id = ${userId}`;
  if (!g) throw new ToolError(`There is no goal with id ${goalId}.`);
  return g.title;
}

/** A deadline as the app keeps it: a month as its last day, a year as December 31 (the web's "By when"). */
function dueOf(due: string, kind: "day" | "month" | "year") {
  const [y, m] = due.split("-").map(Number);
  if (kind === "year") return `${y}-12-31`;
  if (kind === "month") return new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
  return due;
}

function dueKind(args: Args): "day" | "month" | "year" | undefined {
  const v = args.due_kind;
  if (v === undefined || v === null) return undefined;
  if (v !== "day" && v !== "month" && v !== "year") throw new ToolError("due_kind must be day, month or year.");
  return v;
}

const RANGE_MAX_DAYS = 93;
const ADD_MAX = 50;

// ── Tools ──

export const TOOLS: Tool[] = [
  {
    name: "list_tasks",
    title: "List tasks",
    description:
      "Lists the person's tasks for one day or a range of days (up to 93), in their own order within each day, with how many are done. Each task has its id, date, title, notes (description), whether it is done, its size if set, its parts if it was split (each with its title, whether it is done and its size; the task is done when its last part is), and the goal it is a step towards, if any.",
    inputSchema: {
      type: "object",
      properties: {
        from: { ...DATE, description: "First day, YYYY-MM-DD." },
        to: { ...DATE, description: "Last day, YYYY-MM-DD. Leave out for just the one day." },
      },
      required: ["from"],
      additionalProperties: false,
    },
    annotations: { title: "List tasks", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["from", "to"]);
      const from = date(args, "from", true)!;
      const to = date(args, "to") ?? from;
      if (to < from) throw new ToolError("to must be the same day as from or later.");
      if ((Date.parse(to) - Date.parse(from)) / 864e5 >= RANGE_MAX_DAYS) throw new ToolError(`Ask for at most ${RANGE_MAX_DAYS} days at a time.`);
      const rows = await sql<TaskRow[]>`${taskSelect()} where t.user_id = ${userId} and t.date between ${from} and ${to} order by ${taskOrder()} limit 2000`;
      return { from, to, total: rows.length, done: rows.filter((t) => t.done).length, tasks: rows.map(taskOut) };
    },
  },
  {
    name: "search_tasks",
    title: "Search tasks",
    description:
      "Finds the person's tasks whose title, notes or parts contain the given words (any day, done or not, up to 50). Today and the days ahead come first, soonest first, then past days, most recent first.",
    inputSchema: {
      type: "object",
      properties: {
        query: { type: "string", minLength: 1, maxLength: 200, description: "Words to look for in titles, notes and parts." },
        today: { ...DATE, description: "The person's current date, YYYY-MM-DD, to tell upcoming tasks from past ones." },
      },
      required: ["query"],
      additionalProperties: false,
    },
    annotations: { title: "Search tasks", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["query", "today"]);
      const q = text(args, "query", { required: true, max: 200 })!.trim();
      const today = date(args, "today") ?? new Date().toISOString().slice(0, 10);
      const like = `%${q.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
      const rows = await sql<TaskRow[]>`
        ${taskSelect()}
        where t.user_id = ${userId} and (t.title ilike ${like} or t.description ilike ${like} or ${partsMatch(like)})
        order by (t.date >= ${today}) desc, case when t.date >= ${today} then t.date end asc, t.date desc, t.created_at desc
        limit 50`;
      return { query: q, found: rows.length, tasks: rows.map(taskOut) };
    },
  },
  {
    name: "list_unfinished_tasks",
    title: "List unfinished earlier tasks",
    description:
      "Lists tasks from days before the given date that are still not done (most recent first, up to 200): what the person left unfinished and may want to move to today or drop.",
    inputSchema: {
      type: "object",
      properties: { before: { ...DATE, description: "Usually the person's current date, YYYY-MM-DD: tasks from earlier days are listed." } },
      required: ["before"],
      additionalProperties: false,
    },
    annotations: { title: "List unfinished earlier tasks", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["before"]);
      const before = date(args, "before", true)!;
      const rows = await sql<TaskRow[]>`
        ${taskSelect()} where t.user_id = ${userId} and not t.done and t.date < ${before}
        order by t.date desc, t.created_at desc limit 201`;
      return { before, count: Math.min(rows.length, 200), more: rows.length > 200, tasks: rows.slice(0, 200).map(taskOut) };
    },
  },
  {
    name: "list_goals",
    title: "List goals",
    description:
      "Lists the person's goals: open ones first, then reached ones. Each has its id, title, notes, deadline (due, with due_kind: day for that exact day, month for sometime that month, year for sometime that year), whether it is reached, and how many of its tasks are done and still open.",
    inputSchema: {
      type: "object",
      properties: { include_reached: { type: "boolean", description: "Include goals already reached. Default true." } },
      additionalProperties: false,
    },
    annotations: { title: "List goals", readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["include_reached"]);
      const all = bool(args, "include_reached") ?? true;
      const rows = await goalsOf(userId, all ? sql`` : sql`and g.reached_at is null`);
      return { goals: rows.map(goalOut) };
    },
  },
  {
    name: "add_tasks",
    title: "Add tasks",
    description:
      "Adds one or more tasks (up to 50) to the person's days, each at the end of its day. Each needs a title and a date; notes, a size and a goal (goal_id, to make it a step towards that goal) are optional. Returns the new tasks with their ids.",
    inputSchema: {
      type: "object",
      properties: {
        tasks: {
          type: "array",
          minItems: 1,
          maxItems: ADD_MAX,
          items: {
            type: "object",
            properties: {
              title: { type: "string", minLength: 1, maxLength: 500, description: "What to do, short." },
              date: { ...DATE, description: "The day it is for, YYYY-MM-DD." },
              description: { type: "string", maxLength: 5000, description: "Notes, if any." },
              size: { type: "string", enum: [...SIZES], description: "How much effort: XS (a minute), S (under 30 min), M (about an hour), L (a few hours), XL (half a day), XXL (a day or more)." },
              goal_id: { ...ID, description: "The goal this task is a step towards." },
              done: { type: "boolean", description: "Add it already done. Default false." },
            },
            required: ["title", "date"],
            additionalProperties: false,
          },
        },
      },
      required: ["tasks"],
      additionalProperties: false,
    },
    annotations: { title: "Add tasks", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false },
    async run(userId, args) {
      only(args, ["tasks"]);
      const list = args.tasks;
      if (!Array.isArray(list) || list.length < 1) throw new ToolError("tasks must list at least one task.");
      if (list.length > ADD_MAX) throw new ToolError(`Add at most ${ADD_MAX} tasks at a time.`);
      const goals = new Map<string, string>();
      const rows = [];
      const now = Date.now();
      for (const [i, item] of list.entries()) {
        const at = `tasks[${i}]`;
        if (!item || typeof item !== "object" || Array.isArray(item)) throw new ToolError(`${at} must be an object with a title and a date.`);
        const a = item as Args;
        try {
          only(a, ["title", "date", "description", "size", "goal_id", "done"]);
          text(a, "title", { required: true });
          date(a, "date", true);
          text(a, "description", { max: 5000 });
          if (a.size !== undefined && a.size !== null && !SIZES.includes(a.size as (typeof SIZES)[number])) throw new ToolError(`size must be one of ${SIZES.join(", ")}.`);
          if (a.goal_id !== undefined && a.goal_id !== null) id(a, "goal_id");
          bool(a, "done");
        } catch (e) {
          throw e instanceof ToolError ? new ToolError(`${at}: ${e.message}`) : e;
        }
        const parsed = parsePatch({ title: a.title, date: a.date, ...(a.description == null ? {} : { description: a.description }), ...(a.done == null ? {} : { done: a.done }) });
        if ("error" in parsed) throw new ToolError(`${at}: ${parsed.error}.`);
        const goalId = typeof a.goal_id === "string" ? a.goal_id.toLowerCase() : null;
        if (goalId && !goals.has(goalId)) goals.set(goalId, await ownGoal(userId, goalId));
        const size = typeof a.size === "string" ? SIZES.indexOf(a.size as (typeof SIZES)[number]) : null;
        const p = parsed.patch;
        rows.push({
          id: randomUUID(),
          user_id: userId,
          date: p.date!,
          title: p.title!,
          description: p.description ?? "",
          done: p.done ?? false,
          // Each after the last (in the order given), on the same scale as a task's place before it is ever moved.
          position: now + i,
          goal_id: goalId,
          size,
          // A size Claude gives is its guess: the person's own pick, made later, always wins over it.
          size_by: size === null ? null : "ai",
        });
      }
      await sql`insert into tasks ${sql(rows, "id", "user_id", "date", "title", "description", "done", "position", "goal_id", "size", "size_by")}`;
      const made = await sql<TaskRow[]>`${taskSelect()} where t.user_id = ${userId} and t.id in ${sql(rows.map((r) => r.id))} order by ${taskOrder()}`;
      return { added: made.length, tasks: made.map(taskOut) };
    },
  },
  {
    name: "update_task",
    title: "Change a task",
    description:
      "Changes one task: its title, notes, date (to move it to another day), whether it is done (to complete it or open it again; a task in parts ticks its open parts, and opening it again opens those again), or its goal (goal_id; null to untie it from its goal). Only the fields given change. Returns the task as it is now.",
    inputSchema: {
      type: "object",
      properties: {
        id: { ...ID, description: "The task's id." },
        title: { type: "string", minLength: 1, maxLength: 500 },
        description: { type: "string", maxLength: 5000, description: "Notes; an empty string clears them." },
        date: { ...DATE, description: "Move it to this day, YYYY-MM-DD." },
        done: { type: "boolean", description: "true marks it done, false opens it again." },
        goal_id: { anyOf: [ID, { type: "null" }], description: "The goal it is a step towards, or null for none." },
      },
      required: ["id"],
      additionalProperties: false,
    },
    annotations: { title: "Change a task", readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["id", "title", "description", "date", "done", "goal_id"]);
      const taskId = id(args, "id");
      text(args, "title");
      text(args, "description", { max: 5000 });
      date(args, "date");
      bool(args, "done");
      const body: Args = {};
      for (const k of ["title", "description", "date", "done"]) if (args[k] !== undefined) body[k] = args[k];
      if ("goal_id" in args) {
        if (args.goal_id === null) body.goalId = null;
        else {
          body.goalId = id(args, "goal_id");
          await ownGoal(userId, body.goalId as string);
        }
      }
      const parsed = parsePatch(body);
      if ("error" in parsed) throw new ToolError(`${parsed.error}.`);
      if (!Object.keys(parsed.patch).length) throw new ToolError("Nothing to change: give at least one of title, description, date, done, goal_id.");
      if (!(await updateTask(userId, taskId, parsed.patch))) throw new ToolError(`There is no task with id ${taskId}.`);
      return { task: await oneTask(userId, taskId) };
    },
  },
  {
    name: "delete_task",
    title: "Delete a task",
    description: "Deletes one task for good. Returns what was deleted.",
    inputSchema: {
      type: "object",
      properties: { id: { ...ID, description: "The task's id." } },
      required: ["id"],
      additionalProperties: false,
    },
    annotations: { title: "Delete a task", readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["id"]);
      const taskId = id(args, "id");
      const [gone] = await sql<{ title: string; date: string }[]>`delete from tasks where id = ${taskId} and user_id = ${userId} returning title, date::text as date`;
      if (!gone) throw new ToolError(`There is no task with id ${taskId}.`);
      return { deleted: { id: taskId, title: gone.title, date: gone.date } };
    },
  },
  {
    name: "add_goal",
    title: "Add a goal",
    description:
      "Adds a goal the person wants to reach. A deadline is optional: due is a date, and due_kind says how exact it is (day: by that day; month: sometime that month; year: sometime that year; default day). Returns the new goal with its id.",
    inputSchema: {
      type: "object",
      properties: {
        title: { type: "string", minLength: 1, maxLength: 140, description: "The goal, short." },
        description: { type: "string", maxLength: 500, description: "Why it matters or what reaching it means, if anything." },
        due: { ...DATE, description: "Deadline, YYYY-MM-DD." },
        due_kind: { type: "string", enum: ["day", "month", "year"], description: "How exact the deadline is. Default day." },
      },
      required: ["title"],
      additionalProperties: false,
    },
    annotations: { title: "Add a goal", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false },
    async run(userId, args) {
      only(args, ["title", "description", "due", "due_kind"]);
      text(args, "title", { required: true, max: 140 });
      text(args, "description");
      const due = date(args, "due");
      const kind = dueKind(args);
      if (kind && !due) throw new ToolError("due_kind needs a due date.");
      const parsed = parseGoal({
        title: args.title,
        ...(args.description == null ? {} : { description: args.description }),
        ...(due ? { due: dueOf(due, kind ?? "day"), dueKind: kind ?? "day" } : {}),
      });
      if ("error" in parsed) throw new ToolError(`${parsed.error}.`);
      const p = parsed.patch;
      const goalId = randomUUID();
      const made = await sql.begin(async (tx) => {
        // As in the web's own route: one at a time for each person, under the guard against runaway scripts.
        await tx`select pg_advisory_xact_lock(hashtextextended(${`goals:${userId}`}, 0))`;
        return tx`
          insert into goals (id, user_id, title, description, due, due_kind, ai)
          select ${goalId}, ${userId}, ${p.title!}, ${p.description ?? ""}, ${p.due ?? null}, ${p.dueKind ?? null}, false
          where (select count(*) from goals where user_id = ${userId}) < ${GOALS_MAX}
          returning id`;
      });
      if (!made.length) throw new ToolError(`The person already has ${GOALS_MAX} goals, the most an account can keep.`);
      const [goal] = await goalsOf(userId, sql`and g.id = ${goalId}`);
      return { goal: goalOut(goal) };
    },
  },
  {
    name: "update_goal",
    title: "Change a goal",
    description:
      "Changes one goal: its title, notes, deadline (due with due_kind; due null removes the deadline), or whether it is reached (true marks it reached now, false opens it again). Only the fields given change. Returns the goal as it is now.",
    inputSchema: {
      type: "object",
      properties: {
        id: { ...ID, description: "The goal's id." },
        title: { type: "string", minLength: 1, maxLength: 140 },
        description: { type: "string", maxLength: 500, description: "Notes; an empty string clears them." },
        due: { anyOf: [DATE, { type: "null" }], description: "New deadline, YYYY-MM-DD, or null for none." },
        due_kind: { type: "string", enum: ["day", "month", "year"], description: "How exact the new deadline is. Default day." },
        reached: { type: "boolean", description: "true marks the goal reached, false opens it again." },
      },
      required: ["id"],
      additionalProperties: false,
    },
    annotations: { title: "Change a goal", readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["id", "title", "description", "due", "due_kind", "reached"]);
      const goalId = id(args, "id");
      text(args, "title", { max: 140 });
      text(args, "description");
      const kind = dueKind(args);
      const body: Args = {};
      for (const k of ["title", "description", "reached"]) if (args[k] !== undefined) body[k] = args[k];
      if (args.due === null) {
        if (kind) throw new ToolError("due_kind needs a due date.");
        body.due = null;
      } else if (args.due !== undefined) {
        const due = date(args, "due")!;
        body.due = dueOf(due, kind ?? "day");
        body.dueKind = kind ?? "day";
      } else if (kind) throw new ToolError("due_kind needs a due date.");
      const parsed = parseGoal(body);
      if ("error" in parsed) throw new ToolError(`${parsed.error}.`);
      const p = parsed.patch;
      const columns: Record<string, string | null> = {};
      if (p.title !== undefined) columns.title = p.title;
      if (p.description !== undefined) columns.description = p.description;
      if (p.due !== undefined) {
        columns.due = p.due;
        columns.due_kind = p.dueKind ?? null;
      }
      const keys = Object.keys(columns);
      if (!keys.length && p.reached === undefined) throw new ToolError("Nothing to change: give at least one of title, description, due, reached.");
      const changed = await sql`
        ${keys.length ? sql`update goals set ${sql(columns, keys)}, updated_at = now()` : sql`update goals set updated_at = now()`}
          ${p.reached === undefined ? sql`` : p.reached ? sql`, reached_at = coalesce(reached_at, now())` : sql`, reached_at = null`}
        where id = ${goalId} and user_id = ${userId}
        returning id`;
      if (!changed.length) throw new ToolError(`There is no goal with id ${goalId}.`);
      const [goal] = await goalsOf(userId, sql`and g.id = ${goalId}`);
      return { goal: goalOut(goal) };
    },
  },
  {
    name: "delete_goal",
    title: "Delete a goal",
    description: "Deletes one goal for good. Its tasks stay on their days, no longer tied to a goal. Returns what was deleted.",
    inputSchema: {
      type: "object",
      properties: { id: { ...ID, description: "The goal's id." } },
      required: ["id"],
      additionalProperties: false,
    },
    annotations: { title: "Delete a goal", readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false },
    async run(userId, args) {
      only(args, ["id"]);
      const goalId = id(args, "id");
      // As the web deletes a goal: the goal and what the AI suggested for it go; its tasks stay, untied.
      const gone = await sql.begin(async (tx) => {
        const [row] = await tx<{ title: string }[]>`delete from goals where id = ${goalId} and user_id = ${userId} returning title`;
        if (!row) return null;
        await tx`update tasks set goal_id = null where user_id = ${userId} and goal_id = ${goalId}`;
        await tx`delete from goal_steps where user_id = ${userId} and goal_id = ${goalId}`;
        await tx`delete from goal_obstacles where user_id = ${userId} and goal_id = ${goalId}`;
        return row;
      });
      if (!gone) throw new ToolError(`There is no goal with id ${goalId}.`);
      return { deleted: { id: goalId, title: gone.title } };
    },
  },
];

export const toolByName = new Map(TOOLS.map((t) => [t.name, t]));
