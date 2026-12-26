"use client";

import { memo, useEffect, useRef, useState } from "react";
import type { Task } from "@/lib/types";
import { tr } from "@/lib/i18n";
import { progressOf } from "@/lib/parts";
import { useLang } from "../lang";
import { AutoTextarea } from "../AutoTextarea";
import { useDrag } from "../drag";
import { ArrowRightIcon, CheckIcon, EllipsisIcon, TrashIcon } from "../icons";
import { motion } from "../motion";
import { isLeft } from "../press";
import { SizeButton } from "../SizeTag";
import { Button, Checkbox, IconButton } from "../ui";
import { endColumn, PartsChip, PartsList, useParts } from "./TaskParts";
import type { TableActions } from "./types";

// A row's columns: its box | its words | ⋯. The box and its gap make 30px, so text starts 12px + 30px into the task's
// card. The ⋯ tile (28px) keeps the same 12px from the card's right edge as the box keeps from its left, so under the
// pointer the two read as a pair. (Under a finger the ⋯ is there on the picked row alone: see `endColumn`.)
const COLS = "grid grid-cols-[30px_minmax(0,1fr)_28px] px-3 pointer-coarse:pr-2.5";

/**
 * How a task's card looks: an open one is a white card with a pale edge, a finished one is filled and has no edge (it
 * has sunk into the page). Under the pointer both take a shade; a picked one (or one whose menu or sizes are out) a
 * deeper shade and a firm edge, firmer still while the keyboard is on it (not a phone's, that has just gone). A card with
 * its parts out keeps its own shade under the pointer (an open one firms its edge): the part under the pointer takes it
 * instead. --row-bg is the card's shade right now, for what lies over it.
 */
const face = (done: boolean, picked: boolean, unfolded: boolean) =>
  picked
    ? "bg-surface-3 shadow-[0_0_0_1px_var(--ink-4)] [--row-bg:var(--surface-3)] pointer-fine:focus-visible:shadow-[0_0_0_1.5px_var(--check-ring)]"
    : `holding:bg-surface-3 holding:shadow-[0_0_0_1px_var(--ink-4)] holding:[--row-bg:var(--surface-3)] ${
        done
          ? `bg-canvas shadow-[0_0_0_1px_transparent] [--row-bg:var(--canvas)] ${
              unfolded
                ? ""
                : "pointer-fine:hover:bg-line pointer-fine:hover:[--row-bg:var(--line)] dark:pointer-fine:hover:bg-surface-2 dark:pointer-fine:hover:[--row-bg:var(--surface-2)]"
            }`
          : `bg-surface shadow-[0_0_0_1px_var(--line)] [--row-bg:var(--surface)] pointer-fine:hover:shadow-[0_0_0_1px_var(--line-2)] ${
              unfolded ? "" : "pointer-fine:hover:bg-surface-2 pointer-fine:hover:[--row-bg:var(--surface-2)]"
            }`
      }`;

const SWIPE = 96; // px a finger has to travel for a swipe to count: by then the words under the row are out whole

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
 * Touch only: a sideways swipe slides the row over its action: right finishes the task (or reopens it), left moves it
 * to tomorrow (to today from an earlier day; nowhere, when it is there already). Vertical movement is left to the page
 * so scrolling stays natural.
 */
function useSwipe(onRight: () => void, onLeft: (() => void) | undefined, lifted: boolean) {
  const [dx, setDx] = useState(0);
  const [back, setBack] = useState(false);
  const gesture = useRef<{ x: number; y: number; id: number; mode: "idle" | "swipe" | "scroll" } | null>(null);
  const moved = useRef(0);
  const swipedAt = useRef(0);
  const timer = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);

  const reset = () => {
    gesture.current = null;
    setBack(true);
    setDx(0);
    clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setBack(false), motion().base + 20);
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
      const v = mx < 0 && !onLeft ? 0 : Math.abs(mx) > limit ? Math.sign(mx) * (limit + (Math.abs(mx) - limit) * 0.2) : mx;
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
      else if (v < -SWIPE) onLeft?.();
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

/**
 * What a swipe uncovers: Done (or Open) on the left, the day the task would go to on the right. Only the strip the row
 * has left (and a little under its rounded corners), and at its full strength once letting go would do it.
 */
function SwipeActions({ dx, done, to }: { dx: number; done: boolean; to: string }) {
  const right = dx > 0;
  return (
    <div
      aria-hidden="true"
      style={{ width: Math.abs(dx) + 10 }}
      className={`absolute inset-y-0 flex items-center overflow-hidden px-4 text-footnote font-semibold ${right ? "left-0 justify-start bg-accent-solid text-on-accent" : "right-0 justify-end bg-primary text-on-primary"}`}
    >
      <span className={`flex flex-none items-center gap-1.5 whitespace-nowrap transition-opacity duration-(--duration-fast) ${Math.abs(dx) > SWIPE ? "" : "opacity-60"}`}>
        {right ? (
          <>
            <CheckIcon size={13} />
            {done ? tr("Open|action") : tr("Done")}
          </>
        ) : (
          <>
            {to}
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
  rest = false,
  editing,
  writing = false,
  variant = "row",
  brief = false,
  swipeTo,
  from,
  goal,
  day,
  actions,
  onMenu,
}: {
  task: Task;
  selected: boolean;
  /** Its menu is open: the row looks picked, without opening up its title (so nothing moves under the menu). */
  active?: boolean;
  /** Another task's menu is open: this one, picked, keeps its words out but not the look of the pick. */
  rest?: boolean;
  /** Its title is a field. */
  editing: boolean;
  /** The line for a new part of it is open. */
  writing?: boolean;
  /** A list row, or a card in a week column. */
  variant?: "row" | "card";
  /** Among several days (the week, looked over): its parts wait to be unfolded, and Claude's offer waits for the day. */
  brief?: boolean;
  /** The date a left swipe moves the task to (none: it is on that day). */
  swipeTo?: string;
  /**
   * A task left open on an earlier day, among today's: the day it was planned for ("Wed, Nov 11"), under its title. In
   * place of its size it has the way to today, and in place of ⋯ the bin (its menu still answers a right click).
   */
  from?: string;
  /** The name of the goal the task is a step of (a word in gray at the end of the row; it leads to the goal). */
  goal?: string;
  /** Its day, in a list of another day (what was just said for other days shows there for a moment: Speak). */
  day?: string;
  actions: TableActions;
  onMenu: (task: Task, anchor: DOMRect | { x: number; y: number }, trigger?: HTMLElement) => void;
}) {
  // Kept from being drawn again needlessly, the row still follows the language.
  useLang();
  const box = useRef<HTMLDivElement>(null);
  const titleRef = useFocusEnd(editing);
  const drag = useDrag();
  const lifted = drag.dragging?.id === task.id;
  const card = variant === "card";
  const picked = (selected && !rest) || editing || active;
  const { offer, parts, open: unfolded, toggle: fold } = useParts(task, writing, card || brief);
  const { dx, back, ...swipeHandlers } = useSwipe(() => actions.toggle(task), swipeTo ? () => actions.move(task, swipeTo) : undefined, lifted);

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
  // A picked task shows its title whole; otherwise one line in lists, two on cards. A big task's offer or count follows
  // its words, which leave it the room.
  // (Cards are narrow: long words hyphenate rather than break mid-word, except in a link, where a dash would read as part
  // of the address. line-clamp brings its own display, so it never goes with `block`.)
  const chipped = !card && !!(offer || parts);
  const width = chipped ? "min-w-0" : "w-full";
  const titleText = card ? "text-footnote" : "text-task";
  const breaks = `break-words ${task.title.includes("://") ? "" : "hyphens-calm"}`;
  const titleFit = selected ? `block ${width} ${breaks}` : card && !compact ? `line-clamp-2 w-full ${breaks}` : `block ${width} truncate`;

  // The first click picks a task and shows it whole; a click on the picked task, Enter or a double click edits it.
  const title = editing ? (
    <AutoTextarea
      ref={titleRef}
      value={task.title}
      onChange={(e) => actions.rename(task.id, e.target.value.replace(/\n/g, " "))}
      onKeyDown={keys}
      onBlur={(e) => isLeft(e) && actions.finishEdit()}
      aria-label={tr("Task title")}
      maxLength={500}
      dir="auto"
      enterKeyHint="done"
      className={`${titleText} text-ink ${chipped ? "min-w-0 supports-[field-sizing:content]:w-auto" : ""}`}
    />
  ) : (
    <span
      dir="auto"
      data-title=""
      className={`${titleFit} ${titleText} transition-colors duration-(--duration-base) ${task.done ? "text-ink-3" : "text-ink"} ${selected ? "cursor-text" : "cursor-default"}`}
      onClick={() => selected && actions.startEdit(task.id)}
      onDoubleClick={() => actions.startEdit(task.id)}
    >
      {task.title}
    </span>
  );

  const checkbox = (
    <Checkbox
      size={card ? 16 : 18}
      checked={task.done}
      progress={progressOf(task)}
      onToggle={(e) => {
        // (e.detail: how many clicks; none, when a key pressed it)
        actions.toggle(task, !e.detail);
        // Ticked with the pointer: the keys go on from the row, not from its box (Space there would open it again).
        if (e.detail) box.current?.focus({ preventScroll: true });
      }}
      label={task.title}
      className={card ? "mt-px" : ""}
    />
  );
  // What waits for the pointer at the end of a row: under it, it becomes a white tile with an edge, so it shows on any
  // row (done ones too). A picked row shows it. Under a finger only a picked one does, as a light circle: a list there
  // is its tasks and nothing else. (An earlier day's bin is always in reach: that list is there to be cleared.)
  // (It comes in by its color, never by opacity: see the grip in globals.css.)
  const tile = `hover:bg-surface! hover:text-ink! hover:shadow-[inset_0_0_0_1px_var(--line-2)] active:bg-line! ${
    active
      ? "bg-surface! text-ink! shadow-[inset_0_0_0_1px_var(--line-2)]"
      : picked
        ? `text-ink-2! ${card || from ? "" : "pointer-coarse:animate-[tile-in_var(--duration-base)_var(--ease-out)] pointer-coarse:bg-surface! pointer-coarse:text-ink! dark:pointer-coarse:bg-ink-4!"}`
        : `text-transparent! group-hover/row:text-ink-2! focus-visible:text-ink-2! ${from ? "pointer-coarse:text-ink-2!" : "pointer-coarse:hidden"}`
  }`;
  // (over the corner of a card it covers the end of the title)
  const cover = picked || active ? "bg-(--row-bg)" : "group-hover/row:bg-(--row-bg) focus-visible:bg-(--row-bg)";
  const menu = from ? (
    <IconButton
      label={tr("Delete “{title}”", { title: task.title })}
      tip={tr("Delete")}
      data-does="delete"
      size="sm"
      onClick={(e) => {
        e.stopPropagation();
        actions.remove(task);
      }}
      className={tile}
    >
      <TrashIcon size={14} />
    </IconButton>
  ) : (
    <IconButton
      label={tr("Actions for {title}", { title: task.title })}
      tip={tr("More actions")}
      aria-haspopup="menu"
      aria-expanded={active}
      size="sm"
      onClick={(e) => {
        e.stopPropagation();
        onMenu(task, e.currentTarget.getBoundingClientRect(), e.currentTarget);
      }}
      className={`${tile} ${card ? `size-6! ${cover}` : ""}`}
    >
      <EllipsisIcon size={card ? 14 : 16} />
    </IconButton>
  );
  // At the end of a task: the goal it leads to, a word in gray, and its size. A task nobody has sized yet shows its
  // (empty) tag only under the pointer, or once picked, so a list without sizes stays quiet.
  const sized = task.size !== null && task.size !== undefined;
  // (Under the title its touch area grows to the sides and down, never over the words above it.)
  const goalLink = (cls: string, under = false) =>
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
        className={`relative -mx-1 flex rounded-[6px] px-1 text-ink-3 transition-colors duration-(--duration-fast) hover:text-ink ${
          under
            ? "min-w-0 focus-visible:outline-offset-0 pointer-coarse:before:absolute pointer-coarse:before:-inset-x-1 pointer-coarse:before:top-0 pointer-coarse:before:-bottom-3.5 pointer-coarse:before:content-['']"
            : "tap"
        } ${cls}`}
      >
        <span className="truncate">{goal}</span>
      </button>
    );
  const chip = <PartsChip task={task} offer={offer} parts={parts} open={unfolded} picked={picked} card={card} onToggle={fold} />;
  const partsList = <PartsList task={task} offer={offer} parts={parts} open={unfolded && !compact} writing={writing} selected={selected} card={card} actions={actions} />;
  const sizeButton = (
    <SizeButton
      size={task.size}
      by={task.sizeBy}
      done={task.done}
      onPick={(size) => actions.size(task, size)}
      // (a size that has just been guessed comes in softly; under the pointer the button is there at once)
      className={`-mr-1 ${sized || selected || active ? "transition-opacity duration-(--duration-base)" : "opacity-0 group-hover/row:opacity-100 focus-visible:opacity-100 aria-expanded:opacity-100 pointer-coarse:hidden"}`}
    />
  );

  const common = {
    ref: box,
    role: "listitem",
    "aria-label": task.title,
    "aria-current": selected || undefined,
    // The picked row holds the keyboard (usePickedRow).
    tabIndex: -1,
    "data-task-row": task.id,
    "data-done": task.done ? "" : undefined,
    "data-editing": editing ? "true" : "false",
    onClick: () => actions.select(task.id),
    // A control in it reached from the keyboard picks it: the keys act on the row the person is at.
    onFocus: (e: React.FocusEvent) => {
      // (its menu's too: React passes on what happens in it, though it stands elsewhere on the page)
      if (!selected && e.target !== e.currentTarget && e.currentTarget.contains(e.target) && e.target.matches(":focus-visible")) actions.select(task.id);
    },
    onContextMenu: (e: React.MouseEvent) => {
      // In a field, the browser's own menu (paste, spelling).
      if ((e.target as Element).closest("input, textarea")) return;
      e.preventDefault();
      // A long press that has lifted the task (touch) is a drag, not a call for the menu.
      if (document.documentElement.dataset.dragging !== undefined) return;
      onMenu(task, { x: e.clientX, y: e.clientY });
    },
  } as const;
  // Kept clear of the edge it is scrolled in from: a little air above it, and room for a toast below.
  const kept = "scroll-mt-4 scroll-mb-20";

  if (card) {
    return (
      <div
        {...common}
        onPointerDown={(e) => !editing && drag.start(e, task)}
        className={`group/row relative rounded-[8px] outline-none ${kept} ${compact ? "py-[5px]" : "py-[7px]"} px-2 transition-[background-color,box-shadow,opacity] duration-(--duration-fast) ${
          lifted ? "opacity-35" : ""
        } ${face(task.done, picked, unfolded)}`}
      >
        <div className="flex items-start gap-2">
          {checkbox}
          {/* The ⋯ button shows over the corner on hover, so titles keep the card's full width (on touch, where it stays
              over a picked card, that one keeps room for it). */}
          <div className={`min-w-0 flex-1 ${picked ? "pointer-coarse:pr-6" : ""}`}>{title}</div>
        </div>
        {!compact && (sized || goal || parts || selected) && (
          <div className="mt-1 -mb-0.5 flex h-[22px] items-center justify-between gap-2 pl-6">
            {/* (beside the count of the parts, or in a lane too narrow for its first words, there is no room for the
                goal's name) */}
            <span className="flex min-w-0 items-center">{parts ? chip : goalLink("text-caption @max-[180px]/lane:hidden", true)}</span>
            {sizeButton}
          </div>
        )}
        {partsList}
        {/* 8px from the right edge, as the box is from the left; centred on the first line of the title. */}
        <div className={`absolute right-2 flex ${compact ? "top-0.5" : "top-1"}`}>
          {/* Under the pointer the title fades out before the ⋯, rather than running under it. */}
          <span
            aria-hidden="true"
            className={`pointer-events-none absolute inset-y-0 right-full w-5 bg-[linear-gradient(to_right,transparent,currentColor)] transition-colors duration-(--duration-fast) pointer-coarse:hidden ${
              picked ? "text-(--row-bg)" : "text-transparent group-hover/row:text-(--row-bg)"
            }`}
          />
          {menu}
        </div>
      </div>
    );
  }

  // The words, and what goes with them. The title with its chip, then the goal and the size, on one line; short of room
  // the goal gives way first, then the title, and the size stays in its column. In a narrow list the goal has a line of
  // its own under the title (`stacked`), closer to the card's edges: the row is hardly taller for it.
  const line = from ? "h-[38px]" : "h-[22px]";
  const stacked = !!goal && !from;
  const space = from
    ? "py-1.5 pr-1 md:py-[5px]"
    : `${stacked ? "@max-[600px]/list:pt-[9px] @max-[600px]/list:pb-2 @min-[600px]/list:py-[13px]" : "py-[14px] md:py-[13px]"} pr-4 pointer-coarse:pr-0`;
  // (what stands on the title's line at either end of the card keeps to its middle)
  const side = stacked ? "@max-[600px]/list:h-10 @min-[600px]/list:h-12" : "h-[50px] md:h-12";
  // (a phone's row is short of room: a chip may come up to the size, words of their own stop a little before it)
  const apart = `gap-3.5 ${chipped ? "pointer-coarse:@max-[600px]/list:gap-0.5" : "pointer-coarse:@max-[600px]/list:gap-2"}`;
  const words = (
    <div className={`col-start-2 row-start-1 flex min-w-0 items-start ${apart} ${space}`}>
      <div className="min-w-0 flex-auto">
        <div className="flex min-w-0 items-start gap-x-2 @min-[600px]/list:gap-x-2.5">
          {title}
          {chipped && chip}
        </div>
        {stacked && <div className="flex @min-[600px]/list:hidden">{goalLink("max-w-full text-footnote", true)}</div>}
        {from && (
          <div className="flex items-baseline gap-2 text-caption text-ink-3">
            <span className="flex-none">{from}</span>
            {goalLink("@min-[600px]/list:hidden", true)}
          </div>
        )}
      </div>
      {day && (
        <span data-day="" className={`flex flex-none items-center text-footnote whitespace-nowrap text-ink-3 ${line}`}>
          {day}
        </span>
      )}
      {goalLink(`max-w-[198px] min-w-[80px] shrink-[100] items-center justify-end text-footnote @max-[600px]/list:hidden ${line}`)}
      <span className={`flex flex-none items-center ${line}`}>
        {from ? (
          <Button
            size="sm"
            variant="plain"
            data-does="today"
            aria-label={tr("Move “{title}” to today", { title: task.title })}
            onClick={(e) => {
              e.stopPropagation();
              // (the second click of a double one is over the next task by then, and isn't meant for it)
              if (e.detail < 2) actions.move(task, swipeTo!);
            }}
            className="gap-1!"
          >
            {tr("Today")}
            <ArrowRightIcon size={12} />
          </Button>
        ) : (
          sizeButton
        )}
      </span>
    </div>
  );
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
      className={`group/row relative rounded-[10px] outline-none ${kept} transition-[background-color,box-shadow,opacity] duration-(--duration-fast) ${dx !== 0 ? "overflow-hidden" : ""} ${
        picked ? "z-[1]" : ""
      } ${task.done || editing ? "" : "grip"} ${face(task.done, picked, unfolded)} ${lifted ? "opacity-35" : ""}`}
    >
      {dx !== 0 && <SwipeActions dx={dx} done={task.done} to={from ? tr("Today") : tr("Tomorrow")} />}
      <div
        className={`relative ${dx !== 0 ? "rounded-[10px] bg-(--row-bg)" : ""}`}
        style={{
          transform: dx ? `translateX(${dx}px)` : undefined,
          transition: back ? "transform var(--duration-base) var(--ease-out)" : undefined,
        }}
      >
        <div className={`${COLS} ${from ? "pointer-coarse:pr-1" : endColumn(picked)} min-h-[50px] items-start md:min-h-12`}>
          <div className={`col-start-1 row-start-1 flex items-center ${side}`}>{checkbox}</div>
          {words}
          <div className={`col-start-3 row-start-1 flex items-center justify-end ${from ? "" : "pointer-coarse:-mr-0.5"} ${side}`}>{menu}</div>
        </div>
        {partsList}
      </div>
    </div>
  );
});
