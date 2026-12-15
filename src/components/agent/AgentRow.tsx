"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { ANSWER_MAX, CALL_MAX, changeable, claudeLink, TEXT_MAX, WORDS_MAX } from "@/lib/agent";
import { m, num, tr, trn } from "@/lib/i18n";
import { partsFrom, progressOf, tally } from "@/lib/parts";
import type { AgentItem, Task } from "@/lib/types";
import { AutoTextarea } from "../AutoTextarea";
import { ChevronDown, OpenIcon } from "../icons";
import { motion, reducedMotion } from "../motion";
import { SizeTag } from "../SizeTag";
import { DashedBox } from "../table/TaskParts";
import type { TableActions } from "../table/types";
import { Button, buttonClass, Checkbox } from "../ui";
import type { Agent, Busy } from "./useAgent";

/*
 * A row of the Agent page: the day's task as in Tasks (its box ticks it off everywhere), with what the agent made of it at
 * the end of the row and a line of it under the title. A click opens it: the agent's question with a field for the
 * answer, the letter to edit and copy, the parts to split the task into, the things to ask on a call, or what Claude will
 * be asked. What the agent made can be changed in a few words of the person's own (Change…), and taken back (Undo).
 */

type Label = { text: string; tone?: "quiet" | "you"; working?: boolean };

/** What the agent has for the task, in a word or two at the end of its row (`short`: too few tokens to ask more of it). */
function labelOf(task: Pick<Task, "parts">, item: AgentItem | null, busy: Busy | undefined, reading: boolean, short: boolean): Label | null {
  if (busy) return { text: busy === "answer" ? tr("Preparing…") : tr("Changing…"), tone: "quiet", working: true };
  if (!item) return reading ? { text: tr("Reading…"), tone: "quiet", working: true } : null;
  // On it from another tab or device: an answer, a change, a task just given.
  if (item.working)
    return { text: item.kind === "ask" ? tr("Preparing…") : item.kind === "none" ? tr("Reading…") : tr("Changing…"), tone: "quiet", working: true };
  switch (item.kind) {
    case "ask":
      // An answer kept for when there are tokens again.
      return item.answer && short ? { text: tr("Waiting for tokens"), tone: "quiet" } : { text: tr("Needs your answer"), tone: "you" };
    case "letter":
      return { text: tr("Draft ready") };
    case "parts": {
      if (task.parts?.length) {
        const { got, of } = tally(task.parts);
        return { text: tr("{done} of {total}", { done: num(got), total: num(of) }) };
      }
      return { text: trn(item.body.parts?.length ?? 0, "{n} part", "{n} parts") };
    }
    case "questions":
      return { text: trn(item.body.items?.length ?? 0, "{n} thing to ask", "{n} things to ask") };
    case "web":
      return item.openedAt ? { text: tr("Opened in Claude"), tone: "quiet" } : { text: tr("Needs the web") };
    default:
      return { text: tr("Left to you"), tone: "quiet" };
  }
}

/** What the agent made for a task, as screen readers hear it once it is there: the task's words, and the row's word or two. */
export function saidOf(task: Pick<Task, "title" | "parts">, item: AgentItem, left: number) {
  const label = labelOf(task, item, undefined, false, item.need > left);
  return label ? tr("“{title}”: {what}", { title: task.title, what: label.text }) : task.title;
}

/** The line under the title: what the agent made, as much of it as fits. */
function previewOf(task: Task, item: AgentItem | null): string | null {
  if (!item) return null;
  switch (item.kind) {
    case "ask":
      return item.answer ? tr("Your answer: {answer}", { answer: item.answer }) : item.question;
    case "letter":
    case "web":
      return item.body.text?.replace(/\s+/g, " ").trim() || null;
    case "parts": {
      if (task.parts?.length) {
        const next = task.parts.find((p) => !p.done);
        return next ? tr("Next: {title}", { title: next.title }) : null;
      }
      return item.body.parts?.map((p) => p.title).join(" · ") || null;
    }
    case "questions":
      return item.body.items?.join(" · ") || null;
    default:
      return null;
  }
}

/** What a result is, as the server last sent it: it changes when the agent writes it again, not when the person edits it. */
const stampOf = (item: AgentItem, split: boolean) => `${item.kind}:${item.undo}:${item.redo}:${split}:${JSON.stringify(item.body)}`;

/**
 * One of the day's open tasks on the Agent page. `item` is what the agent made for it (null: nothing yet); while the
 * agent goes through the day (`running`) the rows fill in and wait to be opened.
 */
export function AgentRow({
  task,
  item,
  reading,
  running,
  busy,
  left,
  open,
  onToggle,
  onAnswer,
  agent,
  actions,
}: {
  task: Task;
  item: AgentItem | null;
  /** The agent is reading this one right now. */
  reading: boolean;
  running: boolean;
  busy?: Busy;
  /** Today's tokens left: what the agent can still be asked about this task (each item says what it needs). */
  left: number;
  open: boolean;
  onToggle: () => void;
  /** The person answered the agent's question. */
  onAnswer: (words: string) => void;
  agent: Agent;
  actions: TableActions;
}) {
  const short = !!item && item.need > left;
  const label = labelOf(task, item, busy, reading, short);
  // The word at the end of the row settles out of a blur when it changes (not when the page opens).
  const [said, setSaid] = useState(label?.text);
  const [live, setLive] = useState(false);
  if (label?.text !== said) {
    setSaid(label?.text);
    setLive(true);
  }
  const made = !!item && item.kind !== "none";
  const can = made && !running && !reading;
  const unfolded = can && open;
  const body = useId();
  const words = (
    <>
      <span className="ag-t" dir="auto">
        {task.title}
      </span>
      {label && (
        <span className="ag-lab" data-tone={label.tone} data-live={live ? "" : undefined}>
          <span key={label.text}>{label.working ? <span className="ag-pulse">{label.text}</span> : label.text}</span>
        </span>
      )}
      <Preview text={previewOf(task, item)} on={!unfolded} />
    </>
  );
  return (
    <li data-flip={task.id} className="ag-card" data-open={unfolded} data-can={can ? "" : undefined} data-done={task.done ? "" : undefined}>
      <div className="ag-head">
        <Tick task={task} actions={actions} />
        {can ? (
          <button type="button" className="ag-main" aria-expanded={unfolded} aria-controls={body} onClick={onToggle}>
            {words}
            <span className="ag-chev" aria-hidden="true">
              <ChevronDown size={12} />
            </span>
          </button>
        ) : (
          <div className="ag-main">{words}</div>
        )}
      </div>
      {made && (
        <div className="ag-fold">
          <div id={body} className="ag-fold-in">
            <div className="ag-body">
              <Made task={task} item={item} busy={busy} short={short} agent={agent} actions={actions} onAnswer={onAnswer} />
            </div>
          </div>
        </div>
      )}
    </li>
  );
}

/** A task the agent has nothing for here (left to the person, or done): its box and its words. */
export function PlainRow({ task, actions }: { task: Task; actions: TableActions }) {
  return (
    <li data-flip={task.id} className="ag-card" data-done={task.done ? "" : undefined}>
      <div className="ag-head">
        <Tick task={task} actions={actions} />
        <div className="ag-main">
          <span className="ag-t" dir="auto">
            {task.title}
          </span>
        </div>
      </div>
    </li>
  );
}

/** A task just given to the agent, while it reads it (it joins the day with what the agent made for it). */
export function PendingRow({ id, title }: { id: string; title: string }) {
  return (
    <li data-flip={id} className="ag-card" aria-busy="true">
      <div className="ag-head">
        <span className="ag-tick" aria-hidden="true">
          <span className="size-[18px] rounded-[6px] border-[1.5px] border-check-ring bg-surface" />
        </span>
        <div className="ag-main">
          <span className="ag-t" dir="auto">
            {title}
          </span>
          <span className="ag-lab" data-tone="quiet">
            <span className="ag-pulse">{tr("Reading…")}</span>
          </span>
        </div>
      </div>
    </li>
  );
}

/** The task's box: ticked here, it is done everywhere (and Undo takes it back, as in Tasks). */
function Tick({ task, actions }: { task: Task; actions: TableActions }) {
  return (
    <span className="ag-tick">
      <Checkbox
        size={18}
        checked={task.done}
        progress={progressOf(task)}
        onToggle={() => actions.toggle(task)}
        label={task.done ? tr("Mark “{title}” as open", { title: task.title }) : tr("Mark “{title}” as done", { title: task.title })}
      />
    </span>
  );
}

/**
 * The line under a title: as many whole words as fit, then "…". It folds away (and the row with it) while the row is
 * open. Hidden from assistive tech: the open row says it all.
 */
function Preview({ text, on }: { text: string | null; on: boolean }) {
  const line = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const el = line.current;
    if (!el) return;
    let width = -1;
    const fit = () => {
      if (el.clientWidth === width) return;
      width = el.clientWidth;
      el.textContent = text ?? "";
      if (!text || el.scrollWidth <= width) return;
      // The most words that fit with "…" after them; a first word too long for the line is cut where the line ends.
      const words = text.split(" ");
      const cut = (n: number) => `${words.slice(0, n).join(" ").replace(/[\s·,;:–—-]+$/, "")}…`;
      let lo = 0;
      let hi = words.length - 1;
      while (lo < hi) {
        const mid = (lo + hi + 1) >> 1;
        el.textContent = cut(mid);
        if (el.scrollWidth <= width) lo = mid;
        else hi = mid - 1;
      }
      el.textContent = lo ? cut(lo) : text;
    };
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    void document.fonts?.ready.then(() => {
      width = -1;
      fit();
    });
    return () => ro.disconnect();
  }, [text]);
  return (
    <span className="ag-pv" data-on={on && text ? "" : undefined} aria-hidden="true">
      <span ref={line} dir="auto" />
    </span>
  );
}

/** What the field for a change suggests, by what is being changed. */
const PLACEHOLDERS = {
  letter: m("What should change? Shorter, more formal, add that…"),
  parts: m("What should change? Fewer parts, smaller parts, add one…"),
  questions: m("What should change? Fewer, more, add one…"),
};

/**
 * What the agent made for a task, inside its open row, and what to do with it: the question and the answer's field; the
 * letter (or what Claude will be asked), to edit; the parts, to split the task into; the things to ask, to tick off.
 */
function Made({
  task,
  item,
  busy,
  short,
  agent,
  actions,
  onAnswer,
}: {
  task: Task;
  item: AgentItem;
  busy?: Busy;
  /** Too few tokens left today for one more request about it: an answer is kept for later, and nothing can be changed. */
  short: boolean;
  agent: Agent;
  actions: TableActions;
  onAnswer: (words: string) => void;
}) {
  const ids = useId();
  const split = item.kind === "parts" && !!task.parts?.length;
  const stamp = stampOf(item, split);
  const [known, setKnown] = useState(stamp);
  const [text, setText] = useState(item.body.text ?? "");
  const [rev, setRev] = useState(0);
  // Written again by the agent (an answer, a change, Undo) or split: the new words take the place of the old.
  if (stamp !== known) {
    setKnown(stamp);
    setText(item.body.text ?? "");
    setRev((r) => r + 1);
  }
  const anew = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    if (!rev || reducedMotion()) return;
    anew.current?.animate([{ opacity: 0, filter: "blur(6px)", transform: "translateY(4px)" }, { opacity: 1, filter: "blur(0)", transform: "none" }], {
      duration: motion().data,
      easing: motion().out,
    });
  }, [rev]);

  // The person's edits are kept a moment after they stop typing, as they leave the field, and before anything else.
  const now = useRef({ item, text });
  now.current = { item, text };
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  /** The words as edited, if they differ from what is kept (the wait to keep them is over). */
  const edited = () => {
    clearTimeout(timer.current);
    const t = now.current.text.trim();
    return t && t !== (now.current.item.body.text ?? "") ? t : undefined;
  };
  const keep = () => {
    const t = edited();
    if (!t) return;
    const it = now.current.item;
    setKnown(stampOf({ ...it, body: { ...it.body, text: t } }, split));
    void agent.edit(it.taskId, { text: t });
  };
  const type = (value: string) => {
    setText(value);
    clearTimeout(timer.current);
    timer.current = setTimeout(keep, 600);
  };

  const [copied, setCopied] = useState(false);
  const copiedTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(
    () => () => {
      clearTimeout(timer.current);
      clearTimeout(copiedTimer.current);
    },
    [],
  );
  const box = useRef<HTMLTextAreaElement>(null);
  const list = useRef<HTMLUListElement>(null);
  const copy = async (words: string) => {
    try {
      await navigator.clipboard.writeText(words);
      setCopied(true);
      clearTimeout(copiedTimer.current);
      copiedTimer.current = setTimeout(() => setCopied(false), 1800);
    } catch {
      // Where copying isn't allowed, the words are selected, ready to copy by hand.
      if (box.current) box.current.select();
      else if (list.current) window.getSelection()?.selectAllChildren(list.current);
    }
  };

  const [changing, setChanging] = useState(false);
  const [ask, setAsk] = useState("");
  const changeButton = useRef<HTMLButtonElement>(null);
  const backToChange = () => requestAnimationFrame(() => changeButton.current?.focus({ preventScroll: true }));
  const cancel = () => {
    setChanging(false);
    setAsk("");
    backToChange();
  };
  const sendChange = async () => {
    const words = ask.replace(/\s+/g, " ").trim();
    if (!words || busy) return;
    const got = await agent.change(item.taskId, words, item.kind === "letter" ? edited() : undefined);
    if (!got) return;
    cancel();
    if (typeof got === "object") agent.tell(saidOf(task, got, Infinity));
  };

  // Undo and Redo: a button that goes once there is nothing more to take back (or bring back) hands the focus to the other.
  const undoButton = useRef<HTMLButtonElement>(null);
  const redoButton = useRef<HTMLButtonElement>(null);
  const stepped = useRef<"undo" | "redo" | null>(null);
  const step = (s: "undo" | "redo") => {
    keep();
    stepped.current = s;
    void agent.edit(item.taskId, { step: s });
  };
  useLayoutEffect(() => {
    const s = stepped.current;
    stepped.current = null;
    if (!s || (document.activeElement && document.activeElement !== document.body)) return;
    const other = (s === "undo" ? redoButton : undoButton).current;
    (other ?? anew.current?.closest("li")?.querySelector<HTMLElement>("button.ag-main"))?.focus({ preventScroll: true });
  }, [item.undo, item.redo]);
  // Split: the suggestions give way to the task's own parts, and the focus goes to the first of them.
  const splitting = useRef(false);
  useLayoutEffect(() => {
    if (!split || !splitting.current) return;
    splitting.current = false;
    anew.current?.querySelector<HTMLElement>(".ag-items button")?.focus({ preventScroll: true });
  }, [split]);

  // The answer waiting with the question, or one that didn't go through (it stays, ready to send again).
  const [answer, setAnswer] = useState(item.answer ?? agent.drafts[item.taskId] ?? "");
  const [waiting, setWaiting] = useState(item.answer);
  if (item.answer !== waiting) {
    setWaiting(item.answer);
    if (item.answer) setAnswer(item.answer);
  }
  const answerWords = answer.replace(/\s+/g, " ").trim();

  const off = !!busy || item.working;
  const canChange = !short && !off && changeable(item.kind, split);
  const more = (
    <>
      {canChange && (
        <Button ref={changeButton} variant="plain" size="sm" onClick={() => setChanging(true)}>
          {tr("Change…")}
        </Button>
      )}
      {item.undo > 0 && !split && (
        <Button ref={undoButton} variant="plain" size="sm" disabled={off} onClick={() => step("undo")}>
          {tr("Undo")}
        </Button>
      )}
      {item.redo > 0 && !split && (
        <Button ref={redoButton} variant="plain" size="sm" disabled={off} onClick={() => step("redo")}>
          {tr("Redo")}
        </Button>
      )}
    </>
  );
  const copyWord = copied ? tr("Copied") : tr("Copy");
  const saidCopied = (
    <span aria-live="polite" className="sr-only">
      {copied ? tr("Copied") : ""}
    </span>
  );
  // A change asked for in a few words, in place of the actions (Enter sends it, Escape leaves it).
  const changeLine = (gap: boolean) => (
    <form
      className="ag-foot"
      data-gap={gap ? "" : undefined}
      onSubmit={(e) => {
        e.preventDefault();
        void sendChange();
      }}
    >
      {/* While the agent changes it, the field and its button stay where the focus is, only not to be used. */}
      <label className="ag-in-at">
        <input
          autoFocus
          className="ag-in"
          value={ask}
          onChange={(e) => setAsk(e.target.value)}
          onKeyDown={(e) => {
            if (e.key !== "Escape" || e.nativeEvent.isComposing) return;
            e.preventDefault();
            e.stopPropagation();
            cancel();
          }}
          aria-label={tr("What should the agent change?")}
          placeholder={item.kind === "letter" || item.kind === "parts" || item.kind === "questions" ? tr(PLACEHOLDERS[item.kind]) : undefined}
          maxLength={WORDS_MAX}
          readOnly={off}
          aria-disabled={off || undefined}
          autoComplete="off"
          enterKeyHint="send"
          dir="auto"
        />
      </label>
      <Button type="submit" variant="primary" size="sm" className="px-[13px] aria-disabled:opacity-40" disabled={!ask.trim()} aria-disabled={off || undefined}>
        {tr("Change")}
      </Button>
      <Button variant="plain" size="sm" onClick={cancel}>
        {tr("Cancel")}
      </Button>
    </form>
  );

  let content: React.ReactNode;
  if (item.kind === "ask") {
    content = (
      <>
        <p id={`${ids}q`} className="ag-q" dir="auto">
          {item.question}
        </p>
        <form
          className="ag-foot"
          data-q=""
          onSubmit={(e) => {
            e.preventDefault();
            if (answerWords && !off) onAnswer(answerWords);
          }}
        >
          {/* While the agent works on the answer, the field and its button keep the focus, only not to be used. */}
          <label className="ag-in-at">
            <input
              className="ag-in"
              value={answer}
              onChange={(e) => setAnswer(e.target.value)}
              aria-label={tr("Your answer")}
              aria-describedby={`${ids}q`}
              placeholder={tr("A few words")}
              maxLength={ANSWER_MAX}
              readOnly={off}
              aria-disabled={off || undefined}
              autoComplete="off"
              enterKeyHint="send"
              dir="auto"
            />
          </label>
          {/* Out of tokens, the answer is kept: the agent picks it up once they start over. */}
          <Button
            type="submit"
            variant="primary"
            size="sm"
            className="px-[13px] aria-disabled:opacity-40"
            disabled={!answerWords || (short && answerWords === item.answer)}
            aria-disabled={off || undefined}
          >
            {short ? tr("Save") : tr("Answer")}
          </Button>
        </form>
      </>
    );
  } else if (item.kind === "letter" || item.kind === "web") {
    const letter = item.kind === "letter";
    const prompt = text.trim() || (item.body.text ?? "");
    const link = letter ? null : claudeLink(prompt);
    content = (
      <>
        {!letter && <p className="ag-lead">{tr("The agent has no web access. Claude does, and with Hyperanchor connected it can tick this task off.")}</p>}
        <div className="ag-box" data-busy={off ? "" : undefined} onClick={() => box.current?.focus()}>
          <AutoTextarea
            ref={box}
            value={text}
            onChange={(e) => type(e.target.value)}
            onBlur={keep}
            readOnly={off}
            spellCheck={false}
            maxLength={TEXT_MAX}
            aria-label={letter ? tr("The draft, yours to edit") : tr("What Claude will be asked, yours to edit")}
            dir="auto"
          />
        </div>
        {changing ? (
          changeLine(true)
        ) : letter ? (
          <div className="ag-foot" data-gap="">
            <Button
              variant="primary"
              size="sm"
              className="min-w-[72px] px-[13px]"
              disabled={off}
              onClick={() => {
                keep();
                void copy(now.current.text.trim());
              }}
            >
              {copyWord}
            </Button>
            {more}
            {saidCopied}
          </div>
        ) : (
          <>
            {/* Too long for an address: Claude gets the start, and all of it is here to copy. */}
            {link?.cut && <p className="ag-lead" data-under="">{tr("Too long for a link: Claude gets only the start. Copy all of it to paste there.")}</p>}
            <div className="ag-foot" data-gap={link?.cut ? undefined : ""}>
              {/* Claude, in a new tab, asked this: it has the web, and with Hyperanchor connected it ticks the task off. */}
              <a
                href={link?.href}
                target="_blank"
                rel="noopener noreferrer"
                onClick={() => {
                  keep();
                  if (!item.openedAt) void agent.edit(item.taskId, { opened: true });
                }}
                className={`${buttonClass("primary", "sm")} px-[13px] no-underline`}
              >
                {tr("Open in Claude")}
                <OpenIcon size={14} />
              </a>
              {link?.cut && (
                <Button
                  variant="plain"
                  size="sm"
                  onClick={() => {
                    keep();
                    void copy(prompt);
                  }}
                >
                  {copyWord}
                </Button>
              )}
              {link?.cut && saidCopied}
            </div>
          </>
        )}
      </>
    );
  } else if (item.kind === "parts" && split) {
    // Split: the task's own parts, to tick off as in Tasks (the last one ticks the task).
    const parts = task.parts ?? [];
    const flip = (id: string) => {
      const part = parts.find((p) => p.id === id);
      if (!part) return;
      actions.parts(
        task,
        parts.map((p) => (p.id === id ? { ...p, done: !p.done } : p)),
        part.done ? tr("“{title}” is done again", { title: part.title }) : tr("“{title}” is open again", { title: part.title }),
      );
    };
    content = (
      <ul className="ag-items" data-end="" aria-label={tr("Parts of “{title}”", { title: task.title })}>
        {parts.map((p) => (
          <li key={p.id} className="ag-item" data-go="" data-done={p.done ? "" : undefined} onClick={() => flip(p.id)}>
            <Checkbox
              size={16}
              checked={p.done}
              onToggle={() => flip(p.id)}
              label={p.done ? tr("Mark “{title}” as open", { title: p.title }) : tr("Mark “{title}” as done", { title: p.title })}
            />
            <span className="ag-item-t" dir="auto">
              {p.title}
            </span>
            <SizeTag size={p.size} done={p.done} />
          </li>
        ))}
      </ul>
    );
  } else if (item.kind === "parts") {
    const parts = item.body.parts ?? [];
    content = (
      <>
        <ul className="ag-items" data-busy={off ? "" : undefined} aria-label={tr("Parts the agent suggests for “{title}”", { title: task.title })}>
          {parts.map((p, i) => (
            <li key={i} className="ag-item">
              <DashedBox size={16} fill />
              <span className="ag-item-t" dir="auto">
                {p.title}
              </span>
              <SizeTag size={p.size} />
            </li>
          ))}
        </ul>
        {changing ? (
          changeLine(false)
        ) : (
          <div className="ag-foot">
            <Button
              variant="primary"
              size="sm"
              className="px-[13px]"
              disabled={off}
              onClick={() => {
                splitting.current = true;
                actions.parts(task, partsFrom(parts), tr("Split undone"), trn(parts.length, "Split into {n} part", "Split into {n} parts"));
              }}
            >
              {tr("Split")}
            </Button>
            {more}
          </div>
        )}
      </>
    );
  } else {
    // Things to ask on a call: ticked off by their words, so a line stays ticked through a change, Undo and Redo.
    const lines = item.body.items ?? [];
    const ticked = new Set(item.ticks);
    const tick = (line: string) => {
      const next = ticked.has(line) ? item.ticks.filter((w) => w !== line) : [...item.ticks, line];
      void agent.edit(item.taskId, { ticks: next.slice(-CALL_MAX * 5) });
    };
    content = (
      <>
        <ul ref={list} className="ag-items" data-busy={off ? "" : undefined} aria-label={tr("Things to ask for “{title}”", { title: task.title })}>
          {lines.map((line, i) => (
            <li key={`${i}:${line}`} className="ag-item" data-go="" data-done={ticked.has(line) ? "" : undefined} onClick={() => tick(line)}>
              <Checkbox size={16} checked={ticked.has(line)} onToggle={() => tick(line)} label={tr("Tick off: {line}", { line })} />
              <span className="ag-item-t" dir="auto">
                {line}
              </span>
            </li>
          ))}
        </ul>
        {changing ? (
          changeLine(false)
        ) : (
          <div className="ag-foot" data-flat="">
            {more}
            <Button variant="plain" size="sm" disabled={off} onClick={() => void copy(lines.map((l) => `- ${l}`).join("\n"))}>
              {copyWord}
            </Button>
            {saidCopied}
          </div>
        )}
      </>
    );
  }
  return <div ref={anew}>{content}</div>;
}
