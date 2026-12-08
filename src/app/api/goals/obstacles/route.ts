import { randomUUID } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, unauthorized, isJson, OBSTACLE_COLUMNS } from "@/lib/api";
import { reserveLook, settleLook, type Spend } from "@/lib/budget";
import { AiError, statusOf, type AiFailure } from "@/lib/claude";
import { shiftDay } from "@/lib/drafts";
import { lookAhead, lookConfigured, lookEstimate, LOOK_TIMEOUT_MS, type FoundObstacle, type LookGoal, type OtherGoal } from "@/lib/obstacles";
import type { DueKind, Obstacle } from "@/lib/types";
import { isDate } from "@/lib/validate";

// Claude thinks before it answers here (ten to twenty seconds); the look itself stops before the function's minute is up.
export const maxDuration = 60;
/** No call to the model starts later than this into the request (with a call's own limit, it is over by about 52 s):
 *  the first always does, and one more after it only when the service turned the first away at once. */
const LAST_CALL_MS = 52_000 - LOOK_TIMEOUT_MS;
/** How many goals one call looks at. One: the model thinks before it answers, so a goal takes ten to twenty seconds, and
 *  each goal's obstacles reach the Roadmap as soon as they are ready. The soonest goal first; the rest wait for the page
 *  to ask again (`more`). */
const LOOK_BATCH = 1;

type Failure = AiFailure | "limit";
const failure = (code: Failure) => NextResponse.json({ error: code }, { status: statusOf(code) });

type Claimed = { id: string; title: string; description: string; due: string | null; dueKind: DueKind | null; since: string; wasFor: string | null; wasAt: Date | null };
type Attempt = { found: FoundObstacle[] } | { error: Failure; unspent: boolean };

// What a look was for: a goal's words and date, and the way of looking (LOOK). When any of them changes, the goal is
// looked at again; so a better way of looking reaches every goal the next time its Roadmap opens.
const LOOK = "2";
const printOf = (g: "g." | "") => {
  const col = (name: string) => sql.unsafe(`${g}${name}`);
  return sql`md5(${LOOK} || chr(31) || ${col("title")} || chr(31) || ${col("description")} || chr(31) || coalesce(${col("due")}::text, '') || chr(31) || coalesce(${col("due_kind")}, ''))`;
};
const print = printOf("g.");
// A goal still open with a way left to it (two days or more, or no deadline) that was never looked at, has changed
// since, or was last looked at a month ago.
const dueFor = (today: string) =>
  sql`g.reached_at is null and (g.due is null or g.due >= ${today}::date + 2) and (g.looked_for is distinct from ${print} or g.looked_at is null or g.looked_at < now() - interval '30 days')`;

/** The obstacles of the goals still open, soonest first (without the ones the person took off). */
const stored = (userId: string) => sql<Obstacle[]>`
  select ${sql.unsafe(OBSTACLE_COLUMNS)} from goal_obstacles o
  where o.user_id = ${userId} and o.removed_at is null
    and exists (select 1 from goals g where g.id = o.goal_id and g.user_id = ${userId} and g.reached_at is null)
  order by o.day, o.created_at, o.id`;

/** The obstacles on the way to the goals still open: `{ obstacles: [...] }`. Reads only; nothing is asked of Claude. */
export async function GET() {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  return NextResponse.json({ obstacles: await stored(userId) });
}

/** One call for `goals`, paid from the day's budget for looks. `unspent`: no answer came, so nothing was used up. */
async function once(userId: string, goals: LookGoal[], others: OtherGoal[], today: string): Promise<Attempt> {
  const hold = await reserveLook(userId, lookEstimate(goals, today, others), goals.length);
  if (!hold) return { error: "limit", unspent: true };
  const cost: { spend: Spend | null } = { spend: null };
  try {
    return { found: await lookAhead(goals, today, others, (spend) => (cost.spend = spend)) };
  } catch (e) {
    if (e instanceof AiError) return { error: e.kind, unspent: cost.spend === null };
    if (cost.spend === null) throw e;
    console.error("Looking ahead failed after the model answered", e);
    return { error: "failed", unspent: false };
  } finally {
    await settleLook(hold, cost.spend);
  }
}

/** `once`, and once more after a moment when the service was busy and there is still time for another call. */
async function attempt(userId: string, goals: LookGoal[], others: OtherGoal[], today: string, inTime: () => boolean): Promise<Attempt> {
  const first = await once(userId, goals, others, today);
  if ("found" in first || first.error !== "busy" || !inTime()) return first;
  await new Promise((resolve) => setTimeout(resolve, 1200));
  return once(userId, goals, others, today);
}

/**
 * Looks ahead at the goals that need it, and answers with the obstacles of every goal still open: `{ today }` →
 * `{ obstacles: [...], looked: [goal ids], more }`. A goal is looked at when it is new, when its words or date changed,
 * and once a month while it is open; the call marks it first (so two tabs never look twice), asks Claude about the
 * soonest of them (and tells it what else the person is after), and puts what comes back in place of the goal's
 * obstacles (the ones the person took off stay off, and Claude is told about them). `more` says other goals still wait,
 * so the page asks again. With nothing to look at it answers at once and costs nothing.
 * Looks are paid from a small budget of their own, not the day's allowance. Errors carry a code: `not_configured`
 * (503), `limit` (429), `refused` (422), `busy` (503), `failed` (502); after `limit` and `busy` the goals can be asked
 * about again, after `refused` and `failed` they wait until they change or a month has passed.
 */
export async function POST(req: NextRequest) {
  const started = Date.now();
  const inTime = () => Date.now() - started < LAST_CALL_MS;
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  // The person's own date (the server can't know their time zone): never more than a day from the server's.
  const today = body?.today;
  const utc = new Date().toISOString().slice(0, 10);
  if (!isDate(today) || today < shiftDay(utc, -1) || today > shiftDay(utc, 1)) return badRequest("Invalid date");

  if (!lookConfigured()) return failure("not_configured");
  const due = dueFor(today);

  // Marked before anything else: a second request finds nothing left to look at. `wasFor` and `wasAt` are what the goal
  // said before, to put back if no answer comes.
  const claimed = await sql<Claimed[]>`
    update goals g set looked_for = ${print}, looked_at = now()
    from goals old
    where old.id = g.id and g.user_id = ${userId} and ${due}
      and g.id in (select g.id from goals g where g.user_id = ${userId} and ${due} order by g.due nulls last, g.created_at limit ${LOOK_BATCH})
    returning g.id, g.title, g.description, g.due::text as due, g.due_kind as "dueKind", (g.created_at at time zone 'UTC')::date::text as since,
      old.looked_for as "wasFor", old.looked_at as "wasAt"`;
  if (!claimed.length) return NextResponse.json({ obstacles: await stored(userId), looked: [], more: false });
  const more = async () => (await sql`select 1 from goals g where g.user_id = ${userId} and ${due} limit 1`).length > 0;

  const release = async (ids: Set<string>) => {
    for (const g of claimed)
      if (ids.has(g.id))
        await sql`update goals set looked_for = ${g.wasFor}, looked_at = ${g.wasAt} where id = ${g.id} and user_id = ${userId} and looked_for is not distinct from ${printOf("")}`;
  };

  // The goals the model was asked about and answered for, usable or not: their look is paid for.
  const spentOn = new Set<string>();
  try {
    const ids = claimed.map((g) => g.id);
    // What the model is told about each goal, a few lines of it: how much was done (and the last few), and what is next.
    const counts = await sql<{ goalId: string; n: number }[]>`
      select goal_id as "goalId", count(*)::int as n from tasks
      where user_id = ${userId} and goal_id in ${sql(ids)} and done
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
    // What the person took off before (the last few for each goal), and what else they are after.
    const off = await sql<{ goalId: string; title: string }[]>`
      select "goalId", title from (
        select goal_id as "goalId", title, row_number() over (partition by goal_id order by removed_at desc) as n
        from goal_obstacles where user_id = ${userId} and goal_id in ${sql(ids)} and removed_at is not null
      ) t where n <= 6 order by n`;
    const others = await sql<OtherGoal[]>`
      select title, due::text as due, due_kind as "dueKind" from goals
      where user_id = ${userId} and reached_at is null and id not in ${sql(ids)}
      order by due nulls last, created_at limit 6`;
    const asking: LookGoal[] = claimed.map((g) => ({
      id: g.id,
      title: g.title,
      note: g.description,
      due: g.due,
      dueKind: g.dueKind,
      since: g.since,
      doneCount: counts.find((c) => c.goalId === g.id)?.n ?? 0,
      done: done.filter((t) => t.goalId === g.id).map((t) => t.title),
      planned: open.filter((t) => t.goalId === g.id).map(({ title, day }) => ({ title, day })),
      removed: off.filter((t) => t.goalId === g.id).map((t) => t.title),
    }));

    const found: FoundObstacle[] = [];
    const answered = new Set<string>();
    const again = new Set<string>();
    let error: Failure | null = null;
    const all = await attempt(userId, asking, others, today, inTime);
    if ("found" in all) {
      found.push(...all.found);
      for (const g of asking) answered.add(g.id);
    } else if ((all.error === "refused" || all.error === "failed") && asking.length > 1) {
      // One goal's words stopped the whole answer (or it came back unusable): each is asked about alone, so the others
      // still get theirs.
      for (const [i, goal] of asking.entries()) {
        const one: Attempt = inTime() ? await attempt(userId, [goal], [...others, ...asking.filter((g) => g !== goal)].slice(0, 8), today, inTime) : { error: "busy", unspent: true };
        if ("found" in one) {
          found.push(...one.found);
          answered.add(goal.id);
        } else {
          error ??= one.error;
          if (one.unspent) {
            for (const rest of asking.slice(i)) again.add(rest.id);
            break;
          }
          spentOn.add(goal.id);
        }
      }
    } else {
      error = all.error;
      for (const g of asking) (all.unspent ? again : spentOn).add(g.id);
    }
    for (const id of answered) spentOn.add(id);

    if (answered.size)
      await sql.begin(async (tx) => {
        // A new look replaces what the goal had (what the person took off stays, to be told again next time); a goal
        // deleted while Claude was answering gets nothing.
        await tx`delete from goal_obstacles where user_id = ${userId} and goal_id in ${tx([...answered])} and removed_at is null`;
        for (const o of found)
          await tx`
            insert into goal_obstacles (id, user_id, goal_id, day, title, why, step)
            select ${randomUUID()}, ${userId}, ${o.goalId}, ${o.day}, ${o.title}, ${o.why}, ${o.step}
            where exists (select 1 from goals where id = ${o.goalId} and user_id = ${userId})`;
      });
    await release(again);
    if (error && !answered.size) return failure(error);
    return NextResponse.json({ obstacles: await stored(userId), looked: [...answered], more: !error && (await more()) });
  } catch (e) {
    // Something of ours went wrong on the way: the goals nothing was spent on can be looked at again.
    await release(new Set(claimed.filter((g) => !spentOn.has(g.id)).map((g) => g.id))).catch(() => {});
    throw e;
  }
}
