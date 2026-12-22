import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, isJson, notFound, unauthorized, TASK_COLUMNS } from "@/lib/api";
import { updateTask } from "@/lib/taskUpdate";
import type { Task } from "@/lib/types";
import { isUuid, parsePatch } from "@/lib/validate";

type Ctx = { params: Promise<{ id: string }> };

export async function PATCH(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const parsed = parsePatch(body);
  if ("error" in parsed) return badRequest(parsed.error);
  if (!Object.keys(parsed.patch).length) return badRequest("Nothing to update");

  // Sent `age` ms ago already, as its page closed, and again now, since nobody heard whether it arrived. If the task has
  // changed since then, by this very change or by a later one from elsewhere, it stays as it is.
  const age = Number(body.age);
  if (age > 0 && age < 1e12) {
    const [newer] = await sql<Task[]>`
      select ${sql.unsafe(TASK_COLUMNS)} from tasks
      where id = ${id} and user_id = ${userId} and updated_at > now() - ${age}::float8 * interval '1 millisecond'`;
    if (newer) return NextResponse.json({ task: newer });
  }

  // Claude's guess never takes the place of a size the person picked: the task stays as it is. Unless the guess is being
  // put back (`restore`, an Undo of that pick).
  const task = await updateTask(userId, id, parsed.patch, { guess: parsed.patch.sizeBy === "ai" && !parsed.restore });
  if (!task) return notFound();
  return NextResponse.json({ task });
}

/**
 * Deletes a task. With `?step=back`, a task that was made from a step the AI suggested for a goal is being taken back
 * (Undo): the step goes on offer again.
 */
export async function DELETE(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();
  const stepBack = req.nextUrl.searchParams.get("step") === "back";

  // An ordinary delete is one statement, as it always was; only taking a step's task back needs the two together.
  const gone = stepBack
    ? await sql.begin(async (tx) => {
        const rows = await tx`delete from tasks where id = ${id} and user_id = ${userId} returning id`;
        if (rows.length) await tx`update goal_steps set state = 'new', task_id = null where task_id = ${id} and user_id = ${userId} and state = 'added'`;
        return rows.length > 0;
      })
    : (await sql`delete from tasks where id = ${id} and user_id = ${userId} returning id`).length > 0;
  if (!gone) return notFound();
  return new NextResponse(null, { status: 204 });
}
