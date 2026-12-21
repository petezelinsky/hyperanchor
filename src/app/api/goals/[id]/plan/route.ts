import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, notFound, unauthorized, isJson } from "@/lib/api";
import { reserve, settle, type Spend } from "@/lib/budget";
import { AiError, statusOf, type AiFailure } from "@/lib/claude";
import { shiftDay } from "@/lib/drafts";
import { planStretch, stepsConfigured, stretchEstimate, type PlanGoal } from "@/lib/goalSteps";
import type { DueKind } from "@/lib/types";
import { isDate, isUuid } from "@/lib/validate";

// One call, usually answered in a second or two (PLAN_TIMEOUT_MS at the most).
export const maxDuration = 60;

/** The steps asked for, at most: a few, one a week. */
const STRETCH_STEPS = 3;

type Ctx = { params: Promise<{ id: string }> };
type Failure = AiFailure | "limit";
const failure = (code: Failure) => NextResponse.json({ error: code }, { status: statusOf(code) });

/**
 * A few steps for the first stretch of a goal's way with nothing planned (the Roadmap's "Plan next steps"):
 * `{ today, from, to }`, the first and the last day of it → `{ steps: [{ title, day, minutes }], left }` (`left`: tokens
 * left today). They carry the plan on from where it stops: a step a week, three at most, in the stretch's first weeks
 * and never at its far end, so the next thing to do is always near. Nothing is kept: the page offers the steps, and the
 * ones the person takes become tasks. Errors as for /api/goals/steps: `not_configured` (503), `limit` (429: not enough
 * tokens left today), `refused` (422), `busy` (503), `failed` (502); 404 for a goal that isn't open.
 */
export async function POST(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id)) return notFound();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  // The person's own date (the server can't know their time zone): never more than a day from the server's.
  const today = body?.today;
  const utc = new Date().toISOString().slice(0, 10);
  if (!isDate(today) || today < shiftDay(utc, -1) || today > shiftDay(utc, 1)) return badRequest("Invalid date");
  const from = body?.from;
  const to = body?.to;
  if (!isDate(from) || !isDate(to) || from < today || to < from || to > shiftDay(today, 3660)) return badRequest("Invalid days");

  if (!stepsConfigured()) return failure("not_configured");

  const [goal] = await sql<{ title: string; description: string; due: string | null; dueKind: DueKind | null }[]>`
    select title, description, due::text as due, due_kind as "dueKind" from goals
    where id = ${id} and user_id = ${userId} and reached_at is null`;
  if (!goal) return notFound();

  // A step for every week of the stretch, on that week's days: from its first day on, three weeks of it at most.
  const length = Math.round((Date.parse(to) - Date.parse(from)) / 864e5) + 1;
  const want = Math.max(1, Math.min(STRETCH_STEPS, Math.round(length / 7)));
  const days: string[] = [];
  for (let d = from; d <= to && days.length < want * 7; d = shiftDay(d, 1)) days.push(d);
  // What the model is told besides the goal: the last steps done, and those planned on either side of the stretch (one
  // left on a day gone by is still to do).
  const done = await sql<{ title: string }[]>`
    select title from tasks where user_id = ${userId} and goal_id = ${id} and done
    order by date desc, updated_at desc limit 4`;
  const planned = await sql<{ title: string; day: string }[]>`
    select * from (
      (select title, date::text as day, created_at from tasks
        where user_id = ${userId} and goal_id = ${id} and not done and date < ${from}
        order by date desc, created_at desc limit 5)
      union all
      (select title, date::text as day, created_at from tasks
        where user_id = ${userId} and goal_id = ${id} and not done and date >= ${from}
        order by date, created_at limit 3)
    ) near order by day, created_at`;
  const asking: PlanGoal = {
    id,
    title: goal.title,
    note: goal.description,
    due: goal.due,
    dueKind: goal.dueKind,
    want,
    done: done.map((t) => t.title),
    planned: planned.map(({ title, day }) => ({ title, day })),
    left: [],
  };

  // Set aside before the call, so the day's allowance holds even when requests arrive side by side.
  const hold = await reserve(userId, stretchEstimate(asking, days, today));
  if (!hold) return failure("limit");
  const cost: { spend: Spend | null } = { spend: null };
  try {
    const steps = await planStretch(asking, days, today, (spend) => {
      cost.spend = spend;
    });
    return NextResponse.json({
      steps: steps.map(({ title, day, minutes }) => ({ title, day, minutes })),
      left: Math.max(0, hold.left - (cost.spend ? cost.spend.input + cost.spend.output : hold.estimate)),
    });
  } catch (e) {
    if (e instanceof AiError) return failure(e.kind);
    throw e;
  } finally {
    await settle(hold, cost.spend);
  }
}
