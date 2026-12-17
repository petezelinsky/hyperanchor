"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { claudeLink, type ItemChange, type RunEvent } from "@/lib/agent";
import { allowanceResets } from "@/lib/allowance";
import { formatTime, ymd } from "@/lib/dates";
import { getLang, tr } from "@/lib/i18n";
import type { AgentDay, AgentItem, AgentRun, Task } from "@/lib/types";
import { prepareFlip } from "../motion";
import type { AiGate } from "../AiConsent";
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

/** The agent's question waits for the person: no answer yet, or one kept for later that today's tokens now cover. */
export const asksYou = (item: AgentItem, left: number) => item.kind === "ask" && !item.working && !(item.answer && item.need > left);

/**
 * A request to the agent: what came back, or what went wrong in the server's word (`offline` when nothing came back,
 * `status` 0).
 */
type Reply<T> = { ok: true; data: T } | { ok: false; error: string; status: number; body: Record<string, unknown> | null };

async function call<T>(url: string, method: string, body?: unknown): Promise<Reply<T>> {
  let res: Response;
  try {
    res = await fetch(url, body === undefined ? { method } : { method, headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  } catch {
    return { ok: false, error: "offline", status: 0, body: null };
  }
  // Signed out meanwhile: back to the sign-in screen.
  if (res.status === 401) {
    window.location.reload();
    return { ok: false, error: "signed_out", status: 401, body: null };
  }
  const data = (await res.json().catch(() => null)) as Record<string, unknown> | null;
  if (res.ok && data) return { ok: true, data: data as T };
  return { ok: false, error: typeof data?.error === "string" ? data.error : "failed", status: res.status, body: data };
}

/** An item the server sent back with an error (what it kept), if it did. */
const keptItem = (body: Record<string, unknown> | null) => (body?.item && typeof body.item === "object" ? (body.item as AgentItem) : null);

/** What the person changed in a result, and in the settings, that the server hasn't confirmed yet. */
type Edit = Omit<ItemChange, "step">;
type Settings = { auto?: boolean; notes?: string };
type Unsent = { items: Record<string, Edit>; settings: Settings };

/** An item with the person's edits on it. */
const edited = (i: AgentItem, e: Edit, at: string): AgentItem => ({
  ...i,
  ...(e.text === undefined ? {} : { body: { ...i.body, text: e.text } }),
  ...(e.ticks ? { ticks: e.ticks } : {}),
  ...(e.opened ? { openedAt: i.openedAt ?? at } : {}),
});

/**
 * Changes waiting for the server, kept in this browser (localStorage, or memory where storage isn't available), as the
 * Tasks page keeps its own: made offline, they are sent once the network is back, or with the next load, even after a
 * reload.
 */
function unsentBox(key: string) {
  let memory: Unsent | null = null;
  const read = (): Unsent => {
    if (memory) return memory;
    try {
      const kept = JSON.parse(localStorage.getItem(key) ?? "null") as Partial<Unsent> | null;
      return { items: kept?.items ?? {}, settings: kept?.settings ?? {} };
    } catch {
      return (memory = { items: {}, settings: {} });
    }
  };
  const write = (u: Unsent) => {
    if (!memory)
      try {
        if (Object.keys(u.items).length || Object.keys(u.settings).length) localStorage.setItem(key, JSON.stringify(u));
        else localStorage.removeItem(key);
        return;
      } catch {}
    memory = u;
  };
  return { read, write };
}

/** A failed request worth sending again by itself: no network, signed out (the page reloads), or trouble on the server. */
const later = (status: number) => status === 0 || status === 401 || status >= 500;

/** The settings' own turn among the requests (the tasks' are by their ids). */
const SETTINGS = "settings";

/**
 * The agent, for today: its page (the settings, the morning, what it made, today's tokens) and everything the person can
 * ask of it. It lives with the app, not the page: the first open of the day goes through the day by itself (when the
 * person asked for every morning), whatever page is on screen, and the sidebar shows the agent at work and the questions
 * that wait. A morning under way elsewhere (another tab, the phone, or one this page left) is followed until it ends.
 */
export function useAgent({
  on,
  account,
  todayKey,
  notify,
  onTask,
  onSpent,
  gate,
}: {
  /** The server can reach Claude: without it there is no agent, and nothing is asked. */
  on: boolean;
  /** Whether the person allowed the AI (AiConsent): until they do, nothing goes to Claude, and each action asks first. */
  gate: AiGate;
  /** Whose changes wait in this browser. */
  account: string;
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
  // What screen readers hear (the page's one live region): the morning starting and ending, each action's result.
  const [news, setNews] = useState("");
  const latest = useRef({ page, todayKey, notify, onTask, onSpent });
  latest.current = { page, todayKey, notify, onTask, onSpent };
  const say = useCallback((error: string) => {
    const text = troubleText(error, latest.current.page?.left ?? 0);
    if (text) latest.current.notify(text);
  }, []);
  /** Said to screen readers (the same words twice are said twice: a no-break space tells them apart). */
  const tell = useCallback((text: string) => setNews((n) => (n === text ? `${text}\u00a0` : text)), []);

  const unsent = useMemo(() => unsentBox(`hyperanchor:agent-outbox:${account}`), [account]);
  /** The server's page with what the person changed on top (newer, still on its way). */
  const withUnsent = useCallback(
    (day: AgentDay): AgentDay => {
      const u = unsent.read();
      const at = new Date().toISOString();
      return { ...day, ...u.settings, items: day.items.map((i) => (u.items[i.taskId] ? edited(i, u.items[i.taskId], at) : i)) };
    },
    [unsent],
  );
  // Loading the page and sending what waits, as they are now (each needs the other).
  const self = useRef({ load: async () => {}, flush: () => {} });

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
    setPage({ ...withUnsent(r.data), day });
    setFailed(false);
    // The server is there: what waited for it goes now.
    self.current.flush();
  }, [withUnsent]);
  useEffect(() => {
    if (on) void load();
  }, [on, load, todayKey]);

  // A chance for the morning to start by itself: the page opened, or the person back on the tab (never the clock alone).
  const chance = useRef(true);
  // Back on the tab: what happened meanwhile (a morning elsewhere, tokens spent on the phone). Back online: the same, and
  // what waited for the network goes.
  useEffect(() => {
    if (!on) return;
    const back = () => {
      if (document.visibilityState !== "visible") return;
      chance.current = true;
      void load();
    };
    const online = () => void load();
    document.addEventListener("visibilitychange", back);
    window.addEventListener("online", online);
    return () => {
      document.removeEventListener("visibilitychange", back);
      window.removeEventListener("online", online);
    };
  }, [on, load]);

  const putItem = useCallback((item: AgentItem, add = true) => {
    asked.current++;
    setPage((p) => {
      if (!p) return p;
      if (p.items.some((i) => i.taskId === item.taskId)) return { ...p, items: p.items.map((i) => (i.taskId === item.taskId ? item : i)) };
      return add ? { ...p, items: [...p.items, item] } : p;
    });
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

  // Changes that couldn't be saved yet are said once, until one goes through; trouble on the server is tried again soon.
  const told = useRef(false);
  const retry = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(retry.current), []);
  const unsaved = useCallback((status: number) => {
    if (status === 401) return;
    if (status) {
      clearTimeout(retry.current);
      retry.current = setTimeout(() => self.current.flush(), 15_000);
    }
    if (told.current) return;
    told.current = true;
    latest.current.notify(status ? tr("Couldn’t save your changes. They’ll be sent again in a moment.") : tr("You’re offline. Your changes will save when you’re back."));
  }, []);

  /** Sends a task's edits that wait (all of them, as they are now), unless an earlier request took them. */
  const sendEdits = useCallback(
    (taskId: string) =>
      inTurn(taskId, async () => {
        const sent = unsent.read().items[taskId];
        if (!sent) return;
        const r = await call<{ item: AgentItem }>(`/api/agent/items/${taskId}`, "PATCH", sent);
        if (!r.ok && later(r.status)) return unsaved(r.status);
        // Taken, or refused for good (the result is gone, or changed into something else elsewhere): it waits no more,
        // but what the person changed since stays.
        const u = unsent.read();
        const now = u.items[taskId];
        if (now) {
          const rest: Edit = { ...now };
          if (sent.text !== undefined && rest.text === sent.text) delete rest.text;
          if (sent.ticks && JSON.stringify(rest.ticks) === JSON.stringify(sent.ticks)) delete rest.ticks;
          if (sent.opened) delete rest.opened;
          const { [taskId]: _, ...others } = u.items;
          unsent.write({ ...u, items: Object.keys(rest).length ? { ...others, [taskId]: rest } : others });
        }
        if (r.ok) {
          told.current = false;
          const { need } = r.data.item;
          // The edit is on the page already; what one more request about the item needs comes back with it.
          setPage((p) => p && { ...p, items: p.items.map((i) => (i.taskId === taskId ? { ...i, need } : i)) });
          return;
        }
        const kept = keptItem(r.body);
        if (kept) putItem(kept);
        // Gone with its task.
        else if (r.status === 404) setPage((p) => p && { ...p, items: p.items.filter((i) => i.taskId !== taskId) });
        else say(r.error);
      }),
    [inTurn, putItem, say, unsaved, unsent],
  );

  /** Sends the settings that wait, unless an earlier request took them. */
  const sendSettings = useCallback(
    () =>
      inTurn(SETTINGS, async () => {
        const sent = unsent.read().settings;
        if (!Object.keys(sent).length) return;
        const r = await call<{ auto: boolean; notes: string }>("/api/agent", "PATCH", sent);
        if (!r.ok && later(r.status)) return unsaved(r.status);
        const u = unsent.read();
        const rest: Settings = { ...u.settings };
        if (rest.auto === sent.auto) delete rest.auto;
        if (rest.notes === sent.notes) delete rest.notes;
        unsent.write({ ...u, settings: rest });
        if (r.ok) {
          told.current = false;
          setPage((p) => p && { ...p, ...r.data, ...rest });
          // The agent reads what it should know with every request: what each one needs follows.
          if (sent.notes !== undefined) void self.current.load();
          return;
        }
        say(r.error);
        void self.current.load();
      }),
    [inTurn, say, unsaved, unsent],
  );

  const flush = useCallback(() => {
    const u = unsent.read();
    for (const taskId of Object.keys(u.items)) void sendEdits(taskId);
    if (Object.keys(u.settings).length) void sendSettings();
  }, [sendEdits, sendSettings, unsent]);
  self.current = { load, flush };

  /**
   * The agent goes through the day: its answer comes task by task, and the rows fill in as it does. `quiet` (the morning
   * starting by itself) says nothing when it can't start. True when it started (here, or before elsewhere); null when
   * this page's own request for it is on its way already.
   */
  const running = useRef(false);
  const run = useCallback(
    async (quiet = false): Promise<boolean | null> => {
      const { page: was, todayKey: day } = latest.current;
      if (running.current) return null;
      if (!was || was.day !== day) return false;
      running.current = true;
      setStopped(null);
      try {
        let res: Response;
        try {
          res = await fetch("/api/agent/run", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ day, lang: getLang() }) });
        } catch {
          if (!quiet) say("offline");
          return false;
        }
        if (res.status === 401) {
          window.location.reload();
          return false;
        }
        if (!res.ok || !res.body) {
          const body = (await res.json().catch(() => null)) as { error?: string } | null;
          const error = body?.error ?? "failed";
          // Done already, or under way elsewhere: the page shows it as it is.
          if (error === "ran") {
            void load();
            return true;
          }
          if (error === "empty") {
            // Nothing open today; from now on it goes through every morning all the same.
            setPage((p) => p && { ...p, auto: true });
            if (!quiet) latest.current.notify(tr("No open tasks today. The agent will go through your day every morning."));
            return false;
          }
          if (!quiet) say(error);
          if (error === "limit") void load();
          return false;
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
          if (event.type === "start") {
            setPass(event.tasks);
            // The morning is under way on the server: should its answer break off, the page goes on following it there.
            const at = new Date().toISOString();
            setPage((p) => {
              if (!p) return p;
              const now: AgentRun = p.run ?? { day: p.day, startedAt: at, endedAt: null, working: true, seen: 0, started: 0, tokens: 0 };
              return { ...p, run: { ...now, working: true } };
            });
          } else if (event.type === "item") putItem(event.item);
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
        return true;
      } finally {
        running.current = false;
      }
    },
    [load, putItem, say, took],
  );

  // A morning under way elsewhere (or this page's own, after its answer broke off), or a request about a task from
  // another tab or device, is looked at every few seconds until it ends.
  const elsewhere = !pass && (!!page?.run?.working || !!page?.items.some((i) => i.working && !busy[i.taskId]));
  useEffect(() => {
    if (!elsewhere) return;
    const t = setTimeout(() => void load(), 2500);
    return () => clearTimeout(t);
  }, [elsewhere, page, load]);

  // With every morning asked for, the agent goes through the day by itself, quietly, when the page is opened or the
  // person comes back to it (not when the clock passes midnight in an open tab): once a day, when it starts.
  const tried = useRef<string | null>(null);
  useEffect(() => {
    if (!page || page.day !== todayKey || !chance.current || document.visibilityState !== "visible") return;
    chance.current = false;
    if (tried.current === todayKey || !gate.allowed || !page.ready || !page.auto || page.run || !page.need.morning || page.left < page.need.morning) return;
    void run(true).then((started) => {
      if (started) tried.current = todayKey;
    });
  }, [page, todayKey, run, gate.allowed]);

  // Answers on their way, or through, by task: each is sent once.
  const sent = useRef(new Map<string, string>());
  /** The person's answer to the agent's question: with it, the agent makes the thing itself (`quiet`: one that waited). */
  const answer = useCallback(
    async (taskId: string, words: string, quiet = false): Promise<AgentItem | null> => {
      sent.current.set(taskId, words);
      setBusy((b) => ({ ...b, [taskId]: "answer" }));
      const r = await inTurn(taskId, () => call<{ item: AgentItem; tokens: number; left: number }>("/api/agent/answer", "POST", { taskId, answer: words, lang: getLang() }));
      settle(taskId);
      // Sent: it waits here no more (the next load says whether it still waits on the server).
      setPage((p) => p && { ...p, waiting: p.waiting.filter((w) => w.taskId !== taskId) });
      if (r.ok) {
        // Left to the person after all, the row goes down to the others.
        prepareFlip();
        // One that waited may be for a task of another day: it isn't on this page.
        putItem(r.data.item, !quiet);
        took(r.data.tokens, r.data.left);
        setDrafts(({ [taskId]: _, ...rest }) => rest);
        return r.data.item;
      }
      sent.current.delete(taskId);
      const kept = keptItem(r.body);
      if (kept) {
        // Claude wouldn't help: the task goes down to the others, left to the person.
        if (kept.kind === "none") prepareFlip();
        putItem(kept, !quiet);
      }
      // Kept for later (no tokens), or the task left to the person: the words are with the task. Anything else (offline,
      // Claude busy): they stay in the field, ready to send again.
      if (r.error !== "limit" && r.error !== "refused") setDrafts((d) => ({ ...d, [taskId]: words }));
      // Another tab or an earlier tap is on it: its result comes.
      if (r.error === "working") return null;
      // Too few tokens left (spent meanwhile, for one that waited): the answer waits on the server, and the agent picks
      // it up once they start over. One that waited says nothing of its own.
      if (r.error === "limit") {
        if (!quiet) {
          const { time, tomorrow } = backAt();
          latest.current.notify(tomorrow ? tr("Saved. The agent picks it up tomorrow after {time}.", { time }) : tr("Saved. The agent picks it up after {time}.", { time }));
        }
        void load();
      } else if (!quiet) say(r.error);
      return null;
    },
    [inTurn, load, putItem, say, took],
  );

  // Answers that waited for tokens go to the agent once today's tokens cover what each needs, one at a time, whatever
  // day their task is on.
  useEffect(() => {
    if (!gate.allowed || !page || page.day !== todayKey || !page.ready || pass || Object.keys(busy).length) return;
    const next = page.waiting.find((w) => w.need <= page.left && sent.current.get(w.taskId) !== w.answer);
    if (next) void answer(next.taskId, next.answer, true);
  }, [page, todayKey, pass, busy, answer, gate.allowed]);
  // The tokens start over at midnight UTC: an open page short of them looks again then, for what waited.
  const short = !!page && (page.left < page.need.task || page.waiting.some((w) => w.need > page.left));
  useEffect(() => {
    if (!on || !short) return;
    const t = setTimeout(() => void load(), Math.min(allowanceResets().getTime() - Date.now() + 5000, 86_400_000));
    return () => clearTimeout(t);
  }, [on, short, load]);

  /**
   * A change, in the person's own words, to what the agent made (`text`: the letter as they edited it). The result as
   * changed; true when the request went through without changing it (the toast says why: it already reads that way, it
   * needs the web); false when it didn't go through.
   */
  const change = useCallback(
    async (taskId: string, words: string, text?: string): Promise<AgentItem | boolean> => {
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
      if (item) {
        putItem(item);
        return item;
      }
      if (same) latest.current.notify(tr("It already reads that way."));
      else if (web) {
        const open = (href: string) => window.open(href, "_blank", "noopener,noreferrer");
        const link = claudeLink(web);
        if (!link.cut) latest.current.notify(tr("That needs the web"), { label: tr("Open in Claude"), run: () => open(link.href) });
        // Too long for a link: all of it is copied, then Claude opens with nothing asked yet, to paste it there.
        else
          latest.current.notify(tr("That needs the web. Copy it, then paste it in Claude."), {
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
   * joins the day and the agent goes through it at once. Answers with what it made, or with what went wrong.
   */
  const give = useCallback(
    async (title: string, id: string): Promise<AgentItem | string> => {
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
      else if (r.error === "limit" && task) {
        // In the day, unread: it can be given to the agent again once the tokens start over.
        const { time, tomorrow } = backAt();
        latest.current.notify(
          tomorrow
            ? tr("Added to today. Give it to the agent again tomorrow after {time}.", { time })
            : tr("Added to today. Give it to the agent again after {time}.", { time }),
        );
      } else if (r.error !== "working") say(r.error);
      if (r.error === "limit" || r.error === "exists") void load();
      return r.error;
    },
    [load, putItem, say, took],
  );

  /**
   * What the person did with a result: its words edited, a call's questions ticked, the prompt opened in Claude (shown at
   * once, and kept in this browser until the server has it), or a step back or forward through its changes (shown as
   * the server has it).
   */
  const edit = useCallback(
    async (taskId: string, change: ItemChange) => {
      if (change.step) {
        const r = await inTurn(taskId, () => call<{ item: AgentItem }>(`/api/agent/items/${taskId}`, "PATCH", { step: change.step }));
        if (r.ok) return putItem(r.data.item);
        const kept = keptItem(r.body);
        if (kept) putItem(kept);
        else say(r.error);
        return;
      }
      const { step: _, ...e } = change;
      asked.current++;
      // On the item as it is now: two changes made at once (the words saved, then the prompt opened) both stay.
      const at = new Date().toISOString();
      setPage((p) => p && { ...p, items: p.items.map((i) => (i.taskId === taskId ? edited(i, e, at) : i)) });
      const u = unsent.read();
      unsent.write({ ...u, items: { ...u.items, [taskId]: { ...u.items[taskId], ...e } } });
      await sendEdits(taskId);
    },
    [inTurn, putItem, say, sendEdits, unsent],
  );

  /** The agent's settings: every morning, and what it should know (kept in this browser until the server has them). */
  const settings = useCallback(
    async (next: Settings) => {
      setPage((p) => p && { ...p, ...next });
      const u = unsent.read();
      unsent.write({ ...u, settings: { ...u.settings, ...next } });
      await sendSettings();
    },
    [sendSettings, unsent],
  );

  // Nothing goes to Claude before the person allows the AI: the morning, an answer, a change, a task given and "every
  // morning" ask first (the AI question), then carry on with what was asked; not allowed, they do nothing.
  const asking = <A extends unknown[], R>(send: (...args: A) => Promise<R>, no: R) =>
    (...args: A): Promise<R> => {
      if (gate.allowed) return send(...args);
      gate.ask(() => void send(...args));
      return Promise.resolve(no);
    };
  const settingsAsking = (next: Settings) =>
    next.auto && !gate.allowed ? (gate.ask(() => void settings(next)), Promise.resolve()) : settings(next);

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
    /** What screen readers last heard from the agent. */
    news,
    tell,
    /** The agent is going through the day, here or elsewhere. */
    working: !!pass || !!today?.run?.working,
    /** Too few tokens left today to give the agent a task. */
    spent: !!today && today.left < today.need.task,
    load,
    run: asking(run, null),
    answer: asking(answer, null),
    change: asking(change, false),
    give: asking(give, "ask"),
    edit,
    settings: settingsAsking,
  };
}

export type Agent = ReturnType<typeof useAgent>;
