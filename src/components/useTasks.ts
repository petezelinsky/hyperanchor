"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { Part, SplitPart, Task } from "@/lib/types";
import { tr } from "@/lib/i18n";
import { mergeParts, sameParts, settleParts } from "@/lib/parts";
import { placeOf } from "@/lib/tasks";
import { outbox } from "./outbox";
import { quoted, type Notify } from "./Toast";

type Fields = Pick<Task, "title" | "description" | "date" | "done" | "position" | "goalId" | "size" | "sizeBy" | "parts" | "split">;
/** A change to a task. New parts go with the list they were made from (`partsBase`), so only what changed goes in. */
type Patch = Partial<Fields> & { partsBase?: Part[] | null };

/** A change the server hasn't confirmed yet (it waits in the outbox). `title` names the task in messages. */
type Change = { id: string; title: string } & (
  | { kind: "create"; body: Task; /** The step the AI suggested for a goal that this task takes up. */ stepId?: string }
  | { kind: "patch"; body: Patch & { restore?: true }; /** When it was handed to the browser as the page closed (see `leave`). */ handed?: number }
  | { kind: "delete"; /** Taking back a task that came from a suggested step: the step goes back on offer. */ stepBack?: boolean }
);

type Tasks = Record<string, Task>;
/** What the server answers a read with. `more`: there were too many for one answer; `first`: the person's first day with a task. */
type Answer = { tasks: Task[]; more?: boolean; first?: string | null };
/** Something the page reads, and reads again now and then: a range of days, or what's left open before today. */
type Reading = {
  name: string;
  url: string;
  /** The tasks its answer would have: one of them that isn't in it has left. */
  covers: (answer: Answer) => (task: Task) => boolean;
  /** When what is here was asked for (0: it is to be asked for again). */
  at: number;
  /** On its way: it is asked for once at a time. */
  busy: boolean;
};

/**
 * A change made to a task here as the server makes it there (taskUpdate.ts): new parts are merged into the ones the
 * task has (another tab or device may have changed them), and whether it is done follows its parts (parts.ts). What
 * only the server reads stays out of the task.
 */
function applied(task: Task, { partsBase, restore: _, ...change }: Patch & { restore?: true }): Task {
  const parts = change.parts === undefined || partsBase === undefined ? change.parts : mergeParts(task.parts ?? null, partsBase, change.parts);
  return { ...task, ...change, ...settleParts(task, { done: change.done, parts }) };
}

const sameTask = (a: Task, b: Task) =>
  (Object.keys({ ...a, ...b }) as (keyof Task)[]).every((k) => a[k] === b[k] || JSON.stringify(a[k] ?? null) === JSON.stringify(b[k] ?? null));

/** Why saving (or reading) stopped: no network, or the server refused for now. */
export type Trouble = "offline" | "error" | null;

export class HttpError extends Error {
  constructor(readonly status: number) {
    super(`HTTP ${status}`);
  }
}

/** Whose page this is. Every request says so: a page left open while somebody else signed in is turned away, and reloads. */
let whose = "";

/**
 * Asks the server. With `patience`, an answer that doesn't come in that time (a train in a tunnel) is given up on, so it
 * doesn't hold the others up; one that has begun may take longer: on a slow network a year of tasks does.
 */
export async function request(url: string, init?: RequestInit, patience?: number) {
  const late = patience ? new AbortController() : null;
  let timer = late ? setTimeout(() => late.abort(), patience) : undefined;
  try {
    const res = await fetch(url, {
      ...init,
      ...(late ? { signal: late.signal } : {}),
      headers: { "Content-Type": "application/json", "X-Account": whose, ...init?.headers },
    });
    if (late) {
      clearTimeout(timer);
      timer = setTimeout(() => late.abort(), 4 * patience!);
    }
    if (res.status === 401) {
      // The session has expired, or is somebody else's by now: back to the sign-in screen, or to their page. Waiting
      // changes stay in this browser for this person's next visit.
      window.location.reload();
      throw new HttpError(401);
    }
    if (!res.ok) {
      // Nobody reads what an error says: let go of it, so the connection isn't kept waiting for a reader.
      void res.body?.cancel().catch(() => {});
      throw new HttpError(res.status);
    }
    return res.status === 204 ? null : await res.json();
  } finally {
    clearTimeout(timer);
  }
}

/** How long an answer is waited for (ms). */
const PATIENCE = 20_000;
/** The waits between tries: this long at first, twice as long each time, up to half a minute (ms). */
const RETRY = 2000;
const RETRY_MAX = 30_000;
/** What was read longer ago than this is read again when it is looked at: it may have changed on the phone (ms). */
const FRESH = 60_000;
/** How long no change has been made, before what is on the page is read once more after a row of them (ms). */
const PAUSE = 600;
/** A network that comes and goes is spoken of no more often than this (ms). */
const QUIET = 10 * 60_000;
/** How many of the ranges looked at last are kept up to date. */
const RANGES = 4;
/** What is read, by its name: a range of days, or what's left open before today. */
const nameOf = (from: string, to: string) => `${from}|${to}`;
const OPEN = "open";
/** Whether the range of that name has every day from `from` to `to`. */
const holds = (name: string, from: string, to: string) => {
  const [a, b] = name.split("|");
  return a <= from && b >= to;
};

/**
 * The tasks, as the page has them. A change shows at once and joins the line of changes waiting for the server (the
 * outbox). They go out oldest first, a task's own one after another, different tasks side by side; without a network
 * they wait until it is back. Whatever the server sends is shown with the waiting ones on top, so a read never undoes
 * them. Reads that fail are tried again by themselves. `holding`: run as the page goes out of sight (`closed`: for good),
 * it puts in what the page still holds back, before what waits is sent.
 */
export function useTasks(account: string, notify: Notify, holding: React.RefObject<(closed: boolean) => void>) {
  const [tasks, setTasks] = useState<Tasks>({});
  // What has come from the server at least once, by its name, so a page can tell "nothing there" from "not yet".
  const [covered, setCovered] = useState<ReadonlySet<string>>(() => new Set());
  // The person's first day with a task, as the server last said (undefined: not heard yet).
  const [first, setFirst] = useState<string | null>();
  // What couldn't be read, and why, until it is.
  const [failed, setFailed] = useState<ReadonlyMap<string, Exclude<Trouble, null>>>(() => new Map());
  // Requests on the wire (for the "Saving…" hint), and changes still waiting.
  const [inFlight, setInFlight] = useState(0);
  const [waiting, setWaiting] = useState(0);
  const [trouble, setTrouble] = useState<Trouble>(null);
  const notifyRef = useRef(notify);
  notifyRef.current = notify;

  const engine = useMemo(() => {
    whose = account;
    const box = outbox<Change>(`hyperanchor:outbox:${account}`);
    // The tasks as they are here, in one place that every answer and every change goes through in turn.
    let all: Tasks = {};
    const show = (next: Tasks) => {
      if (next !== all) setTasks((all = next));
    };
    const change = (id: string, to: (t: Task) => Task) => all[id] && show({ ...all, [id]: to(all[id]) });
    const without = (id: string) => {
      const { [id]: _, ...rest } = all;
      show(rest);
    };

    // The titles being typed: each is saved once the typing pauses. The one whose field is open keeps its words.
    const typing = new Map<string, { title: string; timer: ReturnType<typeof setTimeout> }>();
    let writing: string | null = null;

    let paused = false;
    let problem: Trouble = null;
    // Whether this stretch without a network has been spoken of, and when one last was.
    let told = false;
    let toldAt = 0;
    let draining = false;
    let again = false;
    let retryTimer: ReturnType<typeof setTimeout> | undefined;
    let retryDelay = RETRY;
    // How many changes the server has confirmed, and the count at each task's last one. An answer that was on its way
    // meanwhile may show those tasks as they were before (and the change no longer waits, to be put on top).
    let confirmed = 0;
    const saved = new Map<string, { at: number; gone: boolean }>();

    const counted = () => setWaiting(box.read().length);

    /** What the server sent, with what it may not have yet on top: the changes still waiting, and a title being typed. */
    const settle = (next: Tasks): Tasks => {
      for (const op of box.read()) {
        if (op.kind === "delete") delete next[op.id];
        else if (op.kind === "create") next[op.id] = { ...next[op.id], ...op.body };
        else if (next[op.id]) next[op.id] = { ...applied(next[op.id], op.body), updatedAt: all[op.id]?.updatedAt ?? next[op.id].updatedAt };
        // Moved into the days that were read by a change they don't know of: as it is here.
        else if (all[op.id]) next[op.id] = all[op.id];
      }
      if (writing && all[writing]) next[writing] = { ...(next[writing] ?? all[writing]), title: all[writing].title };
      // What came back the same stays the same object, so nothing is drawn again for it.
      let same = Object.keys(next).length === Object.keys(all).length;
      for (const id of Object.keys(next)) {
        if (all[id] && sameTask(all[id], next[id])) next[id] = all[id];
        else same = false;
      }
      return same ? all : next;
    };

    // ── Saving ────────────────────────────────────────────────────────────────
    const tell = () => {
      if (told || problem !== "offline" || !box.read().length || Date.now() - toldAt < QUIET) return;
      told = true;
      toldAt = Date.now();
      notifyRef.current(tr("You’re offline. Your changes will save when you’re back."));
    };
    /**
     * Saving stops and is tried again by itself, a little later each time, and at once when the network comes back. One
     * message per stretch of trouble.
     */
    const fail = (kind: Exclude<Trouble, null>) => {
      paused = true;
      problem = kind;
      setTrouble(kind);
      tell();
      retryTimer ??= setTimeout(() => {
        retryDelay = Math.min(retryDelay * 2, RETRY_MAX);
        resume();
      }, retryDelay);
    };
    const well = () => {
      problem = null;
      told = false;
      retryDelay = RETRY;
      setTrouble(null);
    };
    function resume() {
      clearTimeout(retryTimer);
      retryTimer = undefined;
      paused = false;
      void drain();
    }
    /** The network may be back, or the person is back on the page: what waits goes out, what was changed elsewhere comes in. */
    const wake = () => {
      resume();
      catchUp();
    };
    /** A request got through, so the network is there. */
    const reached = () => {
      if (problem !== "offline") return;
      well();
      wake();
    };

    const send = (op: Change, init?: RequestInit, patience?: number) =>
      op.kind === "create"
        ? request("/api/tasks", { ...init, method: "POST", body: JSON.stringify(op.stepId ? { ...op.body, stepId: op.stepId } : op.body) }, patience)
        : op.kind === "patch"
          ? request(`/api/tasks/${op.id}`, { ...init, method: "PATCH", body: JSON.stringify(op.handed ? { ...op.body, age: Date.now() - op.handed } : op.body) }, patience)
          : request(`/api/tasks/${op.id}${op.stepBack ? "?step=back" : ""}`, { ...init, method: "DELETE" }, patience);

    /** After a send that failed: true when the change is done with all the same. */
    const over = (op: Change, e: unknown) => {
      if (!(e instanceof HttpError)) {
        fail("offline");
        return false;
      }
      if (e.status === 401) {
        paused = true; // the page is reloading
        return false;
      }
      // Already so: the create got through before (and may have been changed since: it is shown as the server has it), or
      // the task is gone (deleted elsewhere).
      if (e.status === 409 && op.kind === "create") {
        refresh();
        return true;
      }
      if (e.status === 404 && op.kind !== "create") {
        if (op.kind === "patch") without(op.id);
        return true;
      }
      const message = tr("Couldn’t save “{title}”.", { title: quoted(op.title) });
      if (e.status !== 400) {
        // The server can't just now: said once, until everything has gone out or the person tries again.
        const news = problem !== "error";
        fail("error");
        if (news)
          notifyRef.current(message, {
            label: tr("Try again"),
            run: () => {
              problem = null;
              resume();
            },
          });
        return false;
      }
      // The server won't take this change: let it go and show what the server has.
      notifyRef.current(message);
      refresh();
      return true;
    };

    /** Sends what's waiting, oldest first: a task's own changes one after another, up to six tasks at once. */
    async function drain() {
      if (draining) {
        again = true;
        return;
      }
      draining = true;
      const run = async () => {
        do {
          again = false;
          while (!paused) {
            const seen = new Set<string>();
            const batch = box
              .read()
              .filter((op) => !seen.has(op.id) && !!seen.add(op.id))
              .slice(0, 6);
            if (!batch.length) break;
            const worked: Task[] = [];
            await Promise.all(
              batch.map(async (op) => {
                setInFlight((k) => k + 1);
                try {
                  const answer = (await send(op, undefined, PATIENCE)) as { task?: Task } | null;
                  saved.set(op.id, { at: ++confirmed, gone: op.kind === "delete" });
                  box.drop(op.n);
                  reached();
                  if (op.kind !== "patch" || !answer?.task) return;
                  if (op.handed) show(settle({ ...all, [op.id]: answer.task }));
                  else if (op.body.parts !== undefined || op.body.done !== undefined) worked.push(answer.task);
                } catch (e) {
                  if (over(op, e)) box.drop(op.n);
                } finally {
                  setInFlight((k) => k - 1);
                }
              }),
            );
            counted();
            if (worked.length) adopt(worked);
          }
        } while (again && !paused);
        // Everything went out: whatever the trouble was, it's over.
        if (!paused && !box.read().length && problem === "error") well();
      };
      try {
        // One tab sends at a time, so two open tabs never send the same change twice.
        if (navigator.locks) await navigator.locks.request(box.key, run);
        else await run();
      } catch {
        // Nothing to do: whatever didn't go out is still waiting.
      } finally {
        draining = false;
      }
    }

    /**
     * The parts and done the server worked out for changes that went through (merged with what other tabs and devices
     * did to the parts): shown here, unless a newer change to the task is waiting.
     */
    const adopt = (worked: Task[]) => {
      const waiting = new Set(box.read().map((op) => op.id));
      for (const t of worked)
        if (!waiting.has(t.id)) change(t.id, (mine) => (mine.done === t.done && sameParts(mine.parts, t.parts) ? mine : { ...mine, done: t.done, parts: t.parts ?? null }));
    };

    const push = (op: Change) => {
      box.add(op);
      counted();
      tell();
      if (due.size) whenQuiet();
      void drain();
    };

    /** Sends a change to a task, with the title typed into it a moment ago, if there is one. */
    const save = (id: string, patch: Patch = {}) => {
      const typed = typing.get(id);
      if (typed) clearTimeout(typed.timer);
      typing.delete(id);
      const body: Patch = { ...(typed ? { title: typed.title } : {}), ...patch };
      if (!Object.keys(body).length) return;
      // This page only ever sends Claude's guess back to put it in place again (Undo): the server takes it even over
      // the person's pick, which the Undo is taking back.
      push({ kind: "patch", id, title: body.title ?? all[id]?.title ?? "", body: body.sizeBy === "ai" ? { ...body, restore: true } : body });
    };

    const drop = (id: string, stepBack: boolean) => {
      clearTimeout(typing.get(id)?.timer);
      typing.delete(id);
      const title = all[id]?.title ?? "";
      without(id);
      push({ kind: "delete", id, title, ...(stepBack ? { stepBack } : {}) });
    };

    // ── Reading ───────────────────────────────────────────────────────────────
    // What is on screen or was a moment ago: the ranges by name, the one looked at last at the end; and, on Today, what's
    // left open before it. These are read again on coming back to the page.
    const ranges = new Map<string, Reading>();
    let open: Reading | undefined;
    const onPage = () => (open ? [...ranges.values(), open] : [...ranges.values()]);
    let readTimer: ReturnType<typeof setTimeout> | undefined;
    let readDelay = RETRY;
    let beside: ReturnType<typeof setTimeout> | undefined;
    // What a change came in between is read once more, but not until no other has been made for a moment: many in a row (a
    // plan being written) are followed by one read, and not by one each.
    const due = new Set<Reading>();
    let quiet: ReturnType<typeof setTimeout> | undefined;
    const whenQuiet = () => {
      clearTimeout(quiet);
      quiet = setTimeout(() => {
        const reads = [...due];
        due.clear();
        for (const r of reads) void read(r);
      }, PAUSE);
    };

    /**
     * Reads tasks and puts them in place. A task changed here since they were asked for stays as it is (it may have come
     * to these days, or left them, after the answer was made), and they are asked for once more. What doesn't come is
     * asked for again a little later.
     */
    async function read(r: Reading): Promise<void> {
      if (r.busy) return;
      r.busy = true;
      due.delete(r);
      const mark = confirmed;
      const asked = Date.now();
      let why: Trouble = null;
      try {
        const answer = (await request(r.url, undefined, PATIENCE)) as Answer;
        const newer = (id: string) => (saved.get(id)?.at ?? 0) > mark;
        const has = r.covers(answer);
        const next: Tasks = {};
        for (const t of Object.values(all)) if (!has(t) || newer(t.id)) next[t.id] = t;
        for (const t of answer.tasks) if (!newer(t.id) || (!all[t.id] && !saved.get(t.id)?.gone)) next[t.id] = t;
        show(settle(next));
        if (answer.first !== undefined) setFirst(answer.first);
        r.at = asked;
        setCovered((was) => (was.has(r.name) ? was : new Set(was).add(r.name)));
      } catch (e) {
        if (e instanceof HttpError && e.status === 401) return; // the page is reloading
        why = e instanceof HttpError ? "error" : "offline";
        r.at = 0;
      } finally {
        r.busy = false;
      }
      setFailed((was) => {
        if ((was.get(r.name) ?? null) === why) return was;
        const next = new Map(was);
        if (why) next.set(r.name, why);
        else next.delete(r.name);
        return next;
      });
      if (why) {
        if (why === "offline") fail("offline");
        readTimer ??= setTimeout(() => {
          readDelay = Math.min(readDelay * 2, RETRY_MAX);
          catchUp();
        }, readDelay);
        return;
      }
      if (onPage().every((x) => x.at)) readDelay = RETRY;
      reached();
      if (confirmed !== mark) {
        due.add(r);
        whenQuiet();
      }
    }
    const stale = (r: Reading) => Date.now() - r.at > FRESH;
    /** Reads what couldn't be read, and what was read a while ago. */
    const catchUp = () => {
      clearTimeout(readTimer);
      readTimer = undefined;
      for (const r of onPage()) if (stale(r)) void read(r);
    };
    /** Reads everything on the page again. */
    const refresh = () => onPage().forEach((r) => void read(r));

    /**
     * The days from `from` to `to` are looked at: they are read, unless they were a moment ago (or are on their way), by
     * themselves or with a longer range.
     */
    const load = (from: string, to: string) => {
      const name = nameOf(from, to);
      const known = ranges.get(name) ?? [...ranges.values()].reverse().find((r) => holds(r.name, from, to) && (r.busy || !stale(r)));
      const r = known ?? {
        name,
        url: `/api/tasks?from=${from}&to=${to}`,
        covers: () => (t) => t.date >= from && t.date <= to,
        at: 0,
        busy: false,
      };
      ranges.delete(r.name);
      ranges.set(r.name, r);
      while (ranges.size > RANGES) ranges.delete(ranges.keys().next().value!);
      if (stale(r)) void read(r);
    };
    /**
     * Every task still open before `before` (today), whatever its date: Today offers to bring them along. Open tasks
     * from earlier days that the server no longer lists were finished or deleted elsewhere, so they leave the page.
     */
    const loadOpen = (before: string) => {
      const url = `/api/tasks/open?before=${before}`;
      if (open?.url !== url)
        open = {
          name: OPEN,
          url,
          covers: ({ tasks: list, more }) => {
            // (`more`: too many for one answer, which says nothing of the days before its last one)
            const reach = more ? (list.at(-1)?.date ?? "") : "";
            return (t) => !t.done && t.date < before && t.date > reach;
          },
          at: 0,
          busy: false,
        };
      if (stale(open)) void read(open);
    };

    const flushAll = () => [...typing.keys()].forEach((id) => save(id));

    return {
      box,
      load,
      loadOpen,
      /** What the page couldn't read, now. */
      reload: () => {
        readDelay = RETRY;
        catchUp();
      },
      /** The first moment: what an earlier visit left waiting shows at once and goes out before anything else. */
      begin: () => {
        show(settle({ ...all }));
        counted();
        void drain();
      },
      /**
       * Another tab changed something: what it couldn't send goes out, and the page is read again: once the person is back
       * on it, or, in a window in sight beside the other one, a moment after its last change.
       */
      others: () => {
        counted();
        for (const r of onPage()) r.at = 0;
        void drain();
        clearTimeout(beside);
        if (document.visibilityState === "visible") beside = setTimeout(catchUp, 400);
      },
      wake,
      flushAll,
      /**
       * The page is being closed: what waits is handed to the browser to deliver without it (what is on its way as well:
       * the browser drops that with the page). As nobody will hear the answers it goes on waiting here too, and the next
       * visit sends it again, marked: by then it must not undo what was done to the task since, on the phone say.
       */
      leave: () => {
        flushAll();
        const there = problem !== "offline" && navigator.onLine;
        let room = 60_000; // bytes: what browsers take from a page on its way out
        const seen = new Set<string>();
        for (const op of box.read()) {
          if (seen.has(op.id)) continue;
          seen.add(op.id);
          room -= JSON.stringify(op).length * 3;
          if (room < 0) continue;
          void send(op, { keepalive: true }).catch(() => {});
          if (op.kind === "patch" && there) box.keep(op.n, { ...op, handed: op.handed ?? Date.now() });
        }
      },

      /** A new task. `stepId`: the step the AI suggested for a goal that it takes up (the server marks it as added). */
      create: (input: Omit<Fields, "position" | "goalId"> & { position?: number | null; goalId?: string | null }, stepId?: string) => {
        const now = new Date().toISOString();
        const task: Task = { position: null, ...input, id: crypto.randomUUID(), createdAt: now, updatedAt: now };
        show({ ...all, [task.id]: task });
        push({ kind: "create", id: task.id, body: task, title: task.title, ...(stepId ? { stepId } : {}) });
        return task.id;
      },

      /** Changes a task, here and on the server. */
      edit: (id: string, patch: Patch) => {
        // (changed now: what was done last is known before the server says so)
        if (Object.keys(patch).length) change(id, (t) => ({ ...applied(t, patch), updatedAt: new Date().toISOString() }));
        save(id, patch);
      },
      /** A title as it is typed: shown at once, saved after a pause. Left empty it is only shown: a task has its words. */
      typed: (id: string, title: string, pause: number) => {
        change(id, (t) => ({ ...t, title }));
        clearTimeout(typing.get(id)?.timer);
        typing.delete(id);
        if (title.trim()) typing.set(id, { title, timer: setTimeout(() => save(id), pause) });
      },
      /** The task whose title is being written (null: none): what the server sends leaves its words alone. */
      keepWords: (id: string | null) => {
        writing = id;
      },

      remove: (id: string) => drop(id, false),
      /** Takes back a task made from a step the AI suggested (Undo): the task goes, the step is on offer again. */
      takeBack: (id: string) => drop(id, true),

      /** Puts a deleted task back (undo), keeping its id and its place (which the server may only know by its age). */
      restore: (task: Task) => {
        const body = { ...task, position: placeOf(task) };
        show({ ...all, [task.id]: body });
        push({ kind: "create", id: task.id, body, title: task.title });
      },

      /** Adds tasks fetched elsewhere (search results), with the waiting changes on top. */
      merge: (list: Task[]) => show(settle({ ...all, ...Object.fromEntries(list.map((t) => [t.id, t])) })),

      /**
       * The tasks tied to goals from `from` on, as the server has them now (the goals page asks for them). A task here
       * that the server no longer ties to a goal was untied elsewhere, so it lets go of its goal. `mark` is what
       * `mark()` said before the goals page asked: a change confirmed since then may be missing from the list (and no
       * longer waits, to be put on top), so the list is left alone and false tells the page to ask again.
       */
      linked: (from: string, list: Task[], mark: number) => {
        if (confirmed !== mark) return false;
        const ids = new Set(list.map((t) => t.id));
        const next: Tasks = {};
        for (const t of Object.values(all)) next[t.id] = t.goalId && t.date >= from && !ids.has(t.id) ? { ...t, goalId: null } : t;
        for (const t of list) next[t.id] = t;
        show(settle(next));
        return true;
      },
      /** How many changes the server has confirmed so far (see `linked`). */
      mark: () => confirmed,
      /**
       * The suggested steps whose tasks are still waiting to be saved (and haven't been taken back since): until the
       * server hears of the task it still has the step on offer, and the page mustn't offer it beside its own task.
       */
      stepsTaken: () => {
        const ops = box.read();
        const gone = new Set(ops.filter((op) => op.kind === "delete").map((op) => op.id));
        return new Set(ops.flatMap((op) => (op.kind === "create" && op.stepId && !gone.has(op.id) ? [op.stepId] : [])));
      },

      /**
       * Sizes Claude guessed on the server (it saved them there): shown here at once, for the tasks that still have none,
       * with the parts it offers for a big task that is open and in one piece. Nothing is sent back, the server has them.
       */
      sized: (sizes: Record<string, number>, splits: Record<string, SplitPart[]>) => {
        confirmed++; // (an answer already on its way doesn't have them)
        for (const id of Object.keys(sizes)) saved.set(id, { at: confirmed, gone: false });
        const next = { ...all };
        for (const [id, size] of Object.entries(sizes)) {
          const t = next[id];
          if (!t || (t.size !== null && t.size !== undefined)) continue;
          const split = splits[id] && !t.done && !t.parts?.length && !t.split ? { split: splits[id] } : {};
          next[id] = { ...t, size, sizeBy: "ai", ...split };
        }
        show(next);
      },
      /** Ids of the tasks with changes still waiting to be saved (the server doesn't have them as they are here yet). */
      waitingIds: () => new Set(box.read().map((op) => op.id)),

      /** A goal was deleted (the server unties its tasks itself): the tasks here let go of it too. */
      untie: (goalId: string) => {
        const tied = Object.values(all).filter((t) => t.goalId === goalId);
        if (tied.length) show({ ...all, ...Object.fromEntries(tied.map((t) => [t.id, { ...t, goalId: null }])) });
      },
    };
  }, [account]);

  useEffect(() => {
    engine.begin();
    const seen = () => {
      if (document.visibilityState === "visible") return engine.wake();
      holding.current(false);
      engine.flushAll();
    };
    const leave = () => {
      holding.current(true);
      engine.leave();
    };
    const other = (e: StorageEvent) => engine.box.owns(e.key) && engine.others();
    window.addEventListener("online", engine.wake);
    // (back in a window that was in sight all along, beside another one)
    window.addEventListener("focus", engine.wake);
    document.addEventListener("visibilitychange", seen);
    window.addEventListener("storage", other);
    window.addEventListener("pagehide", leave);
    return () => {
      window.removeEventListener("online", engine.wake);
      window.removeEventListener("focus", engine.wake);
      document.removeEventListener("visibilitychange", seen);
      window.removeEventListener("storage", other);
      window.removeEventListener("pagehide", leave);
    };
  }, [engine, holding]);

  /** Whether every day from `from` to `to` has come back from the server (in one range). */
  const covers = useCallback((from: string, to: string) => [...covered].some((name) => holds(name, from, to)), [covered]);
  /** Why the days from `from` to `to` couldn't be read when they were last asked for (null: they could, or are on their way). */
  const missing = (from: string, to: string): Trouble => [...failed].find(([name]) => holds(name, from, to))?.[1] ?? null;
  return {
    ...engine,
    tasks,
    first,
    covers,
    missing,
    // (the same of what's left open on earlier days)
    openLoaded: covered.has(OPEN),
    openMissing: failed.get(OPEN) ?? null,
    saving: inFlight > 0,
    waiting,
    trouble,
  };
}
