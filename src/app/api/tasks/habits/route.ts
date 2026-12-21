import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, unauthorized } from "@/lib/api";
import { shiftDay } from "@/lib/drafts";
import { HABIT_AHEAD, HABIT_DAYS, HABIT_REACH, habitsFor, usualDay, type Past } from "@/lib/suggest";
import { isDate } from "@/lib/validate";

/**
 * What the person's own history offers for a day: `?day=YYYY-MM-DD&today=YYYY-MM-DD` → `{ habits: [{ key, title,
 * goalId }], usual }`. `habits` are the things they keep coming back to that the day fits (src/lib/suggest.ts), the
 * surest first, six at most; `usual` is how many tasks a day of theirs usually holds (0: not known yet). Worked out
 * from their tasks each time: no AI, nothing kept, nothing spent. `today` is the person's own date (the server can't
 * know their time zone), never more than a day from the server's; `day` is today or one of the next 31 days.
 */
export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  const day = req.nextUrl.searchParams.get("day");
  const today = req.nextUrl.searchParams.get("today");
  const utc = new Date().toISOString().slice(0, 10);
  if (!isDate(today) || today < shiftDay(utc, -1) || today > shiftDay(utc, 1)) return badRequest("Invalid date");
  if (!isDate(day) || day < today || day > shiftDay(today, HABIT_REACH)) return badRequest("Invalid day");

  const past = await sql<Past[]>`
    select title, date::text as date, done, goal_id as "goalId" from tasks
    where user_id = ${userId} and date between ${shiftDay(day, -HABIT_DAYS)} and ${shiftDay(day, HABIT_AHEAD)}
    order by date, created_at`;
  return NextResponse.json({ habits: habitsFor(day, today, past), usual: usualDay(today, past) });
}
