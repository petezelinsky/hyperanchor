import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, notFound, unauthorized, TASK_COLUMNS } from "@/lib/api";
import { isUuid, parsePatch, taskColumns } from "@/lib/validate";
import type { Task } from "@/lib/types";

type Ctx = { params: Promise<{ id: string }> };

export async function PATCH(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();

  const parsed = parsePatch(await req.json().catch(() => null));
  if ("error" in parsed) return badRequest(parsed.error);
  const columns = taskColumns(parsed.patch);
  const keys = Object.keys(columns);
  if (!keys.length) return badRequest("Nothing to update");

  // Claude's guess never takes the place of a size the person picked: the task stays as it is. Unless the guess is being
  // put back (`restore`, an Undo of that pick).
  const guess = parsed.patch.sizeBy === "ai" && !parsed.restore;
  if (guess) {
    // The rest of the change goes through either way; only the size waits on who gave it.
    const rest = keys.filter((k) => k !== "size" && k !== "size_by");
    if (rest.length) await sql`update tasks set ${sql(columns, rest)}, updated_at = now() where id = ${id} and user_id = ${userId}`;
  }
  const [task] = await sql<Task[]>`
    update tasks set ${sql(columns, keys)}, updated_at = now()
    where id = ${id} and user_id = ${userId} ${guess ? sql`and size_by is distinct from 'me'` : sql``}
    returning ${sql.unsafe(TASK_COLUMNS)}`;
  if (!task && guess) {
    const [kept] = await sql<Task[]>`select ${sql.unsafe(TASK_COLUMNS)} from tasks where id = ${id} and user_id = ${userId}`;
    if (kept) return NextResponse.json({ task: kept });
  }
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
