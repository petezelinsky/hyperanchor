import { randomUUID } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, unauthorized, isJson, STEP_COLUMNS } from "@/lib/api";
import { reserve, settle, type Spend } from "@/lib/budget";
import { AiError, statusOf, type AiFailure } from "@/lib/claude";
import { shiftDay } from "@/lib/drafts";
import { weekOf, WEEK_STEPS } from "@/lib/goals";
import { planEstimate, planSteps, stepsConfigured, type PlanGoal, type PlannedStep } from "@/lib/goalSteps";
import type { DueKind, GoalStep } from "@/lib/types";
import { isDate } from "@/lib/validate";

// Claude usually answers in a second or two; the function may wait out one retry.
export const maxDuration = 60;

type Failure = AiFailure | "limit";
const failure = (code: Failure) => NextResponse.json({ error: code }, { status: statusOf(code) });

type Claimed = { id: string; title: string; description: string; due: string | null; dueKind: DueKind | null; was: string | null };
type Attempt = { steps: PlannedStep[]; left: number } | { error: Failure; unspent: boolean };

/** One call for `goals`, paid from the day's allowance. `unspent`: no answer came, so nothing was used up. */
async function attempt(userId: string, goals: PlanGoal[], days: string[]): Promise<Attempt> {
  // Set aside before the call, so the day's allowance holds even when requests arrive side by side.
  const hold = await reserve(userId, planEstimate(goals, days));
  if (!hold) return { error: "limit", unspent: true };
  const cost: { spend: Spend | null } = { spend: null };
  try {
    const steps = await planSteps(goals, days, (spend) => {
      cost.spend = spend;
    });
    return { steps, left: Math.max(0, hold.left - (cost.spend ? cost.spend.input + cost.spend.output : hold.estimate)) };
  } catch (e) {
    if (!(e instanceof AiError)) throw e;
    return { error: e.kind, unspent: cost.spend === null };
  } finally {
    await settle(hold, cost.spend);
  }
}

/**
 * This week's steps for the goals with "Plan with AI" on: `{ today, weekStart? }` → `{ week, planned: [goal ids],
 * steps: [...], left? }`. A goal is planned once a week: the call marks it first (so two tabs never plan the same week
 * twice), asks Claude about every goal that needs it in one request, and keeps what comes back in `goal_steps`. A goal
 * whose week is already full (three steps done or in the list) isn't asked about. With nothing to plan it answers at
 * once with the steps still on offer, and costs nothing. `left`: tokens left today, when any were spent.
 * Errors carry a code: `not_configured` (503), `limit` (429: not enough tokens left today), `refused` (422), `busy`
 * (503), `failed` (502). After `limit` and `busy` nothing was spent and the week can be asked for again; after `refused`
 * and `failed` the goals wait for next week.
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  // The person's own date (the server can't know their time zone): never more than a day from the server's.
  const today = body?.today;
  const utc = new Date().toISOString().slice(0, 10);
  if (!isDate(today) || today < shiftDay(utc, -1) || today > shiftDay(utc, 1)) return badRequest("Invalid date");
  const week = weekOf(today, body?.weekStart === 0 ? 0 : 1);
  const end = shiftDay(week, 6);

  if (!stepsConfigured()) return failure("not_configured");

  const onOffer = () => sql<GoalStep[]>`
    select ${sql.unsafe(STEP_COLUMNS)} from goal_steps
    where user_id = ${userId} and state = 'new' and day between ${week} and ${end}
    order by day, created_at, id`;

  // Marked before anything else: a second request for the same week finds nothing left to plan. `was` is what the
  // goal said before, to put back if no answer comes. Weeks are told apart by six days (see needsPlan).
  const claimed = await sql<Claimed[]>`
    update goals g set planned_week = ${week}
    from goals old
    where old.id = g.id and g.user_id = ${userId} and g.ai and g.reached_at is null
      and (g.planned_week is null or g.planned_week <= ${shiftDay(week, -6)})
    returning g.id, g.title, g.description, g.due::text as due, g.due_kind as "dueKind", old.planned_week::text as was`;
  if (!claimed.length) return NextResponse.json({ week, planned: [], steps: await onOffer() });

  const release = async (ids: Set<string>) => {
    for (const g of claimed)
      if (ids.has(g.id)) await sql`update goals set planned_week = ${g.was} where id = ${g.id} and user_id = ${userId} and planned_week = ${week}`;
  };

  try {
    const ids = claimed.map((g) => g.id);
    // Suggestions from more than five weeks back have served their purpose.
    await sql`delete from goal_steps where user_id = ${userId} and day < ${shiftDay(week, -35)}`;
    // What the model is told about each goal, a few lines of it: this week's steps so far, the last ones done, the
    // next ones in the list, and what was suggested before and left.
    const counts = await sql<{ goalId: string; n: number }[]>`
      select goal_id as "goalId", count(*)::int as n from tasks
      where user_id = ${userId} and goal_id in ${sql(ids)} and date between ${week} and ${end}
      group by goal_id`;
    const done = await sql<{ goalId: string; title: string }[]>`
      select "goalId", title from (
        select goal_id as "goalId", title, row_number() over (partition by goal_id order by date desc, updated_at desc) as n
        from tasks where user_id = ${userId} and goal_id in ${sql(ids)} and done
      ) t where n <= 4 order by n`;
    const open = await sql<{ goalId: string; title: string; day: string }[]>`
      select "goalId", title, day from (
        select goal_id as "goalId", title, date::text as day, row_number() over (partition by goal_id order by date, created_at) as n
        from tasks where user_id = ${userId} and goal_id in ${sql(ids)} and not done and date >= ${today}
      ) t where n <= 4 order by n`;
    const before = await sql<{ goalId: string; title: string }[]>`
      select "goalId", title from (
        select goal_id as "goalId", title, row_number() over (partition by goal_id order by created_at desc) as n
        from goal_steps where user_id = ${userId} and goal_id in ${sql(ids)} and state <> 'added'
      ) s where n <= 3 order by n`;

    const days: string[] = [];
    for (let d = today; d <= end; d = shiftDay(d, 1)) days.push(d);
    // A week is full at three steps: the AI fills what's missing, a step a day at most.
    const asking: PlanGoal[] = claimed
      .map((g) => ({
        id: g.id,
        title: g.title,
        note: g.description,
        due: g.due,
        dueKind: g.dueKind,
        want: Math.max(0, Math.min(WEEK_STEPS - (counts.find((c) => c.goalId === g.id)?.n ?? 0), days.length)),
        done: done.filter((t) => t.goalId === g.id).map((t) => t.title),
        planned: open.filter((t) => t.goalId === g.id).map(({ title, day }) => ({ title, day })),
        left: before.filter((t) => t.goalId === g.id).map((t) => t.title),
      }))
      .filter((g) => g.want > 0);

    const steps: PlannedStep[] = [];
    const again = new Set<string>();
    let error: Failure | null = null;
    let answered = asking.length === 0;
    let left: number | undefined;
    if (asking.length) {
      const all = await attempt(userId, asking, days);
      if ("steps" in all) {
        steps.push(...all.steps);
        left = all.left;
        answered = true;
      } else if (all.error === "refused" && asking.length > 1) {
        // One goal's words stopped the whole answer: each is asked about alone, so the others still get their steps.
        for (const [i, goal] of asking.entries()) {
          const one = await attempt(userId, [goal], days);
          if ("steps" in one) {
            steps.push(...one.steps);
            left = one.left;
            answered = true;
          } else {
            error ??= one.error;
            if (one.unspent) {
              // Out of allowance, or the service is away: the goals not asked about yet wait for another try.
              for (const rest of asking.slice(i)) again.add(rest.id);
              break;
            }
          }
        }
      } else {
        error = all.error;
        if (all.unspent) for (const goal of asking) again.add(goal.id);
      }
    }

    if (steps.length)
      await sql.begin(async (tx) => {
        // A goal deleted while Claude was answering gets nothing.
        for (const s of steps)
          await tx`
            insert into goal_steps (id, user_id, goal_id, title, day, minutes)
            select ${randomUUID()}, ${userId}, ${s.goalId}, ${s.title}, ${s.day}, ${s.minutes}
            where exists (select 1 from goals where id = ${s.goalId} and user_id = ${userId})`;
      });
    await release(again);
    if (error && !answered) return failure(error);
    return NextResponse.json({ week, planned: claimed.filter((g) => !again.has(g.id)).map((g) => g.id), steps: await onOffer(), ...(left === undefined ? {} : { left }) });
  } catch (e) {
    // Something of ours went wrong on the way: the goals can be planned again rather than wait a week.
    await release(new Set(claimed.map((g) => g.id))).catch(() => {});
    throw e;
  }
}
