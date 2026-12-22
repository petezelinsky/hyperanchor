/*
 * The drawing under the Roadmap's words: the roads (draw.ts), the arrow that is you, and a check for every goal reached
 * behind you. Flat, black and white.
 */
import { memo } from "react";
import type { Shape } from "./draw";

const FILL = { road: "var(--road)", edge: "var(--road-edge)", ink: "var(--ink)", page: "var(--surface)" } as const;
const r2 = (v: number) => Math.round(v * 100) / 100;

export const Shapes = memo(function Shapes({ list }: { list: Shape[] }) {
  return list.map((s, i) => <path key={i} d={s.d} fill={FILL[s.tone]} fillOpacity={s.o === undefined || s.o === 1 ? undefined : r2(s.o)} />);
});

/** You: a navigator's arrow, white on a black disc. */
export function You({ x, y, r }: { x: number; y: number; r: number }) {
  return (
    <g transform={`translate(${r2(x)} ${r2(y)}) scale(${r2(r / 22)})`}>
      <circle r="22" fill="var(--ink)" />
      <path d="M0-12.4 9.8 9.8 0 5.6-9.8 9.8Z" fill="var(--surface)" stroke="var(--surface)" strokeWidth="2.2" strokeLinejoin="round" />
    </g>
  );
}

/** Behind you: a goal reached (`on`: pointed at). */
export function Passed({ x, y, r = 9, on = false }: { x: number; y: number; r?: number; on?: boolean }) {
  return (
    <g transform={`translate(${r2(x)} ${r2(y)}) scale(${r2(r / 9)})`}>
      <circle r="9" fill={on ? "var(--ink)" : "var(--road-done)"} />
      <path d="M-3.9.3-1.3 2.9 3.9-2.7" fill="none" stroke="var(--surface)" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" />
    </g>
  );
}
