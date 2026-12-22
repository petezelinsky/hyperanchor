"use client";

/*
 * What the Roadmap's map is set with: words at a height of their own, rings to tick, the signs of what is in the way.
 */
import { forwardRef, useState } from "react";
import { BIG, tracking, type Measure, type Setting } from "./type";

/** How loud a text is: ink, a step under it, or quiet. */
export type Tone = "ink" | "soft" | "quiet";

/** One line at a size, as a setting. */
export const line = (text: string, size: number, weight = 400): Setting => ({ text, size, weight, lines: [text] });

/** Where a text goes: its left (or right) edge, and the height its first line's capitals stand centred on. Big letters
 *  are pulled back by the air they carry, so every line starts on the same edge. */
export const place = (s: Setting, m: Measure, { x, right, y = 0 }: { x?: number; right?: number; y?: number }): React.CSSProperties => ({
  left: x === undefined ? undefined : x + m.bearing(s.text, s.size, s.weight),
  right,
  top: y - m.mid(s.size, s.weight),
  fontSize: s.size,
  fontWeight: s.weight,
  letterSpacing: `${tracking(s.size).toFixed(4)}em`,
});

type WordsProps = { s: Setting; m: Measure; x?: number; right?: number; y?: number; tone?: Tone; className?: string };
/** Words cut short say themselves in full when they are pointed at. */
const cutTip = (s: Setting) => (s.lines.at(-1)?.endsWith("…") && !s.text.endsWith("…") ? s.text : undefined);
const classOf = (s: Setting, tone: Tone, className: string) => `rd-t ${s.size >= BIG ? "rd-big " : ""}rd-${tone} ${className}`;
const Lines = ({ s }: { s: Setting }) => s.lines.map((l, i) => <span key={i}>{l}</span>);

export function Words({ s, m, x, right, y, tone = "quiet", className = "" }: WordsProps) {
  return (
    <span className={classOf(s, tone, className)} style={place(s, m, { x, right, y })} data-tip={cutTip(s)}>
      <Lines s={s} />
    </span>
  );
}

/** Words that open what they name. */
export const WordButton = forwardRef<HTMLButtonElement, WordsProps & Omit<React.ButtonHTMLAttributes<HTMLButtonElement>, "className">>(function WordButton(
  { s, m, x, right, y, tone = "quiet", className = "", ...props },
  ref,
) {
  return (
    <button ref={ref} type="button" className={classOf(s, tone, `rd-b ${className}`)} style={place(s, m, { x, right, y })} data-tip={cutTip(s)} {...props}>
      <Lines s={s} />
    </button>
  );
});

/** A check, and a plus. */
const TICK = "M3.4 8.4 6.6 11.5 12.6 5";
const PLUS = "M8 3v10M3 8h10";

export type RingKind = "tick" | "late" | "plus" | "done" | "ticked";
/** The ring of a step: a click ticks it off. `plus`: there is no step yet, a click makes one; `ticked`: just done, on its
 *  way behind you. Ticked, it may hold the next step at once: that one doesn't look ticked too while the pointer is
 *  still on it. */
export function Ring({
  r,
  edge,
  hit = 0,
  label,
  kind = "tick",
  className = "",
  onClick,
}: {
  r: number;
  edge: number;
  /** At least this wide to the pointer. */
  hit?: number;
  label: string;
  kind?: RingKind;
  className?: string;
  onClick?: () => void;
}) {
  const size = Math.max(r * 2, hit);
  // (The tick of something done is the one the goals reached have: Drawing.tsx, Passed.)
  const mark = r * (kind === "done" ? 1.5 : 1.12);
  const [still, setStill] = useState(false);
  return (
    <button
      type="button"
      {...(kind === "plus" ? {} : { role: "checkbox", "aria-checked": kind === "done" || kind === "ticked" })}
      aria-label={label}
      className={`rd-ring ${className}`}
      data-kind={kind}
      data-still={still}
      style={{ width: size, height: size, margin: -size / 2 }}
      onClick={() => {
        setStill(true);
        onClick?.();
      }}
      onPointerLeave={() => setStill(false)}
    >
      <i style={{ width: r * 2, height: r * 2, borderWidth: edge }}>
        <svg width={mark} height={mark} viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth={r > 15 || kind === "done" ? 2 : 2.4} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d={kind === "plus" ? PLUS : TICK} />
        </svg>
      </i>
    </button>
  );
}

/** Something in the way: a road sign, a diamond with a mark in it. (`met`: with a tick, there is a step for it.) */
export const Diamond = ({ r, edge = 1.8, met = false }: { r: number; edge?: number; met?: boolean }) => (
  <svg className="rd-sign" width={r * 2 + 4} height={r * 2 + 4} viewBox={`${-r - 2} ${-r - 2} ${r * 2 + 4} ${r * 2 + 4}`} fill="none" strokeWidth={edge} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d={`M0 ${-r}L${r} 0 0 ${r} ${-r} 0Z`} fill="var(--surface)" stroke={met ? "var(--check-ring)" : "var(--ink)"} />
    {met ? <path d="M-3.1.3-.9 2.5 3.2-2.2" stroke="var(--ink-3)" /> : <path d="M0-3.9V.7M0 3.7v.1" stroke="var(--ink)" />}
  </svg>
);

/** A step Claude suggests: a ring of dashes. */
export const Dashed = ({ r, edge = 2 }: { r: number; edge?: number }) => {
  const dash = (2 * Math.PI * r) / 9;
  return (
    <svg className="rd-sign" width={r * 2 + 4} height={r * 2 + 4} viewBox={`${-r - 2} ${-r - 2} ${r * 2 + 4} ${r * 2 + 4}`} aria-hidden="true">
      <circle r={r + 1} fill="var(--surface)" />
      <circle r={r} fill="none" stroke="var(--check-ring)" strokeWidth={edge} strokeDasharray={`${dash * 0.6} ${dash * 0.4}`} strokeDashoffset={dash * 0.3} />
    </svg>
  );
};
