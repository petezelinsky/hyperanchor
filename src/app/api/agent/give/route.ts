import { randomUUID } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { langOf, nearToday, oneLine } from "@/lib/agent";
import { itemOf, saveItem, settingsOf, tasksOn } from "@/lib/agentStore";
import { agentConfigured, doTask, taskEstimate, withNeed } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, TASK_COLUMNS, unauthorized } from "@/lib/api";
import { reserve, settle, type Spend } from "@/lib/budget";
import { AiError, statusOf } from "@/lib/claude";
import { sql } from "@/lib/db";
import { sameTitle } from "@/lib/sizes";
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
 * tokens spent); one it left to the person, or never saw, gets another go.
 *
 * Errors: `done` (409: the day has it, done), `exists` (409: the id is taken), `not_configured` (503), `limit` (429:
 * nothing is added), `refused` (422), `busy` (503), `failed` (502); after these three the task stays added (`task`),
 * left to the person.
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

  const settings = await settingsOf(userId);
  const person = { today: day, name: settings.name, notes: settings.notes };
  const same = (await tasksOn(userId, day)).find((t) => sameTitle(t.title) === sameTitle(title));
  if (same?.done) return failure("done", 409);
  if (same) {
    const had = await itemOf(userId, same.id);
    const task = await taskById(userId, same.id);
    if (had && had.kind !== "none" && task) return NextResponse.json({ task, item: withNeed(had, same, person) });
  }

  const ctx = { ...person, lang: langOf(body.lang) };
  const reading = same ?? { title, description: "", inParts: false };
  const hold = await reserve(userId, taskEstimate(reading, ctx));
  if (!hold) return failure("limit", 429);
  const cost: { spend: Spend | null } = { spend: null };
  let task: Task | null = null;
  try {
    task = same
      ? await taskById(userId, same.id)
      : ((
          await sql<Task[]>`
            insert into tasks (id, user_id, date, title) values (${id}, ${userId}, ${day}, ${title})
            on conflict (id) do nothing
            returning ${sql.unsafe(TASK_COLUMNS)}`
        )[0] ?? null);
    if (!task) return failure("exists", 409);
    const made = await doTask(reading, ctx, (spend) => (cost.spend = spend));
    const item = withNeed(await saveItem(userId, task.id, made, true), reading, person);
    const tokens = cost.spend ? cost.spend.input + cost.spend.output : hold.estimate;
    return NextResponse.json({ task, item, tokens, left: Math.max(0, hold.left - tokens) });
  } catch (e) {
    if (!(e instanceof AiError)) throw e;
    return failure(e.kind, statusOf(e.kind), { task });
  } finally {
    await settle(hold, cost.spend);
  }
}
