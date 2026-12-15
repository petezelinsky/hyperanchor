import { randomUUID } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { langOf, nearToday, oneLine } from "@/lib/agent";
import { dropGiven, letGo, saveGiven, settingsOf, takeGiven, taskOf, type StoredItem } from "@/lib/agentStore";
import { agentConfigured, doTask, LEFT, taskEstimate, withNeed, type AgentTask } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, notFound, TASK_COLUMNS, unauthorized } from "@/lib/api";
import { reserve, settle, type Hold, type Spend } from "@/lib/budget";
import { AiError, statusOf } from "@/lib/claude";
import { sql } from "@/lib/db";
import type { Task } from "@/lib/types";
import { isDate, isUuid, TITLE_MAX } from "@/lib/validate";

// One small request: some seconds.
export const maxDuration = 60;

const failure = (error: string, status: number, more: object = {}) => NextResponse.json({ error, ...more }, { status });

const taskById = async (userId: string, id: string) =>
  (await sql<Task[]>`select ${sql.unsafe(TASK_COLUMNS)} from tasks where id = ${id} and user_id = ${userId}`)[0] ?? null;

/**
 * A task given to the agent: `{ day, title, id?, lang? }` → `{ task, item, tokens, left }`. The task is added to the end
 * of the day (with `id`, the page's own id for it) and the agent goes through it at once. A task the day already has,
 * by the same words, isn't added twice: one the agent made something for comes back as it is (`{ task, item }`, no
 * tokens spent); one it left to the person, or never saw, gets another go. The same words given twice at once, or sent
 * again, get one go: the other answers `working` (409, with `task` and `item`; the result comes).
 *
 * Errors: `done` (409: the day has it, done), `exists` (409: the id is taken), `working` (409), `not_configured` (503),
 * `limit` (429), `refused` (422, with `item`: left to the person), `busy` (503), `failed` (502); after `limit`, `busy` and
 * `failed` the task stays added (`task`), as one the agent hasn't seen.
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const day: unknown = body?.day;
  if (!isDate(day) || !nearToday(day)) return badRequest("Invalid date");
  const title = oneLine(body?.title, TITLE_MAX);
  if (!title) return badRequest("Invalid title");
  const id: unknown = body?.id ?? randomUUID();
  if (!isUuid(id)) return badRequest("Invalid id");
  if (!agentConfigured()) return failure("not_configured", 503);

  const claim = randomUUID();
  const given = await takeGiven(userId, day, title, id, claim);
  if ("done" in given) return failure("done", 409);
  if ("exists" in given) return failure("exists", 409);
  const { taskId } = given;
  const settings = await settingsOf(userId);
  const person = { today: day, name: settings.name, notes: settings.notes };
  const task = await taskById(userId, taskId);
  const reading: AgentTask | null = await taskOf(userId, taskId);
  if (!task || !reading) return notFound();
  const out = (item: StoredItem) => withNeed(item, reading, person);
  if (!given.held) return given.item.working ? failure("working", 409, { task, item: out(given.item) }) : NextResponse.json({ task, item: out(given.item) });

  let hold: Hold | null = null;
  const cost: { spend: Spend | null } = { spend: null };
  let kept = false;
  try {
    const ctx = { ...person, lang: langOf(body.lang) };
    hold = await reserve(userId, taskEstimate(reading, ctx));
    if (!hold) return failure("limit", 429, { task });
    try {
      const made = await doTask(reading, ctx, (spend) => (cost.spend = spend));
      const item = await saveGiven(userId, taskId, claim, made);
      kept = true;
      const tokens = cost.spend ? cost.spend.input + cost.spend.output : hold.estimate;
      return item ? NextResponse.json({ task, item: out(item), tokens, left: Math.max(0, hold.left - tokens) }) : notFound();
    } catch (e) {
      if (!(e instanceof AiError)) throw e;
      // Claude wouldn't help: the task is the person's. Anything else: added, as one the agent hasn't seen.
      if (e.kind !== "refused") return failure(e.kind, statusOf(e.kind), { task });
      const item = await saveGiven(userId, taskId, claim, LEFT);
      kept = true;
      return failure(e.kind, statusOf(e.kind), { task, ...(item ? { item: out(item) } : {}) });
    }
  } finally {
    if (hold) await settle(hold, cost.spend);
    if (!kept && given.fresh) await dropGiven(userId, taskId, claim);
    else await letGo(userId, taskId, claim);
  }
}
