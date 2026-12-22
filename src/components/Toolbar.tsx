"use client";

import { tr } from "@/lib/i18n";
import { ChevronDown, ChevronLeft, ChevronRight, ChevronUp, ReturnIcon } from "./icons";
import { SkyMark } from "./sky/SkyMark";

/**
 * ‹ ›: one framed pair of arrows, a capsule cut in two (the day, week, month or period before and after). `upright`:
 * ↑ ↓, for things that lie one over another, the next one on top (the goals on the Roadmap). An arrow with nowhere to go
 * is pale and does nothing; it keeps the keyboard's focus, so stepping up to the end never loses it.
 */
export function Stepper({
  prevLabel,
  nextLabel,
  onPrev,
  onNext,
  prevDisabled = false,
  nextDisabled = false,
  upright = false,
}: {
  prevLabel: string;
  nextLabel: string;
  onPrev: () => void;
  onNext: () => void;
  prevDisabled?: boolean;
  nextDisabled?: boolean;
  upright?: boolean;
}) {
  // On touch each answers in a 44px square that grows away from the other: the edge between them stays the edge.
  const cell =
    "relative flex size-8 items-center justify-center text-ink-2 transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line aria-disabled:pointer-events-none aria-disabled:text-ink-4 pointer-coarse:before:absolute pointer-coarse:before:-inset-y-1.5 pointer-coarse:before:content-['']";
  const prev = { label: prevLabel, onClick: prevDisabled ? undefined : onPrev, off: prevDisabled };
  const next = { label: nextLabel, onClick: nextDisabled ? undefined : onNext, off: nextDisabled };
  const [first, second] = upright ? [next, prev] : [prev, next];
  const [One, Two] = upright ? [ChevronUp, ChevronDown] : [ChevronLeft, ChevronRight];
  return (
    <div role="group" className="flex h-8 flex-none items-center rounded-full bg-surface shadow-[inset_0_0_0_1px_var(--line-2)]">
      <button type="button" aria-label={first.label} data-tip={first.label} onClick={first.onClick} aria-disabled={first.off || undefined} className={`${cell} rounded-l-full pl-0.5 before:right-0 before:-left-3`}>
        <One size={15} />
      </button>
      <button
        type="button"
        aria-label={second.label}
        data-tip={second.label}
        onClick={second.onClick}
        aria-disabled={second.off || undefined}
        className={`${cell} rounded-r-full border-l border-line-2 pr-0.5 before:-right-3 before:left-0`}
      >
        <Two size={15} />
      </button>
    </div>
  );
}

/** A small round button in the bar, framed like the arrows: the way back to the present, the AI summary. */
export const barCircle =
  "tap relative flex size-8 flex-none items-center justify-center rounded-full bg-surface text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)] transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line";

/**
 * The way back to the present, shown only away from it: an arrow that turns round (today, this week, this month). It goes
 * once it is pressed; pressed with a key, it leaves the focus to the arrows beside it.
 */
export function ReturnButton({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-label={label}
      data-tip={`${label} (T)`}
      onClick={(e) => {
        if (!e.detail) e.currentTarget.closest("header")?.querySelector<HTMLElement>("[role='group'] button")?.focus();
        onClick();
      }}
      className={`${barCircle} animate-pop-in`}
    >
      <ReturnIcon size={15} />
    </button>
  );
}

/** Speak your tasks: a small, quiet button beside "New task", with a pinch of the sky's dots as its sign. */
export function SpeakChip({ onClick }: { onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={tr("Speak your tasks")}
      data-tip={tr("Speak your tasks (V)")}
      className="tap relative flex h-7 flex-none items-center gap-1.5 rounded-full bg-surface pr-3 pl-2.5 text-footnote font-medium text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)] transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line"
    >
      <SkyMark />
      {tr("Speak")}
    </button>
  );
}
