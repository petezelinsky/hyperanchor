"use client";

import { tr } from "@/lib/i18n";
import { ChevronLeft, ChevronRight, ReturnIcon } from "./icons";
import { SkyMark } from "./sky/SkyMark";

/** ‹ ›: one framed pair of arrows, a capsule cut in two (the day, week, month or period before and after). */
export function Stepper({
  prevLabel,
  nextLabel,
  onPrev,
  onNext,
  prevDisabled = false,
  nextDisabled = false,
}: {
  prevLabel: string;
  nextLabel: string;
  onPrev: () => void;
  onNext: () => void;
  prevDisabled?: boolean;
  nextDisabled?: boolean;
}) {
  const cell =
    "tap relative flex size-8 items-center justify-center text-ink-2 transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line disabled:pointer-events-none disabled:text-ink-4";
  return (
    <div role="group" className="flex h-8 flex-none items-center rounded-full bg-surface shadow-[inset_0_0_0_1px_var(--line-2)]">
      <button type="button" aria-label={prevLabel} data-tip={prevLabel} onClick={onPrev} disabled={prevDisabled} className={`${cell} rounded-l-full pl-0.5`}>
        <ChevronLeft size={15} />
      </button>
      <button type="button" aria-label={nextLabel} data-tip={nextLabel} onClick={onNext} disabled={nextDisabled} className={`${cell} rounded-r-full border-l border-line-2 pr-0.5`}>
        <ChevronRight size={15} />
      </button>
    </div>
  );
}

/** A small round button in the bar, framed like the arrows: the way back to the present, the AI summary. */
export const barCircle =
  "tap relative flex size-8 flex-none items-center justify-center rounded-full bg-surface text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)] transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line";

/** The way back to the present, shown only away from it: an arrow that turns round (today, this week, this month). */
export function ReturnButton({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-label={label}
      data-tip={`${label} (T)`}
      onClick={onClick}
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
