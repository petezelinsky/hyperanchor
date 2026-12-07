import { NextResponse, type NextRequest } from "next/server";
import { badRequest, currentUserId, isJson, unauthorized } from "@/lib/api";
import { reserve, settle, type Spend } from "@/lib/budget";
import { AiError, statusOf } from "@/lib/claude";
import { sql } from "@/lib/db";
import { guessSize, nearest, sizeConfigured, sizeEstimate, type SizedTask } from "@/lib/sizes";
import { TITLE_MAX } from "@/lib/validate";

// A guess takes a second; the function may wait out one retry.
export const maxDuration = 30;

/** How far back the person's own sized tasks are read for examples. */
const PAST_MAX = 400;

const failure = (code: string, status: number) => NextResponse.json({ error: code }, { status });

/**
 * Claude's guess of a task's size as it is written: `{ title }` → `{ size, like, left }`. `size` is 0 (XS) … 5 (XXL);
 * `like` is the person's past task it is most like (`{ title, date, size }`), or null; `left`: tokens left today. Nothing
 * is saved: the client puts the size on the task (POST or PATCH /api/tasks with `size`), and the person's pick wins.
 * Errors carry a code: `not_configured` (503), `limit` (429), `refused` (422), `busy` (503), `failed` (502).
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const title = typeof body?.title === "string" ? body.title.replace(/\s+/g, " ").trim() : "";
  if (!title) return badRequest("Title is required");
  if (title.length > TITLE_MAX) return badRequest("Title is too long");
  if (!sizeConfigured()) return failure("not_configured", 503);

  // The person's own sense of size: their latest sized tasks, the ones most like this one first.
  const past = await sql<SizedTask[]>`
    select title, size, date::text as date from tasks
    where user_id = ${userId} and size is not null
    order by updated_at desc
    limit ${PAST_MAX}`;
  const examples = nearest(title, past);

  const hold = await reserve(userId, sizeEstimate(title, examples), title.length);
  if (!hold) return failure("limit", 429);
  const cost: { spend: Spend | null } = { spend: null };
  try {
    const { size, like } = await guessSize(title, examples, (spend) => {
      cost.spend = spend;
    });
    const spent = cost.spend ? cost.spend.input + cost.spend.output : hold.estimate;
    return NextResponse.json({ size, like, left: Math.max(0, hold.left - spent) });
  } catch (e) {
    if (!(e instanceof AiError)) throw e;
    return failure(e.kind, statusOf(e.kind));
  } finally {
    await settle(hold, cost.spend);
  }
}
