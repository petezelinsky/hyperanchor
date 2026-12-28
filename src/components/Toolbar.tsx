"use client";

import { tr } from "@/lib/i18n";
import { ChevronDown, ChevronLeft, ChevronRight, ChevronUp, ReturnIcon } from "./icons";
import { SkyMark } from "./sky/SkyMark";

/*
 * The controls of the bar are one family: capsules and circles of one height (36px, on phones 44px, as tall as the switch
 * beside them), white with one hairline round them, a gray circle under the pointer, and a little give under a press.
 */

/** The hairline round a control whose own parts light up inside it: drawn over them. */
const RING = "after:pointer-events-none after:absolute after:inset-0 after:rounded-full after:shadow-[inset_0_0_0_1px_var(--line-2)] after:content-['']";

/**
 * ‹ ›: a pair of arrows in one capsule (the day, week, month or period before and after). `upright`: ↑ ↓, for things that
 * lie one over another, the next one on top (the goals on the Roadmap). An arrow with nowhere to go is pale and does
 * nothing; it keeps the keyboard's focus, so stepping up to the end never loses it.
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
  // On a tablet each answers in a 44px square that grows away from the other: the edge between them stays the edge.
  const cell =
    "press relative flex size-9 items-center justify-center rounded-full text-ink [--give:0.92] hover:bg-surface-3 active:bg-line aria-disabled:pointer-events-none aria-disabled:text-ink-4 max-md:h-11 max-md:w-12 max-md:[&>svg]:size-[18px] md:pointer-coarse:before:absolute md:pointer-coarse:before:-inset-y-1 md:pointer-coarse:before:content-['']";
  const prev = { label: prevLabel, onClick: prevDisabled ? undefined : onPrev, off: prevDisabled };
  const next = { label: nextLabel, onClick: nextDisabled ? undefined : onNext, off: nextDisabled };
  const [first, second] = upright ? [next, prev] : [prev, next];
  const [One, Two] = upright ? [ChevronUp, ChevronDown] : [ChevronLeft, ChevronRight];
  return (
    <div role="group" className={`relative flex flex-none items-center rounded-full bg-elevated ${RING}`}>
      <button type="button" aria-label={first.label} data-tip={first.label} onClick={first.onClick} aria-disabled={first.off || undefined} className={`${cell} before:right-0 before:-left-2`}>
        <One size={16} />
      </button>
      <button
        type="button"
        aria-label={second.label}
        data-tip={second.label}
        onClick={second.onClick}
        aria-disabled={second.off || undefined}
        className={`${cell} before:-right-2 before:left-0`}
      >
        <Two size={16} />
      </button>
    </div>
  );
}

/** A small round button in the bar, framed like the arrows: the way back to the present, the AI summary. */
export const barCircle =
  "tap press relative flex size-9 flex-none items-center justify-center rounded-full bg-elevated text-ink shadow-[inset_0_0_0_1px_var(--line-2)] [--give:0.92] hover:bg-surface-3 active:bg-line max-md:size-11 max-md:[&>svg]:size-[18px]";

/**
 * The way back to the present, shown only away from it: an arrow that turns round (today, this week, this month). It goes
 * once it is pressed; pressed with a key, it leaves the focus to the arrows beside it.
 */
export function ReturnButton({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <button
      type="button"
      data-return=""
      aria-label={label}
      data-tip={`${label} (T)`}
      onClick={(e) => {
        if (!e.detail) e.currentTarget.closest("header")?.querySelector<HTMLElement>("[role='group'] button")?.focus();
        onClick();
      }}
      className={`${barCircle} animate-pop-in`}
    >
      <ReturnIcon size={16} />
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
      className="tap press relative flex h-[30px] flex-none items-center gap-1.5 rounded-full bg-elevated pr-3 pl-2.5 text-footnote font-medium text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)] hover:bg-surface-3 hover:text-ink active:bg-line"
    >
      <SkyMark />
      {tr("Speak")}
    </button>
  );
}
