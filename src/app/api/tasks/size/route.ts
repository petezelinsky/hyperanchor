import { NextResponse, type NextRequest } from "next/server";
import { sql } from "@/lib/db";
import { badRequest, currentUserId, unauthorized, isJson } from "@/lib/api";
import { reserveSizing, settleSizing, type Spend } from "@/lib/budget";
import { AiError, statusOf, type AiFailure } from "@/lib/claude";
import { examplesFor, guessSizes, knownSize, likeOf, SIZE_BATCH, sizeEstimate, sizingConfigured, type Sized } from "@/lib/sizeGuess";
import { isUuid, TITLE_MAX } from "@/lib/validate";

// An answer takes about a second; the function never waits out a retry.
export const maxDuration = 30;

/** How many of the person's sized tasks the guesses learn from and are likened to (the latest). */
const KNOWN = 400;

const failure = (code: AiFailure | "limit") => NextResponse.json({ error: code }, { status: statusOf(code) });

/** The person's tasks that have a size, the latest first. */
const sizedOf = (userId: string) =>
  sql<Sized[]>`
    select title, size, date::text as date, size_by as by from tasks
    where user_id = ${userId} and size is not null
    order by updated_at desc
    limit ${KNOWN}`;

/**
 * How big a task is, as Claude guesses it from the title, XS to XXL (0 to 5). Two ways to ask:
 * - `{ title }` → `{ size, like }`, for a task being written; nothing is saved. `like` is a task of the person's of the
 *   same size that reads like it (`{ title, date }`), or null; the page says what the guess was likened to.
 * - `{ ids }` (at most SIZE_BATCH) → `{ sizes: { [id]: size } }`: sizes the person's tasks that have none yet and keeps
 *   each as Claude's guess. A size the person picked is never touched.
 * A title the person has sized before is answered from that, without asking Claude. Guesses have their own small budget
 * for the day, apart from the allowance. Errors carry a code: `not_configured` (503), `limit` (429: today's guesses are
 * used up), `refused` (422), `busy` (503), `failed` (502).
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);

  // ── One title, as it is written ──
  if (body && typeof body === "object" && "title" in body) {
    const title = typeof body.title === "string" ? body.title.replace(/\s+/g, " ").trim() : "";
    if (!title || title.length > TITLE_MAX) return badRequest("Invalid title");
    const sized = await sizedOf(userId);
    const known = knownSize(title, sized);
    if (known) return NextResponse.json({ size: known.size, like: { title: known.title, date: known.date } });
    if (!sizingConfigured()) return failure("not_configured");

    const examples = examplesFor([title], sized.filter((s) => s.by === "me"));
    const hold = await reserveSizing(userId, sizeEstimate([title], examples), 1);
    if (!hold) return failure("limit");
    const cost: { spend: Spend | null } = { spend: null };
    try {
      const [size] = await guessSizes([title], examples, (spend) => {
        cost.spend = spend;
      });
      if (size === null || size === undefined) return failure("failed");
      const like = likeOf(title, size, sized);
      return NextResponse.json({ size, like: like && { title: like.title, date: like.date } });
    } catch (e) {
      if (!(e instanceof AiError)) throw e;
      return failure(e.kind);
    } finally {
      await settleSizing(hold, cost.spend);
    }
  }

  // ── A list of tasks that have no size yet ──
  const ids: unknown = body?.ids;
  if (!Array.isArray(ids) || !ids.length || ids.length > SIZE_BATCH || !ids.every(isUuid)) return badRequest("Invalid ids");
  const tasks = await sql<{ id: string; title: string }[]>`
    select id, title from tasks
    where user_id = ${userId} and id = any(${[...new Set(ids as string[])]}::uuid[]) and size is null`;
  if (!tasks.length) return NextResponse.json({ sizes: {} });

  const sized = await sizedOf(userId);
  const sizes: Record<string, number> = {};
  const ask: { id: string; title: string }[] = [];
  for (const t of tasks) {
    const known = knownSize(t.title, sized);
    if (known) sizes[t.id] = known.size;
    else ask.push(t);
  }

  let error: AiFailure | "limit" | null = null;
  if (ask.length && !sizingConfigured()) error = "not_configured";
  else if (ask.length) {
    const titles = ask.map((t) => t.title);
    const examples = examplesFor(titles, sized.filter((s) => s.by === "me"));
    const hold = await reserveSizing(userId, sizeEstimate(titles, examples), titles.length);
    if (!hold) error = "limit";
    else {
      const cost: { spend: Spend | null } = { spend: null };
      try {
        const guessed = await guessSizes(titles, examples, (spend) => {
          cost.spend = spend;
        });
        guessed.forEach((size, i) => {
          if (size !== null) sizes[ask[i].id] = size;
        });
      } catch (e) {
        if (!(e instanceof AiError)) throw e;
        error = e.kind;
      } finally {
        await settleSizing(hold, cost.spend);
      }
    }
  }

  // Kept as guesses, and only where there is still no size (the person may have picked one meanwhile). A guess isn't an
  // edit: the task's time of change stays as it was.
  const entries = Object.entries(sizes);
  const kept: Record<string, number> = {};
  if (entries.length) {
    const rows = await sql<{ id: string; size: number }[]>`
      update tasks t set size = v.size::smallint, size_by = 'ai'
      from (select unnest(${entries.map(([id]) => id)}::uuid[]) as id, unnest(${entries.map(([, size]) => size)}::int[]) as size) v
      where t.id = v.id and t.user_id = ${userId} and t.size is null
      returning t.id, t.size`;
    for (const r of rows) kept[r.id] = r.size;
  }
  // What could be sized is kept even when the rest failed; the error comes alone only when nothing was.
  if (error && !Object.keys(kept).length) return failure(error);
  return NextResponse.json({ sizes: kept, ...(error ? { error } : {}) });
}
