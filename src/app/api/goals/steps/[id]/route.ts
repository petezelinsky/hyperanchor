import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, notFound, unauthorized, isJson, STEP_COLUMNS } from "@/lib/api";
import { isUuid } from "@/lib/validate";
import type { GoalStep } from "@/lib/types";

type Ctx = { params: Promise<{ id: string }> };

/**
 * A suggested step waved away (`{ state: "dismissed" }`) or put back on offer (`"new"`: Undo, after waving it away or
 * after adding it and taking the task back). A step taken up as a task is marked by the task itself (POST /api/tasks
 * with `stepId`), not here.
 */
export async function PATCH(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const state = body?.state;
  if (state !== "dismissed" && state !== "new") return badRequest("Invalid state");

  const [step] = await sql<GoalStep[]>`
    update goal_steps set state = ${state}, task_id = null
    where id = ${id} and user_id = ${userId}
    returning ${sql.unsafe(STEP_COLUMNS)}`;
  if (!step) return notFound();
  return NextResponse.json({ step });
}
