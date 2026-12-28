"use client";

import { useEffect, useRef, useState } from "react";
import { buzz } from "./buzz";
import { motion } from "./motion";

/*
 * Touch only: a sideways swipe slides a line over what it does. A task: right finishes it (or reopens it), left sends it
 * to tomorrow. A thing offered for the day: right adds it, left waves it away. Up and down is left to the page, so
 * scrolling stays natural (give the line `touch-action: pan-y`).
 */

/** px a finger has to travel for a swipe to count: by then the words under the line are out whole. */
const FAR = 96;

/** Which way a swipe goes, what it does there, and how it answers in the hand. */
type Way = { run: () => void; feel: Parameters<typeof buzz>[0] };

/** `left`: undefined where there is nowhere to go. `lifted`: the line is in the person's hand (a long press), not swiped. */
export function useSwipe(right: Way, left: Way | undefined, lifted = false) {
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
      const v = mx < 0 && !left ? 0 : Math.abs(mx) > limit ? Math.sign(mx) * (limit + (Math.abs(mx) - limit) * 0.2) : mx;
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
      const way = v > FAR ? right : v < -FAR ? left : undefined;
      if (way) {
        buzz(way.feel);
        way.run();
      }
      reset();
    },
    onPointerCancel: () => {
      moved.current = 0;
      reset();
    },
    /** A click that comes right out of a swipe isn't a tap on the line (later taps are). */
    onClickCapture: (e: React.MouseEvent) => {
      if (performance.now() - swipedAt.current > 400) return;
      swipedAt.current = 0;
      e.stopPropagation();
      e.preventDefault();
    },
  };
}

/** How the line itself stands while it is swiped, and as it goes back. */
export const swiped = (dx: number, back: boolean): React.CSSProperties => ({
  transform: dx ? `translateX(${dx}px)` : undefined,
  transition: back ? "transform var(--duration-base) var(--ease-out)" : undefined,
});

/**
 * What a swipe uncovers, in white on black: what it does to the right on the left, to the left on the right. Only the
 * strip the line has left (and a little under its rounded corners), and at its full strength once letting go would do it.
 */
export function SwipeActions({ dx, right, left }: { dx: number; right: React.ReactNode; left: React.ReactNode }) {
  const goes = dx > 0;
  return (
    <div
      aria-hidden="true"
      style={{ width: Math.abs(dx) + 10 }}
      className={`absolute inset-y-0 flex items-center overflow-hidden px-4 text-footnote font-semibold ${goes ? "left-0 justify-start bg-accent-solid text-on-accent" : "right-0 justify-end bg-primary text-on-primary"}`}
    >
      <span className={`flex flex-none items-center gap-1.5 whitespace-nowrap transition-opacity duration-(--duration-fast) ${Math.abs(dx) > FAR ? "" : "opacity-60"}`}>{goes ? right : left}</span>
    </div>
  );
}
