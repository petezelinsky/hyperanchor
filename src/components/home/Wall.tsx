"use client";

import { useRef, type CSSProperties } from "react";
import { AppIcon } from "../Brand";
import { useSteps } from "./play";

const COLS = 21;
const ROWS = 3;
/** A number from 0 to 1 that is always the same for `n`. */
const luck = (n: number) => (Math.imul(n + 1, 2654435761) >>> 0) / 2 ** 32;
const off = (n: number, most: number) => ((luck(n) - 0.5) * 2 * most).toFixed(1);

/**
 * The icon to look for, among others that have no name. They lie anyhow; it stands still, and once it is looked at they
 * come to order round it, the nearest first.
 */
export function Wall() {
  const box = useRef<HTMLDivElement>(null);
  const { step } = useSteps(box, [350], { share: 0.55 });
  return (
    <div ref={box} className="hp-wall" data-set={step > 0 || undefined} aria-hidden="true">
      {Array.from({ length: COLS * ROWS }, (_, i) => {
        const x = (i % COLS) - (COLS - 1) / 2;
        const y = Math.floor(i / COLS) - (ROWS - 1) / 2;
        if (!x && !y) return <AppIcon key={i} size={104} />;
        const near = Math.hypot(x, y);
        return <i key={i} style={{ "--x": `${off(i, 30)}px`, "--y": `${off(i + 500, 30)}px`, "--turn": `${off(i + 900, 16)}deg`, "--late": `${Math.round(near * 90)}ms` } as CSSProperties} />;
      })}
    </div>
  );
}
