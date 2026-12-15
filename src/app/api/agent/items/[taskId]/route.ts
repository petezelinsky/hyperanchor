import { NextResponse, type NextRequest } from "next/server";
import { parseItemChange } from "@/lib/agent";
import { editItem, itemOf, stepItem } from "@/lib/agentStore";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { isUuid } from "@/lib/validate";

type Ctx = { params: Promise<{ taskId: string }> };

/**
 * What the person did with what the agent made for a task: `{ text? }` (the letter or the prompt for Claude, as they
 * edited it), `{ ticks? }` (the call's questions ticked off, by their words), `{ step: "undo" | "redo" }` (the result
 * before the last change, or that change again), `{ opened: true }` (the prompt went to Claude) → `{ item }`.
 * A change that doesn't fit the item (text for a list, Undo with nothing to bring back) is refused with 409.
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
  if (!was) return notFound();
  const fits =
    (text === undefined || was.kind === "letter" || was.kind === "web") &&
    (ticks === undefined || was.kind === "questions") &&
    (opened === undefined || was.kind === "web");
  if (!fits) return NextResponse.json({ error: "Doesn't fit", item: was }, { status: 409 });

  let item = was;
  if (step) {
    const stepped = await stepItem(userId, taskId, step);
    if (!stepped) return NextResponse.json({ error: "Nothing to bring back", item: was }, { status: 409 });
    item = stepped;
  }
  if (text !== undefined || ticks || opened) {
    item = (await editItem(userId, taskId, { ...(text === undefined ? {} : { body: { ...item.body, text } }), ticks, opened })) ?? item;
  }
  return NextResponse.json({ item });
}
