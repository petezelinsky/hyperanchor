"use client";

import { useEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from "react";

/** One mark of a chart: what it says when it is pointed at, and how high it stands (in hundredths of the chart). */
export type Mark = { name: string; lines: string[]; top: number };

/** Custom properties for a style attribute. */
export const vars = (v: Record<`--${string}`, string | number>) => v as CSSProperties;

/** Where a key goes from mark `i`, a column of `rows` after another: a mark, itself at an edge, or null for other keys. */
function step(i: number, key: string, rows: number, last: number): number | null {
  const row = i % rows;
  if (key === "Home") return 0;
  if (key === "End") return last;
  if (key === "ArrowLeft") return i >= rows ? i - rows : i;
  if (key === "ArrowRight") return i + rows <= last ? i + rows : i;
  if (rows === 1) return null;
  if (key === "ArrowUp") return row ? i - 1 : i;
  if (key === "ArrowDown") return row < rows - 1 && i < last ? i + 1 : i;
  return null;
}

/** A double click opens a mark, too: its second click is not for what has come up under the pointer by then. */
function onceOnly() {
  const stop = (e: MouseEvent) => {
    if (e.detail < 2) return;
    e.preventDefault();
    e.stopPropagation();
  };
  const kinds = ["click", "dblclick"] as const;
  for (const kind of kinds) window.addEventListener(kind, stop, true);
  setTimeout(() => {
    for (const kind of kinds) window.removeEventListener(kind, stop, true);
  }, 600);
}

/**
 * Pointing at a chart, the same way in every one of them. The chart is a grid of equal cells with no gaps between them,
 * one a mark (column by column, `rows` to a column), so the nearest mark is always the one pointed at. A soft band
 * glides over it and a small card above it says what it holds.
 *
 * - The mouse: the card is there at once; a click opens the mark.
 * - A finger: a tap shows the card, a second one (on the mark, or on the card, which is easier to hit) opens it; moving
 *   sideways runs through the marks, up and down scrolls the page. A tap elsewhere puts the card away.
 * - The keyboard: one Tab stop, the arrows inside, Enter opens, Escape puts the card away.
 *
 * Without `onOpen` the marks only say what they hold: the chart is one picture, named by `label`.
 */
export function Pointed({
  label,
  marks,
  rows = 1,
  start,
  onOpen,
  children,
}: {
  label: string;
  marks: Mark[];
  rows?: number;
  /** Where the keyboard begins (the last mark, unless there is a better one). */
  start?: number;
  onOpen?: (i: number) => void;
  /** The marks as they are drawn (they aren't drawn again as the pointer moves). */
  children: ReactNode;
}) {
  // The mark pointed at and what points at it; `glide`: from another mark, not from nowhere. The last one stays where it
  // was, unseen, so its card leaves from its own place.
  const [at, setAt] = useState<{ i: number; by: "mouse" | "touch" | "keys" | null; glide: boolean }>({ i: -1, by: null, glide: false });
  const [stop, setStop] = useState<number | null>(null);
  const box = useRef<HTMLDivElement>(null);
  const press = useRef({ touch: false, x: 0, y: 0, was: -1, moved: false });

  const point = (i: number, by: "mouse" | "touch" | "keys") => setAt((a) => (a.i === i && a.by === by ? a : { i, by, glide: a.by !== null }));
  const leave = () => setAt((a) => (a.by === null ? a : { ...a, by: null }));
  const under = (e: { target: EventTarget }) => Number((e.target as Element).closest<HTMLElement>("[data-i]")?.dataset.i ?? -1);

  const open = (i: number) => {
    onceOnly();
    onOpen?.(i);
  };

  const touched = at.by === "touch";
  useEffect(() => {
    if (!touched) return;
    const away = (e: PointerEvent) => {
      if (!box.current?.contains(e.target as Node)) leave();
    };
    document.addEventListener("pointerdown", away, true);
    return () => document.removeEventListener("pointerdown", away, true);
  }, [touched]);

  const opens = !!onOpen;
  const last = marks.length - 1;
  const from = start === undefined || start < 0 ? last : start;
  const tab = Math.min(stop ?? from, last);
  const cells = useMemo(
    () =>
      marks.map((m, i) =>
        opens ? (
          <button key={i} type="button" data-i={i} tabIndex={i === tab ? 0 : -1} aria-label={`${m.name}: ${m.lines.join(", ")}`} />
        ) : (
          <span key={i} data-i={i} />
        ),
      ),
    [marks, opens, tab],
  );

  const cols = Math.ceil(marks.length / rows);
  const mark = marks[at.i];
  const col = Math.floor(at.i / rows);
  return (
    <div
      ref={box}
      role={opens ? "group" : "img"}
      aria-label={label}
      className="an-point"
      data-by={mark ? (at.by ?? undefined) : undefined}
      data-glide={at.glide}
      style={vars({ "--cols": cols, "--rows": rows, "--col": col, "--row": at.i % rows, "--x": ((col + 0.5) / cols) * 100, "--y": mark?.top ?? 0 })}
      onPointerLeave={(e) => {
        if (e.pointerType !== "touch") leave();
      }}
      onPointerDown={(e) => {
        const touch = e.pointerType === "touch";
        press.current = { touch, x: e.clientX, y: e.clientY, was: touched ? at.i : -1, moved: false };
        // A finger holds on to what it touched first; let go, so moving it reaches the marks beside.
        const el = e.target as Element;
        if (touch && el.hasPointerCapture(e.pointerId)) el.releasePointerCapture(e.pointerId);
      }}
      // (Moving, not being over: a chart that changes under a mouse at rest isn't pointed at.)
      onPointerMove={(e) => {
        const i = under(e);
        if (i < 0) return;
        if (e.pointerType !== "touch") return point(i, "mouse");
        const p = press.current;
        const dx = Math.abs(e.clientX - p.x);
        p.moved ||= dx > 8 && dx > Math.abs(e.clientY - p.y);
        if (p.moved) point(i, "touch");
      }}
      onClick={(e) => {
        const p = press.current;
        const i = under(e);
        // (A key's click has no presses in it.)
        const finger = e.detail > 0 && p.touch;
        if (i < 0 || (finger && p.moved)) return;
        if (finger && p.was !== i) return point(i, "touch");
        if (onOpen) open(i);
        else if (finger) leave();
      }}
      onFocus={(e) => {
        const i = under(e);
        if (i < 0) return;
        setStop(i);
        if (e.target.matches(":focus-visible")) point(i, "keys");
      }}
      onBlur={() => setAt((a) => (a.by === "keys" ? { ...a, by: null } : a))}
      onKeyDown={(e) => {
        if (e.key === "Escape" && at.by) {
          e.preventDefault();
          return leave();
        }
        if (e.altKey || e.ctrlKey || e.metaKey || e.shiftKey) return;
        const i = under(e);
        const to = i < 0 ? null : step(i, e.key, rows, last);
        if (to === null) return;
        e.preventDefault();
        box.current?.querySelector<HTMLElement>(`[data-i="${to}"]`)?.focus();
      }}
    >
      {children}
      <div className="an-cells">{cells}</div>
      <div aria-hidden="true" className="an-over">
        <span className="an-band" />
        {mark && (
          <div className="an-said" onClick={touched && onOpen ? () => open(at.i) : undefined}>
            <b>
              {mark.name}
              {touched && opens && (
                <svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M4.5 2.5 8 6l-3.5 3.5" />
                </svg>
              )}
            </b>
            {mark.lines.map((line) => (
              <span key={line}>{line}</span>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}
