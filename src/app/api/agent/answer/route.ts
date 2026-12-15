import { NextResponse, type NextRequest } from "next/server";
import { ANSWER_MAX, langOf, oneLine } from "@/lib/agent";
import { itemOf, keepAnswer, saveItem, settingsOf, taskOf } from "@/lib/agentStore";
import { agentConfigured, answerEstimate, answerTask, withNeed } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { reserve, settle, type Spend } from "@/lib/budget";
import { AiError, statusOf } from "@/lib/claude";
import { isUuid } from "@/lib/validate";

// One small request: some seconds.
export const maxDuration = 60;

const failure = (error: string, status: number, more: object = {}) => NextResponse.json({ error, ...more }, { status });

/**
 * The person's answer to the agent's question: `{ taskId, answer, lang? }` → `{ item, tokens, left }`. The agent makes
 * the thing itself with it (a letter, parts, things to ask, a prompt for Claude), or leaves the task (`none`). The answer
 * is kept first: with too few tokens left today it waits there (`limit`, 429, with the item), and the page sends it again
 * once there are.
 *
 * Errors: `answered` (409: there is no question waiting, with the item), `not_configured` (503), `limit` (429),
 * `refused` (422), `busy` (503), `failed` (502); each but the first with the item as kept.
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

  const was = await itemOf(userId, taskId);
  const task = await taskOf(userId, taskId);
  if (!was || !task) return notFound();
  const settings = await settingsOf(userId);
  const person = { today: task.date, name: settings.name, notes: settings.notes };
  if (was.kind !== "ask" || !was.question) return failure("answered", 409, { item: withNeed(was, task, person) });
  const kept = (await keepAnswer(userId, taskId, answer)) ?? was;
  const item = withNeed(kept, task, person);
  if (!agentConfigured()) return failure("not_configured", 503, { item });

  const ctx = { ...person, lang: langOf(body.lang) };
  const hold = await reserve(userId, answerEstimate(task, ctx, was.question, answer));
  if (!hold) return failure("limit", 429, { item });
  const cost: { spend: Spend | null } = { spend: null };
  try {
    const made = await answerTask(task, ctx, was.question, answer, (spend) => (cost.spend = spend));
    const next = withNeed(await saveItem(userId, taskId, made, false), task, person);
    const tokens = cost.spend ? cost.spend.input + cost.spend.output : hold.estimate;
    return NextResponse.json({ item: next, tokens, left: Math.max(0, hold.left - tokens) });
  } catch (e) {
    if (!(e instanceof AiError)) throw e;
    return failure(e.kind, statusOf(e.kind), { item });
  } finally {
    await settle(hold, cost.spend);
  }
}
