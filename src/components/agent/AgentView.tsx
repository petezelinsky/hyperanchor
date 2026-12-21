"use client";

import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from "react";
import { NOTES_MAX, WISH_MAX, type AgentPage } from "@/lib/agent";
import { addDays, dayDiff, formatMedium, midSentence, parseYmd, relativeDay, startOfWeek } from "@/lib/dates";
import { rich, tr, trn } from "@/lib/i18n";
import { AutoTextarea } from "../AutoTextarea";
import { ArrowUpIcon, StopIcon } from "../icons";
import { motion, reducedMotion } from "../motion";
import { TaskTable } from "../table/TaskTable";
import type { Section, TableActions, TableState } from "../table/types";
import { IconButton } from "../ui";
import { Dots } from "./Dots";
import { FIELD, spentText, type Agent } from "./useAgent";

/** Fewer tasks than this say little about a person: the agent asks them to say more. */
const LITTLE = 15;

/** On a computer the field is ready for typing by itself; on a phone the keyboard would come up over the page. */
const typesAtOnce = () => window.matchMedia("(pointer: fine)").matches;

/** Wishes ready to send, as the day stands: what is left of today, tomorrow, and the week (this one while there is some left of it). */
function wishes(todayKey: string) {
  const today = parseYmd(todayKey);
  const left = dayDiff(addDays(startOfWeek(today), 6), today);
  return [...(new Date().getHours() < 18 ? [tr("Plan today")] : []), tr("Plan tomorrow"), left >= 2 ? tr("Plan the rest of the week") : tr("Plan next week")];
}

/** What a plan is built on, so that it is no mystery where the tasks come from. */
function basis({ tasks, goals }: AgentPage) {
  if (tasks < LITTLE) return tr("It doesn’t know you well yet, so say what the day is for.");
  const done = trn(tasks, "{n} task", "{n} tasks");
  return goals ? tr("Goes by your history: {tasks} and {goals}.", { tasks: done, goals: trn(goals, "{n} goal", "{n} goals") }) : tr("Goes by your history: {tasks}.", { tasks: done });
}

/**
 * The agent's page: one field. The person writes which days they want planned, in their own words, and the tasks land
 * there as the agent writes them, ordinary tasks of the app that can be ticked, edited and moved right here. Under the
 * field, one line: what the agent is doing, then what it says of the plan, with Undo for all of it at once. Over the field
 * of an empty page, its question.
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
  const { page, run, done, doing, trouble } = agent;
  const root = useRef<HTMLDivElement>(null);
  const plan = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  // No day on the page yet: the field waits where the eye rests, and goes up as the first one comes (motion.ts). What was
  // on the day already comes up with it, and after Undo the question waits until the field has gone by.
  const blank = !agent.days.length;
  const planned = useRef(false);
  useLayoutEffect(() => {
    if (blank) return;
    planned.current = true;
    plan.current?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: reducedMotion() ? motion().reduced : motion().move, easing: motion().out });
  }, [blank]);
  const later = planned.current ? "[animation-delay:160ms]" : "";
  // (once shown, the days stay while more of them are read)
  const [shown, setShown] = useState(false);
  if (!shown && (ready || doing)) setShown(true);

  // Whatever was pressed, the cursor is in the field for the next words (a letter typed outside it is one of the app's
  // shortcuts). On a phone the keyboard goes away as a wish is sent.
  const typing = () => typesAtOnce() && field.current?.focus({ preventScroll: true });
  const send = (words: string) => {
    root.current?.closest("main")?.scrollTo({ top: 0, behavior: reducedMotion() ? "auto" : "smooth" });
    agent.send(words);
    if (!typesAtOnce()) field.current?.blur();
    typing();
  };
  // Nothing came of the wish but words, a question as a rule: they stand over the field, to be answered in it.
  const asks = blank && run && !run.steps.length ? run.said : null;
  const line = doing ? null : (trouble?.text ?? (run && !asks ? run.said || tr("Stopped halfway.") : page && page.left < page.need ? spentText() : null));
  // Beside the sentence of the wish it takes back, Undo needs no more words. When the line is about a wish after it, which
  // failed or was only answered, the plan on the page can still go, by its name.
  const own = done === run && (!trouble || trouble.halfway);
  const undo = !done || !shown ? null : own ? tr("Undo") : blank ? null : tr("Undo the plan");

  return (
    <div
      ref={root}
      className={`mx-auto flex w-full max-w-[792px] flex-col pb-6 md:px-6 ${blank ? "" : "md:pb-16"}`}
    >
      {/* A little above the middle of the page, where the eye rests; more words go up, and the field stays where it is. */}
      {blank && (
        <div aria-live="polite" className="flex min-h-[calc(26dvh+28px)] flex-col justify-end px-4 pb-5 text-center md:min-h-[calc(26dvh+32px)] md:pb-6">
          <h2 key={asks} className={`mx-auto max-w-[600px] animate-rise font-display text-title-2 font-semibold text-balance text-ink md:text-title ${later}`}>
            {asks ?? tr("Which day shall we plan?")}
          </h2>
        </div>
      )}

      {/* (over a plan it stays at the top, and hides the rows that go by behind it, their edges too) */}
      <div className={blank ? "px-3 md:px-0" : "bg-surface px-3 pt-1 md:sticky md:top-0 md:z-10 md:-mx-6 md:px-6 md:pt-3"}>
        <Field
          field={field}
          agent={agent}
          placeholder={blank ? tr("Tasks for Friday, a light day") : tr("Change it, or plan another day")}
          onSend={send}
          onStop={() => {
            agent.stop();
            typing();
          }}
        />
      </div>

      <div role="status" className={`text-callout text-pretty text-ink ${blank ? "px-4 text-center text-ink-2" : "px-6 md:px-3"}`}>
        {doing ? (
          <p key="doing" className={`flex animate-rise items-center gap-2.5 pt-4 pb-1 text-ink-3 ${blank ? "justify-center" : ""}`}>
            <Dots />
            {doingText(doing.days, state.todayKey)}
          </p>
        ) : (
          line && (
            <p key={trouble ? "trouble" : run?.id} className="animate-rise pt-4 pb-1">
              {line}
              {undo && (
                <>
                  {" "}
                  <button
                    type="button"
                    onClick={() => {
                      agent.undo();
                      typing();
                    }}
                    className="tap relative font-medium whitespace-nowrap text-ink-2 underline decoration-ink-4 underline-offset-[3px] transition-colors duration-(--duration-fast) hover:text-ink hover:decoration-current"
                  >
                    {undo}
                  </button>
                </>
              )}
            </p>
          )
        )}
      </div>

      {!blank && <div ref={plan}>{shown && <TaskTable sections={sections} state={state} actions={actions} grouped />}</div>}
      {blank && !doing && !line && !asks && (
        <div className={`flex animate-rise flex-col items-center px-4 text-center ${later}`}>
          <div className="mt-4 flex flex-wrap justify-center gap-2">
            {wishes(state.todayKey).map((wish) => (
              <button
                key={wish}
                type="button"
                onClick={() => send(wish)}
                className="tap relative h-8 rounded-full px-3.5 text-footnote font-medium text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)] transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line"
              >
                {wish}
              </button>
            ))}
          </div>
          {page && <p className="mt-7 animate-rise text-footnote text-balance text-ink-3">{basis(page)}</p>}
        </div>
      )}
      {!!page?.notes && !(blank && doing) && <Memory notes={page.notes} onSave={agent.remembers} className={blank ? "mt-1 self-center px-4 text-center" : "mt-4 px-6 md:px-3"} />}
    </div>
  );
}

/** What it is doing: reading, then the day it is at. */
function doingText(days: string[], todayKey: string) {
  const at = days.at(-1);
  if (!at) return tr("Reading your history");
  return tr("Planning {day}", { day: relativeDay(at, todayKey)?.toLowerCase() ?? midSentence(formatMedium(parseYmd(at))) });
}

/** Where the wish is written: Enter sends it. While it is carried out its words stay, and the button stops the agent. */
function Field({
  field,
  agent,
  placeholder,
  onSend,
  onStop,
}: {
  field: RefObject<HTMLTextAreaElement | null>;
  agent: Agent;
  placeholder: string;
  onSend: (words: string) => void;
  onStop: () => void;
}) {
  const { doing, draft, drafted } = agent;
  const [text, setText] = useState(draft.current);
  /** Whether anything was written here since: ⌘Z is about that then; before, it takes back the plan, as outside the field. */
  const [typed, setTyped] = useState(false);
  // Changed by the agent: sent, or handed back to be put another way.
  useLayoutEffect(() => {
    setText(draft.current);
    setTyped(false);
  }, [draft, drafted]);
  useEffect(() => {
    // (not over a question that came up with the page)
    if (typesAtOnce() && !document.querySelector("[data-floating]")) field.current?.focus({ preventScroll: true });
  }, [field]);

  const send = () => {
    if (text.trim() && !doing) onSend(text);
  };

  return (
    <div
      data-flip={FIELD}
      onClick={(e) => e.target === e.currentTarget && field.current?.focus()}
      className="flex cursor-text items-end gap-2 rounded-2xl bg-surface py-2.5 pr-2.5 pl-4 shadow-[0_0_0_1px_var(--ink-4),var(--shadow-write)] transition-shadow duration-(--duration-fast) focus-within:shadow-[0_0_0_1px_var(--ink-3),var(--shadow-write)]"
    >
      <AutoTextarea
        ref={field}
        value={doing ? doing.words : text}
        readOnly={!!doing}
        onChange={(e) => {
          draft.current = e.target.value;
          setText(e.target.value);
          setTyped(true);
        }}
        onKeyDown={(e) => {
          if (e.nativeEvent.isComposing) return;
          if (e.key === "Enter" && !e.shiftKey) {
            e.preventDefault();
            send();
          } else if (e.key === "Escape") {
            e.preventDefault();
            if (doing) onStop();
            else e.currentTarget.blur();
          }
        }}
        data-untouched={typed || text ? undefined : ""}
        placeholder={placeholder}
        aria-label={tr("What should be planned?")}
        maxLength={WISH_MAX}
        enterKeyHint="send"
        className={`max-h-[40dvh] flex-1 overflow-y-auto py-[5px] text-[16px] leading-[22px] ${doing ? "text-ink-2" : "text-ink"}`}
      />
      <IconButton
        variant="primary"
        label={doing ? tr("Stop") : tr("Send")}
        tip={doing ? tr("Stop") : `${tr("Send")} (↵)`}
        disabled={!doing && !text.trim()}
        onClick={doing ? onStop : send}
      >
        {doing ? <StopIcon size={14} /> : <ArrowUpIcon />}
      </IconButton>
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
    <div className={`w-full max-w-[560px] text-footnote ${className}`}>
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
          className="rounded-[10px] px-3 py-2 text-left text-[16px] leading-[22px] text-ink shadow-[0_0_0_1px_var(--ink-4)] md:text-footnote"
        />
      ) : (
        <button type="button" onClick={() => setText(notes)} data-tip={tr("Edit")} className="tap relative animate-rise [text-align:inherit] text-pretty text-ink-3 transition-colors duration-(--duration-fast) hover:text-ink">
          {rich("Remembers: {notes}", { notes })}
        </button>
      )}
    </div>
  );
}
