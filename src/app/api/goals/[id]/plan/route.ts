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

/** The days of a stretch Claude chooses from, at most: four weeks of it. */
const STRETCH_DAYS = 28;
/** The steps asked for, at most: a few, about one a week. */
const STRETCH_STEPS = 3;

type Ctx = { params: Promise<{ id: string }> };
type Failure = AiFailure | "limit";
const failure = (code: Failure) => NextResponse.json({ error: code }, { status: statusOf(code) });

/**
 * A few steps for the stretch of a goal where its plan runs out (the Roadmap's "Plan next steps"): `{ today, from, to }`,
 * the first and the last day with nothing planned → `{ steps: [{ title, day, minutes }], left }` (`left`: tokens left
 * today). About a step a week, three at most, on days of the stretch: its last four weeks for a goal with a date (so
 * the plan reaches it), its next four for one without. Nothing is kept: the page offers the steps, and the ones the
 * person takes become tasks. Errors as for /api/goals/steps: `not_configured` (503), `limit` (429: not enough tokens
 * left today), `refused` (422), `busy` (503), `failed` (502); 404 for a goal that isn't open.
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

  const length = Math.round((Date.parse(to) - Date.parse(from)) / 864e5) + 1;
  const first = goal.due && length > STRETCH_DAYS ? shiftDay(to, 1 - STRETCH_DAYS) : from;
  const days: string[] = [];
  for (let d = first; d <= to && days.length < STRETCH_DAYS; d = shiftDay(d, 1)) days.push(d);
  // What the model is told besides the goal: the last steps done, and the last ones planned before the stretch.
  const done = await sql<{ title: string }[]>`
    select title from tasks where user_id = ${userId} and goal_id = ${id} and done
    order by date desc, updated_at desc limit 4`;
  const planned = await sql<{ title: string; day: string }[]>`
    select title, date::text as day from tasks where user_id = ${userId} and goal_id = ${id} and not done and date >= ${today}
    order by date desc, created_at desc limit 4`;
  const asking: PlanGoal = {
    id,
    title: goal.title,
    note: goal.description,
    due: goal.due,
    dueKind: goal.dueKind,
    want: Math.max(1, Math.min(STRETCH_STEPS, Math.round(length / 7))),
    done: done.map((t) => t.title),
    planned: planned.reverse(),
    left: [],
  };

  // Set aside before the call, so the day's allowance holds even when requests arrive side by side.
  const hold = await reserve(userId, stretchEstimate(asking, days));
  if (!hold) return failure("limit");
  const cost: { spend: Spend | null } = { spend: null };
  try {
    const steps = await planStretch(asking, days, (spend) => {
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
