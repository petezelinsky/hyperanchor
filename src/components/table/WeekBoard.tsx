"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { addDays, dayShort, parseYmd, ymd } from "@/lib/dates";
import type { Task } from "@/lib/types";
import { num, tr } from "@/lib/i18n";
import { useDrag } from "../drag";
import { PlusIcon } from "../icons";
import { motion } from "../motion";
import { Menu } from "../ui";
import { ComposerSize } from "./ComposerSize";
import { taskMenu, type MenuState } from "./TaskTable";
import { TaskRow } from "./TaskRow";
import type { Composer, Section, TableActions, TableState } from "./types";

/** A one-line composer at the bottom of a column: Enter adds and stays open, Esc closes. */
function ComposerCard({ composer, actions, sizing }: { composer: Composer; actions: TableActions; sizing: boolean }) {
  const ref = useRef<HTMLTextAreaElement>(null);
  // The text lives here while it's typed, so a key press redraws this card and nothing else.
  const [title, setTitle] = useState("");
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    setTitle("");
    ref.current?.focus();
    // The field that was here just became the task; a new one appears in its place.
    box.current?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: motion().fast, easing: motion().out });
  }, [composer.nonce]);
  return (
    <div ref={box} data-editing="true" className="rounded-[8px] bg-surface px-2 py-[7px] shadow-[0_0_0_1px_var(--ink-4)]">
      <textarea
        ref={ref}
        rows={2}
        value={title}
        onChange={(e) => {
          const next = e.target.value.replace(/\n/g, " ");
          setTitle(next);
          actions.composerChange({ title: next });
        }}
        onKeyDown={(e) => {
          if (e.nativeEvent.isComposing) return;
          if (e.key === "Enter") {
            e.preventDefault();
            actions.composerSubmit(true);
          } else if (e.key === "Escape") {
            e.preventDefault();
            e.stopPropagation();
            actions.composerCancel();
          }
        }}
        placeholder={tr("New task")}
        aria-label={tr("New task title")}
        maxLength={500}
        className="block w-full resize-none bg-transparent text-footnote text-ink outline-none"
      />
      {/* The size, where a card shows it: bottom right. A dash holds its place while Claude guesses. */}
      {sizing && (
        <div className="-mt-0.5 -mr-1 -mb-0.5 flex h-[22px] items-center justify-end">
          <ComposerSize title={title} nonce={composer.nonce} sizing={sizing} actions={actions} field={ref} compact />
        </div>
      )}
    </div>
  );
}

/**
 * The week as seven lanes that run the height of the screen, split by hairlines; today's lane is shaded. Each day's head
 * is centred: its name over its date (today's in bold, nothing heavier), how much is done on the left and + on the right
 * (not on days gone by), and a thin line under it that fills as tasks get done. Then what's left, as cards, and what's
 * finished below them, quieter. Days gone by step back a little (80%) and come forward under the pointer, or while
 * something in them is picked, written or carried over them. A new task starts at the top of its day; a lane takes a
 * drop anywhere.
 */
export function WeekBoard({ sections, state, actions }: { sections: Section[]; state: TableState; actions: TableActions }) {
  const [menu, setMenu] = useState<MenuState>(null);
  const openMenu = useCallback((task: Task, anchor: DOMRect | { x: number; y: number }, trigger?: HTMLElement) => setMenu({ task, anchor, trigger }), []);
  const drag = useDrag();
  const root = useRef<HTMLDivElement>(null);
  const tomorrow = ymd(addDays(parseYmd(state.todayKey), 1));

  useEffect(() => {
    if (!state.selectedId) return;
    root.current?.querySelector(`[data-task-row="${state.selectedId}"]`)?.scrollIntoView({ block: "nearest" });
  }, [state.selectedId]);

  const goalTitles = new Map(state.goals.map((g) => [g.id, g.title]));
  const card = (t: Task, list: string) => (
    <TaskRow
      key={t.id}
      variant="card"
      task={t}
      goal={t.goalId ? goalTitles.get(t.goalId) : undefined}
      selected={state.selectedId === t.id}
      active={menu?.task.id === t.id}
      editingField={state.editing?.id === t.id ? state.editing.field : null}
      writing={state.writingPart === t.id}
      tomorrow={tomorrow}
      actions={actions}
      onMenu={openMenu}
    />
  );

  return (
    // Pulled out by the lanes' and rows' padding: day names and checkboxes line up with the page title, and a hovered
    // row's box hangs just outside that line, as in Day.
    <div ref={root} role="grid" aria-label={tr("Tasks")} className="grid grid-cols-7">
      {sections.map((s) => {
        const d = parseYmd(s.date);
        const isToday = s.date === state.todayKey;
        const past = s.date < state.todayKey;
        const done = s.completed ?? [];
        const all = s.tasks.length + done.length;
        const doneN = done.length + s.tasks.filter((t) => t.done).length;
        const hot = drag.target?.zone === "list" && drag.target.date === s.date;
        const composing = state.composer?.date === s.date;
        // A day gone by is quieter (`day-gone` in globals.css), unless the person is at work in it.
        const held = (t: Task) => t.id === state.selectedId || t.id === menu?.task.id || t.id === state.editing?.id || t.id === state.writingPart;
        const quiet = past && !hot && !composing && !s.tasks.some(held) && !done.some(held);
        return (
          <div
            key={s.date}
            role="rowgroup"
            aria-label={`${dayShort(d)}, ${d.getDate()}`}
            data-drop-date={s.date}
            data-drop-zone="list"
            data-drop-list=""
            // A double click on a column's free space adds a task to that day.
            onDoubleClick={(e) => {
              if (!(e.target as HTMLElement).closest("[data-task-row], [data-editing], button, textarea, input")) actions.openComposer(s.date);
            }}
            // Lanes, not boxes: a hairline between days; only today's is shaded.
            className={`group/col flex min-h-[max(420px,calc(100dvh-56px))] min-w-0 flex-col border-l border-line px-2 pb-3 transition-colors duration-(--duration-fast) first:border-l-0 ${
              hot ? "bg-accent-soft" : isToday ? "bg-surface-2" : ""
            }`}
          >
            {/* The lane's hairline keeps its weight; what's in the lane steps back. */}
            <div
              data-quiet={quiet ? "" : undefined}
              className={`flex min-h-0 flex-1 flex-col transition-opacity duration-(--duration-base) ${quiet ? "day-gone group-hover/col:day-here group-focus-within/col:day-here" : ""}`}
            >
              <div className="px-0.5 pt-3.5">
                <div className="grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center gap-1">
                  {/* How much is done, quiet, on the left; + on the right, where the hand goes after reading the day. */}
                  <span className="tabular truncate pl-1 text-caption text-ink-3" aria-label={all ? tr("{done} of {total} done", { done: num(doneN), total: num(all) }) : undefined}>
                    {all ? `${doneN}/${all}` : ""}
                  </span>
                  <div className="flex flex-col items-center">
                    <span className={`text-caption leading-4 font-medium ${isToday ? "text-accent-ink" : "text-ink-3"}`}>{dayShort(d)}</span>
                    <span
                      className={`tabular mt-0.5 flex h-8 items-center justify-center text-[19px] leading-none tracking-[-0.02em] ${
                        isToday ? "font-semibold text-accent-ink" : past ? "font-medium text-ink-3" : "font-medium text-ink"
                      }`}
                    >
                      {d.getDate()}
                    </span>
                  </div>
                  <span className="flex justify-end">
                    {!past && (
                      <button
                        type="button"
                        aria-label={tr("New task on {day}", { day: `${dayShort(d)} ${d.getDate()}` })}
                        data-tip={tr("New task")}
                        onClick={() => actions.openComposer(s.date)}
                        className="tap relative flex size-6 flex-none items-center justify-center rounded-full text-ink-3 opacity-0 transition-[opacity,color,background-color] duration-(--duration-fast) group-hover/col:opacity-100 hover:bg-surface hover:text-ink hover:shadow-[inset_0_0_0_1px_var(--line-2)] focus-visible:opacity-100 pointer-coarse:opacity-100"
                      >
                        <PlusIcon size={13} />
                      </button>
                    )}
                  </span>
                </div>
                {/* The day's progress: a thin line that fills as tasks get done. */}
                <div aria-hidden="true" className="mx-1 mt-3 mb-2.5 h-[2px] overflow-hidden rounded-full bg-line">
                  <div
                    className={`h-full origin-left rounded-full transition-transform duration-(--duration-data) ease-out ${isToday ? "bg-accent" : "bg-ink-3"}`}
                    style={{ transform: `scaleX(${all ? doneN / all : 0})` }}
                  />
                </div>
              </div>
              <div data-list="open" className="flex flex-col gap-1.5">
                {composing && <ComposerCard composer={state.composer!} actions={actions} sizing={state.sizing} />}
                {s.tasks.map((t) => card(t, "open"))}
              </div>
              {done.length > 0 && (
                <div data-list="done" className={`${s.tasks.length || composing ? "mt-3" : ""} flex flex-col gap-1.5`}>
                  {done.map((t) => card(t, "done"))}
                </div>
              )}
            </div>
          </div>
        );
      })}
      {menu && (
        <Menu
          anchor={menu.anchor}
          trigger={menu.trigger}
          align="end"
          label={tr("Actions for {title}", { title: menu.task.title })}
          entries={taskMenu(menu.task, state.todayKey, actions, state.goals)}
          onClose={() => setMenu(null)}
        />
      )}
    </div>
  );
}
