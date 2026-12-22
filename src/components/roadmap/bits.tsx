"use client";

/*
 * What the Roadmap's page is set with: words at a height of their own, rings to tick, pills. All of it stands where the
 * layout says (px from the page's top left corner).
 */
import { forwardRef, useState } from "react";
import { Button } from "../ui";
import { pillHeight, type Frame } from "./layout";
import { tracking, type Measure, type Setting } from "./type";

/** How loud a text is: ink, a step under it, or quiet. */
export type Tone = "ink" | "soft" | "quiet";

/** One line at a size, as a setting. */
export const line = (text: string, size: number, weight = 400): Setting => ({ text, size, weight, lines: [text] });

/** Where a text goes: its left (or right) edge, and the height its first line's capitals stand centred on. Big letters
 *  are pulled back by the air they carry, so every line starts on the same edge. */
export const place = (s: Setting, m: Measure, { x, right, y }: { x?: number; right?: number; y: number }): React.CSSProperties => ({
  left: x === undefined ? undefined : x + m.bearing(s.text, s.size, s.weight),
  right,
  top: y - m.mid(s.size, s.weight),
  fontSize: s.size,
  fontWeight: s.weight,
  letterSpacing: `${tracking(s.size).toFixed(4)}em`,
});

type WordsProps = { s: Setting; m: Measure; x?: number; right?: number; y: number; tone?: Tone; className?: string };
/** Words cut short say themselves in full when they are pointed at. */
const cutTip = (s: Setting) => (s.lines.at(-1)?.endsWith("…") && !s.text.endsWith("…") ? s.text : undefined);
const classOf = (s: Setting, tone: Tone, className: string) => `rd-t ${s.size >= 22 ? "rd-big " : ""}rd-${tone} ${className}`;
export const Lines = ({ s }: { s: Setting }) => s.lines.map((l, i) => <span key={i}>{l}</span>);

export function Words({ s, m, x, right, y, tone = "quiet", className = "" }: WordsProps) {
  return (
    <span className={classOf(s, tone, className)} style={place(s, m, { x, right, y })} data-tip={cutTip(s)}>
      <Lines s={s} />
    </span>
  );
}

/** Words that open what they name (`tip`: what a click does; words cut short say themselves in full instead). */
export const WordButton = forwardRef<HTMLButtonElement, WordsProps & { tip?: string } & Omit<React.ButtonHTMLAttributes<HTMLButtonElement>, "className">>(function WordButton(
  { s, m, x, right, y, tone = "quiet", className = "", tip, ...props },
  ref,
) {
  return (
    <button ref={ref} type="button" className={classOf(s, tone, `rd-b ${className}`)} style={place(s, m, { x, right, y })} data-tip={cutTip(s) ?? tip} {...props}>
      <Lines s={s} />
    </button>
  );
});

/** The ring of a step: a click ticks it off. `plus`: there is no step yet, a click makes one. Ticked, it may hold the next
 *  step at once: that one doesn't look ticked too while the pointer is still on it. */
export function Ring({
  x,
  y,
  r,
  edge,
  hit = 0,
  label,
  kind = "tick",
  onClick,
}: {
  x: number;
  y: number;
  r: number;
  edge: number;
  /** At least this wide to the pointer. */
  hit?: number;
  label: string;
  kind?: "tick" | "late" | "plus" | "done";
  onClick: () => void;
}) {
  const size = Math.max(r * 2, hit);
  // (The tick of something done is the one the goals reached have: Drawing.tsx, Passed.)
  const mark = r * (kind === "done" ? 1.5 : 1.12);
  const [still, setStill] = useState(false);
  return (
    <button
      type="button"
      {...(kind === "plus" ? {} : { role: "checkbox", "aria-checked": kind === "done" })}
      aria-label={label}
      className="rd-ring"
      data-kind={kind}
      data-still={still}
      style={{ left: x - size / 2, top: y - size / 2, width: size, height: size }}
      onClick={() => {
        setStill(true);
        onClick();
      }}
      onPointerLeave={() => setStill(false)}
    >
      <i style={{ width: r * 2, height: r * 2, borderWidth: edge }}>
        <svg width={mark} height={mark} viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth={r > 15 || kind === "done" ? 2 : 2.4} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d={kind === "plus" ? "M8 3v10M3 8h10" : "M3.4 8.4 6.6 11.5 12.6 5"} />
        </svg>
      </i>
    </button>
  );
}

/** A pill in the middle of a line. */
export function Pill({
  F,
  x,
  right,
  y,
  solid = false,
  className = "",
  ...props
}: { F: Frame; x?: number; right?: number; y: number; solid?: boolean } & React.ButtonHTMLAttributes<HTMLButtonElement>) {
  const h = pillHeight(F);
  return <Button variant={solid ? "primary" : "secondary"} className={`rd-pill ${className}`} style={{ left: x, right, top: y - h / 2, height: h }} {...props} />;
}
