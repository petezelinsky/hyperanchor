import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, unauthorized, TASK_COLUMNS } from "@/lib/api";
import type { Task } from "@/lib/types";
import { isDate } from "@/lib/validate";

const LIMIT = 50;

/**
 * Every task of the person whose title, notes or parts contain `q`: today and the days ahead first (soonest first), then
 * the past (most recent first). `today` is the person's local date; without it the server's date is used.
 */
export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  const q = (req.nextUrl.searchParams.get("q") ?? "").trim();
  if (!q || q.length > 200) return badRequest("Invalid query");
  const like = `%${q.replace(/[\\%_]/g, (c) => `\\${c}`)}%`;
  const todayParam = req.nextUrl.searchParams.get("today") ?? "";
  const today = isDate(todayParam) ? todayParam : new Date().toISOString().slice(0, 10);

  const tasks = await sql<Task[]>`
    select ${sql.unsafe(TASK_COLUMNS)} from tasks
    where user_id = ${userId}
      and (title ilike ${like} or description ilike ${like} or exists (select 1 from jsonb_array_elements(parts) p where p->>'title' ilike ${like}))
    order by (date >= ${today}) desc,
      case when date >= ${today} then date end asc,
      date desc, created_at desc
    limit ${LIMIT}`;
  return NextResponse.json({ tasks });
}
