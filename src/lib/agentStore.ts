import type { AgentPage, Wish } from "./agent";
import { busyDay, usualWeek, type GoalRow, type History, type Row, type StepRow } from "./agentHistory";
import { TASK_COLUMNS } from "./api";
import { sql } from "./db";
import { shiftDay } from "./drafts";
import { weekOf } from "./goals";
import type { Task } from "./types";

/*
 * What the agent reads of a person, and the one thing it keeps: what they told it to remember (`users.agent_notes`).
 * Every read and write is the person's own: by user id.
 */

/** The latest tasks it reads, the days ahead included: years of anybody's days. */
const TASKS_MAX = 10_000;

/** How far back it looks for what a day of theirs usually holds: ten weeks, and as many again they may have been away. */
const DAYS_BACK = 180;

/**
 * What the Agent page goes by as it opens: how many tasks and open goals there are, what it was told to remember, and how
 * much a day of theirs usually holds, and a busy one.
 */
export async function aboutOf(userId: string, today: string): Promise<Pick<AgentPage, "tasks" | "goals" | "notes" | "usual" | "busy">> {
  const [[row], days] = await Promise.all([
    sql<{ tasks: number; goals: number; notes: string }[]>`
      select (select count(*)::int from tasks where user_id = ${userId}) as tasks,
        (select count(*)::int from goals where user_id = ${userId} and reached_at is null) as goals,
        coalesce((select agent_notes from users where id = ${userId}), '') as notes`,
    sql<{ date: string }[]>`
      select date::text as date from tasks
      where user_id = ${userId} and date >= ${shiftDay(today, -DAYS_BACK)} and date < ${today}
      order by date desc
      limit ${TASKS_MAX}`,
  ]);
  return { ...row, usual: usualWeek(today, days), busy: busyDay(today, days) };
}

/** Everything there is to go by for a wish (agentHistory.ts boils it down): the tasks, the open goals, their steps on offer. */
export async function historyOf(userId: string, { today, weekStart }: Pick<Wish, "today" | "weekStart">): Promise<History> {
  const [{ notes, ...count }] = await sql<{ notes: string; total: number; done: number; since: string | null }[]>`
    select coalesce((select agent_notes from users where id = ${userId}), '') as notes,
      count(*)::int as total, count(*) filter (where done)::int as done, min(date)::text as since
    from tasks where user_id = ${userId}`;
  const latest = await sql<Row[]>`
    select id, title, date::text as date, done, size, size_by as "by", goal_id as "goalId" from tasks
    where user_id = ${userId}
    order by date desc, created_at desc
    limit ${TASKS_MAX}`;
  const goals = await sql<GoalRow[]>`
    select id, title, description as note, due::text as due, due_kind as "dueKind" from goals
    where user_id = ${userId} and reached_at is null
    order by created_at, id`;
  // The steps planned for this week, as the days themselves offer them.
  const week = weekOf(today, weekStart);
  const steps = goals.length
    ? await sql<StepRow[]>`
        select id, goal_id as "goalId", title, day::text as day from goal_steps
        where user_id = ${userId} and state = 'new' and day between ${week} and ${shiftDay(week, 6)} and goal_id in ${sql(goals.map((g) => g.id))}
        order by day, created_at, id`
    : [];
  return { notes, past: [...latest].reverse(), goals, steps, count };
}

/** A task as it is right now, while it is still there and still open. */
export async function openTask(userId: string, id: string): Promise<Task | null> {
  const [task] = await sql<Task[]>`select ${sql.unsafe(TASK_COLUMNS)} from tasks where id = ${id} and user_id = ${userId} and not done`;
  return task ?? null;
}

/**
 * Keeps what the agent should remember. Null when there is no such person (every sign-in adds them, so the account was
 * just deleted, maybe on another device): a profile is never made again here.
 */
export async function saveNotes(userId: string, notes: string): Promise<string | null> {
  const [row] = await sql<{ notes: string }[]>`update users set agent_notes = ${notes} where id = ${userId} returning agent_notes as notes`;
  return row ? row.notes : null;
}
