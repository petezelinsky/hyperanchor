import { NextResponse, type NextRequest } from "next/server";
import { langOf, lines, oneLine, started, TEXT_MAX, WORDS_MAX } from "@/lib/agent";
import { changeItem, editItem, itemOf, settingsOf, taskOf } from "@/lib/agentStore";
import { agentConfigured, changeMade, changePrompt, taskEstimate } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { reserve, settle, type Spend } from "@/lib/budget";
import { AiError, statusOf } from "@/lib/claude";
import { isUuid } from "@/lib/validate";

// One small request: some seconds.
export const maxDuration = 60;

const failure = (error: string, status: number, more: object = {}) => NextResponse.json({ error, ...more }, { status });

/**
 * A change, in the person's own words, to what the agent made (a letter, parts not yet split, a call's questions):
 * `{ taskId, words, text?, lang? }` → `{ item, tokens, left }`, the earlier result kept for Undo. `text` is the letter as
 * the person edited it, changed as it stands. When it already reads that way: `{ same: true, tokens, left }`; when the
 * change needs the web: `{ web, tokens, left }`, what to ask Claude (nothing is changed).
 *
 * Errors: `unchangeable` (409: nothing here to change), `not_configured` (503), `limit` (429), `refused` (422), `busy`
 * (503), `failed` (502).
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const taskId: unknown = body?.taskId;
  if (!isUuid(taskId)) return badRequest("Invalid task");
  const words = oneLine(body?.words, WORDS_MAX);
  if (!words) return badRequest("Invalid words");
  const text = body?.text === undefined ? undefined : lines(body.text, TEXT_MAX);
  if (text === null || text === "") return badRequest("Invalid text");

  let item = await itemOf(userId, taskId);
  const task = await taskOf(userId, taskId);
  if (!item || !task) return notFound();
  // Parts already taken are the task's own, changed in Tasks.
  if (!started(item.kind) || (item.kind === "parts" && task.inParts)) return failure("unchangeable", 409, { item });
  if (text !== undefined && item.kind === "letter" && text !== item.body.text) item = (await editItem(userId, taskId, { body: { ...item.body, text } })) ?? item;
  if (!agentConfigured()) return failure("not_configured", 503);

  const settings = await settingsOf(userId);
  const ctx = { today: task.date, name: settings.name, notes: settings.notes, lang: langOf(body.lang) };
  const asked = item.question && item.answer ? { question: item.question, answer: item.answer } : null;
  const hold = await reserve(userId, taskEstimate(changePrompt(task, ctx, item, asked, words)));
  if (!hold) return failure("limit", 429);
  const cost: { spend: Spend | null } = { spend: null };
  try {
    const changed = await changeMade(task, ctx, item, asked, words, (spend) => (cost.spend = spend));
    const tokens = cost.spend ? cost.spend.input + cost.spend.output : hold.estimate;
    const left = Math.max(0, hold.left - tokens);
    if ("same" in changed) return NextResponse.json({ same: true, tokens, left });
    if ("web" in changed) return NextResponse.json({ web: changed.web, tokens, left });
    return NextResponse.json({ item: (await changeItem(userId, taskId, changed.made.body)) ?? item, tokens, left });
  } catch (e) {
    if (!(e instanceof AiError)) throw e;
    return failure(e.kind, statusOf(e.kind));
  } finally {
    await settle(hold, cost.spend);
  }
}
