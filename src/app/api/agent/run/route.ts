import { randomUUID } from "node:crypto";
import { after, NextResponse, type NextRequest } from "next/server";
import { langOf, nearToday, type RunEvent } from "@/lib/agent";
import { claimRun, keepMorning, runOf, saveSettings, settingsOf, stopRun, unseenTasks } from "@/lib/agentStore";
import { agentConfigured, goThrough, LEFT, MORNING_MAX, morningEstimate, morningPrompt, type Made } from "@/lib/agentWork";
import { badRequest, currentUserId, errorCode, isJson, unauthorized } from "@/lib/api";
import { reserve, settle, today, type Spend } from "@/lib/budget";
import { AiError } from "@/lib/claude";
import { isDate } from "@/lib/validate";

// One request for the whole morning: a few seconds, a minute at most.
export const maxDuration = 60;

const failure = (error: string, status: number, more: object = {}) => NextResponse.json({ error, ...more }, { status });

/**
 * The agent goes through the day: `{ day, lang? }` (the person's own date, today; the app's language). From now on it
 * does so every morning by itself (`auto`). It reads the day's open tasks it hasn't seen yet, in the person's order, and
 * answers with a stream, a line of JSON each (RunEvent): `start` with the tasks it goes through, `item` with what it made
 * for each as soon as that is written, then `done` with the morning (`run`) and the tokens left today, or `error`. The
 * work goes on if the page goes away; a morning that stopped half way can be run again and goes on from there.
 *
 * Errors before it starts: `ran` (409, with `run`: the morning is done, or under way elsewhere), `empty` (422: no open
 * task to go through, nothing is kept), `not_configured` (503), `limit` (429: too few tokens left today).
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const body = await req.json().catch(() => null);
  const day: unknown = body?.day;
  if (!isDate(day) || !nearToday(day)) return badRequest("Invalid date");
  if (!agentConfigured()) return failure("not_configured", 503);

  // Asked once, the agent goes through every morning from now on.
  const settings = await settingsOf(userId);
  if (!settings.auto) await saveSettings(userId, { auto: true });
  const was = await runOf(userId, day);
  if (was?.endedAt || was?.working) return failure("ran", 409, { run: was });
  const tasks = await unseenTasks(userId, day, MORNING_MAX);
  if (!tasks.length && !was) return failure("empty", 422);

  const ctx = { today: day, name: settings.name, notes: settings.notes, lang: langOf(body.lang) };
  const hold = tasks.length ? await reserve(userId, morningEstimate(morningPrompt(tasks, ctx), tasks.length)) : null;
  if (tasks.length && !hold) return failure("limit", 429);
  const claim = randomUUID();
  if (!(await claimRun(userId, day, claim))) {
    if (hold) await settle(hold, null);
    return failure("ran", 409, { run: await runOf(userId, day) });
  }

  const encoder = new TextEncoder();
  let out: ReadableStreamDefaultController<Uint8Array> | null = null;
  let listening = true;
  const send = (event: RunEvent) => {
    if (!listening || !out) return;
    try {
      out.enqueue(encoder.encode(`${JSON.stringify(event)}\n`));
    } catch {
      listening = false;
    }
  };
  const stream = new ReadableStream<Uint8Array>({
    start: (controller) => {
      out = controller;
    },
    // The page went away: the morning goes on all the same, and the page finds it when it comes back.
    cancel: () => {
      listening = false;
    },
  });

  const work = async () => {
    const cost: { spend: Spend | null } = { spend: null };
    const handed = new Set<number>();
    let error: string | null = null;
    /**
     * What was made for a task, kept, and the morning goes on: a task deleted meanwhile is passed over, and so is one
     * that can't be kept for any other reason. False when the morning isn't this request's any more.
     */
    const keep = async (i: number, made: Made) => {
      handed.add(i);
      try {
        const item = await keepMorning(userId, day, claim, tasks[i].id, made);
        if (item === "lost") return false;
        if (item) send({ type: "item", item });
      } catch (e) {
        console.error("The agent couldn't keep what it made for a task:", errorCode(e));
      }
      return true;
    };
    try {
      send({ type: "start", tasks: tasks.map((t) => t.id) });
      try {
        if (tasks.length) await goThrough(tasks, ctx, keep, (spend) => (cost.spend = spend));
      } catch (e) {
        if (!(e instanceof AiError)) throw e;
        error = e.kind;
      }
      // What the answer said nothing about is left to the person; so is the whole day when Claude wouldn't read it.
      if (!error || error === "refused") {
        error = null;
        for (let i = 0; i < tasks.length && !error; i++) if (!handed.has(i) && !(await keep(i, LEFT))) error = "failed";
      }
    } catch (e) {
      console.error("The agent's morning failed:", errorCode(e));
      error = "failed";
    }
    if (hold) await settle(hold, cost.spend);
    try {
      const run = await stopRun(userId, day, claim, cost.spend ? cost.spend.input + cost.spend.output : 0, !error);
      if (error || !run) send({ type: "error", error: error ?? "failed" });
      else send({ type: "done", run, left: (await today(userId)).left });
    } catch (e) {
      console.error("Couldn't end the agent's morning:", errorCode(e));
      send({ type: "error", error: "failed" });
    }
    try {
      if (listening) out?.close();
    } catch {
      // Already closed: the page went away.
    }
  };
  after(work());

  return new Response(stream, {
    headers: { "Content-Type": "application/x-ndjson; charset=utf-8", "Cache-Control": "no-store, no-transform", "X-Accel-Buffering": "no" },
  });
}
