"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { NOTES_MAX } from "@/lib/agent";
import { addDays, dayDiff, formatMedium, midSentence, parseYmd, relativeDay, startOfWeek, ymd } from "@/lib/dates";
import { rich, tr, trn } from "@/lib/i18n";
import { AutoTextarea } from "../AutoTextarea";
import { motion, reducedMotion } from "../motion";
import { TaskTable } from "../table/TaskTable";
import type { Section, TableActions, TableState } from "../table/types";
import { cursorOn, thick, type Cursor, type Spot } from "./cursor";
import { Line, type LineHandle } from "./Line";
import { spentText, type Agent } from "./useAgent";

/** Fewer tasks than this say little about a person: a day alone wouldn't tell the agent what to put on it. */
const LITTLE = 15;
/** How long the line waits to know whom it asks. */
const KNOWN_MS = 700;

/** On a computer the line is ready for typing by itself; on a phone the keyboard would come up over the page. */
const typesAtOnce = () => window.matchMedia("(pointer: fine)").matches;

/**
 * Days to plan, a word each, as the day stands: what is left of today, tomorrow, and the week (this one while there is some
 * left of it). Over a plan, the next one that isn't in it.
 */
function daysOn(todayKey: string, planned: string[]) {
  const today = parseYmd(todayKey);
  const left = dayDiff(addDays(startOfWeek(today), 6), today);
  const week = left >= 2;
  const last = planned.at(-1);
  if (!last) return [...(new Date().getHours() < 18 ? [tr("Today")] : []), tr("Tomorrow"), week ? tr("The rest of the week") : tr("Next week")];
  const ahead = dayDiff(parseYmd(last), today);
  return ahead < 1 ? [tr("Tomorrow")] : week && ahead < left ? [tr("The rest of the week")] : ahead < left + 7 ? [tr("Next week")] : [];
}

/** What it is doing: reading, then the day it is at. */
function doingText(days: string[], todayKey: string, tasks: number, goals: number) {
  const at = days.at(-1);
  if (at) return tr("Planning {day}", { day: relativeDay(at, todayKey)?.toLowerCase() ?? midSentence(formatMedium(parseYmd(at))) });
  if (!tasks) return tr("One moment");
  const all = trn(tasks, "{n} task", "{n} tasks");
  return goals ? tr("Reading {tasks} and {goals}", { tasks: all, goals: trn(goals, "{n} goal", "{n} goals") }) : tr("Reading {tasks}", { tasks: all });
}

/**
 * The agent's page: a sheet with one line at its top. The agent asks there which day to plan, in gray; the person writes over
 * it, in their own words, and Enter sends it. Then the cursor itself goes down the page and writes the tasks into their
 * rows, ordinary tasks of the app that can be ticked, edited and moved right here, and what it has to say of them into the
 * line, where it can be answered. Under the line stand a few words, the likeliest next steps: a click says one of them.
 */
export function AgentView({
  agent,
  sections,
  state,
  actions,
  ready,
}: {
  agent: Agent;
  /** The days of the plan, with everything on them. */
  sections: Section[];
  state: TableState;
  actions: TableActions;
  /** Their tasks have come from the server. */
  ready: boolean;
}) {
  const { page, run, done, doing, trouble, draft, drafted, hand } = agent;
  const { todayKey } = state;
  const sheet = useRef<HTMLDivElement>(null);
  const bar = useRef<HTMLSpanElement>(null);
  const line = useRef<LineHandle>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  const under = useRef<HTMLDivElement>(null);
  const plan = useRef<HTMLDivElement>(null);
  const busyWith = useRef<HTMLSpanElement>(null);

  const [text, setText] = useState(draft.current);
  /** Whether anything was written here since: ⌘Z is about that then; before, it takes back the plan, as outside the line. */
  const [typed, setTyped] = useState(false);
  // Changed by the agent: sent, or handed back to be put another way.
  const [handed, setHanded] = useState(drafted);
  if (handed !== drafted) {
    setHanded(drafted);
    setText(drafted.words);
    setTyped(false);
  }

  // No day on the page yet: the line is all there is, and its type is big.
  const blank = !agent.days.length;
  useLayoutEffect(() => {
    if (!blank) plan.current?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: reducedMotion() ? motion().reduced : motion().move, easing: motion().out });
  }, [blank]);
  // (once shown, the days stay while more of them are read)
  const [shown, setShown] = useState(false);
  if (!shown && (ready || doing)) setShown(true);

  // ── What the agent says in the line ──
  // Somebody it knows picks a day; somebody new says what they would like to do. So it waits a moment to know which it is.
  const [late, setLate] = useState(false);
  useEffect(() => {
    const timer = setTimeout(() => setLate(true), KNOWN_MS);
    return () => clearTimeout(timer);
  }, []);
  const stranger = !!page && page.tasks < LITTLE;
  const spent = !!page && page.left < page.need;
  const told = doing ? doing.said : run?.said;
  const says = doing ? told || null : told || (page || late ? (stranger ? tr("What would you like to get done?") : tr("Which day shall we plan?")) : null);
  const words = doing && !doing.said ? doing.words : doing ? "" : text;

  // ── The words under the line ──
  // What went wrong, or that it was stopped, with Undo for what was done by then. Else the likeliest next steps: the days to
  // plan; over a plan a lighter one, the next day, and Undo.
  const own = done === run && (!trouble || trouble.halfway);
  const undo = !done || !shown || (blank && !own) ? null : own ? tr("Undo") : tr("Undo the plan");
  const note = trouble?.text ?? (run && !run.said ? tr("Stopped halfway.") : spent ? spentText() : null);
  const asked = !!told?.trimEnd().endsWith("?");
  const added = own && !trouble ? (run?.steps.filter((s) => s.did === "add").length ?? 0) : 0;
  const next = note || stranger || asked || !says ? [] : [...(added > 2 ? [tr("Lighter")] : []), ...daysOn(todayKey, agent.days)];

  // ── The cursor ──
  const cursor = useRef<Cursor | null>(null);
  /** The word the pointer is on, or the keyboard. */
  const word = useRef<HTMLElement | null>(null);
  const rest = useRef<() => Spot | null>(() => null);
  rest.current = () => {
    if (word.current?.isConnected) {
      const r = word.current.getBoundingClientRect();
      return { x: r.left - thick(r.height * 0.7) - 4, mid: r.top + r.height / 2, tall: Math.min(22, r.height * 0.7) };
    }
    if (doing && busyWith.current) {
      const r = busyWith.current.getBoundingClientRect();
      return { x: r.right + 4, mid: r.top + r.height / 2, tall: Math.min(22, r.height * 0.7) };
    }
    return line.current?.spot() ?? null;
  };
  const wake = useCallback((ms?: number) => cursor.current?.wake(ms), []);
  useLayoutEffect(() => {
    const it = cursorOn(sheet.current!, bar.current!, () => rest.current());
    cursor.current = it;
    // The agent writes with it for as long as its page is on screen (useAgent.ts).
    hand.current = it;
    const look = () => it.wake();
    void document.fonts?.ready.then(look);
    for (const e of ["resize", "focus", "blur"]) window.addEventListener(e, look);
    return () => {
      hand.current = null;
      cursor.current = null;
      it.stop();
      for (const e of ["resize", "focus", "blur"]) window.removeEventListener(e, look);
    };
  }, [hand]);
  useLayoutEffect(() => wake());

  // The agent's words are written by the cursor when they are new: its question as the page opens, its sentence once a wish is
  // carried out. (Any others are just there: the sentence of a plan come back to, the question after the line was emptied.)
  const opened = useRef(!blank);
  const worked = useRef(false);
  useLayoutEffect(() => {
    const el = line.current?.said();
    if (doing && !doing.said) worked.current = true;
    else if (words) {
      worked.current = false;
      cursor.current?.back();
    } else if (says && el && (worked.current || !opened.current)) {
      worked.current = false;
      opened.current = true;
      if (reducedMotion() || document.hidden) cursor.current?.back();
      else void cursor.current?.say(el);
    }
  }, [doing, says, words]);

  // What is under the line goes along when that grows or shrinks.
  const top = useRef<number | null>(null);
  useLayoutEffect(() => {
    const el = under.current;
    if (!el) return;
    const was = top.current;
    top.current = el.offsetTop;
    if (was === null || Math.abs(was - top.current) < 2 || reducedMotion()) return;
    const { move, out } = motion();
    el.animate([{ transform: `translateY(${was - top.current}px)` }, { transform: "none" }], { duration: move, easing: out });
    wake(move + 60);
  });

  // ── What the person does ──
  // Whatever was pressed, the keyboard is in the line for the next words (a letter typed outside it is one of the app's
  // shortcuts). On a phone it goes away as a wish is sent.
  const typing = () => typesAtOnce() && field.current?.focus({ preventScroll: true });
  useEffect(() => {
    // (not over a question that came up with the page)
    if (typesAtOnce() && !document.querySelector("[data-floating]")) field.current?.focus({ preventScroll: true });
  }, []);
  const from = useRef<{ rect: DOMRect; size: number } | null>(null);
  const send = (wish: string, picked?: HTMLElement) => {
    if (!wish.trim() || doing) return;
    from.current = picked ? { rect: picked.getBoundingClientRect(), size: parseFloat(getComputedStyle(picked).fontSize) } : null;
    word.current = null;
    sheet.current?.closest("main")?.scrollTo({ top: 0, behavior: reducedMotion() ? "auto" : "smooth" });
    agent.send(wish);
    if (!typesAtOnce()) field.current?.blur();
    typing();
  };
  const stop = () => {
    agent.stop();
    typing();
  };
  const point = (el: HTMLElement | null) => {
    if (word.current === el) return;
    word.current = el;
    wake();
  };
  /** The keyboard among the words: the arrows go from one to the next and back to the line, and a letter is written there. */
  const row = useRef<HTMLDivElement>(null);
  const wordKeys = (e: React.KeyboardEvent) => {
    const all = [...(row.current?.querySelectorAll("button") ?? [])];
    const i = all.indexOf(e.target as HTMLButtonElement);
    if (i < 0 || e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === "ArrowRight" || e.key === "ArrowLeft") all[i + (e.key === "ArrowRight" ? 1 : -1)]?.focus();
    else if (e.key === "ArrowUp" || e.key === "Escape") field.current?.focus({ preventScroll: true });
    else if (e.key === "ArrowDown") return e.stopPropagation();
    else if (e.key.length === 1 && e.key !== " ") return (field.current?.focus({ preventScroll: true }), e.stopPropagation());
    else return;
    e.preventDefault();
    e.stopPropagation();
  };
  const button = (label: string, onClick: (el: HTMLElement) => void) => (
    <button
      key={label}
      type="button"
      onClick={(e) => onClick(e.currentTarget)}
      // (not when it comes up under a pointer that rests)
      onPointerMove={(e) => e.pointerType === "mouse" && point(e.currentTarget)}
      onPointerLeave={() => point(null)}
      onFocus={(e) => e.currentTarget.matches(":focus-visible") && point(e.currentTarget)}
      onBlur={() => point(null)}
      className="tap relative font-medium text-ink-2 outline-none transition-colors duration-(--duration-fast) hover:text-ink focus-visible:text-ink"
    >
      {label}
    </button>
  );

  // (a key press in the line draws the line, not the days)
  const table = useMemo(() => shown && <TaskTable sections={sections} state={state} actions={actions} grouped />, [shown, sections, state, actions]);
  const big = blank && !doing;
  const quiet = !!words && !doing && !note;

  return (
    <div
      ref={sheet}
      // A click on the empty sheet is a click on its line.
      onMouseDown={(e) => {
        if (e.target !== e.currentTarget || !typesAtOnce()) return;
        e.preventDefault();
        typing();
      }}
      className={`relative mx-auto flex w-full max-w-[792px] flex-col pb-6 md:px-6 ${blank ? "md:min-h-full md:cursor-text" : "md:pb-16"}`}
    >
      <div className="px-6 pt-7 md:px-3 md:pt-12">
        <Line
          ref={line}
          field={field}
          value={words}
          says={says}
          big={big}
          busy={!!doing}
          from={from}
          untouched={!typed && !text}
          onWrite={(next) => {
            draft.current = next;
            setText(next);
            setTyped(true);
          }}
          onSend={() => send(text)}
          onDown={() => {
            const first = row.current?.querySelector("button");
            first?.focus();
            return !!first;
          }}
          onEscape={() => (doing ? stop() : field.current?.blur())}
          onTurn={() => wake()}
        />
      </div>

      <div ref={under}>
        <div
          ref={row}
          key={doing ? "doing" : (note ?? (says ? "next" : "none"))}
          onKeyDown={wordKeys}
          inert={quiet}
          // (what can be done next comes once the sentence before it is nearly there)
          className={`flex min-h-8 ${doing || note ? "animate-[fade_var(--duration-base)_var(--ease-out)_160ms_both]" : "animate-[fade_var(--duration-base)_var(--ease-out)_420ms_both]"} flex-wrap items-center gap-x-6 gap-y-1.5 px-6 font-display transition-opacity duration-(--duration-fast) md:px-3 ${
            big ? "mt-5 text-[19px] leading-8 tracking-[-0.012em] md:mt-6 md:text-[21px]" : "mt-3.5 text-[16px] leading-7 tracking-[-0.008em] md:text-[17px]"
          } ${quiet ? "opacity-0!" : ""}`}
        >
          {doing ? (
            !doing.said && (
              <>
                <span ref={busyWith} className="text-ink-3">
                  {doingText(doing.days, todayKey, page?.tasks ?? 0, page?.goals ?? 0)}
                </span>
                {button(tr("Stop"), stop)}
              </>
            )
          ) : (
            <>
              {note && <span className="text-pretty text-ink-2">{note}</span>}
              {next.map((wish) => button(wish, (el) => send(wish, el)))}
              {undo &&
                button(undo, () => {
                  word.current = null;
                  agent.undo();
                  typing();
                })}
            </>
          )}
        </div>

        {!blank && (
          <div ref={plan} className="mt-1">
            {table}
          </div>
        )}
        {!!page?.notes && !(blank && doing) && <Memory notes={page.notes} onSave={agent.remembers} className={blank ? "mt-8" : "mt-4"} />}
      </div>

      <span ref={bar} aria-hidden="true" className="ag-cursor" />
      <p role="status" className="sr-only">
        {doing && !doing.said ? doingText(doing.days, todayKey, page?.tasks ?? 0, page?.goals ?? 0) : (note ?? told ?? "")}
      </p>
    </div>
  );
}

/** What it was told to remember, in the person's own words: a click opens it to change, and emptied, it is forgotten. */
function Memory({ notes, onSave, className }: { notes: string; onSave: (notes: string) => void; className: string }) {
  const [text, setText] = useState<string | null>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  const editing = text !== null;
  useEffect(() => {
    const el = field.current;
    if (!editing || !el) return;
    el.focus();
    el.setSelectionRange(el.value.length, el.value.length);
  }, [editing]);
  const save = () => {
    if (text !== null) onSave(text.trim());
    setText(null);
  };
  return (
    <div className={`w-full max-w-[584px] px-6 text-footnote md:px-3 ${className}`}>
      {editing ? (
        <AutoTextarea
          ref={field}
          value={text}
          onChange={(e) => setText(e.target.value)}
          onBlur={save}
          onKeyDown={(e) => {
            if (e.nativeEvent.isComposing) return;
            if (e.key === "Enter" && !e.shiftKey) {
              e.preventDefault();
              save();
            } else if (e.key === "Escape") {
              e.preventDefault();
              setText(null);
            }
          }}
          aria-label={tr("What it remembers")}
          maxLength={NOTES_MAX}
          enterKeyHint="done"
          className="text-[16px] leading-[22px] text-ink md:text-footnote"
        />
      ) : (
        <button type="button" onClick={() => setText(notes)} data-tip={tr("Edit")} className="tap relative animate-rise text-left text-pretty text-ink-3 transition-colors duration-(--duration-fast) hover:text-ink">
          {rich("Remembers: {notes}", { notes })}
        </button>
      )}
    </div>
  );
}
