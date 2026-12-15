import { randomUUID } from "node:crypto";
import { after, NextResponse, type NextRequest } from "next/server";
import { langOf, nearToday, type RunEvent } from "@/lib/agent";
import { claimRun, keepMorning, runOf, saveSettings, settingsOf, stopRun, unseenTasks } from "@/lib/agentStore";
import { agentConfigured, goThrough, LEFT, MORNING_MAX, morningEstimate, withNeed, type AgentTask, type Context, type Made } from "@/lib/agentWork";
import { badRequest, currentUserId, errorCode, isJson, notFound, unauthorized } from "@/lib/api";
import { reserve, settle, today, type Spend } from "@/lib/budget";
import { AiError } from "@/lib/claude";
import { isDate } from "@/lib/validate";

// One request for the whole morning: a few seconds, a minute at most.
export const maxDuration = 60;

/** The longest the morning reads Claude's answers: what was made by then is kept, and Go on does the rest. */
const MORNING_MS = 50_000;
/** Less time left than this, no more of the day's tasks are started in this request. */
const ANOTHER_MS = 15_000;

const failure = (error: string, status: number, more: object = {}) => NextResponse.json({ error, ...more }, { status });

/**
 * As many of `tasks` as today's tokens cover, in the person's order, with what they may cost set aside: the first few
 * (one at the least), or null when not even one is covered.
 */
async function reserveTasks(userId: string, tasks: AgentTask[], ctx: Context) {
  const { left } = await today(userId);
  let n = tasks.length;
  while (n > 0 && morningEstimate(tasks.slice(0, n), ctx) > left) n--;
  const hold = n ? await reserve(userId, morningEstimate(tasks.slice(0, n), ctx)) : null;
  return hold && { hold, count: n };
}

/**
 * The agent goes through the day: `{ day, lang? }` (the person's own date, today; the app's language). From now on it
 * does so every morning by itself (`auto`). It reads the day's open tasks it hasn't seen yet, in the person's order, as
 * many as today's tokens cover, and answers with a stream, a line of JSON each (RunEvent): `start` with the tasks it
 * goes through, `item` with what it made for each as soon as that is written, then `done` with the morning (`run`) and
 * the tokens left today, or `error` (`limit`: the tokens ran out before the last task). The work goes on if the page
 * goes away; a morning that stopped half way can be run again and goes on from there.
 *
 * Errors before it starts: `ran` (409, with `run`: the morning is done, or under way elsewhere), `empty` (422: no open
 * task to go through, nothing is kept), `not_configured` (503), `limit` (429: too few tokens left today for one task).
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
  if (!settings.auto && !(await saveSettings(userId, { auto: true }))) return notFound();
  const was = await runOf(userId, day);
  if (was?.endedAt || was?.working) return failure("ran", 409, { run: was });
  const tasks = await unseenTasks(userId, day, MORNING_MAX);
  if (!tasks.length && !was) return failure("empty", 422);

  const person = { today: day, name: settings.name, notes: settings.notes };
  const ctx = { ...person, lang: langOf(body.lang) };
  const first = tasks.length ? await reserveTasks(userId, tasks, ctx) : null;
  if (tasks.length && !first) return failure("limit", 429);
  const claim = randomUUID();
  if (!(await claimRun(userId, day, claim))) {
    if (first) await settle(first.hold, null);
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
    const until = Date.now() + MORNING_MS;
    const handed = new Set<number>();
    let tokens = 0;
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
        if (item) send({ type: "item", item: withNeed(item, tasks[i], person) });
      } catch (e) {
        console.error("The agent couldn't keep what it made for a task:", errorCode(e));
      }
      return true;
    };
    try {
      send({ type: "start", tasks: tasks.map((t) => t.id) });
      // The tasks the tokens cover go to Claude together; when what they really cost leaves room for more, the next few
      // go too, until the day's tasks are through, the tokens are, or the time is.
      let from = 0;
      for (let next = first; next; ) {
        const at = from;
        const batch = tasks.slice(at, at + next.count);
        const cost: { spend: Spend | null } = { spend: null };
        try {
          await goThrough(batch, ctx, until, (i, made) => keep(at + i, made), (spend) => (cost.spend = spend));
        } catch (e) {
          if (!(e instanceof AiError)) throw e;
          error = e.kind;
        } finally {
          await settle(next.hold, cost.spend);
          tokens += cost.spend ? cost.spend.input + cost.spend.output : 0;
        }
        // What the answer said nothing about is left to the person; so is the whole list when Claude wouldn't read it.
        if (!error || error === "refused") {
          error = null;
          for (let i = at; i < at + batch.length && !error; i++) if (!handed.has(i) && !(await keep(i, LEFT))) error = "failed";
        }
        from = at + batch.length;
        if (error || from >= tasks.length) break;
        if (until - Date.now() < ANOTHER_MS) {
          error = "busy";
          break;
        }
        next = await reserveTasks(userId, tasks.slice(from), ctx);
        if (!next) error = "limit";
      }
    } catch (e) {
      console.error("The agent's morning failed:", errorCode(e));
      error = "failed";
    }
    try {
      const run = await stopRun(userId, day, claim, tokens, !error);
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
