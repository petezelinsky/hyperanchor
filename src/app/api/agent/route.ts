import { NextResponse, type NextRequest } from "next/server";
import { parseSettings } from "@/lib/agent";
import { itemsOn, runOf, saveSettings, settingsOf } from "@/lib/agentStore";
import { agentConfigured } from "@/lib/agentWork";
import { badRequest, currentUserId, isJson, unauthorized } from "@/lib/api";
import { today } from "@/lib/budget";
import type { AgentDay } from "@/lib/types";
import { isDate } from "@/lib/validate";

/**
 * The Agent page for a day (`?day=YYYY-MM-DD`, the person's own date): `{ ready, auto, notes, run, items, left, limit }`
 * (see AgentDay). `ready`: this server can reach Claude; `run`: the day's morning, or null; `items`: what the agent made
 * for the day's tasks; `left` and `limit`: today's AI tokens.
 */
export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const day = req.nextUrl.searchParams.get("day");
  if (!isDate(day)) return badRequest("Invalid date");
  const settings = await settingsOf(userId);
  const run = await runOf(userId, day);
  const items = await itemsOn(userId, day);
  const { left, limit } = await today(userId);
  const page: AgentDay = { ready: agentConfigured(), auto: settings.auto, notes: settings.notes, run, items, left, limit };
  return NextResponse.json(page, { headers: { "Cache-Control": "no-store" } });
}

/**
 * The agent's settings: `{ auto?, notes? }` → `{ auto, notes }`. `auto`: it goes through the day every morning, when the
 * person first opens the app; `notes`: what it should know about them (up to 300 characters).
 */
export async function PATCH(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const parsed = parseSettings(await req.json().catch(() => null));
  if ("error" in parsed) return badRequest(parsed.error);
  return NextResponse.json(await saveSettings(userId, parsed.change));
}
