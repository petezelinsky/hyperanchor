"use client";

import { useRef, useState, type PointerEvent } from "react";

type Limits = { min: number; max: number; normal: number };

/** A sidebar's width as the person set it, remembered on this device. */
export function useSidebarWidth(key: string, { min, max, normal }: Limits) {
  const [width, setWidth] = useState(() => {
    try {
      const w = Number(localStorage.getItem(key));
      return w >= min && w <= max ? w : normal;
    } catch {
      return normal;
    }
  });
  const keep = (w: number) => {
    setWidth(w);
    try {
      localStorage.setItem(key, String(w));
    } catch {}
  };
  return [width, keep] as const;
}

/**
 * The edge a sidebar faces the page with: drag it to make the sidebar wider or narrower. The arrow keys move it too
 * (Home and End: as far as it goes), and a double click sets it back. The sidebar is the element around it, as wide as
 * its --w says and the page lets it be. While the edge is dragged the width goes straight there (nothing is drawn again
 * on every move); `onWidth` hears of it once the edge is let go.
 */
export function SidebarEdge({
  side,
  label,
  limits,
  width,
  onWidth,
}: {
  /** Which side of the sidebar the edge is on. */
  side: "left" | "right";
  label: string;
  limits: Limits;
  width: number;
  onWidth: (w: number) => void;
}) {
  const edge = useRef<HTMLDivElement>(null);
  const drag = useRef<{ pointer: number; from: number; was: number } | null>(null);
  const wider = side === "right" ? 1 : -1;
  /** How wide the sidebar is on screen (the page may leave it less room than it was given). */
  const shown = () => edge.current?.parentElement?.offsetWidth ?? width;
  const show = (w: number) => edge.current?.parentElement?.style.setProperty("--w", `${Math.round(Math.min(limits.max, Math.max(limits.min, w)))}px`);
  /** What is on screen now is kept, unless nothing changed: then what was given stays. */
  const settle = (was: number) => (shown() === was ? show(width) : onWidth(shown()));
  const follow = (e: PointerEvent) => {
    const d = drag.current;
    if (d?.pointer === e.pointerId) show(d.was + wider * (e.clientX - d.from));
  };

  return (
    <div
      ref={edge}
      role="separator"
      aria-orientation="vertical"
      aria-label={label}
      aria-valuemin={limits.min}
      aria-valuemax={limits.max}
      aria-valuenow={width}
      tabIndex={0}
      data-side={side}
      className="sidebar-edge"
      onPointerDown={(e) => {
        if (e.button || drag.current) return;
        e.preventDefault();
        e.currentTarget.setPointerCapture(e.pointerId);
        e.currentTarget.toggleAttribute("data-dragging", true);
        drag.current = { pointer: e.pointerId, from: e.clientX, was: shown() };
      }}
      onPointerMove={follow}
      onPointerUp={follow}
      // However the drag ends: let go, or cut short.
      onLostPointerCapture={(e) => {
        const d = drag.current;
        if (d?.pointer !== e.pointerId) return;
        drag.current = null;
        e.currentTarget.removeAttribute("data-dragging");
        settle(d.was);
      }}
      onDoubleClick={() => onWidth(limits.normal)}
      onKeyDown={(e) => {
        const was = shown();
        const to = { ArrowRight: was + wider * 16, ArrowLeft: was - wider * 16, Home: limits.min, End: limits.max }[e.key];
        if (to === undefined) return;
        e.preventDefault();
        show(to);
        settle(was);
      }}
    />
  );
}
