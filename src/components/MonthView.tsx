"use client";

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { addDays, formatLong, monthGrid, MONTHS, parseYmd, weekdayNames, ymd } from "@/lib/dates";
import { progressOf } from "@/lib/parts";
import type { Task } from "@/lib/types";
import { num, tr } from "@/lib/i18n";
import { useDrag, useDropTarget } from "./drag";
import { ArrowRightIcon, PlusIcon, XIcon } from "./icons";
import { BoxMark } from "./marks";
import { useRoom } from "./media";
import { motion, reducedMotion } from "./motion";
import { MiniMonth } from "./Sidebar";
import { TaskMenu, useTaskMenu } from "./table/TaskMenu";
import { TaskTable } from "./table/TaskTable";
import type { Section, TableActions, TableState } from "./table/types";
import { Button, Checkbox, doneOf, IconButton, Popover, Tally } from "./ui";
import { useLine } from "./useLine";

/** px of work area below which the tasks written in the grid's days would be stubs, and the month becomes numbers. */
const GRID_MIN = 640;
/** A line of a day in the grid (12/16px) and the 3px between two of them. */
const LINE = 19;

type Props = {
  year: number;
  month: number;
  selected: string;
  /** The chosen day's tasks, as Day has them. */
  section: Section;
  byDate: (key: string) => Task[];
  state: TableState;
  actions: TableActions;
  /** The month has come from the server: until then no day says it is empty. */
  ready: boolean;
  onShift: (n: number) => void;
  onSelectDate: (key: string) => void;
  onOpenDay: (key: string) => void;
  /** Opens a day with one of its tasks picked. */
  onOpenTask: (task: Task) => void;
  /** A task written in a day's window; it lands after the one written there just before. Returns the new one's id. */
  onCreate: (date: string, title: string, after?: string) => string;
  onSpeak?: () => void;
  completedOpen: boolean;
  onCompletedOpen: (open: boolean) => void;
};

/**
 * The month, from edge to edge of the work area. Where there is room, the whole month as a grid that fills the height,
 * the tasks written in the days; a click on a day opens it in a small window. On phones (and wherever the page is as
 * narrow) the month as numbers, and the chosen day under it. Which month it is, and the way to others, is in the bar above.
 */
export function MonthView(props: Props) {
  const [box, setBox] = useState<HTMLDivElement | null>(null);
  const grid = useRoom(box, GRID_MIN);
  return (
    <div ref={setBox} className="flex min-h-full flex-col">
      {grid === true && <MonthGrid key={`${props.year}-${props.month}`} {...props} />}
      {grid === false && <MonthNumbers {...props} />}
    </div>
  );
}

/** What's left first, then what's done. */
const ordered = (tasks: Task[]) => [...tasks.filter((t) => !t.done), ...tasks.filter((t) => t.done)];

/** A finger this far to the side (px) turns the month. */
const TURN = 56;

/**
 * The phone's month turned with a finger: it goes along a little, and past a point the next one (or the one before) comes
 * in its place, from the side it was called from. Turned with the arrows, it comes in the same way.
 */
function useTurning(month: number, onShift: (n: number) => void) {
  const grid = useRef<HTMLDivElement>(null);
  const shown = useRef(month);
  useLayoutEffect(() => {
    const way = Math.sign(month - shown.current);
    shown.current = month;
    const el = grid.current;
    if (!way || !el) return;
    el.style.transform = "";
    const still = reducedMotion();
    el.animate([{ opacity: 0, transform: still ? "none" : `translateX(${way * 40}px)` }, { opacity: 1, transform: "none" }], { duration: still ? motion().reduced : motion().base, easing: motion().out });
  }, [month]);
  const finger = useRef<{ id: number; x: number; y: number; on: boolean } | null>(null);
  const turned = useRef(0);
  const move = (dx: number, back = false) => {
    const el = grid.current;
    if (!el) return;
    el.style.transition = back ? "transform var(--duration-base) var(--ease-out), opacity var(--duration-base)" : "none";
    el.style.transform = dx ? `translateX(${dx * 0.6}px)` : "";
    el.style.opacity = dx ? String(1 - Math.min(0.5, Math.abs(dx) / 300)) : "";
  };
  return {
    ref: grid,
    onPointerDown: (e: React.PointerEvent) => {
      if (e.pointerType === "touch") finger.current = { id: e.pointerId, x: e.clientX, y: e.clientY, on: false };
    },
    onPointerMove: (e: React.PointerEvent) => {
      const f = finger.current;
      if (!f || f.id !== e.pointerId || document.documentElement.dataset.dragging !== undefined) return;
      const dx = e.clientX - f.x;
      const dy = e.clientY - f.y;
      if (!f.on) {
        if (Math.abs(dy) > 10 && Math.abs(dy) >= Math.abs(dx)) return void (finger.current = null);
        if (Math.abs(dx) < 10) return;
        f.on = true;
        e.currentTarget.setPointerCapture(e.pointerId);
      }
      move(dx);
    },
    onPointerUp: (e: React.PointerEvent) => {
      const f = finger.current;
      finger.current = null;
      if (!f?.on) return;
      turned.current = performance.now();
      const dx = e.clientX - f.x;
      if (Math.abs(dx) < TURN) return move(0, true);
      move(0);
      onShift(dx < 0 ? 1 : -1);
    },
    onPointerCancel: () => {
      if (finger.current?.on) move(0, true);
      finger.current = null;
    },
    /** (the day the finger came up on isn't picked) */
    onClickCapture: (e: React.MouseEvent) => {
      if (performance.now() - turned.current > 400) return;
      turned.current = 0;
      e.stopPropagation();
      e.preventDefault();
    },
  };
}

/** The month as numbers (dark where something is still to do), and the chosen day as its own page has it. */
function MonthNumbers({ year, month, selected, section, byDate, state, actions, ready, onShift, onSelectDate, onOpenDay, onSpeak, completedOpen, onCompletedOpen }: Props) {
  const total = section.tasks.length + section.completed.length;
  const done = section.completed.length + section.tasks.filter((t) => t.done).length;
  const turning = useTurning(year * 12 + month, onShift);
  return (
    <>
      <div data-month="" {...turning} className="touch-pan-y touch-pinch-zoom px-2.5 pt-1 pb-2 md:px-6">
        <MiniMonth large head={false} year={year} month={month} selected={selected} todayKey={state.todayKey} byDate={byDate} onShift={onShift} onSelect={onSelectDate} />
      </div>
      <div className="mb-1 flex h-11 items-center justify-between gap-3 border-y border-line bg-surface-2 pr-4 pl-2 md:pr-9 md:pl-7">
        <button
          type="button"
          onClick={() => onOpenDay(selected)}
          className="tap relative flex h-8 min-w-0 items-center gap-1.5 rounded-full px-2 text-footnote font-semibold transition-colors duration-(--duration-fast) hover:bg-surface-3 active:bg-line"
        >
          <span className="truncate">{formatLong(parseYmd(selected))}</span>
          <ArrowRightIcon size={12} className="flex-none text-ink-3" />
        </button>
        {total > 0 && (
          <span role="img" aria-label={doneOf(done, total)} className="tabular flex-none text-footnote text-ink-3">
            {tr("{done} of {total}", { done: num(done), total: num(total) })}
          </span>
        )}
      </div>
      <div className="pb-6 md:px-6">
        <TaskTable
          key={selected}
          sections={[section]}
          state={state}
          actions={actions}
          onSpeak={onSpeak}
          completedOpen={completedOpen}
          onCompletedOpen={onCompletedOpen}
          cleared={
            ready ? (
              <p className="flex h-12 items-center pl-[42px] text-body text-ink-3">
                {!total ? tr("Nothing planned.") : selected === state.todayKey ? tr("All done for today.") : tr("Everything on this day is done.")}
              </p>
            ) : null
          }
        />
      </div>
    </>
  );
}

/**
 * The whole month as a grid, the tasks written in the days (as many as a day has lines for). A click on a day
 * opens it in a small window beside it, a second one closes it, a double click goes to the day itself. One Tab stop for
 * all of them: the arrows go from day to day, Enter opens one.
 */
function MonthGrid({ year, month, selected, byDate, state, actions, ready, onSelectDate, onOpenDay, onOpenTask, onCreate }: Props) {
  const { todayKey } = state;
  const [open, setOpen] = useState<{ key: string; cell: HTMLElement } | null>(null);
  const close = useCallback(() => setOpen(null), []);
  const drag = useDrag();
  const target = useDropTarget();
  const { start, rows } = monthGrid(year, month);
  const keys = Array.from({ length: rows * 7 }, (_, i) => ymd(addDays(start, i)));
  const isCurrent = ymd(new Date(year, month, 1)).slice(0, 7) === todayKey.slice(0, 7);
  const todayIndex = (parseYmd(todayKey).getDay() - start.getDay() + 7) % 7;

  // How many titles fit under a day's number, by the height the weeks share.
  const grid = useRef<HTMLDivElement>(null);
  const [lines, setLines] = useState(rows > 5 ? 4 : 5);
  useLayoutEffect(() => {
    const el = grid.current;
    if (!el) return;
    // (the day's padding, its number and the gap under it take 44px)
    const measure = () => el.clientHeight && setLines(Math.max(3, Math.floor((el.clientHeight / rows - 44 + 3) / LINE)));
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, [rows]);

  const [active, setActive] = useState<string | null>(null);
  const tabKey = [active, selected, todayKey, ymd(new Date(year, month, 1))].find((k) => k && keys.includes(k));
  const onKeyDown = (e: React.KeyboardEvent) => {
    const from = keys.indexOf((e.target as HTMLElement).dataset.dropDate ?? "");
    const step = ({ ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 } as Record<string, number>)[e.key];
    if (from < 0 || !step || e.altKey || e.metaKey || e.ctrlKey) return;
    e.preventDefault();
    e.stopPropagation();
    grid.current?.querySelector<HTMLElement>(`[data-drop-date="${keys[Math.min(keys.length - 1, Math.max(0, from + step))]}"]`)?.focus();
  };

  return (
    <div className="@container/month flex flex-1 flex-col">
      <div aria-hidden="true" className="grid flex-none grid-cols-7 border-b border-line">
        {weekdayNames("short").map((d, i) => (
          <div
            key={d}
            className={`flex h-8 min-w-0 items-center px-3 text-caption font-medium @max-[760px]/month:px-2 ${i ? "border-l border-line" : ""} ${
              isCurrent && i === todayIndex ? "text-ink" : "text-ink-3"
            }`}
          >
            {d}
          </div>
        ))}
      </div>
      {/* The weeks share the screen's height, so the month always fills the work area, down to its last line. */}
      <div
        ref={grid}
        role="group"
        aria-label={`${MONTHS[month]} ${year}`}
        onKeyDown={onKeyDown}
        style={{ "--weeks": rows } as React.CSSProperties}
        className="grid flex-1 animate-[fade_var(--duration-fast)_var(--ease-out)_both] grid-cols-7 [grid-template-rows:repeat(var(--weeks),minmax(104px,1fr))]"
      >
        {keys.map((key, i) => {
          const d = parseYmd(key);
          const tasks = ordered(byDate(key));
          // A line that would only say "+1 more" shows that task instead.
          const shown = tasks.length > lines ? lines - 1 : tasks.length;
          const out = d.getMonth() !== month;
          const isToday = key === todayKey;
          const isOpen = open?.key === key;
          const number = isToday
            ? "-ml-1 w-6 rounded-full bg-primary font-semibold text-on-primary"
            : key === selected
              ? "-ml-1 w-6 rounded-full font-semibold text-ink shadow-[inset_0_0_0_1.5px_var(--ink)]"
              : out
                ? "text-ink-3"
                : "font-medium text-ink";
          const hot = !!drag.dragging && target?.zone === "month" && target.date === key;
          // A day gone by steps back a little (80%), and comes forward under the pointer, while it's open, or while a
          // task is carried over it (`day-gone` in globals.css). Only what's written in the day: the grid's lines keep
          // their weight, and so does a task it left open, so it stands out among the finished ones.
          const quiet = key < todayKey && !isOpen && !hot ? "day-gone transition-opacity duration-(--duration-fast) group-hover/day:day-here group-focus-visible/day:day-here" : "";
          return (
            <button
              key={key}
              type="button"
              data-drop-date={key}
              data-drop-zone="month"
              tabIndex={key === tabKey ? 0 : -1}
              aria-haspopup="dialog"
              aria-expanded={isOpen}
              aria-current={isToday ? "date" : undefined}
              aria-label={tasks.length ? `${formatLong(d)}, ${doneOf(tasks.filter((t) => t.done).length, tasks.length)}` : formatLong(d)}
              onFocus={() => setActive(key)}
              onClick={(e) => {
                onSelectDate(key);
                setOpen(isOpen ? null : { key, cell: e.currentTarget });
              }}
              onDoubleClick={() => onOpenDay(key)}
              className={`group/day relative flex min-w-0 flex-col gap-[3px] overflow-hidden border-line px-3 py-2 text-left transition-[background-color,box-shadow] duration-(--duration-fast) focus-visible:z-[1] focus-visible:-outline-offset-2 @max-[760px]/month:px-2 ${
                i % 7 ? "border-l" : ""
              } ${i >= 7 ? "border-t" : ""} ${
                hot
                  ? "bg-accent-soft shadow-[inset_0_0_0_1px_var(--accent)]"
                  : isOpen
                    ? "bg-surface-3 shadow-[inset_0_0_0_1px_var(--line-2)]"
                    : `hover:bg-surface-3 active:bg-line ${out ? "bg-surface-2" : ""}`
              }`}
            >
              <span className={`mb-px flex h-6 flex-none items-center ${quiet}`}>
                {/* Marked as in the small calendar: today's number in a filled circle, the chosen day's in an outlined one. */}
                <span data-day-dot={key} className={`tabular flex h-6 items-center justify-center text-footnote ${number}`}>
                  {d.getDate()}
                </span>
              </span>
              {tasks.slice(0, shown).map((t) => (
                // A task can be dragged straight from here onto another day.
                <span
                  key={t.id}
                  dir="auto"
                  onPointerDown={(e) => drag.start(e, t)}
                  className={`block w-full min-w-0 flex-none truncate text-caption ${drag.dragging?.id === t.id ? "opacity-35" : t.done ? quiet : ""} ${t.done ? "text-ink-3" : out ? "text-ink-2" : "text-ink"}`}
                >
                  {t.title}
                </span>
              ))}
              {tasks.length > shown && <span className={`flex-none text-caption text-ink-3 ${quiet}`}>{tr("+{n} more", { n: num(tasks.length - shown) })}</span>}
            </button>
          );
        })}
      </div>

      {open && (
        <DayWindow
          key={open.key}
          date={open.key}
          cell={open.cell}
          tasks={byDate(open.key)}
          state={state}
          actions={actions}
          ready={ready}
          onClose={close}
          onCreate={onCreate}
          onOpenDay={() => onOpenDay(open.key)}
          onOpenTask={onOpenTask}
        />
      )}
    </div>
  );
}

/**
 * A day of the month, opened in place: its name, a line to add a task, its tasks to tick off, and at the foot
 * how much is done and the way into the day itself (a task's words lead there too, to that task). What is typed on the
 * line and not yet entered is added as the window closes; Esc drops it.
 */
function DayWindow({
  date,
  cell,
  tasks,
  state,
  actions,
  ready,
  onClose,
  onCreate,
  onOpenDay,
  onOpenTask,
}: {
  date: string;
  /** The day in the grid it stands beside. */
  cell: HTMLElement;
  tasks: Task[];
  state: TableState;
  actions: TableActions;
  ready: boolean;
  onClose: () => void;
  onCreate: Props["onCreate"];
  onOpenDay: () => void;
  onOpenTask: (task: Task) => void;
}) {
  const { menu, openMenu, closeMenu } = useTaskMenu();
  const last = useRef<string>(undefined);
  const line = useLine((title) => (last.current = onCreate(date, title, last.current)));
  // The order it opened with stays while it is open: a task just ticked doesn't jump from under the pointer. What is
  // added meanwhile comes first.
  const [order] = useState(() => ordered(tasks).map((t) => t.id));
  const list = [...tasks.filter((t) => !order.includes(t.id)), ...order.flatMap((id) => tasks.find((t) => t.id === id) ?? [])];
  const day = formatLong(parseYmd(date));
  const done = tasks.filter((t) => t.done).length;
  // A task taken away or moved from its menu: the keys stay in the window.
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (document.activeElement === document.body) box.current?.closest<HTMLElement>("[role=dialog]")?.focus({ preventScroll: true });
  });
  return (
    <Popover
      anchor={cell}
      trigger={cell}
      onClose={(e) => {
        if (e?.type === "keydown") line.drop();
        onClose();
      }}
      label={day}
      className="w-[340px] max-w-[calc(100vw-16px)]"
    >
      <div ref={box} className="flex max-h-[min(80vh,520px)] flex-col">
        <div className="flex h-12 flex-none items-center justify-between gap-3 pr-2 pl-4">
          <h2 className="min-w-0 truncate text-callout font-semibold">{day}</h2>
          <IconButton label={tr("Close")} size="sm" onClick={onClose}>
            <XIcon size={14} />
          </IconButton>
        </div>
        <form
          className="flex h-11 flex-none items-center gap-3 border-y border-line px-4"
          onSubmit={(e) => {
            e.preventDefault();
            line.done();
          }}
        >
          <BoxMark>
            <PlusIcon size={12} />
          </BoxMark>
          <input
            {...line.field}
            placeholder={tr("New task")}
            aria-label={tr("New task on {day}", { day })}
            maxLength={500}
            dir="auto"
            enterKeyHint="next"
            data-autofocus={ready && !tasks.length ? "" : undefined}
            className="h-full min-w-0 flex-1 bg-transparent text-task-sm outline-none"
          />
        </form>
        <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain py-1">
          <ul>
            {list.map((t) => (
              <li
                key={t.id}
                onContextMenu={(e) => {
                  e.preventDefault();
                  openMenu(t, { x: e.clientX, y: e.clientY });
                }}
                className={`relative flex items-start pl-4 transition-colors duration-(--duration-fast) hover:bg-surface-3 ${menu?.task.id === t.id ? "bg-surface-3" : ""}`}
              >
                <Checkbox size={18} checked={t.done} progress={progressOf(t)} onToggle={() => actions.toggle(t)} label={t.title} className="mt-[10px]" />
                <button
                  type="button"
                  dir="auto"
                  onClick={() => onOpenTask(t)}
                  className={`min-w-0 flex-1 py-[9px] pr-4 pl-3 text-left text-task-sm break-words transition-colors duration-(--duration-base) focus-visible:-outline-offset-2 ${t.done ? "text-ink-3" : "text-ink"}`}
                >
                  {t.title}
                </button>
              </li>
            ))}
          </ul>
          {!tasks.length && ready && <p className="px-4 py-2.5 text-body text-ink-3">{tr("Nothing planned.")}</p>}
        </div>
        <div className="flex h-12 flex-none items-center justify-between gap-3 border-t border-line pr-2.5 pl-4">
          <span className="tabular text-caption text-ink-3">{tasks.length > 0 && doneOf(done, tasks.length)}</span>
          <Button size="sm" onClick={onOpenDay} className="gap-1.5 pr-2">
            {tr("Open day")}
            <ArrowRightIcon size={12} className="text-ink-3" />
          </Button>
        </div>
      </div>
      {menu && (
        <TaskMenu
          menu={menu}
          state={state}
          // Its words are written where it stands whole: on its day's own page.
          actions={{
            ...actions,
            startEdit: (id) => {
              onOpenTask(menu.task);
              actions.startEdit(id);
            },
            writePart: (id) => {
              onOpenTask(menu.task);
              actions.writePart(id);
            },
          }}
          onClose={closeMenu}
        />
      )}
    </Popover>
  );
}
