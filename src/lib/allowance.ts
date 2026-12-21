/**
 * Each person's AI allowance for a day (UTC), in tokens: hearing what was said, sorting it into tasks and writing the
 * summary in Analytics all draw on it. The same for every account. Kept apart from budget.ts (which talks to the
 * database) so the page can show it too.
 */
export const DAILY_TOKENS = 15_000;
/** The agent's own, apart from it: every wish reads the person's whole history, so about ten wishes a day. */
export const AGENT_TOKENS = 60_000;

/** When the day's allowance starts over: the next midnight, UTC. */
export function allowanceResets(now = new Date()) {
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1));
}

/** The longest one listening runs: a minute, then what was said is written down and sorted by itself. */
export const LISTEN_SECONDS = 60;
/** The least time worth listening for: about one short task ("Call the bank tomorrow"). */
export const LISTEN_LEAST = 5;
/**
 * About what speaking costs from start to finish, with a little to spare: hearing it (about 20 tokens a second, the
 * words written down included, more in Cyrillic) and sorting what it says (1,900 set aside, and about six a second for
 * the words, drafts.ts).
 */
const SPEAKING_BASE = 2100;
const SPEAKING_PER_SECOND = 30;

/**
 * How long someone can speak on what's left of today's tokens: a minute, or less once the day's tokens run low, so that
 * what was said can still be written down and sorted. Under `LISTEN_LEAST` there's nothing worth starting.
 */
export const speakableSeconds = (left: number) =>
  Math.max(0, Math.min(LISTEN_SECONDS, Math.floor((left - SPEAKING_BASE) / SPEAKING_PER_SECOND)));
