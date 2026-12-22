import type { ReactNode } from "react";
import { CheckIcon } from "./icons";

/*
 * What stands in the column of the tasks' boxes without being one: the box of a task (or a part) that isn't there yet,
 * and the small circles that hold an icon ("+" adds, "›" folds). All of it takes the circle of a task's own box
 * (`Checkbox` in ui.tsx), so the column reads as one line from the first row of a list to the last. Nothing here can be
 * pressed: the row it stands in is.
 */

/** A task's box, only drawn: a task being written, found by the search, read by the agent (16px on the week's cards). */
export function BoxShape({ done = false, size = 18, className = "" }: { done?: boolean; size?: 16 | 18; className?: string }) {
  return (
    <span
      aria-hidden="true"
      style={{ width: size, height: size }}
      className={`flex flex-none items-center justify-center rounded-full ${done ? "bg-accent text-on-accent" : "border-[1.5px] border-check-ring bg-surface"} ${className}`}
    >
      {done && <CheckIcon size={9} />}
    </span>
  );
}

/** A box drawn dashed: a part that isn't one yet (Claude's offer, or the line a new one is written on). */
export function DashedBox({ size, fill, className = "" }: { size: number; fill?: boolean; className?: string }) {
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} fill="none" aria-hidden="true" className={`flex-none ${className}`}>
      <circle
        cx={size / 2}
        cy={size / 2}
        r={(size - 1.5) / 2}
        pathLength={60}
        fill={fill ? "var(--surface)" : "none"}
        stroke="var(--check-ring)"
        strokeWidth={1.5}
        strokeDasharray="3.2 2.8"
      />
    </svg>
  );
}

/** A circle with an icon where a box would be. */
export function BoxMark({ children, className = "" }: { children: ReactNode; className?: string }) {
  return (
    <span
      aria-hidden="true"
      className={`flex size-[18px] flex-none items-center justify-center rounded-full bg-surface-2 text-ink-2 shadow-ring-line transition-colors duration-(--duration-fast) ${className}`}
    >
      {children}
    </span>
  );
}
