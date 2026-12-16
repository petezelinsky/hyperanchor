import { NextResponse, type NextRequest } from "next/server";
import { parseItemChange } from "@/lib/agent";
import { editItem, itemOf, settingsOf, stepItem, taskOf } from "@/lib/agentStore";
import { withNeed } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { isUuid } from "@/lib/validate";

type Ctx = { params: Promise<{ taskId: string }> };

/**
 * What the person did with what the agent made for a task: `{ text? }` (the letter or the prompt for Claude, as they
 * edited it), `{ ticks? }` (the call's questions ticked off, by their words), `{ step: "undo" | "redo" }` (the result
 * before the last change, or that change again), `{ opened: true }` (the prompt went to Claude) → `{ item }`.
 *
 * Errors, each with the item as it is (changed elsewhere meanwhile): `wrong_kind` (409: the change doesn't fit what the
 * agent made, such as text for a list), `no_step` (409: Undo or Redo with nothing to bring back).
 */
export async function PATCH(req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { taskId } = await params;
  if (!isUuid(taskId)) return notFound();
  if (!isJson(req)) return badRequest("JSON only");
  const parsed = parseItemChange(await req.json().catch(() => null));
  if ("error" in parsed) return badRequest(parsed.error);
  const { text, ticks, step, opened } = parsed.change;

  const was = await itemOf(userId, taskId);
  const task = await taskOf(userId, taskId);
  if (!was || !task) return notFound();
  const settings = await settingsOf(userId);
  const person = { today: task.date, name: settings.name, notes: settings.notes };
  const fits =
    (text === undefined || was.kind === "letter" || was.kind === "web") &&
    (ticks === undefined || was.kind === "questions") &&
    (opened === undefined || was.kind === "web");
  if (!fits) return NextResponse.json({ error: "wrong_kind", item: withNeed(was, task, person) }, { status: 409 });

  let item = was;
  if (step) {
    const stepped = await stepItem(userId, taskId, step);
    if (!stepped) return NextResponse.json({ error: "no_step", item: withNeed(was, task, person) }, { status: 409 });
    item = stepped;
  }
  if (text !== undefined || ticks || opened) {
    item = (await editItem(userId, taskId, { ...(text === undefined ? {} : { body: { ...item.body, text } }), ticks, opened })) ?? item;
  }
  return NextResponse.json({ item: withNeed(item, task, person) });
}
