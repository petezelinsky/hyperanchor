import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, notFound, unauthorized, isJson, OBSTACLE_COLUMNS } from "@/lib/api";
import { isUuid } from "@/lib/validate";
import type { Obstacle } from "@/lib/types";

type Ctx = { params: Promise<{ id: string }> };

/**
 * An obstacle taken off the Roadmap as not the person's (`{ removed: true }`), or put back (`false`: Undo). It stays
 * stored, marked: the next look at its goal is told, and doesn't name it again. Answers `{ obstacle }`.
 */
export async function PATCH(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const removed = body?.removed;
  if (typeof removed !== "boolean") return badRequest("Invalid state");

  const [obstacle] = await sql<Obstacle[]>`
    update goal_obstacles set removed_at = ${removed ? sql`coalesce(removed_at, now())` : null}
    where id = ${id} and user_id = ${userId}
    returning ${sql.unsafe(OBSTACLE_COLUMNS)}`;
  if (!obstacle) return notFound();
  return NextResponse.json({ obstacle });
}
