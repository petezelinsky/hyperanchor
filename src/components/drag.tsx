"use client";

import { createContext, useCallback, useContext, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import type { Task } from "@/lib/types";
import { buzz } from "./buzz";
import { BoxShape } from "./marks";
import { flyIntoDay, leaveHand, playFlip } from "./motion";

/** Where a carried task would land: a day, the place it would take among its open tasks (null: none in particular), and which kind of zone it's over. */
export type DropTarget = { date: string; index: number | null; zone: string };

type DragApi = {
  /** onPointerDown of a draggable task: a mouse or pen drags at once, a finger after resting on the task for a moment. */
  start: (e: React.PointerEvent<HTMLElement>, task: Task) => void;
  dragging: Task | null;
};

const Drag = createContext<DragApi>({ start: () => {}, dragging: null });
const Target = createContext<DropTarget | null>(null);
/** The way to lift a task, and the one in the hand. */
export const useDrag = () => useContext(Drag);
/** Where it would land right now. It changes all along a drag, so only what lights up under the task asks for it. */
export const useDropTarget = () => useContext(Target);

const THRESHOLD = 5; // px of movement before a press becomes a drag
const EDGE = 56; // px from the scroller's edge where dragging scrolls it
const HOLD = 320; // ms a finger rests on a task before it lifts (a finger that moves sooner is scrolling or swiping)
const SLOP = 8; // px a resting finger may wander

type Press = {
  task: Task;
  /** The pointer that holds it (another finger on the page neither carries it nor lets it go). */
  pointer: number;
  /** What was pressed: the task's row or card, or its title in the month. */
  el: HTMLElement;
  /** Where, on the page and in it. */
  x: number;
  y: number;
  dx: number;
  dy: number;
  width: number;
  touch: boolean;
  /** What is carried: a copy of the row as it was. */
  copy: HTMLElement | null;
};

/** The row as it looked when it was picked up, without its parts (they stay in the list), for the hand to carry. */
function copyOf(row: HTMLElement) {
  const copy = row.cloneNode(true) as HTMLElement;
  copy.querySelector("[data-parts]")?.remove();
  for (const el of [copy, ...copy.querySelectorAll<HTMLElement>("[id], [data-flip]")]) {
    el.removeAttribute("id");
    delete el.dataset.taskRow;
    delete el.dataset.flip;
  }
  copy.style.background = "var(--elevated)";
  copy.style.boxShadow = "var(--shadow-float)";
  return copy;
}

/** The release that ends a drag isn't a click on whatever is under it (`held`: that release is still to come). */
function swallowClick(held: boolean) {
  const stop = (e: MouseEvent) => {
    e.stopPropagation();
    e.preventDefault();
  };
  const done = () => void setTimeout(() => window.removeEventListener("click", stop, true), 0);
  window.addEventListener("click", stop, true);
  if (held) window.addEventListener("pointerup", done, { capture: true, once: true });
  else done();
}

/**
 * Drag and drop for tasks. Drop zones are plain markup: `data-drop-date` on anything that takes a task (a list, a week
 * column, a day of the calendar or the month), and `data-drop-zone` naming its kind, so only the zone under the pointer
 * lights up. In a list (`data-drop-list`) the tasks inside its `data-list="open"` set the order, and a line shows where
 * the task would go; beside or under the lists the nearest of them takes it. The task's own row follows the pointer,
 * held where it was taken; let go, it goes to its place from there (back to its own, if it was let go over nothing, or
 * over the group it was taken from).
 * Esc cancels. On touch screens a task lifts after the finger has rested on it for a moment (with a short buzz); from
 * then on the page holds still under it.
 */
export function DragProvider({
  scroller,
  onDrop,
  children,
}: {
  scroller: React.RefObject<HTMLElement | null>;
  onDrop: (task: Task, target: DropTarget) => void;
  children: React.ReactNode;
}) {
  const [dragging, setDragging] = useState<Task | null>(null);
  const [target, setTarget] = useState<DropTarget | null>(null);
  const press = useRef<Press | null>(null);
  const hold = useRef(0);
  const lift = useRef<() => void>(() => {});
  const active = useRef(false);
  const point = useRef({ x: 0, y: 0 });
  const targetRef = useRef<DropTarget | null>(null);
  const ghost = useRef<HTMLDivElement>(null);
  const line = useRef<HTMLDivElement>(null);
  const latest = useRef({ onDrop });
  latest.current = { onDrop };

  const start = useCallback((e: React.PointerEvent<HTMLElement>, task: Task) => {
    if (e.button !== 0 || e.altKey || e.metaKey || e.ctrlKey || !e.isPrimary) return;
    const el = e.currentTarget;
    const blocker = (e.target as HTMLElement).closest("button, input, textarea, a, [data-no-drag]");
    if (blocker && el.contains(blocker)) return;
    const box = el.getBoundingClientRect();
    const touch = e.pointerType === "touch";
    press.current = { task, pointer: e.pointerId, el, x: e.clientX, y: e.clientY, dx: e.clientX - box.left, dy: e.clientY - box.top, width: box.width, touch, copy: null };
    point.current = { x: e.clientX, y: e.clientY };
    clearTimeout(hold.current);
    // A finger lifts the task by resting on it; a mouse by moving (below).
    if (touch) hold.current = window.setTimeout(() => press.current?.touch && lift.current(), HOLD);
  }, []);

  const placeGhost = useCallback(() => {
    const p = press.current;
    if (p && ghost.current) ghost.current.style.transform = `translate(${point.current.x - p.dx}px, ${point.current.y - p.dy}px)`;
  }, []);

  useEffect(() => {
    let frame = 0;
    let last = 0;
    // An edge scrolls the page once the hand has gone there, not because the task was picked up beside it.
    let armed = { up: false, down: false };

    /** The day `under` the pointer; beside or under the lists, the nearest of them. */
    const zoneAt = (under: Element | null, x: number, y: number) => {
      const day = under?.closest<HTMLElement>("[data-drop-date]");
      if (day) return day;
      const page = scroller.current;
      const box = page?.getBoundingClientRect();
      if (!page || !box || x < box.left || x > box.right || y < box.top || y > box.bottom) return null;
      let nearest: HTMLElement | null = null;
      let far = Infinity;
      for (const zone of page.querySelectorAll<HTMLElement>("[data-drop-list]")) {
        const z = zone.getBoundingClientRect();
        const off = Math.max(z.top - y, y - z.bottom, 0);
        if (z.width && off < far) [nearest, far] = [zone, off];
      }
      return nearest;
    };

    const hitTest = () => {
      const p = press.current;
      if (!p) return;
      const { x, y } = point.current;
      const over = zoneAt(document.elementFromPoint(x, y), x, y);
      // Level with the group it was taken from, where that is no day's own list (the earlier days), it is still at home.
      const group = p.el.closest("[data-list]") ? null : p.el.closest<HTMLElement>('[data-flip^="fold:"]');
      const box = group && over?.contains(group) ? group.getBoundingClientRect() : null;
      const zone = box && y >= box.top && y <= box.bottom ? null : over;
      const list = zone?.querySelector<HTMLElement>('[data-list="open"]');
      const date = zone?.dataset.dropDate ?? "";
      let next: DropTarget | null = null;
      let at: { left: number; width: number; y: number } | null = null;
      if (zone && list && !p.task.done) {
        // (one just ticked, on its way to Done, holds no place)
        const all = [...list.querySelectorAll<HTMLElement>("[data-task-row]:not([data-done])")];
        const own = all.findIndex((r) => r.dataset.taskRow === p.task.id);
        const rows = all.filter((_, i) => i !== own).map((r) => r.getBoundingClientRect());
        const before = rows.findIndex((r) => y < r.top + r.height / 2);
        const index = before < 0 ? rows.length : before;
        // Where it already is, there is nothing to show and nothing to do.
        if (index !== own) {
          next = { date, index, zone: zone.dataset.dropZone ?? "" };
          // The line sits in the gap the task would fill, as wide as the tasks beside it.
          const above = rows[index - 1];
          const below = rows[index];
          const beside = below ?? above ?? list.getBoundingClientRect();
          at = {
            left: beside.left + 4,
            width: beside.width - 8,
            y: above && below ? (above.bottom + below.top) / 2 : above ? above.bottom + 3 : below ? below.top - 3 : beside.top + 3,
          };
        }
      } else if (zone && date !== p.task.date) next = { date, index: null, zone: zone.dataset.dropZone ?? "" };
      if (line.current) {
        line.current.style.opacity = at ? "1" : "0";
        if (at) {
          line.current.style.transform = `translate(${at.left}px, ${at.y - 1}px)`;
          line.current.style.width = `${Math.max(0, at.width)}px`;
        }
      }
      const cur = targetRef.current;
      if (cur?.date !== next?.date || cur?.index !== next?.index || cur?.zone !== next?.zone) {
        targetRef.current = next;
        setTarget(next);
      }
    };

    // Near the top or bottom of the page it keeps scrolling while the pointer stays there: the closer, the faster.
    const edgeScroll = (ms: number) => {
      const el = scroller.current;
      const inside = !!el && el.scrollHeight > el.clientHeight;
      // (on phones the window scrolls, between the bars that stand over it: the page's own scroll padding)
      const kept = getComputedStyle(document.documentElement);
      const top = inside ? el.getBoundingClientRect().top : parseFloat(kept.scrollPaddingTop) || 0;
      const bottom = inside ? el.getBoundingClientRect().bottom : window.innerHeight - (parseFloat(kept.scrollPaddingBottom) || 0);
      const { y } = point.current;
      const from = press.current?.y ?? y;
      const up = top + EDGE - y;
      const down = y - (bottom - EDGE);
      if (up <= 0 || y < from - SLOP) armed.up = true;
      if (down <= 0 || y > from + SLOP) armed.down = true;
      const speed = up > 0 && armed.up ? -up : down > 0 && armed.down ? down : 0;
      if (speed) (inside ? el : window).scrollBy(0, (Math.max(-18, Math.min(18, speed / 3)) * ms) / 16.7);
    };

    const tick = (now: number) => {
      if (!active.current) return;
      frame = requestAnimationFrame(tick);
      edgeScroll(Math.min(50, last ? now - last : 0));
      last = now;
      hitTest();
    };

    const end = (drop: boolean, held = false) => {
      // (it goes where it was let go, not where the last frame saw it)
      if (drop && active.current) hitTest();
      const p = press.current;
      press.current = null;
      clearTimeout(hold.current);
      if (!active.current) return;
      active.current = false;
      cancelAnimationFrame(frame);
      delete document.documentElement.dataset.dragging;
      const t = drop ? targetRef.current : null;
      targetRef.current = null;
      if (p && t) {
        // Dropped on the calendar: the card flies into the day (before it's taken away below).
        if (t.zone === "calendar") flyIntoDay(ghost.current, t.date);
        latest.current.onDrop(p.task, t);
        if (p.touch) buzz("move");
      }
      if (p && ghost.current) leaveHand(p.task.id, ghost.current.getBoundingClientRect());
      setDragging(null);
      setTarget(null);
      swallowClick(held);
    };

    // The press becomes a drag: the task lifts.
    lift.current = () => {
      const p = press.current;
      if (!p || active.current) return;
      active.current = true;
      if (p.el.hasAttribute("data-task-row")) p.copy = copyOf(p.el);
      document.documentElement.dataset.dragging = "";
      window.getSelection()?.removeAllRanges();
      if (p.touch) buzz("lift");
      setDragging(p.task);
      armed = { up: false, down: false };
      last = 0;
      frame = requestAnimationFrame(tick);
    };

    const onMove = (e: PointerEvent) => {
      const p = press.current;
      if (!p || e.pointerId !== p.pointer) return;
      // The button came up somewhere the page couldn't hear it.
      if (e.pointerType === "mouse" && !e.buttons) return end(false);
      if (!active.current) {
        const moved = Math.hypot(e.clientX - p.x, e.clientY - p.y);
        if (p.touch) {
          // A finger that moves before the task has lifted is scrolling the page or swiping the row.
          if (moved > SLOP) {
            clearTimeout(hold.current);
            press.current = null;
          }
          return;
        }
        if (moved < THRESHOLD) return;
        point.current = { x: e.clientX, y: e.clientY };
        return lift.current();
      }
      point.current = { x: e.clientX, y: e.clientY };
      placeGhost();
    };
    // While a finger carries a task, the page under it doesn't scroll.
    const onTouchMove = (e: TouchEvent) => {
      if (active.current && e.cancelable) e.preventDefault();
    };
    const onUp = (e: PointerEvent) => {
      if (e.pointerId !== press.current?.pointer) return;
      point.current = { x: e.clientX, y: e.clientY };
      end(true);
    };
    const onCancel = (e: PointerEvent) => e.pointerId === press.current?.pointer && end(false);
    const onBlur = () => end(false);
    // With a task in the hand the keys wait: only Esc means something, and puts it back.
    const onKey = (e: KeyboardEvent) => {
      if (!active.current) return;
      e.stopPropagation();
      if (!e.metaKey && !e.ctrlKey) e.preventDefault();
      if (e.key === "Escape") end(false, true);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("touchmove", onTouchMove, { passive: false });
    window.addEventListener("pointerup", onUp);
    window.addEventListener("pointercancel", onCancel);
    window.addEventListener("keydown", onKey, true);
    window.addEventListener("blur", onBlur);
    return () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("touchmove", onTouchMove);
      window.removeEventListener("pointerup", onUp);
      window.removeEventListener("pointercancel", onCancel);
      window.removeEventListener("keydown", onKey, true);
      window.removeEventListener("blur", onBlur);
      clearTimeout(hold.current);
      cancelAnimationFrame(frame);
    };
  }, [scroller, placeGhost]);

  // The copy comes into the hand as soon as there is a place for it, held where the task was taken (by its middle, if
  // that was one of its parts); let go, its row goes to its place from there.
  useLayoutEffect(() => {
    const p = press.current;
    if (!dragging) return playFlip();
    const hand = ghost.current?.firstElementChild as HTMLElement | null;
    if (!p || !hand) return;
    if (p.copy) hand.replaceChildren(p.copy);
    if (p.dx > hand.offsetWidth) p.dx = 40;
    if (p.dy > hand.offsetHeight) p.dy = hand.offsetHeight / 2;
    hand.style.transformOrigin = `${p.dx}px ${p.dy}px`;
    placeGhost();
  }, [dragging, placeGhost]);

  // The same object until a task is lifted or let go, so the rows needn't redraw as it is carried over them.
  const api = useMemo(() => ({ start, dragging }), [start, dragging]);
  const row = press.current?.el.hasAttribute("data-task-row");

  return (
    <Drag.Provider value={api}>
      <Target.Provider value={target}>{children}</Target.Provider>
      {dragging &&
        createPortal(
          <>
            {/* (a list of its own, as wide as the row: the row keeps the layout it had in its list) */}
            <div ref={ghost} aria-hidden="true" inert className="pointer-events-none fixed top-0 left-0 z-[200] @container/list" style={{ width: row ? press.current?.width : 240 }}>
              <div className={`animate-[lift_var(--duration-fast)_var(--ease-out)_both] ${(press.current?.width ?? 0) > 360 && row ? "[--lift:1.01] [--turn:0deg]" : ""}`}>
                {!row && (
                  // From the month, where a task is only its title: a small card.
                  <div className="flex items-center gap-3 rounded-[10px] bg-elevated px-3 py-2.5 shadow-float">
                    <BoxShape done={dragging.done} />
                    <span className={`truncate text-body ${dragging.done ? "text-ink-3" : "text-ink"}`}>{dragging.title}</span>
                  </div>
                )}
              </div>
            </div>
            <div
              ref={line}
              aria-hidden="true"
              className="pointer-events-none fixed top-0 left-0 z-[190] h-[2px] rounded-full bg-accent opacity-0 transition-opacity duration-(--duration-press) before:absolute before:-top-[3px] before:-left-1 before:size-2 before:rounded-full before:border-2 before:border-accent before:bg-surface"
            />
          </>,
          document.body,
        )}
    </Drag.Provider>
  );
}
