"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import type { Part, SplitPart, Task } from "@/lib/types";
import { tr } from "@/lib/i18n";
import { mergeParts, sameParts, settleParts } from "@/lib/parts";

type Fields = Pick<Task, "title" | "description" | "date" | "done" | "position" | "goalId" | "size" | "sizeBy" | "parts" | "split">;
/** A change to a task. New parts go with the list they were made from (`partsBase`), so only what changed goes in. */
type Patch = Partial<Fields> & { partsBase?: Part[] | null };
export type Notify = (message: string, action?: { label: string; run: () => void }) => void;

/**
 * A change the server hasn't confirmed yet. Changes wait in this browser (localStorage) until it has, so nothing ticked
 * or typed without a network is lost, not even across a reload. `title` names the task in messages.
 */
type Change = { id: string; title: string } & (
  | { kind: "create"; body: Task; /** The step the AI suggested for a goal that this task takes up. */ stepId?: string }
  | { kind: "patch"; body: Patch & { restore?: true } }
  | { kind: "delete"; /** Taking back a task that came from a suggested step: the step goes back on offer. */ stepBack?: boolean }
);
type Op = Change & { n: string };

/**
 * A change made to a task here as the server makes it there (taskUpdate.ts): new parts are merged into the ones the
 * task has (another tab or device may have changed them), and whether it is done follows its parts (parts.ts). What
 * only the server reads stays out of the task.
 */
function applied(task: Task, { partsBase, restore: _, ...change }: Patch & { restore?: true }): Task {
  const parts = change.parts === undefined || partsBase === undefined ? change.parts : mergeParts(task.parts ?? null, partsBase, change.parts);
  return { ...task, ...change, ...settleParts(task, { done: change.done, parts }) };
}

/** Why saving stopped: no network, or the server refused for now. */
export type Trouble = "offline" | "error" | null;

export class HttpError extends Error {
  constructor(readonly status: number) {
    super(`HTTP ${status}`);
  }
}

export async function request(url: string, init?: RequestInit) {
  const res = await fetch(url, {
    ...init,
    headers: { "Content-Type": "application/json", ...init?.headers },
  });
  if (res.status === 401) {
    // Session expired: back to the sign-in screen. Waiting changes stay in this browser for the next visit.
    window.location.reload();
    throw new HttpError(401);
  }
  if (!res.ok) {
    // Nobody reads what an error says: let go of it, so the connection isn't kept waiting for a reader.
    void res.body?.cancel().catch(() => {});
    throw new HttpError(res.status);
  }
  return res.status === 204 ? null : res.json();
}

/** The waiting changes, kept in localStorage (or in memory where storage isn't available). */
export function outbox<Op>(key: string) {
  let memory: Op[] | null = null;
  const read = (): Op[] => {
    if (memory) return memory;
    try {
      return JSON.parse(localStorage.getItem(key) ?? "[]");
    } catch {
      return (memory = []);
    }
  };
  const write = (ops: Op[]) => {
    if (!memory)
      try {
        if (ops.length) localStorage.setItem(key, JSON.stringify(ops));
        else localStorage.removeItem(key);
        return;
      } catch {}
    memory = ops;
  };
  return { key, read, write };
}

/** How long no change has been made, before the lists are read once more after a row of them (ms). */
const QUIET_MS = 600;

/**
 * Client-side task cache. Local state is authoritative while editing: every change shows at once and joins a queue of
 * changes waiting for the server. The queue goes out oldest first — a task's own changes one after another, different
 * tasks side by side — and, without a network, waits (in localStorage) until it's back. Whatever the server sends in the
 * meantime is shown with the waiting changes on top, so a reload never undoes them.
 */
export function useTasks(account: string, notify: Notify) {
  const [tasks, setTasks] = useState<Record<string, Task>>({});
  // The ranges that have come back from the server, and when last (so a page can tell "nothing there" from "not yet").
  const covered = useRef<{ from: string; to: string; at: number }[]>([]);
  // The person's first day with a task, as the server last said (undefined: not heard yet).
  const first = useRef<string | null | undefined>(undefined);
  // Requests on the wire (for the "Saving…" hint), changes still waiting, and whether the first load has come back.
  const [inFlight, setInFlight] = useState(0);
  const [waiting, setWaiting] = useState(0);
  const [trouble, setTrouble] = useState<Trouble>(null);
  const [loads, setLoads] = useState(0);
  // The ranges that couldn't be loaded, and why, until they are (the engine's `lost`).
  const [failed, setFailed] = useState<ReadonlyMap<string, "offline" | "error">>(() => new Map());
  const notifyRef = useRef(notify);
  notifyRef.current = notify;
  const tasksRef = useRef(tasks);
  tasksRef.current = tasks;

  const engine = useMemo(() => {
    const box = outbox<Op>(`hyperanchor:outbox:${account}`);
    // Ranges loaded recently (main view, mini calendar, analytics…); all are re-fetched when the network is back.
    const ranges = new Map<string, [string, string]>();
    // Those on their way now; the reads that didn't come through, and why; and those of them the server refused, which are
    // asked again by themselves, a little later each time.
    const going = new Set<string>();
    const lost = new Map<string, "offline" | "error">();
    const refused = new Map<string, () => void>();
    let askTimer: ReturnType<typeof setTimeout> | undefined;
    let askDelay = 2000;
    // Typing is batched: a pending patch per task, sent after a pause.
    const pendingPatch = new Map<string, Patch>();
    const timers = new Map<string, ReturnType<typeof setTimeout>>();
    const tab = Math.random().toString(36).slice(2, 8);
    let seq = 0;
    let paused = false;
    let problem: Trouble = null;
    let draining = false;
    let again = false;
    let retryTimer: ReturnType<typeof setTimeout> | undefined;
    let retryDelay = 2000;
    // How many changes the server has confirmed. A read that was on its way while one was confirmed may show the tasks
    // as they were before it (and the change no longer waits, to be put on top), so it is followed by another.
    let confirmed = 0;
    // …and the count at each task's last one, to tell which tasks such a read doesn't have right.
    const saved = new Map<string, { at: number; gone: boolean }>();
    // The reads that follow, by their list: they wait until no change has been made for a moment, so that many in a row (a
    // plan being written) are followed by one read, and not by one each.
    const toRead = new Map<string, () => void>();
    let quiet: ReturnType<typeof setTimeout> | undefined;
    const whenQuiet = () => {
      clearTimeout(quiet);
      quiet = setTimeout(() => {
        const reads = [...toRead.values()];
        toRead.clear();
        for (const read of reads) read();
      }, QUIET_MS);
    };
    const readAgain = (list: string, read: () => void) => {
      toRead.set(list, read);
      whenQuiet();
    };

    const counted = () => setWaiting(box.read().length);

    /** What the server sent, with the waiting changes applied on top (they're newer); typing in progress keeps its text. */
    const settle = (prev: Record<string, Task>, next: Record<string, Task>) => {
      for (const op of box.read()) {
        if (op.kind === "delete") delete next[op.id];
        else if (op.kind === "create") next[op.id] = { ...next[op.id], ...op.body };
        else if (next[op.id]) next[op.id] = applied(next[op.id], op.body);
      }
      for (const id of timers.keys()) if (prev[id]) next[id] = prev[id];
      return next;
    };

    /** A request got through: the network is there (a server error clears only once the queue is empty). */
    const reached = () => {
      if (problem !== "offline") return;
      problem = null;
      setTrouble(null);
      retryDelay = 2000;
    };
    /**
     * Saving stops and is tried again by itself, a little later each time (at most every 30 s), at once when the network
     * comes back. One message per stretch of trouble.
     */
    const fail = (kind: Exclude<Trouble, null>, message: string, action?: { label: string; run: () => void }) => {
      paused = true;
      if (problem !== kind) {
        problem = kind;
        setTrouble(kind);
        notifyRef.current(message, action);
      }
      retryTimer ??= setTimeout(() => {
        retryDelay = Math.min(retryDelay * 2, 30_000);
        resume();
      }, retryDelay);
    };
    const offline = () => fail("offline", tr("You’re offline. Your changes will save when you’re back."));

    function resume() {
      clearTimeout(retryTimer);
      retryTimer = undefined;
      const wasOffline = problem === "offline";
      paused = false;
      void drain();
      // Back online: catch up with changes made elsewhere in the meantime.
      if (wasOffline) for (const [from, to] of [...ranges.values()]) load(from, to);
    }

    const send = (op: Op) =>
      op.kind === "create"
        ? request("/api/tasks", { method: "POST", body: JSON.stringify(op.stepId ? { ...op.body, stepId: op.stepId } : op.body) })
        : op.kind === "patch"
          ? request(`/api/tasks/${op.id}`, { method: "PATCH", body: JSON.stringify(op.body) })
          : request(`/api/tasks/${op.id}${op.stepBack ? "?step=back" : ""}`, { method: "DELETE" });

    /** After a failed send: true when the change should leave the queue. */
    const settled = (op: Op, e: unknown) => {
      if (!(e instanceof HttpError)) {
        offline();
        return false;
      }
      if (e.status === 401) {
        paused = true; // the page is reloading
        return false;
      }
      // Already done: the task is gone (deleted elsewhere), or the create got through before.
      if (e.status === 409 && op.kind === "create") return true;
      if (e.status === 404 && op.kind !== "create") {
        if (op.kind === "patch") setTasks(({ [op.id]: _, ...rest }) => rest);
        return true;
      }
      if (e.status >= 500 || e.status === 408 || e.status === 429) {
        fail("error", tr("Couldn’t save “{title}”.", { title: op.title }), { label: tr("Try again"), run: resume });
        return false;
      }
      // The server won't take this change: let it go and show what the server has.
      notifyRef.current(tr("Couldn’t save “{title}”.", { title: op.title }));
      confirmed++; // (a read on its way is followed by another, as after a change that went through)
      for (const [from, to] of [...ranges.values()]) load(from, to);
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
            const gone = new Set<string>();
            const worked: Task[] = [];
            await Promise.all(
              batch.map(async (op) => {
                setInFlight((k) => k + 1);
                try {
                  const answer = (await send(op)) as { task?: Task } | null;
                  reached();
                  saved.set(op.id, { at: ++confirmed, gone: op.kind === "delete" });
                  gone.add(op.n);
                  if (op.kind === "patch" && (op.body.parts !== undefined || op.body.done !== undefined) && answer?.task) worked.push(answer.task);
                } catch (e) {
                  if (settled(op, e)) gone.add(op.n);
                } finally {
                  setInFlight((k) => k - 1);
                }
              }),
            );
            box.write(box.read().filter((op) => !gone.has(op.n)));
            counted();
            if (worked.length) adopt(worked);
          }
        } while (again && !paused);
        // Everything went out: whatever the trouble was, it's over.
        if (!paused && !box.read().length && problem) {
          problem = null;
          setTrouble(null);
          retryDelay = 2000;
        }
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
     * did to the parts): shown here, unless a newer change to the task is waiting or being typed.
     */
    const adopt = (worked: Task[]) => {
      const waiting = new Set(box.read().map((op) => op.id));
      setTasks((prev) => {
        let next: Record<string, Task> | null = null;
        for (const t of worked) {
          const mine = prev[t.id];
          if (!mine || waiting.has(t.id) || timers.has(t.id) || (mine.done === t.done && sameParts(mine.parts, t.parts))) continue;
          next ??= { ...prev };
          next[t.id] = { ...mine, done: t.done, parts: t.parts ?? null };
        }
        return next ?? prev;
      });
    };

    const push = (change: Change) => {
      box.write([...box.read(), { ...change, n: `${tab}.${++seq}` }]);
      counted();
      if (toRead.size) whenQuiet();
      void drain();
    };

    /**
     * Puts in place a list the server read once `mark` changes had been confirmed. `covers`: the tasks it would have had, so
     * one that isn't in it has left. A task changed here since the list was asked for stays as it is: it may have come to
     * these days, or left them, after the list was made.
     */
    const take = (fetched: Task[], mark: number, covers: (task: Task) => boolean) =>
      setTasks((prev) => {
        const next: Record<string, Task> = {};
        const changing = new Set(box.read().map((op) => op.id));
        const newer = (id: string) => (saved.get(id)?.at ?? 0) > mark;
        for (const t of Object.values(prev)) if (!covers(t) || changing.has(t.id) || newer(t.id)) next[t.id] = t;
        for (const t of fetched) if (!newer(t.id) || (!prev[t.id] && !saved.get(t.id)?.gone)) next[t.id] = t;
        return settle(prev, next);
      });

    /** Everything from `from` to `to`, as the server has it. `within`: not if it came less than that many ms ago. */
    const load = (from: string, to: string, within = 0) => {
      if (covered.current.some((c) => c.from <= from && c.to >= to && performance.now() - c.at < within)) return;
      const key = `${from}|${to}`;
      ranges.delete(key);
      ranges.set(key, [from, to]);
      while (ranges.size > 4) ranges.delete(ranges.keys().next().value!);
      toRead.delete(key);
      // (Asked for again: the page waits for it, rather than still saying that it failed.)
      if (lost.delete(key)) setFailed(new Map(lost));
      void read(key, from, to);
    };

    async function read(key: string, from: string, to: string) {
      if (going.has(key)) return;
      going.add(key);
      const mark = confirmed;
      try {
        const answer = (await request(`/api/tasks?from=${from}&to=${to}`)) as { tasks: Task[]; first: string | null };
        first.current = answer.first;
        back(key);
        take(answer.tasks, mark, (t) => t.date >= from && t.date <= to);
        covered.current = [...covered.current.filter((c) => c.from < from || c.to > to), { from, to, at: performance.now() }].slice(-24);
        setLoads((n) => n + 1);
      } catch (e) {
        return failedLoad(key, e, () => (ranges.has(key) ? void read(key, from, to) : void refused.delete(key)));
      } finally {
        going.delete(key);
      }
      if (confirmed !== mark) readAgain(key, () => void read(key, from, to));
    }

    /** A read got through. Changes that waited for the network go now rather than at the next retry. */
    const back = (key: string) => {
      if (lost.delete(key)) setFailed(new Map(lost));
      refused.delete(key);
      if (!refused.size) askDelay = 2000;
      const wasOffline = problem === "offline";
      reached();
      if (wasOffline && paused) {
        clearTimeout(retryTimer);
        retryTimer = undefined;
        paused = false;
        void drain();
      }
    };

    /** A read didn't get through: `ask` tries it once more. One message per stretch of trouble. */
    const failedLoad = (key: string, e: unknown, ask: () => void) => {
      const refusal = e instanceof HttpError;
      if (refusal && e.status === 401) return; // the page is reloading
      setFailed(new Map(lost.set(key, refusal ? "error" : "offline")));
      // (Without a network, `resume` asks again.)
      if (!refusal) return offline();
      if (!refused.size) notifyRef.current(tr("Couldn’t load your tasks."), { label: tr("Try again"), run: () => askAgain(true) });
      refused.set(key, ask);
      if (e.status >= 500 || e.status === 408 || e.status === 429) askTimer ??= setTimeout(askAgain, askDelay);
    };
    /** `asked` by the person: the page waits again, and they hear of it if it fails again. */
    const askAgain = (asked = false) => {
      clearTimeout(askTimer);
      askTimer = undefined;
      askDelay = Math.min(askDelay * 2, 30_000);
      const asks = [...refused.values()];
      if (asked) {
        refused.clear();
        lost.clear();
        setFailed(new Map());
      }
      for (const ask of asks) ask();
    };

    /**
     * Every task still open before `before` (today), whatever its date: Today offers to bring them along. Open tasks
     * from earlier days that the server no longer lists were finished or deleted elsewhere, so they leave the store.
     * (`more`: there are too many for one answer; it says nothing about the days before its last one.)
     */
    async function loadOpen(before: string) {
      const mark = confirmed;
      try {
        const { tasks: fetched, more } = (await request(`/api/tasks/open?before=${before}`)) as { tasks: Task[]; more?: boolean };
        back("open");
        const last = more ? (fetched.at(-1)?.date ?? "") : "";
        take(fetched, mark, (t) => !t.done && t.date < before && t.date > last);
      } catch (e) {
        return failedLoad("open", e, () => void loadOpen(before));
      }
      if (confirmed !== mark) readAgain("open", () => void loadOpen(before));
    }

    const flush = (id: string) => {
      clearTimeout(timers.get(id));
      timers.delete(id);
      const patch = pendingPatch.get(id);
      pendingPatch.delete(id);
      if (!patch || !Object.keys(patch).length) return;
      // This page only ever sends Claude's guess back to put it in place again (Undo): the server takes it even over
      // the person's pick, which the Undo is taking back.
      const body = patch.sizeBy === "ai" ? { ...patch, restore: true as const } : patch;
      push({ kind: "patch", id, body, title: patch.title ?? tasksRef.current[id]?.title ?? "" });
    };

    const drop = (id: string, stepBack: boolean) => {
      clearTimeout(timers.get(id));
      timers.delete(id);
      pendingPatch.delete(id);
      const title = tasksRef.current[id]?.title ?? "";
      setTasks(({ [id]: _, ...rest }) => rest);
      push({ kind: "delete", id, title, ...(stepBack ? { stepBack } : {}) });
    };

    return {
      load,
      loadOpen,
      drain,
      resume: () => problem && resume(),
      counted,
      flushAll: () => [...timers.keys()].forEach(flush),
      box,

      /** A new task. `stepId`: the step the AI suggested for a goal that it takes up (the server marks it as added). */
      create: (input: Omit<Fields, "position" | "goalId"> & { position?: number | null; goalId?: string | null }, stepId?: string) => {
        const now = new Date().toISOString();
        const task: Task = { position: null, ...input, id: crypto.randomUUID(), createdAt: now, updatedAt: now };
        setTasks((prev) => ({ ...prev, [task.id]: task }));
        push({ kind: "create", id: task.id, body: task, title: task.title, ...(stepId ? { stepId } : {}) });
        return task.id;
      },

      /** Applies `patch` locally and saves it — now, or after `delay` ms of inactivity (for typing). */
      edit: (id: string, patch: Patch, delay = 0) => {
        // (Changed now: what was done last is known before the server says so.)
        if (Object.keys(patch).length) setTasks((prev) => (prev[id] ? { ...prev, [id]: { ...applied(prev[id], patch), updatedAt: new Date().toISOString() } } : prev));
        // Changes waiting together go as one, their parts measured from the list the first of them was made from.
        const waiting = pendingPatch.get(id);
        pendingPatch.set(id, { ...waiting, ...patch, ...(waiting?.parts !== undefined ? { partsBase: waiting.partsBase } : {}) });
        if (delay > 0) {
          clearTimeout(timers.get(id));
          timers.set(id, setTimeout(() => flush(id), delay));
        } else {
          flush(id);
        }
      },

      remove: (id: string) => drop(id, false),
      /** Takes back a task made from a step the AI suggested (Undo): the task goes, the step is on offer again. */
      takeBack: (id: string) => drop(id, true),

      /** Puts a deleted task back (undo), keeping its id. */
      restore: (task: Task) => {
        setTasks((prev) => ({ ...prev, [task.id]: task }));
        push({ kind: "create", id: task.id, body: task, title: task.title });
      },

      /** Adds tasks fetched elsewhere (search results), with the waiting changes on top. */
      merge: (list: Task[]) =>
        setTasks((prev) => {
          const next = { ...prev };
          for (const t of list) next[t.id] = t;
          return settle(prev, next);
        }),

      /**
       * The tasks tied to goals from `from` on, as the server has them now (the goals page asks for them). A task here
       * that the server no longer ties to a goal was untied elsewhere, so it lets go of its goal. `mark` is what
       * `mark()` said before the goals page asked: a change confirmed since then may be missing from the list (and no
       * longer waits, to be put on top), so the list is left alone and false tells the page to ask again.
       */
      linked: (from: string, list: Task[], mark: number) => {
        if (confirmed !== mark) return false;
        setTasks((prev) => {
          const ids = new Set(list.map((t) => t.id));
          const next: Record<string, Task> = {};
          for (const t of Object.values(prev)) next[t.id] = t.goalId && t.date >= from && !ids.has(t.id) ? { ...t, goalId: null } : t;
          for (const t of list) next[t.id] = t;
          return settle(prev, next);
        });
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
      sized: (sizes: Record<string, number>, splits: Record<string, SplitPart[]>) =>
        setTasks((prev) => {
          let next: Record<string, Task> | null = null;
          for (const [id, size] of Object.entries(sizes)) {
            const t = prev[id];
            if (!t || (t.size !== null && t.size !== undefined)) continue;
            next ??= { ...prev };
            const split = splits[id] && !t.done && !t.parts?.length && !t.split ? { split: splits[id] } : {};
            next[id] = { ...t, size, sizeBy: "ai", ...split };
          }
          return next ?? prev;
        }),
      /** Ids of the tasks with changes still waiting to be saved (the server doesn't have them as they are here yet). */
      waitingIds: () => new Set(box.read().map((op) => op.id)),

      /** A goal was deleted (the server unties its tasks itself): the tasks here let go of it too. */
      untie: (goalId: string) =>
        setTasks((prev) => {
          if (!Object.values(prev).some((t) => t.goalId === goalId)) return prev;
          const next: Record<string, Task> = {};
          for (const t of Object.values(prev)) next[t.id] = t.goalId === goalId ? { ...t, goalId: null } : t;
          return next;
        }),
    };
  }, [account]);

  useEffect(() => {
    // Changes left from an earlier visit go out first.
    engine.counted();
    void engine.drain();
    const back = () => engine.resume();
    const shown = () => document.visibilityState === "visible" && engine.resume();
    // Another tab changed the queue: show its count, and pick up what it may have left behind.
    const other = (e: StorageEvent) => {
      if (e.key !== engine.box.key) return;
      engine.counted();
      void engine.drain();
    };
    // Leaving with text still being typed: it joins the queue (and so outlives the page).
    const leaving = () => engine.flushAll();
    window.addEventListener("online", back);
    document.addEventListener("visibilitychange", shown);
    window.addEventListener("storage", other);
    window.addEventListener("pagehide", leaving);
    return () => {
      window.removeEventListener("online", back);
      document.removeEventListener("visibilitychange", shown);
      window.removeEventListener("storage", other);
      window.removeEventListener("pagehide", leaving);
    };
  }, [engine]);

  const { load, loadOpen, create, edit, remove, takeBack, restore, merge, linked, mark, stepsTaken, untie, sized, waitingIds } = engine;
  /** Whether every day from `from` to `to` has come back from the server (in one range). Changes with `loads`. */
  const covers = (from: string, to: string) => covered.current.some((c) => c.from <= from && c.to >= to);
  /** Why the days from `from` to `to` couldn't be loaded the last time they were asked for (null: they could, or are on their way). */
  const missing = (from: string, to: string) => failed.get(`${from}|${to}`) ?? null;
  return { tasks, load, loadOpen, create, edit, remove, takeBack, restore, merge, linked, mark, stepsTaken, untie, sized, waitingIds, saving: inFlight > 0, waiting, trouble, loads, covers, missing, first: first.current };
}
