import { NextResponse, type NextRequest } from "next/server";
import { badRequest, currentUserId, unauthorized } from "@/lib/api";
import { sql } from "@/lib/db";
import type { SavedSummary, Summary, SummaryPeriod, SummaryState } from "@/lib/summaries";
import { isDate } from "@/lib/validate";

type Row = {
  id: string;
  period: SummaryPeriod;
  start: string;
  end: string;
  label: string;
  done: number;
  summary: Summary;
  tokens: number;
  createdAt: Date;
};

const saved = ({ id, period, start, end, label, done, summary, tokens, createdAt }: Row): SavedSummary => ({ id, period, start, end, label, done, summary, tokens, createdAt: createdAt.toISOString() });

const COLUMNS = `id, period, start_date::text as start, end_date::text as end, label, done_count as done, summary, tokens, created_at as "createdAt"`;

const PERIODS = new Set(["day", "week", "month", "year"]);

/** What is kept of each period asked about ("week:2026-11-09"), and what its next summary has to beat (see SummaryState). */
async function statesOf(userId: string, keys: string[]): Promise<Record<string, SummaryState>> {
  const rows = await sql<(Row & { deleted: boolean })[]>`
    select ${sql.unsafe(COLUMNS)}, deleted_at is not null as deleted from ai_summaries
    where user_id = ${userId} and period || ':' || start_date::text = any(${keys}::text[])
    order by created_at desc`;
  const [{ total }] = await sql<{ total: number }[]>`select count(*)::int as total from ai_summaries where user_id = ${userId} and deleted_at is null`;
  return Object.fromEntries(
    keys.map((key) => {
      // The latest one written, deleted or not, says what the next has to beat; the latest one kept is shown.
      const written = rows.filter((r) => `${r.period}:${r.start}` === key);
      const kept = written.find((r) => !r.deleted);
      return [key, { current: kept ? saved(kept) : null, since: written[0]?.done ?? null, total }];
    }),
  );
}

/**
 * The AI summaries kept for the signed-in person.
 * - `?period=week&start=2026-11-09`: that period's state, `{ current, since, total }` (see SummaryState).
 * - `?keys=day:2026-11-14,week:2026-11-09,…` (up to eight): those periods' states at once, `{ states: { [key]: … } }`.
 * - No query: every summary kept, newest first, `{ items }` (the history).
 */
export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const q = req.nextUrl.searchParams;
  const [keys, period, start] = [q.get("keys"), q.get("period"), q.get("start")];
  const headers = { "Cache-Control": "private, no-store" };
  const valid = (key: string) => {
    const [p, s, ...more] = key.split(":");
    return PERIODS.has(p) && isDate(s) && !more.length;
  };

  if (keys) return NextResponse.json({ states: await statesOf(userId, keys.split(",").slice(0, 8).filter(valid)) }, { headers });

  if (period || start) {
    const key = `${period}:${start}`;
    if (!valid(key)) return badRequest("Invalid period");
    return NextResponse.json((await statesOf(userId, [key]))[key], { headers });
  }

  const rows = await sql<Row[]>`
    select ${sql.unsafe(COLUMNS)} from ai_summaries
    where user_id = ${userId} and deleted_at is null
    order by created_at desc limit 300`;
  return NextResponse.json({ items: rows.map(saved) }, { headers });
}
