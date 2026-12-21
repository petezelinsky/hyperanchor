import { DAILY_TOKENS } from "./allowance";
import { sql } from "./db";

export { DAILY_TOKENS };

/*
 * Each person's AI allowance for a day (UTC), in tokens (DAILY_TOKENS, allowance.ts): hearing what was said (OpenAI),
 * sorting it into tasks and writing the summary in Analytics (Anthropic) all draw on it. Counted in `ai_usage`, one
 * line per person and day; the words themselves are never stored. The allowance is the same for every account, with no
 * exceptions and no setting that changes it.
 */

/** What a call cost: tokens read (cached ones included) and tokens written. */
export type Spend = { input: number; output: number };

/** A call's place on today's line: what it set aside, and how much the day had left before it. */
export type Hold = { userId: string; day: string; estimate: number; left: number };

/**
 * Sets `estimate` tokens aside on today's line before a call, so calls side by side can't overdraw the day. Null when
 * the day hasn't that much left: nothing is set aside then. The last call of a day may cost a little more than its
 * estimate; the day simply has nothing left after it.
 */
export async function reserve(userId: string, estimate: number, chars = 0): Promise<Hold | null> {
  const [row] = await sql<{ used: string; day: string }[]>`
    insert into ai_usage (user_id, day, requests, chars, input_tokens) values (${userId}, current_date, 1, ${chars}, ${estimate})
    on conflict (user_id, day) do update set
      requests = ai_usage.requests + 1,
      chars = ai_usage.chars + excluded.chars,
      input_tokens = ai_usage.input_tokens + excluded.input_tokens
    returning (input_tokens + output_tokens)::text as used, day::text as day`;
  const left = DAILY_TOKENS - (Number(row.used) - estimate);
  if (left < estimate) {
    await sql`
      update ai_usage set requests = greatest(0, requests - 1), chars = greatest(0, chars - ${chars}), input_tokens = greatest(0, input_tokens - ${estimate})
      where user_id = ${userId} and day = ${row.day}`;
    return null;
  }
  return { userId, day: row.day, estimate, left };
}

/** Puts what the call really cost in place of what was set aside (nothing, when the call never reached a model). */
export async function settle(hold: Hold, spend: Spend | null) {
  try {
    await sql`
      update ai_usage set
        input_tokens = greatest(0, input_tokens - ${hold.estimate} + ${spend?.input ?? 0}),
        output_tokens = output_tokens + ${spend?.output ?? 0}
      where user_id = ${hold.userId} and day = ${hold.day}`;
  } catch (e) {
    // Counting never stands in the way of the answer.
    console.error("Couldn't record the usage", e);
  }
}

/**
 * Size guesses (sizeGuess.ts) don't draw on the allowance: they come without being asked for, as tasks are written, and
 * should never use up what the person keeps for speaking and summaries. They have a small budget of their own instead,
 * this many tokens a day (about forty lists of titles, or a few hundred single titles), counted on the same line.
 */
export const SIZE_TOKENS = 40_000;

/** Sets `estimate` tokens aside from today's size guesses before a call; null when there aren't that many left. */
export async function reserveSizing(userId: string, estimate: number, titles: number): Promise<Hold | null> {
  const [row] = await sql<{ used: string; day: string }[]>`
    insert into ai_usage (user_id, day, sized, sized_tokens) values (${userId}, current_date, ${titles}, ${estimate})
    on conflict (user_id, day) do update set
      sized = ai_usage.sized + excluded.sized,
      sized_tokens = ai_usage.sized_tokens + excluded.sized_tokens
    returning sized_tokens::text as used, day::text as day`;
  const left = SIZE_TOKENS - (Number(row.used) - estimate);
  if (left < estimate) {
    await sql`
      update ai_usage set sized = greatest(0, sized - ${titles}), sized_tokens = greatest(0, sized_tokens - ${estimate})
      where user_id = ${userId} and day = ${row.day}`;
    return null;
  }
  return { userId, day: row.day, estimate, left };
}

/** Puts what the guesses really cost in place of what was set aside. */
export async function settleSizing(hold: Hold, spend: Spend | null) {
  try {
    await sql`
      update ai_usage set sized_tokens = greatest(0, sized_tokens - ${hold.estimate} + ${spend ? spend.input + spend.output : 0})
      where user_id = ${hold.userId} and day = ${hold.day}`;
  } catch (e) {
    console.error("Couldn't record the usage", e);
  }
}

/**
 * Claude's looks ahead at goals for obstacles (obstacles.ts) don't draw on the allowance either: they come on their own
 * when the Roadmap opens, about once a month a goal. Their own small budget, this many tokens a day (a look takes some
 * 2,500 with the thinking before it, so a first look at a dozen goals fits), counted on the same line.
 */
export const LOOK_TOKENS = 30_000;

/** Sets `estimate` tokens aside from today's looks before a call; null when there aren't that many left. */
export async function reserveLook(userId: string, estimate: number, goals: number): Promise<Hold | null> {
  const [row] = await sql<{ used: string; day: string }[]>`
    insert into ai_usage (user_id, day, looked, looked_tokens) values (${userId}, current_date, ${goals}, ${estimate})
    on conflict (user_id, day) do update set
      looked = ai_usage.looked + excluded.looked,
      looked_tokens = ai_usage.looked_tokens + excluded.looked_tokens
    returning looked_tokens::text as used, day::text as day`;
  const left = LOOK_TOKENS - (Number(row.used) - estimate);
  if (left < estimate) {
    await sql`
      update ai_usage set looked = greatest(0, looked - ${goals}), looked_tokens = greatest(0, looked_tokens - ${estimate})
      where user_id = ${userId} and day = ${row.day}`;
    return null;
  }
  return { userId, day: row.day, estimate, left };
}

/** Puts what a look really cost in place of what was set aside. */
export async function settleLook(hold: Hold, spend: Spend | null) {
  try {
    await sql`
      update ai_usage set looked_tokens = greatest(0, looked_tokens - ${hold.estimate} + ${spend ? spend.input + spend.output : 0})
      where user_id = ${hold.userId} and day = ${hold.day}`;
  } catch (e) {
    console.error("Couldn't record the usage", e);
  }
}

/**
 * Speak sorts what is said phrase by phrase (speakWork.ts), and every phrase takes the same instructions and what was
 * said before it along. The first phrase of a talk counts against the allowance whole, as sorting the talk in one go
 * does; a later one counts only with what is its own: hearing it, its words and what is written for it. What it repeats
 * has a budget apart, this many tokens a day (some seven minutes of talk, about as much as the allowance covers), on the
 * same line. When that is used up, a phrase counts whole.
 */
export const REPEAT_TOKENS = 200_000;

/** What a phrase cost: its own part, and the tokens it only repeated. */
export type SpeechSpend = Spend & { again: number };
/** A phrase's place on today's line. `whole`: what it repeats counts against the allowance too. */
export type SpeechHold = Hold & { again: number; whole: boolean };

/** Adds to today's line (or takes back, below zero), and says what it comes to. */
async function putSpeech(userId: string, requests: number, chars: number, own: number, again: number) {
  const [row] = await sql<{ used: string; repeated: string; day: string }[]>`
    insert into ai_usage (user_id, day, requests, chars, input_tokens, repeated_tokens)
    values (${userId}, current_date, ${requests}, ${chars}, ${Math.max(0, own)}, ${Math.max(0, again)})
    on conflict (user_id, day) do update set
      requests = greatest(0, ai_usage.requests + ${requests}),
      chars = greatest(0, ai_usage.chars + ${chars}),
      input_tokens = greatest(0, ai_usage.input_tokens + ${own}),
      repeated_tokens = greatest(0, ai_usage.repeated_tokens + ${again})
    returning (input_tokens + output_tokens)::text as used, repeated_tokens::text as repeated, day::text as day`;
  return { used: Number(row.used), repeated: Number(row.repeated), day: row.day };
}

/** Sets a phrase's tokens aside before it is heard and sorted; null when the day hasn't that many left. */
export async function reserveSpeech(userId: string, first: boolean, own: number, again: number, chars = 0): Promise<SpeechHold | null> {
  const requests = first ? 1 : 0;
  let whole = first;
  let row = await putSpeech(userId, requests, chars, whole ? own + again : own, whole ? 0 : again);
  if (!whole && row.repeated > REPEAT_TOKENS) {
    whole = true;
    row = await putSpeech(userId, 0, 0, again, -again);
  }
  const estimate = whole ? own + again : own;
  const left = DAILY_TOKENS - (row.used - estimate);
  if (left < estimate) {
    await putSpeech(userId, -requests, -chars, -estimate, whole ? 0 : -again);
    return null;
  }
  return { userId, day: row.day, estimate, left, again: whole ? 0 : again, whole };
}

/** Puts what the phrase really cost in place of what was set aside. */
export async function settleSpeech(hold: SpeechHold, spend: SpeechSpend) {
  try {
    await sql`
      update ai_usage set
        input_tokens = greatest(0, input_tokens - ${hold.estimate} + ${spend.input + (hold.whole ? spend.again : 0)}),
        output_tokens = output_tokens + ${spend.output},
        repeated_tokens = greatest(0, repeated_tokens - ${hold.again} + ${hold.whole ? 0 : spend.again})
      where user_id = ${hold.userId} and day = ${hold.day}`;
  } catch (e) {
    console.error("Couldn't record the usage", e);
  }
}

/** What the day has left once a phrase is through. */
export const leftAfter = (hold: SpeechHold, spend: SpeechSpend) =>
  Math.max(0, hold.left - spend.input - spend.output - (hold.whole ? spend.again : 0));

/** Today's allowance: used, left (never below zero) and the whole of it. */
export async function today(userId: string) {
  const [row] = await sql<{ used: string | null }[]>`
    select (select (input_tokens + output_tokens)::text from ai_usage where user_id = ${userId} and day = current_date) as used`;
  const used = Number(row?.used ?? 0);
  return { used, left: Math.max(0, DAILY_TOKENS - used), limit: DAILY_TOKENS };
}

/** A day of the allowance, as the Usage window draws it. */
export type UsageDay = { day: string; tokens: number; requests: number };

/** The last `days` days (UTC, oldest first, today last), every day present: what was used on each. */
export async function history(userId: string, days = 14): Promise<UsageDay[]> {
  const n = Math.max(1, Math.min(60, Math.round(days)));
  const rows = await sql<{ day: string; tokens: string; requests: number }[]>`
    select d::date::text as day, coalesce(u.input_tokens + u.output_tokens, 0)::text as tokens, coalesce(u.requests, 0) as requests
    from generate_series(current_date - ${n - 1}::int, current_date, interval '1 day') d
    left join ai_usage u on u.user_id = ${userId} and u.day = d::date
    order by d`;
  return rows.map((r) => ({ day: r.day, tokens: Number(r.tokens), requests: r.requests }));
}
