"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import type { Fill } from "@/lib/agent";
import { dayShort, formatLong, parseYmd } from "@/lib/dates";
import { trn } from "@/lib/i18n";
import type { Task } from "@/lib/types";
import { useDrag, useDropTarget } from "../drag";
import { motion, reducedMotion } from "../motion";

/** A day's edge above its first line, and the number under its last one (px). */
const TOP = 10;
const NUMBER = 20;
/** How many lines a day has room for, at least and at most (one with more tasks than that is just a long one). */
const ROWS = { least: 10, most: 24 };
/** A line with the gap under it, by how many of them a day has to hold (px). */
const pitchFor = (rows: number) => (rows <= 14 ? 9 : rows <= 18 ? 8 : 7);
/** How far over the pointer the number stands, so that the hand doesn't cover it. */
const LIFT = 9;

/** What is about to come to a day: so many tasks, still empty lines. `go`: it is what a click brings; else it is only said. */
export type Coming = { more: number; go: boolean };

/**
 * The coming days, side by side, with a line for every task on them: as long as its title, pale once it is done, black when
 * the agent has just written it. What is about to come stands under them as empty lines, with their number. The person can
 * fill a day by hand, too: the deeper they point into it, the more it is, and a click has the agent write it in. (A finger
 * points with one tap, and the number is the button.) The days gone by are there to see how much a day of theirs holds.
 */
export function Days({
  weeks,
  todayKey,
  byDate,
  busy,
  fresh,
  coming,
  meant,
  working,
  reading,
  fillable,
  open,
  onAim,
  onGo,
  onOpen,
}: {
  /** The weeks shown, seven days each. */
  weeks: string[][];
  todayKey: string;
  byDate: (key: string) => Task[];
  /** What a busy day of theirs holds. */
  busy: number;
  /** The tasks of the last plan. */
  fresh: ReadonlySet<string>;
  coming: ReadonlyMap<string, Coming>;
  /** The days the words in the line speak of, or the agent is at. */
  meant: ReadonlySet<string>;
  working: boolean;
  /** It is reading through the days and hasn't begun to write. */
  reading: boolean;
  /** Days can be filled by hand now; else a click only opens them. */
  fillable: boolean;
  /** The day looked at below. */
  open: string | null;
  /** What the person points at (null: at none of the days), and where the pointer is (null: it was a finger). */
  onAim: (fill: Fill | null, at: { x: number; y: number } | null) => void;
  onGo: (fill: Fill) => void;
  onOpen: (day: string) => void;
}) {
  const drag = useDrag();
  const target = useDropTarget();
  const root = useRef<HTMLDivElement>(null);
  const all = weeks.flat();
  const most = Math.max(0, ...all.map((day) => byDate(day).length));
  const rows = Math.min(ROWS.most, Math.max(ROWS.least, busy + 2, most + 4));
  const pitch = pitchFor(rows);
  const height = TOP + rows * pitch + NUMBER + TOP;

  // One Tab stop for all of them; the arrows move between the days, as in the small calendar.
  const [active, setActive] = useState(todayKey);
  const stop = all.includes(active) ? active : todayKey;
  const onKey = (e: React.KeyboardEvent) => {
    const step = ({ ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 } as Record<string, number>)[e.key];
    const i = all.indexOf((e.target as HTMLElement).dataset.day ?? "");
    if (!step || i < 0) return;
    e.preventDefault();
    e.stopPropagation();
    root.current?.querySelector<HTMLElement>(`[data-day="${all[Math.min(all.length - 1, Math.max(0, i + step))]}"]`)?.focus();
  };

  // On a phone the weeks lie side by side, and the one that is spoken of comes into view.
  const shown = [...coming.keys(), ...meant].sort()[0];
  useEffect(() => {
    const box = root.current;
    const week = shown ? box?.querySelector(`[data-day="${shown}"]`)?.closest("[data-week]") : null;
    if (!box || !week || box.scrollWidth <= box.clientWidth + 1) return;
    const left = box.scrollLeft + week.getBoundingClientRect().left - box.getBoundingClientRect().left - 16;
    box.scrollTo({ left, behavior: reducedMotion() ? "auto" : "smooth" });
  }, [shown]);

  const touch = useRef(false);
  /** How many tasks a point of the day stands for: as deep as it is, up to the last line. On the number itself, that many. */
  const fillAt = (e: React.MouseEvent, day: string, have: number): Fill => {
    const y = e.clientY - e.currentTarget.getBoundingClientRect().top;
    const now = coming.get(day)?.more ?? 0;
    const number = TOP + (have + Math.min(now, rows - have)) * pitch;
    if (now && y >= number && y <= number + NUMBER) return { day, more: now };
    const more = Math.round((y - (touch.current ? 0 : LIFT) - TOP - NUMBER / 2) / pitch) - have;
    return { day, more: Math.min(rows - have, Math.max(1, more)) };
  };

  /** Off the days, or over what can't be filled. (Between two of them the mouse still means the one it came from, so that
      nothing flickers on the way.) */
  const off = (e: React.PointerEvent) => e.pointerType === "mouse" && onAim(null, { x: e.clientX, y: e.clientY });

  return (
    <div ref={root} onKeyDown={onKey} onPointerLeave={off} className="ag-days" style={{ "--pitch": `${pitch}px` } as React.CSSProperties}>
      {weeks.map((days, w) => (
        <div key={days[0]} data-week="" className="ag-week">
          {days.map((day, i) => {
            const d = parseYmd(day);
            const tasks = byDate(day);
            const past = day < todayKey;
            const today = day === todayKey;
            const lines = [...tasks.filter((t) => t.done), ...tasks.filter((t) => !t.done && !fresh.has(t.id)), ...tasks.filter((t) => !t.done && fresh.has(t.id))].slice(0, rows - 3);
            // (a task dragged over a day has its place there as well)
            const over = !past && !!drag.dragging && target?.zone === "calendar" && target.date === day;
            const next = past ? undefined : over ? { more: 1, go: false } : coming.get(day);
            const empty = Math.min(next?.more ?? 0, rows - lines.length);
            const named = meant.has(day);
            return (
              <div key={day} data-drop-date={past ? undefined : day} data-drop-zone="calendar" className="min-w-0" style={{ "--i": w * 7 + i } as React.CSSProperties}>
                <button
                  type="button"
                  data-day={day}
                  tabIndex={day === stop ? 0 : -1}
                  onFocus={() => setActive(day)}
                  onPointerEnter={off}
                  onClick={() => onOpen(day)}
                  aria-label={`${formatLong(d)}${tasks.length ? `, ${trn(tasks.length, "{n} task", "{n} tasks")}` : ""}`}
                  aria-pressed={open === day}
                  className={`group/date flex w-full flex-col items-center gap-0.5 rounded-sm pb-1.5 ${past ? "opacity-60" : ""}`}
                >
                  <span className={`text-caption-2 transition-colors duration-(--duration-fast) ${named || today ? "text-ink-2" : "text-ink-3"}`}>{dayShort(d)}</span>
                  <span
                    data-day-dot={day}
                    className={`tabular flex size-6 items-center justify-center rounded-full text-footnote transition-[color,background-color,box-shadow] duration-(--duration-fast) ${
                      today
                        ? "bg-primary font-semibold text-on-primary"
                        : named || open === day
                          ? "font-semibold text-ink shadow-[inset_0_0_0_1.5px_var(--ink)]"
                          : "text-ink-2 group-hover/date:bg-surface-3"
                    }`}
                  >
                    {d.getDate()}
                  </span>
                </button>
                <div
                  aria-hidden="true"
                  className="ag-day"
                  data-past={past ? "" : undefined}
                  data-near={next || (named && !past) ? "" : undefined}
                  style={{ height }}
                  onPointerDown={(e) => (touch.current = e.pointerType !== "mouse")}
                  onPointerMove={(e) => {
                    if (past || working || !fillable || drag.dragging) return void off(e);
                    if (e.pointerType !== "mouse") return;
                    touch.current = false;
                    onAim(fillAt(e, day, lines.length), { x: e.clientX, y: e.clientY });
                  }}
                  onClick={(e) => {
                    if (working) return;
                    if (past || !fillable) return onOpen(day);
                    const at = fillAt(e, day, lines.length);
                    if (touch.current && !(next?.go && at.more === next.more)) onAim(at, null);
                    else onGo(at);
                  }}
                >
                  {lines.map((t, n) => (
                    <Line key={t.id} at={n} long={t.title.length} look={t.done ? "done" : fresh.has(t.id) ? "new" : "open"} reading={reading && !past} />
                  ))}
                  {Array.from({ length: empty }, (_, n) => (
                    <span key={n} className="ag-line ag-empty" data-soon={working ? "" : undefined} style={{ "--at": lines.length + n, "--n": n } as React.CSSProperties} />
                  ))}
                  {next && next.more > 0 && !working && !over && (
                    <span className="ag-number tabular" data-go={next.go ? "" : undefined} style={{ top: TOP + (lines.length + empty) * pitch }}>
                      +{next.more}
                    </span>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      ))}
    </div>
  );
}

/** A task as a line of its day. One the agent has just written is drawn from its beginning to its end. */
function Line({ at, long, look, reading }: { at: number; long: number; look: "done" | "open" | "new"; reading: boolean }) {
  const line = useRef<HTMLSpanElement>(null);
  const born = useRef(look);
  useLayoutEffect(() => {
    if (born.current !== "new" || reducedMotion()) return;
    line.current?.animate([{ clipPath: "inset(0 100% 0 0 round 3px)" }, { clipPath: "inset(0 0 0 0 round 3px)" }], { duration: motion().move, easing: motion().out });
  }, []);
  return (
    <span
      ref={line}
      data-look={look}
      data-read={reading ? "" : undefined}
      className="ag-line"
      style={{ "--at": at, "--long": Math.min(1, 0.36 + long / 62).toFixed(2) } as React.CSSProperties}
    />
  );
}
