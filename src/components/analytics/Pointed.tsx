"use client";

import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from "react";
import { PHONE, useMedia } from "../media";
import { Modal, Popover } from "../ui";

/**
 * One mark of a chart: what it says when it is pointed at, and how high it stands (in hundredths of the chart). `bare`:
 * there is nothing more to it than that, so it doesn't open.
 */
export type Mark = { name: string; lines: string[]; top: number; bare?: boolean };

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

/** A double click opens a mark, too: its second click neither closes it again nor presses what has come up by then. */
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
 * glides over it and a small card above it says what it holds. Opened, a mark tells more in a window of its own beside it
 * (`inside`; Inside.tsx), a sheet on a phone: the page stays, and its band stays with the mark.
 *
 * - The mouse: the card is there at once; a click opens the mark, and closes it again.
 * - A finger: a tap shows the card, a second one (on the mark, or on the card, which is easier to hit) opens it; moving
 *   sideways runs through the marks, up and down scrolls the page. A tap elsewhere puts the card away.
 * - The keyboard: one Tab stop, the arrows inside, Enter opens, Escape puts the card or the window away.
 */
export function Pointed({
  label,
  marks,
  rows = 1,
  start,
  inside,
  children,
}: {
  label: string;
  marks: Mark[];
  rows?: number;
  /** Where the keyboard begins (the last mark, unless there is a better one). */
  start?: number;
  /** What a mark holds, in brief. */
  inside: (i: number, close: () => void) => ReactNode;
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

  // The mark whose window is open, and its cell, which the window stands by.
  const [opened, setOpened] = useState<{ i: number; cell: HTMLElement } | null>(null);
  const close = useCallback(() => setOpened(null), []);
  const phone = useMedia(PHONE);
  const open = (i: number) => {
    const cell = box.current?.querySelector<HTMLElement>(`[data-i="${i}"]`);
    if (!cell || !marks[i] || marks[i].bare) return;
    onceOnly();
    setOpened((was) => (was?.i === i ? null : { i, cell }));
    leave();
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

  const last = marks.length - 1;
  const from = start === undefined || start < 0 ? last : start;
  const tab = Math.min(stop ?? from, last);
  const cells = useMemo(
    () =>
      marks.map((m, i) => (
        <button key={i} type="button" data-i={i} tabIndex={i === tab ? 0 : -1} aria-disabled={m.bare} aria-haspopup={m.bare ? undefined : "dialog"} aria-label={`${m.name}: ${m.lines.join(", ")}`} />
      )),
    [marks, tab],
  );

  const cols = Math.ceil(marks.length / rows);
  const mark = marks[at.i];
  const col = Math.floor(at.i / rows);
  // (its window says it all, and more: the small card isn't needed over the open mark)
  const by = mark && at.i !== opened?.i ? at.by : null;
  const holds = opened && marks[opened.i] && inside(opened.i, close);
  return (
    <>
      <div
        ref={box}
        role="group"
        aria-label={label}
        className="an-point"
        data-by={by ?? undefined}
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
          open(i);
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
          {opened && <span className="an-band" data-open="" style={vars({ "--col": Math.floor(opened.i / rows), "--row": opened.i % rows })} />}
          <span className="an-band" />
          {mark && (
            <div className="an-said" onClick={touched ? () => open(at.i) : undefined}>
              <b>
                {mark.name}
                {touched && !mark.bare && (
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
      {holds &&
        (phone ? (
          <Modal key={opened.i} label={marks[opened.i].name} sheet onClose={close} className="max-w-[420px]">
            {holds}
          </Modal>
        ) : (
          <Popover key={opened.i} anchor={opened.cell} trigger={opened.cell} align="side" label={marks[opened.i].name} onClose={close} className="w-[320px]">
            {holds}
          </Popover>
        ))}
    </>
  );
}
