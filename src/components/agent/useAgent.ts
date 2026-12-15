"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { claudeLink, type ItemChange, type RunEvent } from "@/lib/agent";
import { allowanceResets } from "@/lib/allowance";
import { formatTime, ymd } from "@/lib/dates";
import { getLang, tr } from "@/lib/i18n";
import type { AgentDay, AgentItem, Task } from "@/lib/types";
import { prepareFlip } from "../motion";
import type { Notify } from "../useTasks";

/** The Agent page for one day, as the server last sent it. */
export type AgentPage = AgentDay & { day: string };
/** What the agent is doing with a result right now: making it from an answer, or changing it. */
export type Busy = "answer" | "change";
/** A task given to the agent, while it reads it (a new one isn't among the tasks yet). */
export type Giving = { id: string; title: string };
/** What the last request took from today's tokens (`key` tells one request from the next). */
export type Spend = { n: number; key: number };

/** When the day's tokens start over, on the person's own clock: at midnight UTC, which is later today or tomorrow here. */
export function backAt() {
  const at = allowanceResets();
  return { time: formatTime(at), tomorrow: ymd(at) !== ymd(new Date()) };
}

/** Too few tokens left today, in a sentence: the agent is back when they start over. */
export function spentText(left: number) {
  const { time, tomorrow } = backAt();
  if (left > 0)
    return tomorrow
      ? tr("Not enough AI tokens left today. The agent is back tomorrow at {time}.", { time })
      : tr("Not enough AI tokens left today. The agent is back at {time}.", { time });
  return tomorrow
    ? tr("That’s all of today’s AI tokens. The agent is back tomorrow at {time}.", { time })
    : tr("That’s all of today’s AI tokens. The agent is back at {time}.", { time });
}

/** What went wrong, in the person's words (nothing to say when they were signed out). */
export function troubleText(error: string, left: number): string | null {
  if (error === "signed_out") return null;
  if (error === "offline") return tr("You’re offline. Try again when you’re back.");
  if (error === "busy") return tr("Claude is busy right now. Try again in a moment.");
  if (error === "limit") return spentText(left);
  if (error === "refused") return tr("Claude can’t help with this one.");
  if (error === "not_configured") return tr("The agent isn’t available on this server.");
  return tr("Something went wrong on our side. Try again in a moment.");
}

/** A request to the agent: what came back, or what went wrong in the server's word (`offline` when nothing came back). */
type Reply<T> = { ok: true; data: T } | { ok: false; error: string; body: Record<string, unknown> | null };

async function call<T>(url: string, method: string, body?: unknown): Promise<Reply<T>> {
  let res: Response;
  try {
    res = await fetch(url, body === undefined ? { method } : { method, headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  } catch {
    return { ok: false, error: "offline", body: null };
  }
  // Signed out meanwhile: back to the sign-in screen.
  if (res.status === 401) {
    window.location.reload();
    return { ok: false, error: "signed_out", body: null };
  }
  const data = (await res.json().catch(() => null)) as Record<string, unknown> | null;
  if (res.ok && data) return { ok: true, data: data as T };
  return { ok: false, error: typeof data?.error === "string" ? data.error : "failed", body: data };
}

/** An item the server sent back with an error (what it kept), if it did. */
const keptItem = (body: Record<string, unknown> | null) => (body?.item && typeof body.item === "object" ? (body.item as AgentItem) : null);

/**
 * The agent, for today: its page (the settings, the morning, what it made, today's tokens) and everything the person can
 * ask of it. It lives with the app, not the page: the first open of the day goes through the day by itself (when the
 * person asked for every morning), whatever page is on screen, and the sidebar shows the agent at work and the questions
 * that wait. A morning under way elsewhere (another tab, the phone, or one this page left) is followed until it ends.
 */
export function useAgent({
  on,
  todayKey,
  notify,
  onTask,
  onSpent,
}: {
  /** The server can reach Claude: without it there is no agent, and nothing is asked. */
  on: boolean;
  todayKey: string;
  notify: Notify;
  onTask: (task: Task) => void;
  onSpent: () => void;
}) {
  const [page, setPage] = useState<AgentPage | null>(null);
  const [failed, setFailed] = useState(false);
  // This tab's own morning: the tasks it goes through, while its answer streams in.
  const [pass, setPass] = useState<string[] | null>(null);
  // Why the morning stopped half way, when this tab saw it stop.
  const [stopped, setStopped] = useState<string | null>(null);
  const [busy, setBusy] = useState<Record<string, Busy>>({});
  // Answers that didn't go through (offline, Claude busy): each stays in its field, ready to send again.
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [giving, setGiving] = useState<Giving[]>([]);
  const [spend, setSpend] = useState<Spend | null>(null);
  const latest = useRef({ page, todayKey, notify, onTask, onSpent });
  latest.current = { page, todayKey, notify, onTask, onSpent };
  const say = useCallback((error: string) => {
    const text = troubleText(error, latest.current.page?.left ?? 0);
    if (text) latest.current.notify(text);
  }, []);

  // A read that was on its way when something newer arrived (an item, an answer) is dropped.
  const asked = useRef(0);
  const load = useCallback(async () => {
    const day = latest.current.todayKey;
    const n = ++asked.current;
    const r = await call<AgentDay>(`/api/agent?day=${day}`, "GET");
    if (n !== asked.current) return;
    if (!r.ok) {
      if (r.error !== "signed_out") setFailed(true);
      return;
    }
    // A morning followed from here has ended: the rows glide from the day's order into the report's.
    const was = latest.current.page;
    if (was?.day === day && was.run?.working && r.data.run?.endedAt) prepareFlip();
    setPage({ ...r.data, day });
    setFailed(false);
  }, []);
  useEffect(() => {
    if (on) void load();
  }, [on, load, todayKey]);
  // Back on the tab: what happened meanwhile (a morning elsewhere, tokens spent on the phone).
  useEffect(() => {
    if (!on) return;
    const back = () => {
      if (document.visibilityState === "visible") void load();
    };
    document.addEventListener("visibilitychange", back);
    return () => document.removeEventListener("visibilitychange", back);
  }, [on, load]);

  const putItem = useCallback((item: AgentItem) => {
    asked.current++;
    setPage((p) => p && { ...p, items: p.items.some((i) => i.taskId === item.taskId) ? p.items.map((i) => (i.taskId === item.taskId ? item : i)) : [...p.items, item] });
  }, []);
  const took = useCallback((tokens: number, left: number) => {
    setPage((p) => p && { ...p, left });
    if (tokens > 0) setSpend({ n: tokens, key: Date.now() });
    latest.current.onSpent();
  }, []);
  const settle = (id: string) => setBusy(({ [id]: _, ...rest }) => rest);

  // One request at a time for each task, in order: an edit sent just before Undo lands before it.
  const queue = useRef(new Map<string, Promise<unknown>>());
  const inTurn = useCallback(<T,>(taskId: string, send: () => Promise<T>) => {
    const next = (queue.current.get(taskId) ?? Promise.resolve()).then(send);
    queue.current.set(taskId, next);
    return next;
  }, []);

  /**
   * The agent goes through the day: its answer comes task by task, and the rows fill in as it does. `quiet` (the morning
   * starting by itself) says nothing when it can't start.
   */
  const running = useRef(false);
  const run = useCallback(
    async (quiet = false) => {
      const { page: was, todayKey: day } = latest.current;
      if (running.current || !was || was.day !== day) return;
      running.current = true;
      setStopped(null);
      try {
        let res: Response;
        try {
          res = await fetch("/api/agent/run", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ day, lang: getLang() }) });
        } catch {
          if (!quiet) say("offline");
          return;
        }
        if (res.status === 401) return window.location.reload();
        if (!res.ok || !res.body) {
          const body = (await res.json().catch(() => null)) as { error?: string } | null;
          const error = body?.error ?? "failed";
          // Done already, or under way elsewhere: the page shows it as it is.
          if (error === "ran") return void load();
          if (error === "empty") {
            // Nothing open today; from now on it goes through every morning all the same.
            setPage((p) => p && { ...p, auto: true });
            if (!quiet) latest.current.notify(tr("No open tasks today. From now on the agent goes through your day every morning."));
            return;
          }
          if (!quiet) say(error);
          if (error === "limit") void load();
          return;
        }
        setPage((p) => p && { ...p, auto: true });
        asked.current++;
        let ended = false;
        const take = (line: string) => {
          if (!line.trim()) return;
          let event: RunEvent;
          try {
            event = JSON.parse(line) as RunEvent;
          } catch {
            return;
          }
          if (event.type === "start") setPass(event.tasks);
          else if (event.type === "item") putItem(event.item);
          else if (event.type === "done") {
            ended = true;
            // The list as it was read gives way to the report: what needs the person first.
            prepareFlip();
            setPass(null);
            setPage((p) => p && { ...p, run: event.run });
            took((latest.current.page?.left ?? event.left) - event.left, event.left);
          } else {
            ended = true;
            setPass(null);
            setStopped(event.error);
            void load();
          }
        };
        const reader = res.body.getReader();
        const decoder = new TextDecoder();
        let buffer = "";
        try {
          for (;;) {
            const { value, done } = await reader.read();
            if (done) break;
            buffer += decoder.decode(value, { stream: true });
            for (let nl = buffer.indexOf("\n"); nl >= 0; nl = buffer.indexOf("\n")) {
              take(buffer.slice(0, nl));
              buffer = buffer.slice(nl + 1);
            }
          }
          take(buffer);
        } catch {
          // The connection dropped: the morning goes on on the server, and the page follows it there.
        }
        if (!ended) {
          setPass(null);
          void load();
        }
      } finally {
        running.current = false;
      }
    },
    [load, putItem, say, took],
  );

  // A morning under way elsewhere, or a request about a task from another tab or device, is looked at every few seconds
  // until it ends.
  const elsewhere = !pass && (!!page?.run?.working || !!page?.items.some((i) => i.working && !busy[i.taskId]));
  useEffect(() => {
    if (!elsewhere) return;
    const t = setTimeout(() => void load(), 2500);
    return () => clearTimeout(t);
  }, [elsewhere, page, load]);

  // The first open of the day: with every morning asked for, the agent goes through the day by itself, quietly. Only
  // then: every morning switched on later in the day starts nothing here (the sheet that switched it on starts today's).
  const tried = useRef<string | null>(null);
  useEffect(() => {
    if (!page || page.day !== todayKey || tried.current === todayKey || document.visibilityState !== "visible") return;
    tried.current = todayKey;
    if (page.ready && page.auto && !page.run && page.left >= page.need.morning) void run(true);
  }, [page, todayKey, run]);

  /** The person's answer to the agent's question: with it, the agent makes the thing itself (`quiet`: picked up again). */
  const answered = useRef(new Set<string>());
  const answer = useCallback(
    async (taskId: string, words: string, quiet = false): Promise<AgentItem | null> => {
      answered.current.add(taskId);
      setBusy((b) => ({ ...b, [taskId]: "answer" }));
      const r = await inTurn(taskId, () => call<{ item: AgentItem; tokens: number; left: number }>("/api/agent/answer", "POST", { taskId, answer: words, lang: getLang() }));
      settle(taskId);
      if (r.ok) {
        // Left to the person after all, the row goes down to the others.
        prepareFlip();
        putItem(r.data.item);
        took(r.data.tokens, r.data.left);
        setDrafts(({ [taskId]: _, ...rest }) => rest);
        return r.data.item;
      }
      const kept = keptItem(r.body);
      if (kept) {
        // Claude wouldn't help: the task goes down to the others, left to the person.
        if (kept.kind === "none") prepareFlip();
        putItem(kept);
      }
      // Kept for later (no tokens), or the task left to the person: the words are with the task. Anything else (offline,
      // Claude busy): they stay in the field, ready to send again.
      if (r.error !== "limit" && r.error !== "refused") setDrafts((d) => ({ ...d, [taskId]: words }));
      // Another tab or an earlier tap is on it: its result comes.
      if (quiet || r.error === "working") return null;
      // Too few tokens left: the answer waits on the server, and the agent picks it up once they start over.
      if (r.error === "limit") {
        const { time, tomorrow } = backAt();
        latest.current.notify(tomorrow ? tr("Saved. The agent picks it up tomorrow after {time}.", { time }) : tr("Saved. The agent picks it up after {time}.", { time }));
        void load();
      } else say(r.error);
      return null;
    },
    [inTurn, load, putItem, say, took],
  );

  // Answers that waited for tokens are picked up once there are enough again (once a visit, quietly).
  useEffect(() => {
    if (!page || page.day !== todayKey || !page.ready || pass) return;
    for (const i of page.items)
      if (i.kind === "ask" && i.answer && i.need <= page.left && !answered.current.has(i.taskId)) {
        answered.current.add(i.taskId);
        void answer(i.taskId, i.answer, true);
      }
  }, [page, todayKey, pass, answer]);

  /**
   * A change, in the person's own words, to what the agent made (`text`: the letter as they edited it). Says whether
   * the request went through: the result changed, or the toast says why not (it already reads that way, it needs the
   * web).
   */
  const change = useCallback(
    async (taskId: string, words: string, text?: string) => {
      setBusy((b) => ({ ...b, [taskId]: "change" }));
      const r = await inTurn(taskId, () =>
        call<{ item?: AgentItem; same?: true; web?: string; tokens: number; left: number }>("/api/agent/change", "POST", {
          taskId,
          words,
          ...(text === undefined ? {} : { text }),
          lang: getLang(),
        }),
      );
      settle(taskId);
      if (!r.ok) {
        const kept = keptItem(r.body);
        if (kept) putItem(kept);
        // Changed meanwhile, or being changed, elsewhere: the page shows it as it is.
        if (r.error === "changed") latest.current.notify(tr("It was changed elsewhere meanwhile. Try again."));
        else if (r.error !== "unchangeable" && r.error !== "working") say(r.error);
        if (r.error === "limit" || (!kept && r.error === "unchangeable")) void load();
        return false;
      }
      const { item, same, web, tokens, left } = r.data;
      took(tokens, left);
      if (item) putItem(item);
      else if (same) latest.current.notify(tr("It already reads that way."));
      else if (web) {
        const open = (href: string) => window.open(href, "_blank", "noopener,noreferrer");
        const link = claudeLink(web);
        if (!link.cut) latest.current.notify(tr("That needs the web"), { label: tr("Open in Claude"), run: () => open(link.href) });
        // Too long for a link: all of it is copied, then Claude opens with nothing asked yet, to paste it there.
        else
          latest.current.notify(tr("That needs the web, and it’s too long for a link. Copy it, then paste it in Claude."), {
            label: tr("Copy"),
            run: () =>
              void navigator.clipboard.writeText(web).then(
                () => latest.current.notify(tr("Copied"), { label: tr("Open in Claude"), run: () => open(claudeLink("").href) }),
                () => open(link.href),
              ),
          });
      }
      return true;
    },
    [inTurn, load, putItem, say, took],
  );

  /**
   * A task given to the agent (`id`: a new task's id, or the day's task with these words, for another go). The new task
   * joins the day and the agent goes through it at once. Answers with what it made, or null.
   */
  const give = useCallback(
    async (title: string, id: string): Promise<AgentItem | null> => {
      const day = latest.current.todayKey;
      setGiving((g) => [...g, { id, title }]);
      const r = await call<{ task: Task; item: AgentItem; tokens?: number; left?: number }>("/api/agent/give", "POST", { day, title, id, lang: getLang() });
      setGiving((g) => g.filter((x) => x.id !== id));
      if (r.ok) {
        // Another go for a task of the day's: its row goes to the end, where the new ones are.
        prepareFlip();
        latest.current.onTask(r.data.task);
        putItem(r.data.item);
        if (r.data.tokens !== undefined && r.data.left !== undefined) took(r.data.tokens, r.data.left);
        return r.data.item;
      }
      // Added, but the agent couldn't go through it: the task stays. Another tab or an earlier tap is on it: its result comes.
      const task = r.body?.task && typeof r.body.task === "object" ? (r.body.task as Task) : null;
      if (task) latest.current.onTask(task);
      const kept = keptItem(r.body);
      if (kept) putItem(kept);
      if (r.error === "done") latest.current.notify(tr("That one is already done."));
      else if (r.error !== "working") say(r.error);
      if (r.error === "limit" || r.error === "exists") void load();
      return null;
    },
    [load, putItem, say, took],
  );

  /**
   * What the person did with a result: its words edited, a call's questions ticked, the prompt opened in Claude (shown at
   * once), or a step back or forward through its changes (shown as the server has it).
   */
  const edit = useCallback(
    async (taskId: string, change: ItemChange) => {
      if (!change.step) {
        asked.current++;
        const at = new Date().toISOString();
        // On the item as it is now: two changes made at once (the words saved, then the prompt opened) both stay.
        const apply = (i: AgentItem): AgentItem => ({
          ...i,
          ...(change.text === undefined ? {} : { body: { ...i.body, text: change.text } }),
          ...(change.ticks ? { ticks: change.ticks } : {}),
          ...(change.opened ? { openedAt: i.openedAt ?? at } : {}),
        });
        setPage((p) => p && { ...p, items: p.items.map((i) => (i.taskId === taskId ? apply(i) : i)) });
      }
      const r = await inTurn(taskId, () => call<{ item: AgentItem }>(`/api/agent/items/${taskId}`, "PATCH", change));
      if (r.ok) {
        const { need } = r.data.item;
        // An edit is on the page already; what one more request about the item needs comes back with it.
        if (change.step) putItem(r.data.item);
        else setPage((p) => p && { ...p, items: p.items.map((i) => (i.taskId === taskId ? { ...i, need } : i)) });
        return;
      }
      const kept = keptItem(r.body);
      if (kept) putItem(kept);
      else say(r.error);
    },
    [inTurn, putItem, say],
  );

  /** The agent's settings: every morning, and what it should know. */
  const settings = useCallback(
    async (next: { auto?: boolean; notes?: string }) => {
      setPage((p) => p && { ...p, ...next });
      const r = await call<{ auto: boolean; notes: string }>("/api/agent", "PATCH", next);
      if (r.ok) {
        setPage((p) => p && { ...p, ...r.data });
        // The agent reads what it should know with every request: what each one needs follows.
        if (next.notes !== undefined) void load();
      } else {
        say(r.error);
        void load();
      }
    },
    [load, say],
  );

  const today = page?.day === todayKey ? page : null;
  return {
    /** Today's page; null until it has come. */
    page: today,
    failed: failed && !today,
    pass,
    stopped,
    busy,
    drafts,
    giving,
    spend,
    /** The agent is going through the day, here or elsewhere. */
    working: !!pass || !!today?.run?.working,
    /** Too few tokens left today to give the agent a task. */
    spent: !!today && today.left < today.need.task,
    load,
    run,
    answer,
    change,
    give,
    edit,
    settings,
  };
}

export type Agent = ReturnType<typeof useAgent>;
