"use client";

import { useRef } from "react";
import { addDays, dayName, formatLong, formatShort, midSentence, parseYmd, ymd } from "@/lib/dates";
import type { Task } from "@/lib/types";
import { num, tr } from "@/lib/i18n";
import { useDrag, useDropTarget } from "../drag";
import { doneOf } from "../ui";
import { dayState, shortDay } from "./dayState";
import { AddToDay, ComposerRow, Fold, Landing, NewTaskRow } from "./ListRows";
import { TaskMenu, useTaskMenu } from "./TaskMenu";
import { TaskRow } from "./TaskRow";
import type { Section, TableActions, TableState } from "./types";
import { usePickedRow } from "./usePickedRow";

/** Draws a task's row the way the table does (its pick, its menu, its goal); `from`: see TaskRow. */
export type RowOf = (task: Task, from?: string) => React.ReactNode;

/**
 * Tasks as a list: one day of them with a line to add to it on top and what's done folded away under it (Day, and the
 * chosen day under the phone's month), or, `grouped`, several days one under another, each under its own head (Week,
 * where seven lanes don't fit, and the days the agent planned).
 */
export function TaskTable({
  sections,
  state,
  actions,
  grouped = false,
  completedOpen = true,
  onCompletedOpen,
  cleared,
  between,
  onSpeak,
  onOpenDay,
}: {
  sections: Section[];
  state: TableState;
  actions: TableActions;
  grouped?: boolean;
  /** Whether the Done group is open. */
  completedOpen?: boolean;
  onCompletedOpen?: (open: boolean) => void;
  /** One quiet line under "New task" when nothing is left to do (or nothing was planned). */
  cleared?: React.ReactNode;
  /** What goes between the open tasks and Done (what's suggested for the day, what's open from earlier ones). */
  between?: (row: RowOf) => React.ReactNode;
  /** Opens the voice screen (the small Speak button beside "New task"). */
  onSpeak?: () => void;
  /** Several days: opens one of them, from its head (without it the head is only its name). */
  onOpenDay?: (date: string) => void;
}) {
  const { menu, openMenu, closeMenu } = useTaskMenu();
  const root = useRef<HTMLDivElement>(null);
  const { dragging } = useDrag();
  const target = useDropTarget();
  usePickedRow(root, state.selectedId);

  const tomorrow = ymd(addDays(parseYmd(state.todayKey), 1));
  const goalTitles = new Map(state.goals.map((g) => [g.id, g.title]));
  const row = (t: Task, from?: string, day?: string) => (
    <TaskRow
      key={t.id}
      task={t}
      from={from}
      brief={grouped}
      selected={state.selectedId === t.id}
      active={menu?.task.id === t.id}
      rest={state.selectedId === t.id && !!menu && menu.task.id !== t.id}
      editing={state.editing?.id === t.id}
      writing={state.writingPart === t.id}
      swipeTo={from ? state.todayKey : t.done || t.date === tomorrow ? undefined : tomorrow}
      goal={t.goalId ? goalTitles.get(t.goalId) : undefined}
      day={day}
      actions={actions}
      onMenu={openMenu}
    />
  );
  /** A day's own rows. (What was just said for another day is among them for a moment, and names it.) */
  const rows = (s: Section, tasks: Task[]) => tasks.map((t) => row(t, undefined, t.date === s.date ? undefined : shortDay(t.date, state.todayKey)));
  return (
    <div ref={root} className="@container/list">
      {sections.map((s) => {
        const { day, today, past, composing, hot, quiet, total, done } = dayState(s, state, menu, dragging, target);
        const lit = grouped && hot;
        const filled = s.tasks.length > 0;
        const name = "flex h-6 min-w-0 items-baseline gap-2";
        const words = (
          <>
            <span className={`flex-none font-semibold ${today ? "text-accent-ink" : past ? "text-ink-3" : "text-ink"}`}>{today ? tr("Today") : dayName(day)}</span>
            <span className="truncate text-ink-3">{today ? midSentence(`${dayName(day)}, ${formatShort(day)}`) : formatShort(day)}</span>
          </>
        );
        return (
          <section
            key={s.date}
            aria-label={formatLong(day)}
            data-today={today ? "" : undefined}
            // Each day is a drop zone; its open rows set the order a dragged task lands in.
            data-drop-date={s.date}
            data-drop-zone="list"
            data-drop-list=""
            // (lit, the day stands 4px out around its cards)
            className={`rounded-[10px] px-4 transition-[background-color,box-shadow,opacity] duration-(--duration-fast) md:px-0 ${
              lit ? "bg-accent-soft shadow-[0_0_0_4px_var(--accent-soft)]" : ""
            } ${grouped && quiet ? "day-gone hover:day-here focus-within:day-here" : ""}`}
          >
            {grouped && (
              // A head per day, over its cards: its name and date (today's name in the accent, nothing heavier; a click
              // opens the day), how much is done, and + to add to it (not to days gone by), right above what the cards end with.
              <div className="flex h-11 items-end justify-between gap-3 pr-3.5 pb-1 pl-3">
                <h2 aria-current={today ? "date" : undefined} className="flex min-w-0 text-footnote leading-6">
                  {onOpenDay ? (
                    <button
                      type="button"
                      onClick={() => onOpenDay(s.date)}
                      data-tip={tr("Open day")}
                      className={`tap relative -ml-2 rounded-full px-2 transition-colors duration-(--duration-fast) hover:bg-surface-3 active:bg-line ${name}`}
                    >
                      {words}
                    </button>
                  ) : (
                    <span className={name}>{words}</span>
                  )}
                </h2>
                {/* (every day keeps the +'s place) */}
                <span className="flex h-6 flex-none items-center gap-2.5">
                  {total > 0 && (
                    <span role="img" aria-label={doneOf(done, total)} className="tabular text-caption text-ink-3">
                      {tr("{done} of {total}", { done: num(done), total: num(total) })}
                    </span>
                  )}
                  {past ? <span className="w-6" /> : <AddToDay day={day} on={state.bar ? state.bar.date === s.date : undefined} onClick={() => actions.openComposer(s.date)} />}
                </span>
              </div>
            )}
            {/* A new task starts at the top of its day, and lands there. */}
            {composing ? (
              <ComposerRow key={state.composer!.nonce} composer={state.composer!} actions={actions} sizing={state.sizing} className={grouped ? "mt-1.5" : ""} />
            ) : (
              !grouped && !state.bar && <NewTaskRow onClick={() => actions.openComposer(s.date)} onSpeak={onSpeak} />
            )}
            <div data-list="open" role={s.tasks.length ? "list" : undefined} className={`flex flex-col gap-1.5 ${filled ? `pt-1.5 ${grouped ? "pb-2" : ""}` : ""}`}>
              {rows(s, s.tasks)}
              {!s.tasks.length && !composing && !s.spoken && cleared}
            </div>
            {state.bar?.writing && state.bar.date === s.date && <Landing />}
            {!grouped && between?.(row)}
            {s.completed.length > 0 &&
              (grouped ? (
                <div data-list="done" role="list" aria-label={tr("Done")} className="flex flex-col gap-1.5 pb-2">
                  {rows(s, s.completed)}
                </div>
              ) : (
                <Fold name="done" label={tr("Done")} count={s.completed.length} open={completedOpen} onToggle={() => onCompletedOpen?.(!completedOpen)}>
                  <div data-list="done" role="list" aria-label={tr("Done")} className="flex flex-col gap-1.5">
                    {rows(s, s.completed)}
                  </div>
                </Fold>
              ))}
          </section>
        );
      })}
      {menu && <TaskMenu menu={menu} state={state} actions={actions} onClose={closeMenu} />}
    </div>
  );
}
