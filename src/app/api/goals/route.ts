import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, unauthorized, isJson, GOAL_COLUMNS, STEP_COLUMNS, TASK_COLUMNS } from "@/lib/api";
import { shiftDay } from "@/lib/drafts";
import { GOALS_ACTIVE_MAX, GOALS_MAX, isDate, isUuid, parseGoal } from "@/lib/validate";
import type { Goal, GoalStep, Task } from "@/lib/types";

/** More steps than a page ever draws; a guard, not a page size. */
const STEPS_MAX = 2000;

/**
 * The person's goals, oldest first: `{ goals, tasks, steps }`.
 * - `?from=YYYY-MM-DD`: `tasks` are the tasks tied to a goal from that day on (a goal's steps, done or not), and each
 *   goal's `doneBefore` counts the steps done before it, so a page can show a few months and still say how many were
 *   done in all.
 * - `?week=YYYY-MM-DD` (the first day of the person's week): `steps` are the steps the AI suggested for that week that
 *   are still on offer.
 */
export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  const from = req.nextUrl.searchParams.get("from");
  const week = req.nextUrl.searchParams.get("week");
  if (from !== null && !isDate(from)) return badRequest("Invalid date");
  // (The week's last day has to be a date too: the year 9999 ends before a week starting on Dec 26 does.)
  if (week !== null && (!isDate(week) || !isDate(shiftDay(week, 6)))) return badRequest("Invalid week");

  const goals = await sql<Goal[]>`
    select ${sql.unsafe(GOAL_COLUMNS)},
      ${from ? sql`(select count(*)::int from tasks t where t.user_id = ${userId} and t.goal_id = goals.id and t.done and t.date < ${from})` : sql`0`} as "doneBefore"
    from goals
    where user_id = ${userId}
    order by created_at, id`;
  const tasks = from
    ? await sql<Task[]>`
        select ${sql.unsafe(TASK_COLUMNS)} from tasks
        where user_id = ${userId} and goal_id is not null and date >= ${from}
        order by date, created_at
        limit ${STEPS_MAX}`
    : [];
  const steps = week
    ? await sql<GoalStep[]>`
        select ${sql.unsafe(STEP_COLUMNS)} from goal_steps
        where user_id = ${userId} and state = 'new' and day between ${week} and ${shiftDay(week, 6)}
        order by day, created_at, id`
    : [];
  return NextResponse.json({ goals, tasks, steps });
}

/**
 * A new goal: `{ id (uuid), title, description?, due?, dueKind?, ai? }`. At most three goals are open at a time (reached
 * ones don't count): a fourth answers 422 `too_many`. The same id sent again answers 409, as with tasks.
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  if (!isUuid(body?.id)) return badRequest("Invalid id");
  const parsed = parseGoal(body);
  if ("error" in parsed) return badRequest(parsed.error);
  const { title, description = "", due = null, dueKind = null, ai = false } = parsed.patch;
  if (!title) return badRequest("Title is required");

  const made = await sql.begin(async (tx) => {
    // One at a time for each person, so two requests side by side can't both slip under the limits.
    await tx`select pg_advisory_xact_lock(hashtextextended(${`goals:${userId}`}, 0))`;
    const [goal] = await tx<Goal[]>`
      insert into goals (id, user_id, title, description, due, due_kind, ai)
      select ${body.id}, ${userId}, ${title}, ${description}, ${due}, ${dueKind}, ${ai}
      where (select count(*) from goals where user_id = ${userId} and reached_at is null) < ${GOALS_ACTIVE_MAX}
        and (select count(*) from goals where user_id = ${userId}) < ${GOALS_MAX}
      on conflict (id) do nothing
      returning ${tx.unsafe(GOAL_COLUMNS)}, 0 as "doneBefore"`;
    if (goal) return goal;
    const [exists] = await tx`select 1 from goals where id = ${body.id}`;
    return exists ? "exists" : "too_many";
  });
  if (made === "exists") return NextResponse.json({ error: "Goal already exists" }, { status: 409 });
  if (made === "too_many") return NextResponse.json({ error: "too_many" }, { status: 422 });
  return NextResponse.json({ goal: made }, { status: 201 });
}
