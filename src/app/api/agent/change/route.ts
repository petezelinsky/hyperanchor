import { randomUUID } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { changeable, langOf, lines, oneLine, TEXT_MAX, WORDS_MAX } from "@/lib/agent";
import { changeItem, editItem, holdItem, itemOf, letGo, settingsOf, taskOf } from "@/lib/agentStore";
import { agentConfigured, changeEstimate, changeMade, withNeed } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { reserve, settle, type Hold, type Spend } from "@/lib/budget";
import { AiError, statusOf } from "@/lib/claude";
import { isUuid } from "@/lib/validate";

// One small request: some seconds.
export const maxDuration = 60;

const failure = (error: string, status: number, more: object = {}) => NextResponse.json({ error, ...more }, { status });

/**
 * A change, in the person's own words, to what the agent made (a letter, parts not yet split, a call's questions):
 * `{ taskId, words, text?, lang? }` → `{ item, tokens, left }`, the earlier result kept for Undo. `text` is the letter as
 * the person edited it, changed as it stands. When it already reads that way: `{ same: true, tokens, left }`; when the
 * change needs the web: `{ web, tokens, left }`, what to ask Claude (nothing is changed). One request about a task at a
 * time: another one on it answers `working`.
 *
 * Errors: `unchangeable` (409: nothing here to change, with the item), `working` (409, with the item as it is),
 * `changed` (409: the result was changed meanwhile, Undo or an edit elsewhere, and stays as that made it; with the
 * item), `not_configured` (503), `limit` (429), `refused` (422), `busy` (503), `failed` (502).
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

  const task = await taskOf(userId, taskId);
  if (!task) return notFound();
  const settings = await settingsOf(userId);
  const person = { today: task.date, name: settings.name, notes: settings.notes };
  const claim = randomUUID();
  let item = await holdItem(userId, taskId, claim);
  if (!item) {
    const now = await itemOf(userId, taskId);
    return now ? failure("working", 409, { item: withNeed(now, task, person) }) : notFound();
  }

  let hold: Hold | null = null;
  const cost: { spend: Spend | null } = { spend: null };
  try {
    // Let go of in the end: as it is, it isn't being worked on.
    item = { ...item, working: false };
    if (!changeable(item.kind, task.inParts)) return failure("unchangeable", 409, { item: withNeed(item, task, person) });
    if (text !== undefined && item.kind === "letter" && text !== item.body.text) {
      const edited = await editItem(userId, taskId, { body: { ...item.body, text } });
      if (edited) item = { ...edited, working: false };
    }
    if (!agentConfigured()) return failure("not_configured", 503);

    const ctx = { ...person, lang: langOf(body.lang) };
    const asked = item.question && item.answer ? { question: item.question, answer: item.answer } : null;
    hold = await reserve(userId, changeEstimate(task, ctx, item, asked, words));
    if (!hold) return failure("limit", 429);
    const changed = await changeMade(task, ctx, item, asked, words, (spend) => (cost.spend = spend));
    const tokens = cost.spend ? cost.spend.input + cost.spend.output : hold.estimate;
    const left = Math.max(0, hold.left - tokens);
    if ("same" in changed) return NextResponse.json({ same: true, tokens, left });
    if ("web" in changed) return NextResponse.json({ web: changed.web, tokens, left });
    // Kept only over the result it changed: one changed meanwhile (Undo, an edit elsewhere) stays as that made it.
    const next = await changeItem(userId, taskId, claim, item.body, changed.made.body);
    if (next) return NextResponse.json({ item: withNeed(next, task, person), tokens, left });
    const now = await itemOf(userId, taskId);
    return now ? failure("changed", 409, { item: withNeed({ ...now, working: false }, task, person) }) : notFound();
  } catch (e) {
    if (!(e instanceof AiError)) throw e;
    return failure(e.kind, statusOf(e.kind));
  } finally {
    if (hold) await settle(hold, cost.spend);
    await letGo(userId, taskId, claim);
  }
}
