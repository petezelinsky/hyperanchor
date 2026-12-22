import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, unauthorized, TASK_COLUMNS, isJson } from "@/lib/api";
import { settleParts } from "@/lib/parts";
import { isDate, isUuid, parsePatch } from "@/lib/validate";
import type { Task } from "@/lib/types";

const MAX_RANGE_DAYS = 800; // a year plus the previous one, for analytics comparisons

export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  const from = req.nextUrl.searchParams.get("from");
  const to = req.nextUrl.searchParams.get("to");
  if (!isDate(from) || !isDate(to) || from > to) return badRequest("Invalid range");
  if ((Date.parse(to) - Date.parse(from)) / 864e5 > MAX_RANGE_DAYS) return badRequest("Range is too large");

  const tasks = await sql<Task[]>`
    select ${sql.unsafe(TASK_COLUMNS)} from tasks
    where user_id = ${userId} and date between ${from} and ${to}
    order by created_at`;
  // The person's first day with a task, however long ago: Analytics counts from there.
  const [{ first }] = await sql<{ first: string | null }[]>`select min(date)::text as first from tasks where user_id = ${userId}`;
  return NextResponse.json({ tasks, first });
}

export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  if (!isUuid(body?.id)) return badRequest("Invalid id");
  const parsed = parsePatch(body);
  if ("error" in parsed) return badRequest(parsed.error);
  const { title, description = "", date, position = null, goalId = null, size = null, sizeBy = null, split = null } = parsed.patch;
  if (!title || !date) return badRequest("Title and date are required");
  // A task in parts is done when its last part is (parts.ts).
  const { parts = null, done = false } = settleParts({ done: false, parts: null }, { done: parsed.patch.done ?? false, parts: parsed.patch.parts ?? null });
  const json = { parts: parts && sql.json(parts), split: split && sql.json(split) };
  // A step the AI suggested for a goal, taken up as this task: the suggestion is marked as added along with it.
  const stepId = body.stepId === undefined || body.stepId === null ? null : body.stepId;
  if (stepId !== null && !isUuid(stepId)) return badRequest("Invalid step");

  // `goalId` isn't checked against the goals table: a task written offline may arrive before its goal does. It can only
  // ever point at the person's own goal, since goals, like tasks, are read by `user_id`.
  // An ordinary task is one statement, as it always was; only a step taken up needs the two to happen together.
  const [task] = stepId
    ? await sql.begin(async (tx) => {
        const rows = await tx<Task[]>`
          insert into tasks (id, user_id, date, title, description, done, "position", goal_id, size, size_by, parts, split)
          values (${body.id}, ${userId}, ${date}, ${title}, ${description}, ${done}, ${position}, ${goalId}, ${size}, ${sizeBy}, ${json.parts}, ${json.split})
          on conflict (id) do nothing
          returning ${tx.unsafe(TASK_COLUMNS)}`;
        if (rows.length) await tx`update goal_steps set state = 'added', task_id = ${body.id} where id = ${stepId} and user_id = ${userId}`;
        return rows;
      })
    : await sql<Task[]>`
        insert into tasks (id, user_id, date, title, description, done, "position", goal_id, size, size_by, parts, split)
        values (${body.id}, ${userId}, ${date}, ${title}, ${description}, ${done}, ${position}, ${goalId}, ${size}, ${sizeBy}, ${json.parts}, ${json.split})
        on conflict (id) do nothing
        returning ${sql.unsafe(TASK_COLUMNS)}`;
  if (!task) return NextResponse.json({ error: "Task already exists" }, { status: 409 });
  return NextResponse.json({ task }, { status: 201 });
}
