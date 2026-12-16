import { randomUUID } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { ANSWER_MAX, langOf, oneLine } from "@/lib/agent";
import { holdItem, itemOf, keepAnswer, letGo, saveAnswer, settingsOf, taskOf, type StoredItem } from "@/lib/agentStore";
import { agentConfigured, answerEstimate, answerTask, LEFT, withNeed } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { reserve, settle, type Hold, type Spend } from "@/lib/budget";
import { AiError, statusOf, type AiFailure } from "@/lib/claude";
import { isUuid } from "@/lib/validate";

// One small request: some seconds.
export const maxDuration = 60;

const failure = (error: string, status: number, more: object = {}) => NextResponse.json({ error, ...more }, { status });

/**
 * The person's answer to the agent's question: `{ taskId, answer, lang? }` → `{ item, tokens, left }`. The agent makes
 * the thing itself with it (a letter, parts, things to ask, a prompt for Claude), or leaves the task (`none`). One
 * request about a task at a time: another one on it answers `working` (409, with the item as it is; its result comes).
 *
 * Errors, each with the item as it is after them: `answered` (409: there is no question waiting), `working` (409),
 * `not_configured` (503), `limit` (429: too few tokens left today; the answer waits with the question, and the page
 * sends it again once there are), `refused` (422: Claude wouldn't help, and the task is left to the person, with the
 * question and the answer), `busy` (503) and `failed` (502): this answer doesn't wait, the question is as it was. Only an
 * answer that waited for tokens already goes on waiting after `busy` (the page sends it again with its next look).
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const taskId: unknown = body?.taskId;
  if (!isUuid(taskId)) return badRequest("Invalid task");
  const answer = oneLine(body?.answer, ANSWER_MAX);
  if (!answer) return badRequest("Invalid answer");

  const task = await taskOf(userId, taskId);
  if (!task) return notFound();
  const settings = await settingsOf(userId);
  const person = { today: task.date, name: settings.name, notes: settings.notes };
  const claim = randomUUID();
  const held = await holdItem(userId, taskId, claim);
  if (!held) {
    const now = await itemOf(userId, taskId);
    return now ? failure("working", 409, { item: withNeed(now, task, person) }) : notFound();
  }

  let hold: Hold | null = null;
  const cost: { spend: Spend | null } = { spend: null };
  /** The answer, with the item as this request leaves it (null: gone meanwhile, with its task). */
  const out = (kept: StoredItem | null, error?: AiFailure | "limit" | "answered") => {
    if (!kept) return notFound();
    const item = withNeed(kept, task, person);
    if (error) return failure(error, error === "answered" ? 409 : statusOf(error), { item });
    const tokens = cost.spend ? cost.spend.input + cost.spend.output : (hold?.estimate ?? 0);
    return NextResponse.json({ item, tokens, left: Math.max(0, (hold?.left ?? 0) - tokens) });
  };
  try {
    // Let go of in the end: as it is, it isn't being worked on.
    const was = { ...held, working: false };
    const question = held.kind === "ask" ? held.question : null;
    if (!question) return out(was, "answered");
    if (!agentConfigured()) return out(was, "not_configured");
    const ctx = { ...person, lang: langOf(body.lang) };
    hold = await reserve(userId, answerEstimate(task, ctx, question, answer));
    if (!hold) return out(await keepAnswer(userId, taskId, claim, answer), "limit");
    try {
      const made = await answerTask(task, ctx, question, answer, (spend) => (cost.spend = spend));
      return out(await saveAnswer(userId, taskId, claim, answer, made));
    } catch (e) {
      if (!(e instanceof AiError)) throw e;
      // Claude wouldn't help: the task is the person's. Claude busy with an answer that waited for tokens: it waits on.
      // Anything else: nothing waits, and one tap sends the answer again.
      if (e.kind === "refused") return out(await saveAnswer(userId, taskId, claim, answer, LEFT), e.kind);
      return out(await keepAnswer(userId, taskId, claim, e.kind === "busy" && held.answer === answer ? answer : null), e.kind);
    }
  } finally {
    if (hold) await settle(hold, cost.spend);
    await letGo(userId, taskId, claim);
  }
}
