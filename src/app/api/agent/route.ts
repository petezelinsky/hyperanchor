import { NextResponse, type NextRequest } from "next/server";
import { parseSettings } from "@/lib/agent";
import { itemsOn, runOf, saveSettings, settingsOf, tasksOn, unseenTasks, waitingAnswers } from "@/lib/agentStore";
import { agentConfigured, dayNeeds, withNeed } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { today } from "@/lib/budget";
import type { AgentDay } from "@/lib/types";
import { isDate } from "@/lib/validate";

/** Answers waiting for tokens that come with the page: the oldest few (the page sends them one by one, as tokens allow). */
const WAITING_MAX = 5;

/**
 * The Agent page for a day (`?day=YYYY-MM-DD`, the person's own date): `{ ready, auto, notes, run, items, left, limit,
 * need, waiting }` (see AgentDay). `ready`: this server can reach Claude; `run`: the day's morning, or null; `items`:
 * what the agent made for the day's tasks, each with the tokens one more request about it needs; `left` and `limit`:
 * today's AI tokens; `need`: the tokens a morning and a task given to the agent need right now; `waiting`: the person's
 * answers kept for when there are tokens, on any day's task, each with what it needs.
 */
export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const day = req.nextUrl.searchParams.get("day");
  if (!isDate(day)) return badRequest("Invalid date");
  const settings = await settingsOf(userId);
  const person = { today: day, name: settings.name, notes: settings.notes };
  const run = await runOf(userId, day);
  const tasks = new Map((await tasksOn(userId, day)).map((t) => [t.id, t]));
  const items = (await itemsOn(userId, day)).flatMap((i) => {
    const task = tasks.get(i.taskId);
    return task ? [withNeed(i, task, person)] : [];
  });
  const [next] = await unseenTasks(userId, day, 1);
  const waiting = (await waitingAnswers(userId, WAITING_MAX)).map(({ item, task }) => ({
    taskId: item.taskId,
    answer: item.answer ?? "",
    need: withNeed(item, task, person).need,
  }));
  const { left, limit } = await today(userId);
  const page: AgentDay = {
    ready: agentConfigured(),
    auto: settings.auto,
    notes: settings.notes,
    run,
    items,
    left,
    limit,
    need: dayNeeds(next ?? null, person),
    waiting,
  };
  return NextResponse.json(page, { headers: { "Cache-Control": "no-store" } });
}

/**
 * The agent's settings: `{ auto?, notes? }` → `{ auto, notes }`. `auto`: it goes through the day every morning, when the
 * person first opens the app; `notes`: what it should know about them (up to 300 characters). 404 when the account is
 * gone (deleted meanwhile).
 */
export async function PATCH(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const parsed = parseSettings(await req.json().catch(() => null));
  if ("error" in parsed) return badRequest(parsed.error);
  const saved = await saveSettings(userId, parsed.change);
  return saved ? NextResponse.json(saved) : notFound();
}
