"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { BEFORE_MAX, type AgentEvent, type AgentPage, type Earlier, type Fill } from "@/lib/agent";
import { allowanceResets } from "@/lib/allowance";
import { formatTime, ymd, type WeekStart } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import type { GoalStep, SizeBy, Task } from "@/lib/types";
import type { AiGate } from "../AiConsent";
import { prepareFlip, reducedMotion, unfoldOnRender } from "../motion";
import type { Notify } from "../Toast";
import type { Trouble, useTasks } from "../useTasks";

/** One of the app's last actions, as its Undo keeps it (TaskApp.tsx). */
type Undo = { run: () => boolean; done: string; busy?: () => boolean };

/** One thing the agent did for a wish, with what it takes to put it back. */
type Step =
  | {
      did: "add";
      id: string;
      /** As it was written: changed by hand since, the task is the person's own. */
      as: Pick<Task, "title" | "date" | "description">;
      /** The goal's step on offer it took. */
      step?: GoalStep;
      /** …which put the goal to rest for today. */
      rested?: boolean;
    }
  | { did: "move"; id: string; from: string; to: string }
  | { did: "change"; id: string; title?: { was: string; now: string }; size?: { was: number | null; by: SizeBy | null; now: number } }
  | { did: "remove"; task: Task }
  | { did: "remember"; was: string; now: string };

/** A wish carried out: the person's words, the agent's sentence, the days it is about and everything it did. */
export type Run = {
  id: number;
  words: string;
  /** The words were put for them: they filled a day by hand and wrote nothing. */
  byHand?: boolean;
  said: string;
  days: string[];
  steps: Step[];
};

/** How many wishes are kept to go back through (for the day: tomorrow the page starts afresh). */
const KEEP = 10;
/** How long after one task the next one comes, in ms: at its ease, and at the quickest, when many wait. */
const PACE = { ease: 170, quick: 45 };
/** A wish waits for changes made just before it to be saved (the agent reads the days on the server), until none was for this long. */
const SAVED_MS = 3000;

type Doing = { words: string; days: string[]; coming: ReadonlyMap<string, number>; said: string };

const sleep = (ms: number) => new Promise((done) => setTimeout(done, ms));
const storeKey = (account: string) => `hyperanchor:agent:${account}`;

/** Today's wishes, as this browser kept them (a question the agent asked last time isn't waited on any more). */
function readRuns(account: string, day: string): Run[] {
  try {
    const kept = JSON.parse(localStorage.getItem(storeKey(account)) ?? "null") as { day: string; runs: Run[] } | null;
    return kept?.day === day && Array.isArray(kept.runs) ? kept.runs.filter((r) => r.steps.length || r.days.length) : [];
  } catch {
    return [];
  }
}
function saveRuns(account: string, day: string, runs: Run[]) {
  try {
    if (runs.length) localStorage.setItem(storeKey(account), JSON.stringify({ day, runs }));
    else localStorage.removeItem(storeKey(account));
  } catch {}
}

/**
 * What goes with a wish: the day filled by hand, whether the words were put for the person, and how many tasks each day is
 * to get, as far as one can tell.
 */
export type Ask = { fill?: Fill; byHand?: boolean; expected: ReadonlyMap<string, number> };

const onPage = (id: string) => !!document.querySelector(`[data-task-row="${id}"]`);
const together = (a: string[], b: string[]) => [...new Set([...a, ...b])].sort();
/** The days on the page: the last wish's, with those of the wishes before it that it came back to ("lighter on Friday"). */
const daysOf = (runs: Run[]) =>
  runs.reduce<string[]>((shown, { days }) => (!days.length ? shown : days.some((d) => shown.includes(d)) ? together(shown, days) : together([], days)), []);

/** The last wish that did something: the one Undo takes back. */
const lastDone = (runs: Run[]) => runs.findLast((r) => r.steps.length) ?? null;

/** A wish as the next one tells it to the agent. */
const earlier = ({ words, said, steps }: Run): Earlier => ({
  words,
  said,
  added: steps.flatMap((s) => (s.did === "add" ? [s.id] : [])),
  moved: steps.flatMap((s) => (s.did === "move" ? [{ id: s.id, from: s.from }] : [])),
});

/** The agent's tokens have run out for today, in a sentence: it is back when they start over (midnight UTC), on the person's own clock. */
export function spentText() {
  const at = allowanceResets();
  const time = formatTime(at);
  return ymd(at) === ymd(new Date())
    ? tr("That’s all of today’s AI tokens. The agent is back at {time}.", { time })
    : tr("That’s all of today’s AI tokens. The agent is back tomorrow at {time}.", { time });
}

/** What went wrong, in the person's words. */
function troubleText(error: string) {
  if (error === "offline") return tr("You’re offline. Try again when you’re back.");
  if (error === "busy") return tr("Claude is busy right now. Try again in a moment.");
  if (error === "limit") return spentText();
  if (error === "refused") return tr("Claude can’t help with this one.");
  if (error === "not_configured") return tr("The agent isn’t available on this server.");
  return tr("Something went wrong on our side. Try again in a moment.");
}

/** The answer as it is written: a line of JSON for each thing decided (a line that can't be read is passed over). */
async function* eventsOf(body: ReadableStream<Uint8Array>): AsyncGenerator<AgentEvent> {
  const reader = body.getReader();
  const decoder = new TextDecoder();
  let text = "";
  try {
    for (;;) {
      const { value, done } = await reader.read();
      text += done ? `${decoder.decode()}\n` : decoder.decode(value, { stream: true });
      for (let end = text.indexOf("\n"); end >= 0; end = text.indexOf("\n")) {
        const line = text.slice(0, end).trim();
        text = text.slice(end + 1);
        let event: AgentEvent | null = null;
        try {
          event = line ? (JSON.parse(line) as AgentEvent) : null;
        } catch {}
        if (event) yield event;
      }
      if (done) return;
    }
  } finally {
    void reader.cancel().catch(() => {});
  }
}

/** Reads on while what came before is being written down: `waiting` says how much there is. */
function readAhead<T>(source: AsyncGenerator<T>) {
  const read: T[] = [];
  let over = false;
  let failed: unknown = null;
  let ring = () => {};
  void (async () => {
    try {
      for await (const it of source) {
        read.push(it);
        ring();
      }
    } catch (e) {
      failed = e ?? new Error("broke off");
    }
    over = true;
    ring();
  })();
  return {
    waiting: () => read.length,
    async next(): Promise<T | null> {
      while (!read.length && !over) await new Promise<void>((heard) => (ring = heard));
      if (!read.length && failed) throw failed;
      return read.shift() ?? null;
    },
  };
}

/**
 * The agent: the person says what they want planned, and the tasks land on their days as it writes them. The page adds
 * and changes them itself, through the same store as anything done by hand, so they are there offline, on every page and
 * in Undo. It lives with the app, not its page: a plan goes on while the person looks at another one.
 */
export function useAgent(given: {
  /** Its page is on screen. */
  open: boolean;
  account: string;
  todayKey: string;
  weekStart: WeekStart;
  gate: AiGate;
  notify: Notify;
  tasks: Record<string, Task>;
  store: Pick<ReturnType<typeof useTasks>, "create" | "edit" | "remove" | "takeBack" | "restore" | "merge">;
  /** Whether Claude may say how big tasks are (Settings): a task written with this off has no size. */
  sizes: boolean;
  /** Changes that wait to be saved, and why they do when they can't be. */
  waiting: number;
  trouble: Trouble;
  /** The goals' steps on offer: one is taken when the agent writes it as a task, and given back with Undo. */
  goals: { steps: GoalStep[]; take: (step: GoalStep) => void; giveBack: (step: GoalStep) => void };
  /** A goal rests for today once a step of it was added (Tasks offers one a day), or no longer does. */
  rest: (goalId: string, on: boolean) => void;
  /** A plan can be taken back like anything else done in the app (⌘Z), and from its own page. */
  remember: (run: () => boolean, done: string, busy?: () => boolean) => Undo;
  undoThis: (undo: Undo) => void;
  onShow: () => void;
}) {
  const { open, account, todayKey, gate } = given;
  const [page, setPage] = useState<AgentPage | null>(null);
  const [runs, setRuns] = useState<Run[]>(() => readRuns(account, todayKey));
  /**
   * The wish being carried out: its words, the days it has come to so far, how many tasks are still to come to each (by the
   * words, until the agent says it itself), and, at the end of it, what the agent says.
   */
  const [doing, setDoing] = useState<Doing | null>(null);
  /** A day the person looks at instead of the plan's. */
  const [looked, look] = useState<string | null>(null);
  /** What went wrong with the last wish, whether some of it was done by then, and whether the day's tokens were the reason. */
  const [trouble, setTrouble] = useState<{ text: string; halfway: boolean; spent: boolean } | null>(null);
  // The line's words outlive its page; `drafted` is new each time they were changed here (sent, or handed back).
  const draft = useRef("");
  const [drafted, setDrafted] = useState({ words: "" });
  const latest = useRef({ ...given, page, runs });
  latest.current = { ...given, page, runs };

  const write = useCallback((words: string) => {
    draft.current = words;
    setDrafted({ words });
  }, []);
  /** The wishes, changed: shown, known at once to what runs next, and kept (with those of another tab, which it doesn't show). */
  const put = useCallback((change: (runs: Run[]) => Run[]) => {
    const l = latest.current;
    const next = change(l.runs).slice(-KEEP);
    latest.current = { ...l, runs: next };
    setRuns(next);
    saveRuns(l.account, l.todayKey, change(readRuns(l.account, l.todayKey)).slice(-KEEP));
  }, []);

  // What it goes by, as the page opens (and each time it does). Out of tokens for the day, it is asked again once they
  // start over, and as the person comes back to the page.
  const [asked, setAsked] = useState(0);
  useEffect(() => {
    if (!open) return;
    let live = true;
    fetch(`/api/agent?today=${todayKey}`)
      .then((r) => (r.ok ? (r.json() as Promise<AgentPage>) : null))
      .then((p) => {
        if (!live || !p) return;
        setPage(p);
        if (p.left >= p.need) setTrouble((t) => (t?.spent ? null : t));
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [open, todayKey, asked]);
  const spent = open && !!page && page.left < page.need;
  useEffect(() => {
    if (!spent) return;
    const ask = () => !document.hidden && setAsked((n) => n + 1);
    const timer = setTimeout(ask, allowanceResets().getTime() - Date.now() + 1000);
    window.addEventListener("focus", ask);
    document.addEventListener("visibilitychange", ask);
    return () => {
      clearTimeout(timer);
      window.removeEventListener("focus", ask);
      document.removeEventListener("visibilitychange", ask);
    };
  }, [spent, asked]);

  const control = useRef<AbortController | null>(null);
  useEffect(() => () => control.current?.abort(), []);
  // A new day starts afresh (once what is being planned is done).
  const day = useRef(todayKey);
  useEffect(() => {
    if (doing || day.current === todayKey) return;
    day.current = todayKey;
    setTrouble(null);
    setRuns(readRuns(account, todayKey));
  }, [doing, account, todayKey]);

  /** Does what the agent decided, and says how to put it back (null: there is nothing to it). */
  const carry = useCallback((event: AgentEvent, position: number): { step: Step; day?: string } | null => {
    const { store, sizes, goals, rest, todayKey: today } = latest.current;
    if (event.type === "add") {
      const { task, stepId } = event;
      const step = stepId ? goals.steps.find((s) => s.id === stepId) : undefined;
      const size = sizes ? task.size : null;
      const id = store.create({ ...task, size, sizeBy: size === null ? null : "ai", done: false, position }, stepId);
      if (step) goals.take(step);
      const rested = !!step && task.date === today;
      if (rested) rest(step.goalId, true);
      unfoldOnRender(id);
      const as = { title: task.title, date: task.date, description: task.description };
      return { step: { did: "add", id, as, ...(step ? { step } : {}), ...(rested ? { rested } : {}) }, day: task.date };
    }
    if (event.type === "move") {
      const { task, date } = event;
      // On the page already, it travels to its new day; else it is written there.
      if (onPage(task.id)) prepareFlip(task.id);
      else unfoldOnRender(task.id);
      store.merge([task]);
      store.edit(task.id, { date });
      return { step: { did: "move", id: task.id, from: task.date, to: date }, day: date };
    }
    if (event.type === "change") {
      const { task, title, size } = event;
      store.merge([task]);
      store.edit(task.id, { ...(title === undefined ? {} : { title }), ...(size === undefined ? {} : { size, sizeBy: "ai" as const }) });
      return {
        step: {
          did: "change",
          id: task.id,
          ...(title === undefined ? {} : { title: { was: task.title, now: title } }),
          ...(size === undefined ? {} : { size: { was: task.size ?? null, by: task.sizeBy ?? null, now: size } }),
        },
        day: task.date,
      };
    }
    if (event.type === "remove") {
      prepareFlip();
      store.remove(event.task.id);
      return { step: { did: "remove", task: event.task }, day: event.task.date };
    }
    if (event.type === "notes") {
      const was = latest.current.page?.notes;
      setPage((p) => p && { ...p, notes: event.notes });
      return was === undefined ? null : { step: { did: "remember", was, now: event.notes } };
    }
    return null;
  }, []);

  /** What it remembers, as the person rewrote it. */
  const remembers = useCallback(async (notes: string) => {
    const was = latest.current.page?.notes ?? "";
    if (notes === was) return;
    setPage((p) => p && { ...p, notes });
    const saved = await fetch("/api/agent", { method: "PATCH", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ notes }) }).catch(() => null);
    if (saved?.ok) return;
    setPage((p) => p && { ...p, notes: was });
    latest.current.notify(troubleText(saved ? "failed" : "offline"));
  }, []);

  /**
   * Takes back all a wish did, the last thing first. What the person has done since stands: a task they finished, moved on or
   * reworded by hand stays as they left it, and so does what it remembers. The words go back to the line, to be put another
   * way.
   */
  const takeBack = useCallback(
    (id: number) => {
      const { runs, tasks, store, goals, rest } = latest.current;
      const run = runs.find((r) => r.id === id);
      if (!run || control.current) return false;
      let any = false;
      prepareFlip();
      for (const s of [...run.steps].reverse()) {
        if (s.did === "remember") {
          const now = latest.current.page?.notes;
          if (now !== undefined && now !== s.now) continue;
          any = true;
          void remembers(s.was);
          continue;
        }
        if (s.did === "remove") {
          if (tasks[s.task.id]) continue;
          any = true;
          unfoldOnRender(s.task.id);
          store.restore(s.task);
          continue;
        }
        const t = tasks[s.id];
        if (!t || (t.done && s.did !== "change")) continue;
        if (s.did === "add") {
          if (t.title !== s.as.title || t.date !== s.as.date || t.description !== s.as.description || t.parts?.length) continue;
          any = true;
          if (s.step) {
            store.takeBack(s.id);
            goals.giveBack(s.step);
            if (s.rested) rest(s.step.goalId, false);
          } else store.remove(s.id);
        } else if (s.did === "move") {
          if (t.date !== s.to) continue;
          any = true;
          store.edit(s.id, { date: s.from });
        } else {
          const back = {
            ...(s.title && t.title === s.title.now ? { title: s.title.was } : {}),
            ...(s.size && t.size === s.size.now ? { size: s.size.was, sizeBy: s.size.by } : {}),
          };
          if (!Object.keys(back).length) continue;
          any = true;
          store.edit(s.id, back);
        }
      }
      // (with what was only said after it: that was about the plan)
      put((all) => all.filter((r) => r.id !== id && (r.id < id || r.steps.length)));
      setTrouble(null);
      if (!draft.current.trim() && !run.byHand) write(run.words);
      return any;
    },
    [put, remembers, write],
  );
  // The way back for each wish of this visit, as the app's own Undo keeps it (one from before a reload is only here). It is
  // for the last wish that did something, whatever was said after it.
  const undos = useRef(new Map<number, Undo>());
  const undo = useCallback(() => {
    const id = lastDone(latest.current.runs)?.id;
    if (id === undefined) return;
    const kept = undos.current.get(id);
    if (kept) latest.current.undoThis(kept);
    else takeBack(id);
  }, [takeBack]);

  const go = useCallback(
    async (words: string, { fill, byHand, expected }: Ask) => {
      if (control.current) return;
      const stop = new AbortController();
      control.current = stop;
      setTrouble(null);
      look(null);
      const coming = new Map(expected);
      const tell = (more: Partial<Doing> = {}) => setDoing({ words, days: [...named], coming: new Map(coming), said: "", ...more });
      const before = latest.current.runs.slice(-BEFORE_MAX).map(earlier);
      let run: Run = { id: Date.now(), words, ...(byHand ? { byHand } : {}), said: "", days: [], steps: [] };
      const keep = (next: Run) => {
        run = next;
        put((all) => [...all.filter((r) => r.id !== next.id), next]);
      };
      // The days it has come to, one after another.
      const named: string[] = [];
      const touched = new Set<string>();
      tell();
      /** What the page shows of them: a day left as it was only if there is something on it. */
      const about = () => {
        const held = new Set(Object.values(latest.current.tasks).map((t) => t.date));
        return together([...touched], named.filter((d) => held.has(d)));
      };
      let error: string | null = null;
      try {
        for (let left = 0, since = Date.now(); latest.current.waiting && !latest.current.trouble && Date.now() - since < SAVED_MS && !stop.signal.aborted; await sleep(50))
          if (left !== latest.current.waiting) [left, since] = [latest.current.waiting, Date.now()];
        const { todayKey: today, weekStart } = latest.current;
        const now = new Date();
        const time = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`;
        const res = await fetch("/api/agent", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ words, today, time, weekStart, before, ...(fill ? { fill } : {}) }),
          signal: stop.signal,
        }).catch(() => null);
        // Signed out meanwhile: back to the sign-in screen.
        if (res?.status === 401) return window.location.reload();
        if (!res) error = "offline";
        else if (!res.ok || !res.body) {
          const body = (await res.json().catch(() => null)) as { error?: string; left?: number } | null;
          error = body?.error ?? "failed";
          if (body?.left !== undefined) setPage((p) => p && { ...p, left: body.left! });
        } else {
          error = "failed"; // unless it says it is done
          const today = latest.current.todayKey;
          const heard = readAhead(eventsOf(res.body));
          for (let event = await heard.next(); event && !stop.signal.aborted; event = await heard.next()) {
            if (event.type === "day") {
              named.push(event.day);
              coming.set(event.day, event.count);
              tell();
            } else if (event.type === "done" || event.type === "error") {
              error = event.type === "error" ? event.error : null;
              const { left } = event;
              if (left !== undefined) setPage((p) => p && { ...p, left });
            } else if (event.type === "say") {
              keep({ ...run, days: about(), said: event.text });
              tell({ coming: new Map(), said: event.text });
            } else {
              const done = carry(event, Date.now() + run.steps.length);
              if (!done) continue;
              // (a task changed on a day gone by doesn't bring that day to the page)
              if (done.day && done.day >= today) touched.add(done.day);
              keep({ ...run, days: about(), steps: [...run.steps, done.step] });
              if (event.type === "add" || event.type === "move") {
                const day = event.type === "add" ? event.task.date : event.date;
                coming.set(day, Math.max(0, (coming.get(day) ?? 0) - 1));
                tell();
              }
              // One after another, so that one sees them come; the quicker, the more of them wait.
              if (latest.current.open && !document.hidden && !reducedMotion()) await sleep(Math.max(PACE.quick, PACE.ease / (1 + heard.waiting() / 4)));
            }
          }
        }
      } catch {
        // The answer broke off.
        error = navigator.onLine ? "failed" : "offline";
      }
      control.current = null;
      if (stop.signal.aborted) error = null;

      const { open, notify, onShow, remember } = latest.current;
      const did = run.steps.length > 0;
      if (did || (run.said && !error)) {
        keep({ ...run, days: about() });
        const { id } = run;
        if (did) undos.current.set(id, remember(() => takeBack(id), tr("Plan undone"), () => !!control.current));
      } else put((all) => all.filter((r) => r.id !== run.id));
      const said = error ? troubleText(error) : null;
      setTrouble(said ? { text: said, halfway: did, spent: error === "limit" } : null);
      // Carried out, the line is free for the next wish; else the words are back in it, to send again or put another way.
      write((error || stop.signal.aborted) && !byHand ? words : "");
      setDoing(null);
      if (!open && !stop.signal.aborted) notify(said ?? (run.said || tr("The plan is ready.")), { label: tr("Show"), run: onShow });
    },
    [carry, put, takeBack, write],
  );

  const send = useCallback(
    (words: string, ask: Ask) => {
      const wish = words.trim();
      if (!wish || control.current) return;
      if (gate.allowed) void go(wish, ask);
      else gate.ask(() => void go(wish, ask));
    },
    [gate, go],
  );
  const stop = useCallback(() => control.current?.abort(), []);

  const planned = useMemo(() => daysOf(runs), [runs]);
  return {
    page,
    /** The last wish carried out (or being carried out), the last one that did something, the days planned, and the days the page shows. */
    run: runs.at(-1) ?? null,
    done: lastDone(runs),
    planned,
    days: useMemo(() => (looked ? [looked] : planned), [looked, planned]),
    looked,
    look,
    doing,
    trouble,
    draft,
    drafted,
    send,
    stop,
    undo,
    remembers,
  };
}
export type Agent = ReturnType<typeof useAgent>;
