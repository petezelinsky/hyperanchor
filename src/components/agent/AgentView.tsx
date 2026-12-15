"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { MORNING_ABOUT } from "@/lib/agent";
import { num, tr, trn } from "@/lib/i18n";
import { sameTitle } from "@/lib/sizes";
import type { AgentItem, Task } from "@/lib/types";
import { TITLE_MAX } from "@/lib/validate";
import { PlusIcon, SlidersIcon } from "../icons";
import { FoldRow } from "../table/TaskTable";
import type { TableActions } from "../table/types";
import type { Notify } from "../useTasks";
import { Accordion, Button, Kbd } from "../ui";
import { AgentRow, PendingRow, PlainRow, saidOf } from "./AgentRow";
import { spentText, troubleText, type Agent } from "./useAgent";

/*
 * The Agent page: it starts your day, you finish it. Every morning (once the person asked for it) the agent goes through
 * the day's open tasks and starts the ones it can. The page is the day's column, as in Tasks: a sentence on the morning,
 * then the tasks the agent has something for (what needs the person first), the line to give it one more, and folded
 * away, the tasks it left to the person and the ones done.
 */

/** The page's one big button: the first morning, and a morning that stopped half way. */
const GO = "h-[34px]! rounded-[10px]! px-[15px]!";

/** Where a result goes in the morning's list: a question for the person first, a job for Claude on the web last. */
const rank = (i: AgentItem) => (i.question ? 0 : i.kind === "web" ? 2 : 1);

export function AgentView({
  agent,
  tasks,
  ready,
  settling,
  actions,
  notify,
}: {
  agent: Agent;
  /** Today's tasks, in the day's own order. */
  tasks: Task[];
  /** Today's tasks have come. */
  ready: boolean;
  /** Tasks just ticked off, still in their place for a moment. */
  settling: string[];
  actions: TableActions;
  notify: Notify;
}) {
  const { page, tell } = agent;
  const head = useRef<HTMLHeadingElement>(null);
  const leftFold = useRef<HTMLDivElement>(null);
  // Go through my day, or Go on: the button goes as the morning starts, and the focus goes to what replaces it.
  const toHead = useRef(false);
  // One result open at a time; the agent's questions stay open (with their fields) unless folded away.
  const [openId, setOpenId] = useState<string | null>(null);
  const [folded, setFolded] = useState<ReadonlySet<string>>(() => new Set());
  const [leftOpen, setLeftOpen] = useState(false);
  const [doneOpen, setDoneOpen] = useState(false);
  const items = useMemo(() => new Map((page?.items ?? []).map((i) => [i.taskId, i])), [page]);

  const running = agent.working;
  // What the page says of the morning, in words: its heading, and the line under it.
  let said: { head: string; sub: string | null } | null = null;
  if (page && ready && !running && page.run) {
    const run = page.run;
    if (run.endedAt) said = { head: endedHead(run.seen, run.started), sub: endedSub(agent, run.tokens, page.left, page.limit) };
    else said = { head: tr("The agent stopped half way"), sub: stoppedWhy(agent, page.left, page.need.morning) };
  }
  const closing = said && [said.head, said.sub].filter(Boolean).join(". ");
  // Screen readers hear the morning start and end (not each task: the list says it is busy while it fills).
  const wasRunning = useRef(running);
  useEffect(() => {
    if (wasRunning.current === running) return;
    wasRunning.current = running;
    if (running) tell(tr("Going through your day…"));
    else if (closing) tell(closing);
  }, [running, closing, tell]);
  useEffect(() => {
    if (!running || !toHead.current) return;
    toHead.current = false;
    head.current?.focus({ preventScroll: true });
  }, [running]);

  if (!page || !ready) {
    if (!agent.failed) return null;
    return (
      <div className="ag">
        <div className="ag-st">
          <p className="ag-st-lead">{tr("The agent didn’t load. Check your connection and try again.")}</p>
          <div className="ag-st-go">
            <Button onClick={() => void agent.load()}>{tr("Try again")}</Button>
          </div>
        </div>
      </div>
    );
  }

  const run = page.run;
  const ended = !running && !!run?.endedAt;
  const giving = new Set(agent.giving.map((g) => g.id));
  const finished = (t: Task) => t.done && !settling.includes(t.id);
  const open = tasks.filter((t) => !finished(t));
  const done = tasks.filter(finished);
  // A task given to the agent in another tab or on another device shows here while the agent reads it.
  const made = (t: Task) => {
    const i = items.get(t.id);
    return !!i && (i.kind !== "none" || i.working);
  };

  // While the agent goes through the day the rows keep the day's order and fill in one by one. After it, what it made
  // comes first (the morning's by what needs the person, then the tasks given to it since, in turn); the tasks it left
  // stay folded away; a task it hasn't seen waits in the list for the morning (or, the morning over, is the person's).
  let main = open;
  let left: Task[] = [];
  if (!running) {
    const order = new Map(tasks.map((t, i) => [t.id, i]));
    const end = run?.endedAt ?? null;
    const morning = (i: AgentItem) => !end || i.createdAt <= end;
    const mine = open
      .filter((t) => made(t) && !giving.has(t.id))
      .sort((a, b) => {
        const x = items.get(a.id)!;
        const y = items.get(b.id)!;
        if (morning(x) !== morning(y)) return morning(x) ? -1 : 1;
        if (morning(x)) return rank(x) - rank(y) || order.get(a.id)! - order.get(b.id)!;
        return x.createdAt < y.createdAt ? -1 : x.createdAt > y.createdAt ? 1 : 0;
      });
    const rest = open.filter((t) => !made(t) && !giving.has(t.id));
    const unseen = rest.filter((t) => !items.has(t.id));
    left = rest.filter((t) => items.has(t.id) || ended);
    main = [...mine, ...open.filter((t) => giving.has(t.id)), ...(ended ? [] : unseen)];
  }
  const pending = agent.giving.filter((g) => !tasks.some((t) => t.id === g.id));

  // The task the morning is reading now: the first of its tasks without a result yet.
  const pass = agent.pass ?? open.filter((t) => !items.has(t.id)).map((t) => t.id);
  const reading = running ? (pass.find((id) => !items.has(id)) ?? null) : null;

  const isOpen = (t: Task) => (items.get(t.id)?.kind === "ask" ? !folded.has(t.id) : openId === t.id);
  const toggle = (t: Task) => {
    if (items.get(t.id)?.kind !== "ask") return setOpenId((o) => (o === t.id ? null : t.id));
    setFolded((f) => {
      const next = new Set(f);
      if (!next.delete(t.id)) next.add(t.id);
      return next;
    });
  };
  /** What the agent made, opened; left to the person after all, it says so (the row goes down to the others). */
  const show = (item: AgentItem) => {
    if (item.kind === "none") notify(tr("Nothing the agent can start here. It’s under Left to you."));
    else if (item.kind !== "ask") setOpenId(item.taskId);
    else
      setFolded((f) => {
        const next = new Set(f);
        return next.delete(item.taskId) ? next : f;
      });
  };
  /** What the agent made, said to screen readers (left to the person, the toast says so). */
  const tellMade = (task: Pick<Task, "title" | "parts">, item: AgentItem) => {
    if (item.kind !== "none") tell(saidOf(task, item, page.left));
  };
  /**
   * After an answer the form goes (the result takes its place, or the task goes down to those left to the person): when
   * the focus went with it, it goes to the row's main button, or to the fold the task went to. A frame later, once the
   * page shows it.
   */
  const refocus = (taskId: string) =>
    requestAnimationFrame(() =>
      requestAnimationFrame(() => {
        if (document.activeElement && document.activeElement !== document.body) return;
        const row = document.querySelector<HTMLElement>(`li[data-flip="${CSS.escape(taskId)}"] button.ag-main`);
        (row ?? leftFold.current?.querySelector<HTMLElement>("button"))?.focus({ preventScroll: true });
      }),
    );
  const answer = async (task: Task, words: string) => {
    const item = await agent.answer(task.id, words);
    if (item) {
      show(item);
      tellMade(task, item);
    }
    refocus(task.id);
  };
  /**
   * A task for the agent: a new one joins the day; the day's own task by these words gets another go, or opens. True
   * when the words are taken (they come back to the line when nothing came of them).
   */
  const give = async (title: string) => {
    const same = [...tasks].sort((a, b) => (a.createdAt < b.createdAt ? -1 : 1)).find((t) => sameTitle(t.title) === sameTitle(title));
    if (same?.done) {
      notify(tr("That one is already done."));
      return true;
    }
    const had = same && items.get(same.id);
    if (had && had.kind !== "none") {
      show(had);
      return true;
    }
    const got = await agent.give(title, same?.id ?? crypto.randomUUID());
    // Done already, or on its way from another tab: nothing to try again.
    if (typeof got === "string") return got === "done" || got === "working";
    show(got);
    tellMade({ title }, got);
    return true;
  };
  const go = async () => {
    toHead.current = true;
    // It didn't start (offline, say): the button stays, and so does the focus.
    if ((await agent.run()) === false) toHead.current = false;
  };

  // The morning is offered while today's tokens cover one more of its tasks (it goes through as many as they cover).
  const spentMorning = page.left < page.need.morning;
  let status: React.ReactNode;
  if (running) {
    // Its own morning counts the tasks it took; one under way elsewhere, those it has seen and those still waiting.
    const n = Math.max(1, agent.pass ? agent.pass.length : (run?.seen ?? 0) + pass.length);
    const i = agent.pass && reading ? agent.pass.indexOf(reading) + 1 : Math.min(n, agent.pass ? n : (run?.seen ?? 0) + 1);
    const title = tasks.find((t) => t.id === reading)?.title;
    const of = { i: num(i), n: num(n) };
    status = (
      <>
        <h2 ref={head} tabIndex={-1}>
          {tr("Going through your day…")}
        </h2>
        <p className="ag-st-sub" data-line="">
          <span className="ag-pulse">{title ? tr("Task {i} of {n} · {title}", { ...of, title }) : tr("Task {i} of {n}", of)}</span>
        </p>
      </>
    );
  } else if (run?.endedAt && said) {
    status = (
      <>
        <h2 ref={head} tabIndex={-1}>
          {said.head}
        </h2>
        <p className="ag-st-sub">{said.sub}</p>
      </>
    );
  } else if (run && said) {
    status = (
      <>
        <h2 ref={head} tabIndex={-1}>
          {said.head}
        </h2>
        {said.sub && <p className="ag-st-sub">{said.sub}</p>}
        <div className="ag-st-go">
          <Button variant="primary" className={GO} disabled={spentMorning} onClick={() => void go()}>
            {tr("Go on")}
          </Button>
        </div>
      </>
    );
  } else {
    status = (
      <>
        <h2 ref={head} tabIndex={-1}>
          {tr("Let the agent start your day")}
        </h2>
        <p className="ag-st-lead">
          {tr(
            "Every morning, when you first open Hyperanchor, the agent goes through your tasks for the day and starts the ones it can: it drafts the letter, suggests parts for a big task, lists what to ask on a call. When it knows too little, it asks one question. It never sends, buys or books anything.",
          )}
        </p>
        <div className="ag-st-go">
          <Button variant="primary" className={GO} disabled={spentMorning} onClick={() => void go()}>
            {tr("Go through my day")}
          </Button>
          <p className="ag-st-note">
            {spentMorning
              ? spentText(page.left)
              : page.auto
                ? tr("A morning takes about {n} of your {limit} tokens.", { n: num(MORNING_ABOUT), limit: num(page.limit) })
                : tr("Today, then every morning. A morning takes about {n} of your {limit} tokens.", { n: num(MORNING_ABOUT), limit: num(page.limit) })}
          </p>
        </div>
      </>
    );
  }

  const empty = main.length + pending.length > 0 ? null : !tasks.length ? tr("Nothing planned for today.") : !open.length ? tr("All done for today.") : null;
  return (
    <div className="ag">
      <div className="ag-st">{status}</div>
      {/* The page's one live region: empty at rest. */}
      <p className="sr-only" role="status">
        {agent.news}
      </p>
      {empty ? (
        <p className="ag-empty">{empty}</p>
      ) : (
        <ul className="ag-rows" aria-label={tr("Today’s tasks")} aria-busy={running || undefined}>
          {main.map((t) => {
            const item = items.get(t.id) ?? null;
            return (
              <AgentRow
                key={t.id}
                task={t}
                item={item}
                reading={t.id === reading || giving.has(t.id)}
                running={running}
                busy={agent.busy[t.id]}
                left={page.left}
                open={isOpen(t)}
                onToggle={() => toggle(t)}
                onAnswer={(words) => void answer(t, words)}
                agent={agent}
                actions={actions}
              />
            );
          })}
          {pending.map((g) => (
            <PendingRow key={g.id} id={g.id} title={g.title} />
          ))}
        </ul>
      )}
      {ended && !agent.spent && <GiveLine onGive={give} />}
      {left.length > 0 && (
        <Fold
          ref={leftFold}
          label={tr("Left to you")}
          list={tr("Tasks the agent left to you")}
          open={leftOpen}
          onToggle={() => setLeftOpen((o) => !o)}
          tasks={left}
          actions={actions}
        />
      )}
      {done.length > 0 && <Fold label={tr("Done")} list={tr("Tasks you have done")} open={doneOpen} onToggle={() => setDoneOpen((o) => !o)} tasks={done} actions={actions} />}
    </div>
  );
}

/** The morning's report, in a sentence: how many of the day's tasks the agent went through, and how many it started. */
function endedHead(n: number, k: number) {
  if (n <= 1) return k ? tr("This morning the agent started your task") : tr("This morning the agent went through your task");
  return k
    ? trn(n, "This morning the agent started {k} of your {n} task", "This morning the agent started {k} of your {n} tasks", { k: num(k) })
    : trn(n, "This morning the agent went through your {n} task", "This morning the agent went through your {n} tasks");
}

/** Under it: what the morning took, or, with too few tokens left for more, when the agent is back. */
function endedSub(agent: Agent, tokens: number, left: number, limit: number) {
  return agent.spent ? spentText(left) : tr("It took {n} of today’s {limit} tokens", { n: num(tokens), limit: num(limit) });
}

/** Why the morning stopped half way: nothing to say when it stopped where the tokens ran out and they have started over. */
function stoppedWhy(agent: Agent, left: number, need: number) {
  if (left < need) return spentText(left);
  return agent.stopped === "limit" ? null : troubleText(agent.stopped ?? "failed", left);
}

/** Tasks folded away under the list (left to the person, done), as Done folds away in Tasks. */
function Fold({
  ref,
  label,
  list,
  open,
  onToggle,
  tasks,
  actions,
}: {
  /** Where its button is. */
  ref?: React.Ref<HTMLDivElement>;
  label: string;
  /** The list's name, for assistive tech. */
  list: string;
  open: boolean;
  onToggle: () => void;
  tasks: Task[];
  actions: TableActions;
}) {
  return (
    <>
      {/* Close under what is above it. Phones: the fold's box under the tasks' boxes (Tasks' lists sit 12px further in). */}
      <div ref={ref} className="-mt-1.5 max-md:-mx-3">
        <FoldRow label={label} count={tasks.length} open={open} onToggle={onToggle} />
      </div>
      <Accordion open={open}>
        <div className="pt-1 pb-1">
          <ul className="ag-rows" aria-label={list}>
            {tasks.map((t) => (
              <PlainRow key={t.id} task={t} actions={actions} />
            ))}
          </ul>
        </div>
      </Accordion>
    </>
  );
}

/**
 * A task for the agent, written under the list: Enter gives it (Escape clears the line). The words leave the line as the
 * task joins the list, and come back when nothing came of them (offline, say), unless something new was typed meanwhile.
 */
function GiveLine({ onGive }: { onGive: (title: string) => Promise<boolean> }) {
  const [value, setValue] = useState("");
  const field = useRef<HTMLInputElement>(null);
  const title = value.replace(/\s+/g, " ").trim();
  return (
    <div className="ag-new" data-has={title ? "" : undefined} onClick={() => field.current?.focus()}>
      <span className="flex w-[30px] flex-none" aria-hidden="true">
        <span className="flex size-[18px] items-center justify-center rounded-[6px] bg-surface-2 text-ink-2 shadow-ring-line">
          <PlusIcon size={12} />
        </span>
      </span>
      <input
        ref={field}
        value={value}
        onChange={(e) => setValue(e.target.value)}
        onKeyDown={(e) => {
          if (e.nativeEvent.isComposing) return;
          if (e.key === "Enter") {
            e.preventDefault();
            if (!title) return;
            setValue("");
            void onGive(title).then((taken) => {
              if (!taken) setValue((now) => now || title);
            });
          } else if (e.key === "Escape" && value) {
            e.preventDefault();
            e.stopPropagation();
            setValue("");
          }
        }}
        aria-label={tr("Give the agent a task")}
        placeholder={tr("Give the agent a task")}
        maxLength={TITLE_MAX}
        autoComplete="off"
        enterKeyHint="send"
        dir="auto"
      />
      <span className="flex-none pointer-coarse:hidden" data-tip={tr("Enter to add")}>
        <Kbd>↵</Kbd>
      </span>
    </div>
  );
}

/** In the bar, on the right: today's tokens (what the last request took shows by them for a moment) and Settings. */
export function AgentBarActions({ agent, onSettings }: { agent: Agent; onSettings: (button: HTMLElement) => void }) {
  if (!agent.page) return null;
  return (
    <>
      <span className="relative flex-none text-footnote whitespace-nowrap text-ink-3 tabular" data-tip={tr("Your AI tokens for today")}>
        {agent.spend && (
          <span key={agent.spend.key} aria-hidden="true" className="ag-spent">
            −{num(agent.spend.n)}
          </span>
        )}
        {trn(agent.page.left, "{n} token left", "{n} tokens left")}
      </span>
      <Button
        onClick={(e) => onSettings(e.currentTarget)}
        aria-label={tr("Settings")}
        data-tip={tr("Agent settings")}
        className="@max-[700px]/appbar:w-8 @max-[700px]/appbar:px-0 @min-[700px]/appbar:pr-3 @min-[700px]/appbar:pl-2.5"
      >
        <SlidersIcon size={15} />
        <span className="@max-[700px]/appbar:hidden">{tr("Settings")}</span>
      </Button>
    </>
  );
}
