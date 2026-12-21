"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { parseYmd, startOfWeek, ymd, type WeekStart } from "@/lib/dates";
import { goalsFrom, needsPlan } from "@/lib/goals";
import { tr } from "@/lib/i18n";
import type { DueKind, Goal, GoalStep, Task } from "@/lib/types";
import { HttpError, outbox, request, type Notify, type Trouble } from "../useTasks";

/** What a person says about a goal: its name, why, by when, and whether the AI plans its weeks. */
export type GoalDraft = { title: string; description: string; due: string | null; dueKind: DueKind | null; ai: boolean };
export type GoalChange = Partial<GoalDraft> & { reached?: boolean };

/** A change the server hasn't confirmed yet. Like tasks' changes, these wait in this browser until it has. */
type Change =
  | { kind: "create"; id: string; body: GoalDraft & { id: string; createdAt: string } }
  | { kind: "patch"; id: string; body: GoalChange }
  | { kind: "delete"; id: string }
  | { kind: "step"; id: string; state: "dismissed" | "new"; step: GoalStep };
type Op = Change & { n: string; title: string };

/** The week's steps: nothing going on, the AI is being asked now, or today's allowance is used up. */
export type Planning = "idle" | "busy" | "limit";

/** Why the goals couldn't be read (the first time): no network, or the server said no. */
export type LoadError = "offline" | "error" | null;

type Options = {
  /** Whether steps may be planned: this server can (it has an Anthropic key) and the person allowed the AI. */
  ai: boolean;
  todayKey: string;
  weekStart: WeekStart;
  /**
   * The tasks tied to goals, as the server has them (the tasks store keeps them). `mark` is what `tasksMark()` said
   * before they were asked for; false means a task changed on the server meanwhile and they should be asked for again.
   */
  onLinked: (from: string, tasks: Task[], mark: number) => boolean;
  tasksMark: () => number;
  /** The suggested steps whose tasks are still waiting to be saved: they aren't on offer, whatever the server says. */
  stepsTaken: () => Set<string>;
  /** A goal was deleted here: its tasks let go of it. */
  onGone: (goalId: string) => void;
};

const byDay = (a: GoalStep, b: GoalStep) => (a.day !== b.day ? (a.day < b.day ? -1 : 1) : a.id < b.id ? -1 : 1);

const fresh = (body: GoalDraft & { id: string; createdAt: string }): Goal => ({
  id: body.id,
  title: body.title,
  description: body.description,
  due: body.due,
  dueKind: body.dueKind,
  ai: body.ai,
  plannedWeek: null,
  reachedAt: null,
  createdAt: body.createdAt,
  updatedAt: body.createdAt,
  doneBefore: 0,
});

const applied = (g: Goal, change: GoalChange): Goal => {
  const { reached, ...fields } = change;
  return { ...g, ...fields, reachedAt: reached === undefined ? g.reachedAt : reached ? (g.reachedAt ?? new Date().toISOString()) : null };
};

/**
 * The person's goals and the steps the AI suggests for them. Local state leads, as with tasks: a change shows at once
 * and joins a queue that goes out in order, waits without a network and outlives a reload. Once a week, for goals with
 * "Plan with AI" on, it asks the server for steps: one request for all of them, and only when a goal really is due.
 */
export function useGoals(account: string, notify: Notify, options: Options) {
  const [goals, setGoals] = useState<Goal[]>([]);
  const [steps, setSteps] = useState<GoalStep[]>([]);
  const [ready, setReady] = useState(false);
  const [loadError, setLoadError] = useState<LoadError>(null);
  const [inFlight, setInFlight] = useState(0);
  const [waiting, setWaiting] = useState(0);
  const [trouble, setTrouble] = useState<Trouble>(null);
  const [planning, setPlanning] = useState<Planning>("idle");
  const notifyRef = useRef(notify);
  notifyRef.current = notify;
  const opts = useRef(options);
  opts.current = options;
  const goalsRef = useRef(goals);
  goalsRef.current = goals;
  const readyRef = useRef(ready);
  readyRef.current = ready;

  const engine = useMemo(() => {
    const box = outbox<Op>(`hyperanchor:goals-outbox:${account}`);
    // After a try that didn't work out, planning waits a while before it asks again (kept across reloads).
    const holdKey = `hyperanchor:goals-plan:${account}`;
    const tab = Math.random().toString(36).slice(2, 8);
    // Steps taken up as tasks here: off the list at once, whatever the server still says (the task's save tells it).
    const taken = new Set<string>();
    // …and steps whose task was taken back (Undo): on offer again, until the server says so itself.
    const returned = new Map<string, GoalStep>();
    // The wait before planning is asked for again, kept here as well: a browser that can't store anything still waits.
    let held: { until: number; limit?: boolean } = { until: 0 };
    let seq = 0;
    let paused = false;
    let problem: Trouble = null;
    let draining = false;
    let again = false;
    let retryTimer: ReturnType<typeof setTimeout> | undefined;
    let retryDelay = 2000;
    let loading = false;
    let loadedAt = 0;
    let planningNow = false;
    // How many changes the server has confirmed. A read that was on its way while one was confirmed may show the
    // goals as they were before it, so it is followed by another.
    let confirmed = 0;

    const counted = () => setWaiting(box.read().length);
    const thisWeek = () => ymd(startOfWeek(parseYmd(opts.current.todayKey)));

    /** What the server sent, with the waiting changes on top (they're newer). */
    const settleGoals = (list: Goal[]) => {
      let next = list;
      for (const op of box.read()) {
        if (op.kind === "create") next = next.some((g) => g.id === op.id) ? next : [...next, fresh(op.body)];
        else if (op.kind === "patch") next = next.map((g) => (g.id === op.id ? applied(g, op.body) : g));
        else if (op.kind === "delete") next = next.filter((g) => g.id !== op.id);
      }
      return next;
    };
    const settleSteps = (list: GoalStep[]) => {
      const saving = opts.current.stepsTaken();
      let next = list.filter((s) => !taken.has(s.id) && !saving.has(s.id));
      for (const [id, step] of returned) {
        // The server has it on offer again: nothing left to remember.
        if (list.some((s) => s.id === id)) returned.delete(id);
        else next.push(step);
      }
      for (const op of box.read()) {
        if (op.kind === "delete") next = next.filter((s) => s.goalId !== op.id);
        else if (op.kind !== "step") continue;
        else if (op.state === "dismissed") next = next.filter((s) => s.id !== op.id);
        else if (!next.some((s) => s.id === op.id)) next = [...next, op.step];
      }
      return [...next].sort(byDay);
    };

    const readHold = (): { until: number; limit?: boolean } => {
      try {
        const v = JSON.parse(localStorage.getItem(holdKey) ?? "null");
        // (Another tab may have been told to wait longer.)
        if (v && typeof v.until === "number" && v.until > held.until) return v;
      } catch {}
      return held;
    };
    const hold = (ms: number, limit = false) => {
      held = ms > 0 ? { until: Date.now() + ms, limit } : { until: 0 };
      try {
        if (ms > 0) localStorage.setItem(holdKey, JSON.stringify(held));
        else localStorage.removeItem(holdKey);
      } catch {}
    };

    const reached = () => {
      if (problem !== "offline") return;
      problem = null;
      setTrouble(null);
      retryDelay = 2000;
    };
    /** Saving stops and is tried again by itself, a little later each time, at once when the network is back. */
    const fail = (kind: Exclude<Trouble, null>, message?: string, action?: { label: string; run: () => void }) => {
      paused = true;
      if (problem !== kind) {
        problem = kind;
        setTrouble(kind);
        if (message) notifyRef.current(message, action);
      }
      retryTimer ??= setTimeout(() => {
        retryDelay = Math.min(retryDelay * 2, 30_000);
        resume();
      }, retryDelay);
    };
    function resume() {
      clearTimeout(retryTimer);
      retryTimer = undefined;
      const wasOffline = problem === "offline";
      paused = false;
      void drain();
      if (wasOffline || !readyRef.current) void load();
    }

    /**
     * This week's steps for the goals that are due them. Asked only when a goal with "Plan with AI" on hasn't been
     * planned this week, nothing is waiting to be saved (the server must know the goal first), and the last try isn't
     * too recent. The server plans each goal once a week whoever asks, so a second tab or device costs nothing.
     */
    async function plan() {
      const o = opts.current;
      // (Not before the goals have been read: until then nothing is known to be due, or not due.)
      if (!o.ai || !readyRef.current || planningNow || paused || box.read().length) return;
      const week = thisWeek();
      if (!goalsRef.current.some((g) => g.ai && !g.reachedAt && needsPlan(g.plannedWeek, week))) {
        // Nothing is due any more (the goal was reached, or AI planning turned off): no allowance is being waited for.
        hold(0);
        return setPlanning("idle");
      }
      const held = readHold();
      if (Date.now() < held.until) return setPlanning(held.limit ? "limit" : "idle");
      planningNow = true;
      setPlanning("busy");
      try {
        const res = (await request("/api/goals/steps", { method: "POST", body: JSON.stringify({ today: o.todayKey, weekStart: o.weekStart }) })) as {
          week: string;
          planned: string[];
          steps: GoalStep[];
          /** More goals wait for this week's plan: the server plans a few at a time, the soonest first. */
          more?: boolean;
        };
        hold(0);
        // (The ref, too: asking again for the rest mustn't count these as still due.)
        goalsRef.current = goalsRef.current.map((g) => (res.planned.includes(g.id) ? { ...g, plannedWeek: res.week } : g));
        setGoals((prev) => prev.map((g) => (res.planned.includes(g.id) ? { ...g, plannedWeek: res.week } : g)));
        setSteps(settleSteps(res.steps));
        setPlanning("idle");
        if (res.more && res.planned.length) {
          planningNow = false;
          setTimeout(() => void plan(), 400);
          return;
        }
        // Nothing was planned though a goal looked due: it was planned elsewhere in the meantime. The server's goals say so.
        if (!res.planned.length) {
          hold(60_000);
          planningNow = false;
          void load();
        }
      } catch (e) {
        const status = e instanceof HttpError ? e.status : 0;
        // 429: today's allowance is used up. 422 and 502: the server keeps the week as planned (asking again would only
        // cost more), and reading the goals again shows it. Anything else: later.
        hold(status === 429 ? 60 * 60_000 : 20 * 60_000, status === 429);
        setPlanning(status === 429 ? "limit" : "idle");
        if (status === 422 || status === 502) {
          planningNow = false;
          void load();
        }
      } finally {
        planningNow = false;
      }
    }

    async function load() {
      if (loading) return;
      loading = true;
      const from = goalsFrom(opts.current.todayKey);
      const mark = confirmed;
      const tasksMark = opts.current.tasksMark();
      let stale = false;
      try {
        const data = (await request(`/api/goals?from=${from}&week=${thisWeek()}`)) as { goals: Goal[]; tasks: Task[]; steps: GoalStep[] };
        stale = confirmed !== mark;
        loadedAt = Date.now();
        reached();
        // The network is back: what waited goes out now rather than at the next retry.
        if (paused && problem === null) {
          clearTimeout(retryTimer);
          retryTimer = undefined;
          paused = false;
          void drain();
        }
        const next = settleGoals(data.goals);
        goalsRef.current = next;
        setGoals(next);
        setSteps(settleSteps(data.steps));
        // (A task saved while this was on its way isn't in it: asked for again, like a goal saved meanwhile.)
        if (!opts.current.onLinked(from, data.tasks, tasksMark)) stale = true;
        setLoadError(null);
        readyRef.current = true;
        setReady(true);
        void plan();
      } catch (e) {
        if (e instanceof HttpError && e.status === 401) return; // the page is reloading
        const offline = !(e instanceof HttpError);
        if (!readyRef.current) setLoadError(offline ? "offline" : "error");
        // Without a network it is tried again when it's back (and a little later each time until then).
        if (offline) fail("offline");
      } finally {
        loading = false;
        // (A moment later, so a run of saves is followed by a few reads rather than one each.)
        if (stale) setTimeout(() => void load(), 250);
      }
    }

    const send = (op: Op) =>
      op.kind === "create"
        ? request("/api/goals", { method: "POST", body: JSON.stringify(op.body) })
        : op.kind === "patch"
          ? request(`/api/goals/${op.id}`, { method: "PATCH", body: JSON.stringify(op.body) })
          : op.kind === "delete"
            ? request(`/api/goals/${op.id}`, { method: "DELETE" })
            : request(`/api/goals/steps/${op.id}`, { method: "PATCH", body: JSON.stringify({ state: op.state }) });

    /** After a failed send: true when the change should leave the queue. */
    const settled = (op: Op, e: unknown) => {
      if (!(e instanceof HttpError)) {
        fail("offline", tr("You’re offline. Your changes will save when you’re back."));
        return false;
      }
      if (e.status === 401) {
        paused = true; // the page is reloading
        return false;
      }
      // Already done: the create got through before, or the goal (or the step) is gone.
      if (e.status === 409 && op.kind === "create") return true;
      if (e.status === 404 && op.kind !== "create") return true;
      if (e.status >= 500 || e.status === 408 || e.status === 429) {
        fail("error", tr("Couldn’t save “{title}”.", { title: op.title }), { label: tr("Try again"), run: resume });
        return false;
      }
      // The server won't take this change: let it go and show what the server has.
      notifyRef.current(tr("Couldn’t save “{title}”.", { title: op.title }));
      void load();
      return true;
    };

    /** Sends what's waiting, oldest first, one at a time: a goal's changes depend on each other. */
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
            const op = box.read()[0];
            if (!op) break;
            let gone = false;
            let answer: unknown = null;
            setInFlight((k) => k + 1);
            try {
              answer = await send(op);
              reached();
              confirmed++;
              gone = true;
            } catch (e) {
              gone = settled(op, e);
            } finally {
              setInFlight((k) => k - 1);
            }
            if (!gone) break;
            box.write(box.read().filter((x) => x.n !== op.n));
            counted();
            // What the server keeps for the goal (its dates, its planned week), with the changes still waiting on top.
            const saved = (answer as { goal?: Goal } | null)?.goal;
            if (saved) setGoals((prev) => settleGoals(prev.map((g) => (g.id === saved.id ? { ...saved, doneBefore: g.doneBefore } : g))));
            // (A read still on its way will be followed by another: see `confirmed`.)
          }
        } while (again && !paused);
        if (!paused && !box.read().length) {
          // Everything went out: a server's refusal is over. (Being offline ends when a request gets through, not
          // when there is nothing to send: clearing it here would start the waits between tries from the beginning.)
          if (problem === "error") {
            problem = null;
            setTrouble(null);
            retryDelay = 2000;
          }
          // Everything is saved: a goal that just asked for AI planning gets its steps.
          void plan();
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

    const push = (change: Change, title: string) => {
      box.write([...box.read(), { ...change, title, n: `${tab}.${++seq}` }]);
      counted();
      void drain();
    };

    return {
      box,
      counted,
      drain,
      load,
      resume: () => (problem || !readyRef.current) && resume(),
      /** The tab is looked at again: catch up with what changed elsewhere (not more than every two minutes). */
      wake: () => {
        if (problem) resume();
        else if (Date.now() - loadedAt > 120_000) void load();
      },

      create: (draft: GoalDraft) => {
        const body = { ...draft, id: crypto.randomUUID(), createdAt: new Date().toISOString() };
        setGoals((prev) => [...prev, fresh(body)]);
        push({ kind: "create", id: body.id, body }, draft.title);
        return body.id;
      },

      update: (id: string, change: GoalChange) => {
        const g = goalsRef.current.find((x) => x.id === id);
        if (!g || !Object.keys(change).length) return;
        setGoals((prev) => prev.map((x) => (x.id === id ? applied(x, change) : x)));
        push({ kind: "patch", id, body: change }, change.title ?? g.title);
      },

      remove: (id: string) => {
        const g = goalsRef.current.find((x) => x.id === id);
        if (!g) return;
        setGoals((prev) => prev.filter((x) => x.id !== id));
        setSteps((prev) => prev.filter((s) => s.goalId !== id));
        opts.current.onGone(id);
        push({ kind: "delete", id }, g.title);
      },

      /** A suggested step waved away. */
      dismiss: (step: GoalStep) => {
        returned.delete(step.id);
        setSteps((prev) => prev.filter((s) => s.id !== step.id));
        push({ kind: "step", id: step.id, state: "dismissed", step }, step.title);
      },
      /** …and brought back (Undo). */
      offer: (step: GoalStep) => {
        setSteps((prev) => (prev.some((s) => s.id === step.id) ? prev : [...prev, step].sort(byDay)));
        push({ kind: "step", id: step.id, state: "new", step }, step.title);
      },

      /** A suggested step became a task: off the list here (the task's own save tells the server). */
      take: (step: GoalStep) => {
        returned.delete(step.id);
        taken.add(step.id);
        setSteps((prev) => prev.filter((s) => s.id !== step.id));
      },
      /** …and the task was taken back (Undo): the step is on offer again (deleting the task tells the server). */
      giveBack: (step: GoalStep) => {
        taken.delete(step.id);
        returned.set(step.id, step);
        setSteps((prev) => (prev.some((s) => s.id === step.id) ? prev : [...prev, step].sort(byDay)));
      },
    };
  }, [account]);

  useEffect(() => {
    // Changes left from an earlier visit go out first; then the goals are read.
    engine.counted();
    void engine.drain();
    void engine.load();
    const back = () => engine.resume();
    const shown = () => document.visibilityState === "visible" && engine.wake();
    const other = (e: StorageEvent) => {
      if (e.key !== engine.box.key) return;
      engine.counted();
      void engine.drain();
    };
    window.addEventListener("online", back);
    document.addEventListener("visibilitychange", shown);
    window.addEventListener("storage", other);
    return () => {
      window.removeEventListener("online", back);
      document.removeEventListener("visibilitychange", shown);
      window.removeEventListener("storage", other);
    };
  }, [engine]);

  // A new day, maybe a new week (or weeks now start on another day): other steps are on offer, and a goal may be due
  // its plan.
  const days = `${options.todayKey}/${options.weekStart}`;
  const seen = useRef(days);
  useEffect(() => {
    if (seen.current === days) return;
    seen.current = days;
    void engine.load();
  }, [engine, days]);

  // The AI allowed just now: a goal may be due its plan (the goals are read again, then planned).
  const aiWas = useRef(options.ai);
  useEffect(() => {
    if (options.ai && !aiWas.current) void engine.load();
    aiWas.current = options.ai;
  }, [engine, options.ai]);

  const { load, create, update, remove, dismiss, offer, take, giveBack } = engine;
  // (Asked for again: the page waits for them, rather than still saying that it failed.)
  const reload = useCallback(() => {
    setLoadError(null);
    void load();
  }, [load]);
  return { goals, steps, ready, loadError, planning, reload, create, update, remove, dismiss, offer, take, giveBack, saving: inFlight > 0, waiting, trouble };
}

export type GoalsStore = ReturnType<typeof useGoals>;
