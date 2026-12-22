"use client";

import { memo, useEffect, useRef, useState } from "react";
import type { Task } from "@/lib/types";
import { tr } from "@/lib/i18n";
import { progressOf } from "@/lib/parts";
import { useLang } from "../lang";
import { AutoTextarea } from "../AutoTextarea";
import { useDrag } from "../drag";
import { ArrowRightIcon, CheckIcon, EllipsisIcon } from "../icons";
import { SizeButton } from "../SizeTag";
import { Checkbox, IconButton } from "../ui";
import { PartsChip, PartsList, useParts } from "./TaskParts";
import type { Field, TableActions } from "./types";

// A row's columns: check | task (the title) | menu. The box and its gap make 30px, so text starts 12px + 30px into the
// task's card. The ⋯ tile (28px) keeps the same 12px from the card's right edge as the box keeps from its left, so under
// the pointer the two read as a pair. On touch there is no tile, only the dots, so they mirror the box instead.
export const COLS = "grid grid-cols-[30px_minmax(0,1fr)_28px] px-3 pointer-coarse:pr-1";

/** A task in a list is a card of its own: a soft rounded box with a pale hairline edge. */
export const CARD = "rounded-[10px] bg-surface shadow-[0_0_0_1px_var(--line)]";

/**
 * How a task's card looks: an open one is a white card with a pale edge, a finished one is filled and has no edge (it
 * has sunk into the page); under the pointer both take a shade, and a picked one gets a firm edge. A card with its parts
 * out keeps its own shade under the pointer (an open one firms its edge): the part under the pointer takes it instead.
 */
const face = (done: boolean, picked: boolean, unfolded: boolean) =>
  picked
    ? "bg-surface-3 shadow-[0_0_0_1px_var(--ink-4)] [--row-bg:var(--surface-3)]"
    : done
      ? `bg-canvas shadow-[0_0_0_1px_transparent] [--row-bg:var(--canvas)] ${unfolded ? "" : "pointer-fine:hover:bg-line pointer-fine:hover:[--row-bg:var(--line)]"}`
      : `bg-surface shadow-[0_0_0_1px_var(--line)] [--row-bg:var(--surface)] pointer-fine:hover:shadow-[0_0_0_1px_var(--line-2)] ${
          unfolded ? "" : "pointer-fine:hover:bg-surface-3 pointer-fine:hover:[--row-bg:var(--surface-3)]"
        }`;

const SWIPE = 72; // px a finger has to travel for a swipe to count

/** Moves the caret to the end once the field mounts. */
function useFocusEnd(active: boolean) {
  const ref = useRef<HTMLInputElement & HTMLTextAreaElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!active || !el) return;
    el.focus();
    el.setSelectionRange(el.value.length, el.value.length);
  }, [active]);
  return ref;
}

/**
 * Touch only: a sideways swipe slides the row over its action — right finishes the task (or reopens it),
 * left moves it to tomorrow. Vertical movement is left to the page so scrolling stays natural.
 */
function useSwipe(onRight: () => void, onLeft: () => void, lifted: boolean) {
  const [dx, setDx] = useState(0);
  const [back, setBack] = useState(false);
  const gesture = useRef<{ x: number; y: number; id: number; mode: "idle" | "swipe" | "scroll" } | null>(null);
  const moved = useRef(0);
  const swipedAt = useRef(0);

  const reset = () => {
    gesture.current = null;
    setBack(true);
    setDx(0);
    setTimeout(() => setBack(false), 260);
  };
  return {
    dx,
    back,
    onPointerDown: (e: React.PointerEvent<HTMLElement>) => {
      if (e.pointerType !== "touch") return;
      gesture.current = { x: e.clientX, y: e.clientY, id: e.pointerId, mode: "idle" };
    },
    onPointerMove: (e: React.PointerEvent<HTMLElement>) => {
      const g = gesture.current;
      if (!g || e.pointerId !== g.id) return;
      // A task that has lifted under the finger (a long press) is being carried, not swiped.
      if (lifted || document.documentElement.dataset.dragging !== undefined) {
        gesture.current = null;
        if (moved.current) reset();
        moved.current = 0;
        return;
      }
      const mx = e.clientX - g.x;
      const my = e.clientY - g.y;
      if (g.mode === "idle") {
        if (Math.abs(my) > 10 && Math.abs(my) > Math.abs(mx)) g.mode = "scroll";
        else if (Math.abs(mx) > 10) {
          g.mode = "swipe";
          e.currentTarget.setPointerCapture(e.pointerId);
        }
      }
      if (g.mode !== "swipe") return;
      // A little give past the commit point, then resistance.
      const limit = 150;
      const v = Math.abs(mx) > limit ? Math.sign(mx) * (limit + (Math.abs(mx) - limit) * 0.2) : mx;
      moved.current = v;
      setDx(v);
    },
    onPointerUp: () => {
      const g = gesture.current;
      if (!g || g.mode !== "swipe") {
        gesture.current = null;
        return;
      }
      swipedAt.current = performance.now();
      const v = moved.current;
      moved.current = 0;
      if (v > SWIPE || v < -SWIPE) navigator.vibrate?.(8);
      if (v > SWIPE) onRight();
      else if (v < -SWIPE) onLeft();
      reset();
    },
    onPointerCancel: () => {
      moved.current = 0;
      reset();
    },
    /** A click that comes right out of a swipe isn't a tap on the row (later taps are). */
    onClickCapture: (e: React.MouseEvent) => {
      if (performance.now() - swipedAt.current > 400) return;
      swipedAt.current = 0;
      e.stopPropagation();
      e.preventDefault();
    },
  };
}

/** What sits under a row while it's swiped: Done (or Open) on the left, Tomorrow on the right. */
function SwipeActions({ dx, done }: { dx: number; done: boolean }) {
  const past = Math.abs(dx) > SWIPE;
  const right = dx > 0;
  return (
    <div
      aria-hidden="true"
      className={`absolute inset-0 flex items-center px-5 text-footnote font-semibold ${right ? "justify-start bg-accent-solid text-on-accent" : "justify-end bg-primary text-on-primary"}`}
    >
      <span className={`flex items-center gap-2 transition-transform duration-(--duration-fast) ${past ? "scale-110" : "scale-90 opacity-80"}`}>
        {right ? (
          <>
            <CheckIcon size={13} />
            {done ? tr("Open|action") : tr("Done")}
          </>
        ) : (
          <>
            {tr("Tomorrow")}
            <ArrowRightIcon size={14} />
          </>
        )}
      </span>
    </div>
  );
}

/**
 * A task in a list or on the week board: its box and its title (notes aren't shown on the web for now; they stay with
 * the task), and a big task's parts (TaskParts). Memoized: a change to one task redraws its row, not the whole list.
 */
export const TaskRow = memo(function TaskRow({
  task,
  selected,
  active = false,
  editingField,
  writing = false,
  variant = "row",
  tomorrow,
  goal,
  day,
  actions,
  onMenu,
}: {
  task: Task;
  selected: boolean;
  /** Its menu is open: the row looks picked, without opening up its title (so nothing moves under the menu). */
  active?: boolean;
  editingField: Field | null;
  /** The line for a new part of it is open. */
  writing?: boolean;
  /** A list row, or a card in a week column. */
  variant?: "row" | "card";
  /** The date a left swipe moves the task to. */
  tomorrow: string;
  /** The name of the goal the task is a step of (shown at the end of the row, a word in gray; it leads to the goal). */
  goal?: string;
  /** Its day, in a list of another day (what was just said for other days shows there for a moment: Speak). */
  day?: string;
  actions: TableActions;
  onMenu: (task: Task, anchor: DOMRect | { x: number; y: number }, trigger?: HTMLElement) => void;
}) {
  // Kept from being drawn again needlessly, the row still follows the language.
  useLang();
  const editing = editingField !== null;
  const titleRef = useFocusEnd(editing);
  const drag = useDrag();
  const lifted = drag.dragging?.id === task.id;
  const card = variant === "card";
  const { offer, parts, open: unfolded, toggle: fold } = useParts(task, writing, card);
  const { dx, back, ...swipeHandlers } = useSwipe(
    () => actions.toggle(task),
    () => actions.move(task, tomorrow),
    lifted,
  );

  const keys = (e: React.KeyboardEvent) => {
    if (e.nativeEvent.isComposing) return;
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      actions.cancelEdit();
    } else if (e.key === "Enter" || e.key === "Tab") {
      e.preventDefault();
      actions.finishEdit();
    }
  };

  // A finished task on the week board steps back to one quiet line (picking it shows it whole again).
  const compact = card && task.done && !selected && !editing;
  // Lists: 15px titles (16px on phones, which also keeps them from zooming in on a field). Cards: 13px.
  const titleText = card ? "text-footnote" : "text-[16px] leading-[22px] md:text-callout";
  // Cards are narrow: long words hyphenate rather than break mid-word.
  // (line-clamp brings its own display, so it never goes with `block`.)
  // A picked task shows its title whole; otherwise one line in lists, two on cards. In a list a big task's offer or count
  // follows its words, which leave it the room.
  const chipped = !card && !!(offer || parts);
  const width = chipped ? "min-w-0" : "w-full";
  const titleFit = selected ? `block ${width} break-words hyphens-calm` : card && !compact ? "line-clamp-2 w-full break-words hyphens-calm" : `block ${width} truncate`;
  const titleCls = `${titleFit} ${titleText} transition-colors duration-(--duration-base) ${task.done ? "text-ink-3" : "text-ink"}`;

  // The first click picks a task and shows it whole; a click on the picked task, Enter or a double click edits it.
  const title = editing ? (
    <AutoTextarea
      ref={titleRef}
      value={task.title}
      onChange={(e) => actions.change(task.id, { title: e.target.value.replace(/\n/g, " ") })}
      onKeyDown={keys}
      aria-label={tr("Task title")}
      maxLength={500}
      dir="auto"
      className={`${titleText} text-ink`}
    />
  ) : (
    <span dir="auto" data-title="" className={titleCls} onClick={() => selected && actions.startEdit(task.id, "title")} onDoubleClick={() => actions.startEdit(task.id, "title")}>
      {task.title}
    </span>
  );

  const checkbox = (
    <Checkbox
      size={card ? 16 : 18}
      checked={task.done}
      progress={progressOf(task)}
      onToggle={() => {
        actions.select(task.id);
        actions.toggle(task);
      }}
      label={task.done ? tr("Mark “{title}” as open", { title: task.title }) : tr("Mark “{title}” as done", { title: task.title })}
      className={card ? "mt-px" : ""}
    />
  );
  // ⋯ waits for the pointer; under it, it becomes a white tile with an edge, so it shows on any row (done ones too).
  const menu = (
    <IconButton
      label={tr("More actions")}
      size="sm"
      onClick={(e) => {
        e.stopPropagation();
        onMenu(task, e.currentTarget.getBoundingClientRect(), e.currentTarget);
      }}
      className={`text-ink-2! hover:bg-surface! hover:text-ink! hover:shadow-[inset_0_0_0_1px_var(--line-2)] ${card ? "size-6! bg-(--row-bg) " : ""}${
        active ? "bg-surface! text-ink! shadow-[inset_0_0_0_1px_var(--line-2)] opacity-100" : selected ? "opacity-100" : "opacity-0 group-hover/row:opacity-100 focus-visible:opacity-100 pointer-coarse:opacity-100"
      }`}
    >
      <EllipsisIcon size={card ? 14 : 16} />
    </IconButton>
  );
  // At the end of a task: the goal it leads to, a word in gray, and its size. A task nobody has sized yet shows its
  // (empty) tag only under the pointer, or once picked, so a list without sizes stays quiet.
  const sized = task.size !== null && task.size !== undefined;
  const goalLink = (cls: string) =>
    goal &&
    task.goalId && (
      <button
        type="button"
        onClick={(e) => {
          e.stopPropagation();
          actions.openGoal(task.goalId!);
        }}
        aria-label={tr("Goal: {title}", { title: goal })}
        data-tip={tr("Goal: {title}", { title: goal })}
        className={`tap relative min-w-0 truncate text-left text-ink-3 transition-colors duration-(--duration-fast) hover:text-ink ${cls}`}
      >
        {goal}
      </button>
    );
  // Cards and wide lists show it beside the size; on a phone it goes under the title, which keeps the room it needs.
  const goalWord = goalLink(card ? "text-caption" : "max-w-[190px] text-footnote max-md:hidden");
  const chip = <PartsChip task={task} offer={offer} parts={parts} open={unfolded} card={card} onToggle={fold} />;
  const partsList = (
    <div role="gridcell">
      <PartsList task={task} offer={offer} parts={parts} open={unfolded && !compact} writing={writing} selected={selected} card={card} actions={actions} />
    </div>
  );
  const sizeButton = (
    <SizeButton
      size={task.size}
      by={task.sizeBy}
      done={task.done}
      onPick={(size) => actions.size(task, size)}
      className={`-mr-1 transition-opacity duration-(--duration-base) ${sized || selected || active ? "" : "opacity-0 group-hover/row:opacity-100 focus-visible:opacity-100 pointer-coarse:hidden"}`}
    />
  );

  const common = {
    role: "row",
    "aria-selected": selected,
    "data-task-row": task.id,
    "data-done": task.done ? "true" : "false",
    "data-editing": editing ? "true" : "false",
    onClick: () => actions.select(task.id),
    onContextMenu: (e: React.MouseEvent) => {
      e.preventDefault();
      // A long press that has lifted the task (touch) is a drag, not a call for the menu.
      if (document.documentElement.dataset.dragging !== undefined) return;
      onMenu(task, { x: e.clientX, y: e.clientY });
    },
  } as const;

  if (card) {
    return (
      <div
        {...common}
        onPointerDown={(e) => !editing && drag.start(e, task)}
        // A card, as in the Day list (see `face`). --row-bg is its shade right now, which the ⋯ button and the fade under
        // it take on.
        className={`group/row relative rounded-[8px] ${compact ? "py-[5px]" : "py-[7px]"} px-2 transition-[background-color,box-shadow,opacity] duration-(--duration-fast) ${
          lifted ? "opacity-35" : ""
        } ${face(task.done, selected || editing || active, unfolded)}`}
      >
        <div className="flex items-start gap-2">
          <div role="gridcell" className="flex-none">
            {checkbox}
          </div>
          {/* The ⋯ button shows over the corner on hover, so titles keep the card's full width (touch keeps room for it). */}
          <div role="gridcell" className="min-w-0 flex-1 pointer-coarse:pr-6">
            {title}
          </div>
        </div>
        {!compact && !editing && (sized || goalWord || parts) && (
          <div role="gridcell" className="mt-1 -mb-0.5 flex h-[22px] items-center justify-between gap-2 pl-6">
            <span className="flex min-w-0 items-center gap-2">
              {parts && chip}
              {goalWord}
            </span>
            {sizeButton}
          </div>
        )}
        {partsList}
        {/* 8px from the right edge, as the box is from the left; centred on the first line of the title. */}
        <div role="gridcell" className="absolute top-1 right-2 flex">
          {/* Under the pointer the title fades out before the ⋯, rather than running under it. */}
          <span
            aria-hidden="true"
            className={`pointer-events-none absolute inset-y-0 right-full w-5 bg-[linear-gradient(to_right,transparent,var(--row-bg))] transition-opacity duration-(--duration-fast) pointer-coarse:hidden ${
              selected || active ? "opacity-100" : "opacity-0 group-hover/row:opacity-100"
            }`}
          />
          {menu}
        </div>
      </div>
    );
  }

  return (
    <div
      {...common}
      {...swipeHandlers}
      onPointerDown={(e) => {
        if (!editing) drag.start(e, task);
        swipeHandlers.onPointerDown(e);
      }}
      style={{ touchAction: "pan-y" }}
      // Each task is a card (see `face`). It clips only while swiped (so the menu button's touch area can reach past
      // its edge). Under the pointer an open one shows a grip in the margin to carry it by (globals.css).
      className={`group/row relative rounded-[10px] transition-[background-color,box-shadow,opacity] duration-(--duration-fast) ${dx !== 0 ? "overflow-hidden" : ""} ${
        selected || editing || active ? "z-[1]" : ""
      } ${task.done || editing ? "" : "grip"} ${face(task.done, selected || editing || active, unfolded)} ${lifted ? "opacity-35" : ""}`}
    >
      {dx !== 0 && <SwipeActions dx={dx} done={task.done} />}
      <div
        className={`relative ${dx !== 0 ? "rounded-[10px] bg-(--row-bg)" : ""}`}
        style={{
          transform: dx ? `translateX(${dx}px)` : undefined,
          transition: back ? "transform var(--duration-base) var(--ease-out)" : undefined,
        }}
      >
        <div className={`${COLS} min-h-[50px] items-start md:min-h-12`}>
          <div role="gridcell" className="col-start-1 row-start-1 flex h-[50px] items-center md:h-12">
            {checkbox}
          </div>
          <div role="gridcell" className="col-start-2 row-start-1 flex min-w-0 items-start gap-3 py-[14px] pr-4 md:py-[13px]">
            <div className="min-w-0 flex-1">
              {chipped && !editing ? (
                <div className="flex min-w-0 items-start gap-2.5">
                  {title}
                  {chip}
                </div>
              ) : (
                title
              )}
              {!editing && goal && <div className="mt-0.5 flex md:hidden">{goalLink("text-footnote")}</div>}
            </div>
            {!editing && (
              <span className="flex h-[22px] flex-none items-center gap-3.5">
                {day && (
                  <span data-day="" className="text-footnote whitespace-nowrap text-ink-3">
                    {day}
                  </span>
                )}
                {goalWord}
                {sizeButton}
              </span>
            )}
          </div>
          <div role="gridcell" className="col-start-3 row-start-1 flex h-[50px] items-center justify-end md:h-12">
            {menu}
          </div>
        </div>
        {partsList}
      </div>
    </div>
  );
});
