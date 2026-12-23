"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { EVENING, NOTES_MAX, roomOn, WISH_MAX, type Fill } from "@/lib/agent";
import { readWish } from "@/lib/agentWords";
import { dayFor, parseYmd, type WeekStart } from "@/lib/dates";
import { rich, tr, trn } from "@/lib/i18n";
import type { Task } from "@/lib/types";
import { useAiGate } from "../AiConsent";
import { AutoTextarea } from "../AutoTextarea";
import { motion, reducedMotion } from "../motion";
import { TaskTable } from "../table/TaskTable";
import type { Section, TableActions, TableState } from "../table/types";
import { Kbd } from "../ui";
import { Days, type Coming } from "./Days";
import { spentText, type Agent } from "./useAgent";

/** Fewer tasks than this say little about a person: a day alone wouldn't tell the agent what to put on it. */
const LITTLE = 15;
/** Once the person types, the days wait for the pointer to be moved this far (px): a hand that only rests on the mouse means none of them. */
const MOVED = 12;

/** On a computer the line is ready for typing by itself; on a phone the keyboard would come up over the page. */
const typesAtOnce = () => window.matchMedia("(pointer: fine)").matches;

/** What it is doing: reading, then the day it is at. */
function doingText(days: string[], todayKey: string, tasks: number, goals: number) {
  const at = days.at(-1);
  if (at) return tr("Planning {day}", { day: dayFor(at, todayKey) });
  if (!tasks) return tr("One moment");
  const all = trn(tasks, "{n} task", "{n} tasks");
  return goals ? tr("Reading {tasks} and {goals}", { tasks: all, goals: trn(goals, "{n} goal", "{n} goals") }) : tr("Reading {tasks}", { tasks: all });
}

/**
 * The agent's page: a line to write in, and the coming days under it (Days.tsx). The person says in their own words what
 * they want planned, or fills a day by hand, to as many tasks as they like. The two say the same thing: the days a wish
 * speaks of show at once what is about to come there, and a day pointed at puts its words in the line. Then the tasks
 * land on the days as the agent writes them, and stand below in full: ordinary tasks of the app, to tick, edit and move.
 */
export function AgentView({
  agent,
  sections,
  state,
  actions,
  weeks,
  byDate,
  weekStart,
}: {
  agent: Agent;
  /** The days of the plan, with everything on them. */
  sections: Section[];
  state: TableState;
  actions: TableActions;
  /** The weeks it shows. */
  weeks: string[][];
  byDate: (key: string) => Task[];
  weekStart: WeekStart;
}) {
  const { page, run, done, doing, trouble, draft, drafted, planned, looked } = agent;
  const { todayKey } = state;
  const line = useRef<HTMLTextAreaElement>(null);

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

  // ── What is about to come, and where ──
  const spent = !!page && page.left < page.need;
  const stranger = !!page && page.tasks < LITTLE;
  const late = new Date().getHours() >= EVENING;
  const usual = page?.usual;
  const busy = page?.busy ?? 0;
  const often = useCallback((day: string) => usual?.[parseYmd(day).getDay()] ?? null, [usual]);
  const wish = text.trim();
  const read = useMemo(() => (wish ? readWish(wish, { today: todayKey, weekStart, late, last: planned }) : null), [wish, todayKey, weekStart, late, planned]);
  /** What the words ask for, day by day, as far as they say it. */
  const asked = useMemo(() => {
    const out = new Map<string, number>();
    if (!read || read.ask === null) return out;
    for (const day of read.days) {
      const have = byDate(day).length;
      const holds = often(day) ?? 4;
      // (over several days, one that has as many as usual gets no more of them, nor one that is left empty as a rule; and a
      // day that holds something already isn't lighter for more)
      const enough = (read.ask === "light" && have * 2 >= holds) || (read.days.length > 1 && read.ask !== "more" && have >= holds);
      const n = typeof read.ask === "number" ? read.ask : enough ? 0 : roomOn(have, often(day), busy, late && day === todayKey)[read.ask];
      if (n) out.set(day, n);
    }
    return out;
  }, [read, byDate, often, busy, late, todayKey]);
  /** With nothing written and nothing planned yet, what Enter does: the first day that is still light gets as many as a usual one has. */
  const first = useMemo((): Fill | null => {
    if (!page || stranger || spent || run) return null;
    const day = weeks.flat().find((d) => d >= todayKey && !(late && d === todayKey) && (often(d) ?? 4) - byDate(d).length >= 2);
    return day ? { day, more: roomOn(byDate(day).length, often(day), busy).plan } : null;
  }, [page, stranger, spent, run, weeks, todayKey, late, often, byDate, busy]);

  /** The day the person points at, and how deep. */
  const [aim, setAim] = useState<Fill | null>(null);
  const still = useRef<{ x: number; y: number } | "typing" | null>(null);
  const pointed = (fill: Fill | null, at: { x: number; y: number } | null) => {
    if (at && still.current === "typing") still.current = at;
    if (at && still.current && still.current !== "typing" && Math.hypot(at.x - still.current.x, at.y - still.current.y) < MOVED) return;
    still.current = null;
    setAim((was) => (was?.day === fill?.day && was?.more === fill?.more ? was : fill));
  };
  const coming = useMemo(() => {
    const out = new Map<string, Coming>();
    if (doing) for (const [day, more] of doing.coming) out.set(day, { more, go: false });
    else if (aim) out.set(aim.day, { more: aim.more, go: true });
    else if (wish) for (const [day, more] of asked) out.set(day, { more, go: false });
    else if (first) out.set(first.day, { more: first.more, go: false });
    return out;
  }, [doing, aim, wish, asked, first]);
  const meant = useMemo(() => new Set(doing ? doing.days : aim ? [] : (read?.days ?? [])), [doing, aim, read]);
  const fresh = useMemo(() => new Set(done?.steps.flatMap((s) => (s.did === "add" || s.did === "move" ? [s.id] : []))), [done]);

  // ── What the person does ──
  const wordsOf = ({ day, more }: Fill) => {
    const at = { day: dayFor(day, todayKey) };
    return byDate(day).length ? trn(more, "{n} more task for {day}", "{n} more tasks for {day}", at) : trn(more, "{n} task for {day}", "{n} tasks for {day}", at);
  };
  const ready = () => typesAtOnce() && line.current?.focus({ preventScroll: true });
  const { allowed } = useAiGate();
  useEffect(() => {
    // (not over a question that came up with the page or with the first wish: once the AI is allowed there, the line is ready again)
    if (typesAtOnce() && !document.querySelector("[data-floating]")) line.current?.focus({ preventScroll: true });
  }, [allowed]);
  const go = (fill: Fill) => {
    setAim(null);
    agent.send(wish || wordsOf(fill), { fill, byHand: !wish, expected: new Map([[fill.day, fill.more]]) });
    ready();
  };
  /** What Enter does: the day pointed at, the words written, or what is offered. */
  const next = aim ?? (wish ? null : first);
  const send = () => {
    if (next) go(next);
    else if (wish) agent.send(wish, { expected: asked });
    if (!typesAtOnce()) line.current?.blur();
  };

  // ── What the agent says ──
  const own = done === run && (!trouble || trouble.halfway);
  const note = trouble?.text ?? (run && !run.said ? tr("Stopped halfway.") : spent ? spentText() : null);
  // (looking at another day, what it said of the plan isn't about what is below)
  const says = doing ? doing.said || doingText(doing.days, todayKey, page?.tasks ?? 0, page?.goals ?? 0) : looked ? (trouble?.text ?? null) : (note ?? run?.said ?? null);
  const act = doing ? (doing.said ? null : { word: tr("Stop"), run: agent.stop }) : done && !looked ? { word: own ? tr("Undo") : tr("Undo the plan"), run: agent.undo } : null;

  const listed = agent.days.length > 0;
  const plan = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    if (listed) plan.current?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: reducedMotion() ? motion().reduced : motion().base, easing: motion().out });
  }, [listed]);
  // (a key press in the line draws the line, not the days below)
  const table = useMemo(() => <TaskTable sections={sections} state={state} actions={actions} grouped />, [sections, state, actions]);

  return (
    <div className="mx-auto w-full max-w-[792px] pt-6 pb-6 md:px-6 md:pt-11 md:pb-16">
      <div className="flex items-start gap-3 px-6 md:px-3">
        <AutoTextarea
          ref={line}
          id="agent-line"
          value={doing ? doing.words : text}
          readOnly={!!doing}
          onChange={(e) => {
            draft.current = e.target.value;
            setText(e.target.value);
            setTyped(true);
            still.current = "typing";
            setAim(null);
          }}
          onKeyDown={(e) => {
            if (e.nativeEvent.isComposing) return;
            if (e.key === "Enter" && !e.shiftKey) {
              e.preventDefault();
              send();
            } else if (e.key === "Escape") {
              e.preventDefault();
              if (doing) agent.stop();
              else line.current?.blur();
            }
          }}
          data-untouched={!typed && !text ? "" : undefined}
          placeholder={aim ? wordsOf(aim) : stranger ? tr("What would you like to get done?") : tr("What shall we plan?")}
          aria-label={tr("What should be planned?")}
          maxLength={WISH_MAX}
          enterKeyHint="send"
          // (set a little looser than a title, and the hint a little in: the caret stands clear of the letters)
          className={`min-w-0 flex-1 text-title-2 font-medium tracking-[0.01em] caret-ink placeholder:indent-[2px] ${aim ? "placeholder:text-ink-2" : "placeholder:text-ink-3"} ${doing ? "text-ink-3" : "text-ink"}`}
        />
        {/* (Its place is always kept, and it comes and goes without an animation: one that moves would have the browser cut
            the days and the tasks below into layers anew each time, and they would tremble.) */}
        <button
          type="button"
          onClick={send}
          aria-label={tr("Send")}
          data-tip={wish || !next ? tr("Send") : wordsOf(next)}
          className={`tap relative flex h-7 flex-none items-center ${(wish || next) && !doing ? "" : "invisible"}`}
        >
          <Kbd>↵</Kbd>
        </button>
      </div>

      <div className="mt-6 md:mt-7">
        <Days
          weeks={weeks}
          todayKey={todayKey}
          byDate={byDate}
          busy={busy}
          fresh={fresh}
          coming={coming}
          meant={meant}
          working={!!doing}
          reading={!!doing && !doing.days.length && !doing.said}
          fillable={!spent && (!stranger || !!wish)}
          open={looked}
          onAim={pointed}
          onGo={go}
          onOpen={(day) => agent.look(looked === day ? null : day)}
        />
      </div>

      <p role="status" className={`px-6 text-body text-pretty text-ink-2 md:px-3 ${looked && !says ? "" : "mt-5 min-h-5"}`}>
        {says ? (
          <span key={says} className={`animate-[fade_var(--duration-base)_var(--ease-out)] ${doing && !doing.said ? "text-ink-3" : ""}`}>
            {says}
          </span>
        ) : (
          page && !looked && !stranger && <Knows page={page} />
        )}
        {act && (
          <button type="button" onClick={act.run} className="tap relative ml-3 font-medium whitespace-nowrap text-ink underline-offset-3 hover:underline">
            {act.word}
          </button>
        )}
      </p>

      {listed && (
        <div ref={plan} className="mt-3">
          {table}
        </div>
      )}
      {!!page?.notes && <Memory notes={page.notes} onSave={agent.remembers} className={listed ? "mt-6" : "mt-1"} />}
    </div>
  );
}

/** What it goes by: everything the person has done here. */
function Knows({ page }: { page: NonNullable<Agent["page"]> }) {
  const tasks = trn(page.tasks, "{n} task", "{n} tasks");
  return (
    <span className="animate-[fade_var(--duration-base)_var(--ease-out)] text-ink-3">
      {page.goals ? tr("It knows all your {tasks} and {goals}", { tasks, goals: trn(page.goals, "{n} goal", "{n} goals") }) : tr("It knows all your {tasks}", { tasks })}
    </span>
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
    <div className={`w-full max-w-[584px] px-6 text-body md:px-3 ${className}`}>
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
          className="text-[16px] leading-[22px] text-ink md:text-body"
        />
      ) : (
        <button type="button" onClick={() => setText(notes)} data-tip={tr("Edit")} className="tap relative animate-[fade_var(--duration-base)_var(--ease-out)] text-left text-pretty text-ink-3 transition-colors duration-(--duration-fast) hover:text-ink">
          {rich("Remembers: {notes}", { notes })}
        </button>
      )}
    </div>
  );
}
