import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, notFound, unauthorized, isJson, GOAL_COLUMNS } from "@/lib/api";
import { GOALS_ACTIVE_MAX, isUuid, parseGoal } from "@/lib/validate";
import type { Goal } from "@/lib/types";

type Ctx = { params: Promise<{ id: string }> };

/**
 * Changes a goal: any of `title`, `description`, `due` with `dueKind` (both null for "no rush"), `ai`, `reached`
 * (true marks it reached now, false opens it again; opening a fourth goal answers 422 `too_many`).
 */
export async function PATCH(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();

  if (!isJson(req)) return badRequest("JSON only");
  const parsed = parseGoal(await req.json().catch(() => null));
  if ("error" in parsed) return badRequest(parsed.error);
  const p = parsed.patch;
  const columns: Record<string, string | boolean | null> = {};
  if (p.title !== undefined) columns.title = p.title;
  if (p.description !== undefined) columns.description = p.description;
  if (p.due !== undefined) {
    columns.due = p.due;
    columns.due_kind = p.dueKind ?? null;
  }
  if (p.ai !== undefined) columns.ai = p.ai;
  const keys = Object.keys(columns);
  if (!keys.length && p.reached === undefined) return badRequest("Nothing to update");

  const result = await sql.begin(async (tx) => {
    if (p.reached === false) {
      // Opening a goal again counts against the three that can be open, like a new one (and waits its turn like one).
      await tx`select pg_advisory_xact_lock(hashtextextended(${`goals:${userId}`}, 0))`;
      const [{ open }] = await tx<{ open: number }[]>`
        select count(*)::int as open from goals where user_id = ${userId} and reached_at is null and id <> ${id}`;
      if (open >= GOALS_ACTIVE_MAX) return "too_many";
    }
    // (The column helper has to follow "update … set" in its own piece of SQL: that is how it knows what to write.)
    const [goal] = await tx<Goal[]>`
      ${keys.length ? tx`update goals set ${tx(columns, keys)}, updated_at = now()` : tx`update goals set updated_at = now()`}
        ${p.reached === undefined ? tx`` : p.reached ? tx`, reached_at = coalesce(reached_at, now())` : tx`, reached_at = null`}
      where id = ${id} and user_id = ${userId}
      returning ${tx.unsafe(GOAL_COLUMNS)}`;
    return goal ?? null;
  });
  if (result === "too_many") return NextResponse.json({ error: "too_many" }, { status: 422 });
  if (!result) return notFound();
  return NextResponse.json({ goal: result });
}

/** Deletes a goal and what the AI suggested for it. Its tasks stay in the list, no longer tied to it. */
export async function DELETE(_req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();

  const gone = await sql.begin(async (tx) => {
    const rows = await tx`delete from goals where id = ${id} and user_id = ${userId} returning id`;
    if (!rows.length) return false;
    await tx`update tasks set goal_id = null where user_id = ${userId} and goal_id = ${id}`;
    await tx`delete from goal_steps where user_id = ${userId} and goal_id = ${id}`;
    return true;
  });
  if (!gone) return notFound();
  return new NextResponse(null, { status: 204 });
}
