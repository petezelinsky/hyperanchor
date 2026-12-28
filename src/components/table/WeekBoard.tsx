"use client";

import { useRef } from "react";
import { dayShort, formatLong, midSentence } from "@/lib/dates";
import type { Task } from "@/lib/types";
import { tr } from "@/lib/i18n";
import { AutoTextarea } from "../AutoTextarea";
import { useDrag, useDropTarget } from "../drag";
import { BoxShape } from "../marks";
import { Tally } from "../ui";
import { ComposerSize } from "./ComposerSize";
import { dayState } from "./dayState";
import { AddToDay, useComposer } from "./ListRows";
import { TaskMenu, useTaskMenu } from "./TaskMenu";
import { TaskRow } from "./TaskRow";
import type { Composer, Section, TableActions, TableState } from "./types";
import { usePickedRow } from "./usePickedRow";

/**
 * A new task on the board: a card laid out as the ones under it, its box still empty, that grows with the words (six
 * lines at most, then they scroll). Enter adds it and stays open for the next, Esc closes it.
 */
function ComposerCard({ composer, actions, sizing }: { composer: Composer; actions: TableActions; sizing: boolean }) {
  const { title, box, field, fieldRef } = useComposer<HTMLTextAreaElement>(composer, actions);
  return (
    <div {...box} className="rounded-[8px] bg-surface px-2 py-[7px] shadow-[0_0_0_1px_var(--ink-4),var(--shadow-write)]">
      <div className="flex items-start gap-2">
        <BoxShape size={16} className="mt-px" />
        <AutoTextarea {...field} className="max-h-[108px] min-w-0 flex-1 overflow-y-auto! text-footnote text-ink" />
      </div>
      {/* The size, where a card shows it: bottom right. A dash holds its place while Claude guesses. */}
      {sizing && (
        <div className="mt-1 -mr-1 -mb-0.5 flex h-[22px] items-center justify-end">
          <ComposerSize key={composer.nonce} title={title} sizing={sizing} onSize={actions.composerChange} field={fieldRef} compact />
        </div>
      )}
    </div>
  );
}

/**
 * The week as seven lanes that run the height of the work area, split by hairlines; today's lane is shaded. Each day's
 * head stays in view over its tasks: its name over its date (today's in bold, nothing heavier; a click opens the day),
 * how much is done on the left and + on the right (not on days gone by), and a thin line under it that fills as tasks
 * get done. Then what's left, as cards, and what's finished below them, quieter. Days gone by step back a little (80%)
 * and come forward under the pointer, or while something in them is picked, written or carried over them. A new task
 * starts at the top of its day; a lane takes a drop anywhere.
 */
export function WeekBoard({ sections, state, actions, onOpenDay }: { sections: Section[]; state: TableState; actions: TableActions; onOpenDay: (date: string) => void }) {
  const { menu, openMenu, closeMenu } = useTaskMenu();
  const { dragging } = useDrag();
  const target = useDropTarget();
  const root = useRef<HTMLDivElement>(null);
  usePickedRow(root, state.selectedId);

  const goalTitles = new Map(state.goals.map((g) => [g.id, g.title]));
  const card = (t: Task) => (
    <TaskRow
      key={t.id}
      variant="card"
      task={t}
      goal={t.goalId ? goalTitles.get(t.goalId) : undefined}
      selected={state.selectedId === t.id}
      active={menu?.task.id === t.id}
      rest={state.selectedId === t.id && !!menu && menu.task.id !== t.id}
      editing={state.editing?.id === t.id}
      writing={state.writingPart === t.id}
      actions={actions}
      onMenu={openMenu}
    />
  );

  return (
    <div ref={root} data-board="" className="grid flex-1 grid-cols-7">
      {sections.map((s) => {
        const { day, today, past, composing, hot, quiet, total, done } = dayState(s, state, menu, dragging, target);
        // (what's in the lane steps back, not the lane: its hairline and its head's ground keep their weight)
        const back = `transition-opacity duration-(--duration-base) ${quiet ? "day-gone group-focus-within/col:day-here group-hover/col:day-here" : ""}`;
        const ground = `transition-colors duration-(--duration-fast) ${hot ? "bg-accent-soft" : today ? "bg-surface-2" : "bg-surface"}`;
        return (
          <section
            key={s.date}
            aria-label={formatLong(day)}
            data-drop-date={s.date}
            data-drop-zone="list"
            data-drop-list=""
            // A double click on a column's free space adds a task to that day.
            onDoubleClick={(e) => {
              if (!(e.target as HTMLElement).closest("[data-task-row], [data-editing], button, textarea, input")) actions.openComposer(s.date);
            }}
            className={`group/col flex min-w-0 flex-col border-l border-line px-2 pb-3 first:border-l-0 ${ground}`}
          >
            <div className={`sticky top-0 z-[3] -mx-2 px-2.5 pt-3 pb-2.5 ${ground}`}>
              <div className={back}>
                {/* How much is done, quiet, on the left; + on the right, where the hand goes after reading the day: both
                    on the line of the date. */}
                <div className="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-end gap-1">
                  <Tally done={done} total={total} className="flex h-8 items-center truncate pl-1 text-caption" />
                  <h2>
                    <button
                      type="button"
                      onClick={() => onOpenDay(s.date)}
                      aria-label={tr("Open {day}", { day: midSentence(formatLong(day)) })}
                      aria-current={today ? "date" : undefined}
                      data-tip={tr("Open day")}
                      className="flex min-w-11 flex-col items-center rounded-[10px] px-2 pt-0.5 transition-colors duration-(--duration-fast) hover:bg-surface-3 active:bg-line"
                    >
                      <span className={`text-caption leading-4 font-medium ${today ? "text-accent-ink" : "text-ink-3"}`}>{dayShort(day)}</span>
                      <span
                        className={`tabular flex h-8 items-center justify-center text-[19px] leading-none tracking-[-0.02em] ${
                          today ? "font-semibold text-accent-ink" : past ? "font-medium text-ink-3" : "font-medium text-ink"
                        }`}
                      >
                        {day.getDate()}
                      </span>
                    </button>
                  </h2>
                  <span className="flex h-8 items-center justify-end">{!past && <AddToDay day={day} onClick={() => actions.openComposer(s.date)} />}</span>
                </div>
                {/* The day's progress: a thin line that fills as tasks get done. */}
                <div aria-hidden="true" className="mx-1 mt-2.5 h-[2px] overflow-hidden rounded-full bg-line">
                  <div
                    className={`h-full origin-left rounded-full transition-transform duration-(--duration-data) ease-out ${today ? "bg-accent" : "bg-ink-3"}`}
                    style={{ transform: `scaleX(${total ? done / total : 0})` }}
                  />
                </div>
              </div>
            </div>
            {/* (the cards' edge is drawn just outside them: 1px keeps the first one's out from under the head) */}
            <div className={`@container/lane flex flex-1 flex-col pt-px ${back}`}>
              {composing && <ComposerCard key={state.composer!.nonce} composer={state.composer!} actions={actions} sizing={state.sizing} />}
              <div data-list="open" role={s.tasks.length ? "list" : undefined} className={`flex flex-col gap-1.5 ${composing && s.tasks.length ? "mt-1.5" : ""}`}>
                {s.tasks.map(card)}
              </div>
              {s.completed.length > 0 && (
                <div data-list="done" role="list" aria-label={tr("Done")} className={`flex flex-col gap-1.5 ${s.tasks.length || composing ? "mt-3" : ""}`}>
                  {s.completed.map(card)}
                </div>
              )}
            </div>
          </section>
        );
      })}
      {menu && <TaskMenu menu={menu} state={state} actions={actions} onClose={closeMenu} />}
    </div>
  );
}
