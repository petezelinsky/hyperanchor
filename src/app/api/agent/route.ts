import { after, NextResponse, type NextRequest } from "next/server";
import { NOTES_MAX, nearToday, parseWish, wordsOf, type AgentEvent, type AgentPage } from "@/lib/agent";
import { knownFor } from "@/lib/agentHistory";
import { agentConfigured, plan, PLAN_LEAST, planEstimate, type Op } from "@/lib/agentPlan";
import { aboutOf, historyOf, openTask, saveNotes } from "@/lib/agentStore";
import { badRequest, currentUserId, errorCode, isJson, notFound, unauthorized } from "@/lib/api";
import { agentToday, reserveAgent, settleAgent, type Spend } from "@/lib/budget";
import { AiError, statusOf, type AiFailure } from "@/lib/claude";
import { isDate } from "@/lib/validate";

// A plan takes a few seconds; a month of one, half a minute.
export const maxDuration = 60;
/** The longest a plan is read: what came by then stands. */
const PLAN_MS = 50_000;

/**
 * The Agent page as it opens: `?today=` (the person's own date) → `{ ready, tasks, goals, notes, usual, busy, left, need }`
 * (AgentPage). `ready`: this server can reach Claude; `tasks` and `goals`: how many of the person's it goes by; `notes`:
 * what it was told to remember; `usual` and `busy`: how much a day of theirs holds; `left`: its own tokens today, apart from
 * the allowance; `need`: the least a wish takes.
 */
export async function GET(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const asked = req.nextUrl.searchParams.get("today");
  const today = isDate(asked) && nearToday(asked) ? asked : new Date().toISOString().slice(0, 10);
  const [about, { left }] = await Promise.all([aboutOf(userId, today), agentToday(userId)]);
  const page: AgentPage = { ready: agentConfigured(), ...about, left, need: PLAN_LEAST };
  return NextResponse.json(page, { headers: { "Cache-Control": "no-store" } });
}

/** What the page is told of one thing decided: the task as it is this moment. Null when there is nothing to tell. */
async function eventOf(userId: string, op: Op): Promise<AgentEvent | null> {
  if (op.type === "notes") {
    const notes = await saveNotes(userId, op.notes);
    return notes === null ? null : { type: "notes", notes };
  }
  if (op.type !== "move" && op.type !== "change" && op.type !== "remove") return op;
  // (done or deleted while the plan was being written: it is left as it is)
  const task = await openTask(userId, op.id);
  if (!task) return null;
  if (op.type === "remove") return { type: "remove", task };
  if (op.type === "move") return task.date === op.date ? null : { type: "move", task, date: op.date };
  const { type, title, size } = op;
  return { type, task, ...(title === undefined ? {} : { title }), ...(size === undefined ? {} : { size }) };
}

/**
 * A wish, in the person's own words, planned: `{ words, today, time?, weekStart?, before?, fill? }` (Wish: their own date
 * and "HH:MM", the last few wishes with what came of them, so that "lighter" makes sense, and the day they filled by hand,
 * if they did). Everything they have done here is read, and Claude answers with a stream, a line of JSON each (AgentEvent):
 * `day` as each day is begun, with how many tasks it is to get, `add` and `move` as soon as each of them is decided,
 * `change` and `remove` for what stands already, `say` with its one sentence, `notes` when it was told something to remember
 * (that is kept here), and `done` with the tokens left today, or `error` (as below; what came before it stands). Nothing
 * else is written here: the page adds and changes the tasks, as it does with any other. A page that goes away ends it.
 *
 * Errors before it starts: `not_configured` (503), `limit` (429, with `left`: too few of the agent's tokens left today);
 * in the stream: `refused`, `busy`, `failed`.
 */
export async function POST(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const parsed = parseWish(await req.json().catch(() => null));
  if ("error" in parsed) return badRequest(parsed.error);
  if (!agentConfigured()) return NextResponse.json({ error: "not_configured" }, { status: statusOf("not_configured") });

  const history = await historyOf(userId, parsed.wish);
  const known = knownFor(parsed.wish, history);
  // Set aside before the call, so the day's tokens hold even when wishes arrive side by side.
  const hold = await reserveAgent(userId, planEstimate(known));
  if (!hold) return NextResponse.json({ error: "limit", left: (await agentToday(userId)).left }, { status: statusOf("limit") });

  const encoder = new TextEncoder();
  const stop = new AbortController();
  let out: ReadableStreamDefaultController<Uint8Array> | null = null;
  const send = (event: AgentEvent) => {
    if (stop.signal.aborted) return;
    try {
      out?.enqueue(encoder.encode(`${JSON.stringify(event)}\n`));
    } catch {
      stop.abort();
    }
  };
  const stream = new ReadableStream<Uint8Array>({
    start: (controller) => {
      out = controller;
    },
    // Stopped, or the page went away: nobody would write the rest down.
    cancel: () => stop.abort(),
  });

  const work = async () => {
    const cost: { spend: Spend | null } = { spend: null };
    let error: AiFailure | null = null;
    try {
      for await (const op of plan(known, history.notes, Date.now() + PLAN_MS, stop.signal, (spend) => (cost.spend = spend))) {
        const event = await eventOf(userId, op);
        if (event) send(event);
      }
    } catch (e) {
      if (!(e instanceof AiError)) console.error("The agent failed:", errorCode(e));
      error = e instanceof AiError ? e.kind : "failed";
    }
    await settleAgent(hold, cost.spend);
    const left = Math.max(0, hold.left - (cost.spend ? cost.spend.input + cost.spend.output : 0));
    send(error ? { type: "error", error, left } : { type: "done", left });
    try {
      if (!stop.signal.aborted) out?.close();
    } catch {
      // Already closed: the page went away.
    }
  };
  // (counted to the end, even when the page has gone)
  after(work());

  return new Response(stream, {
    headers: { "Content-Type": "application/x-ndjson; charset=utf-8", "Cache-Control": "no-store, no-transform", "X-Accel-Buffering": "no" },
  });
}

/** What the agent remembers, as the person rewrote it: `{ notes }` → `{ notes }`. 404 when the account is gone (deleted meanwhile). */
export async function PATCH(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const notes = wordsOf((await req.json().catch(() => null))?.notes, NOTES_MAX);
  if (notes === null) return badRequest("Invalid notes");
  const saved = await saveNotes(userId, notes);
  return saved === null ? notFound() : NextResponse.json({ notes: saved });
}
