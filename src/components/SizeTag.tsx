"use client";

import { useEffect, useId, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { tr } from "@/lib/i18n";
import type { SizeBy } from "@/lib/types";
import { isSize, SIZE_TIMES, SIZE_WORDS, SIZES } from "@/lib/sizes";
import { useDismiss, useFloating, useLeaveGently } from "./ui";

/** What a size means, for its tooltip: "Some effort · about an hour". */
export const sizeTip = (size: number) => `${tr(SIZE_WORDS[size])} · ${tr(SIZE_TIMES[size])}`;

/** The tag's shape: a small outlined chip, the letters in the middle (a button that changes the size uses it too). */
export const SIZE_TAG = "grid h-[18px] w-8 flex-none place-items-center rounded-[5px] text-[10.5px] leading-none font-semibold tracking-[0.02em] tabular-nums";

/** Its ink: quiet once the task is done, or while nobody has said how big it is. */
export const sizeTagInk = (size: number | null, done: boolean) =>
  done || size === null ? "text-ink-4 shadow-[inset_0_0_0_1px_var(--line)]" : "text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)]";

/** A task's size, XS to XXL, as a small outlined tag; a dash when nobody has said. Its tooltip says what it means. */
export function SizeTag({ size, done = false, className = "" }: { size: number | null | undefined; done?: boolean; className?: string }) {
  const s = isSize(size) ? size : null;
  return (
    <span
      className={`${SIZE_TAG} ${sizeTagInk(s, done)} ${className}`}
      data-tip={s === null ? undefined : sizeTip(s)}
      aria-label={s === null ? tr("No size") : tr("Size: {size}", { size: `${SIZES[s]}, ${sizeTip(s)}` })}
    >
      {s === null ? "–" : SIZES[s]}
    </span>
  );
}

/**
 * "How big is it?": the six sizes, each with its word and its time, under the tag or the chip that opened it. The
 * arrow keys move through them, Enter or a click picks one, Escape (or a click elsewhere) closes it.
 */
export function SizePicker({
  anchor,
  value,
  onPick,
  onClose,
  trigger,
  footer,
  composer = false,
  returnFocus,
}: {
  anchor: DOMRect;
  /** The size shown as chosen (the person's pick or Claude's guess), or null. */
  value: number | null;
  onPick: (size: number) => void;
  onClose: () => void;
  /** The button that opened it (a click on it closes rather than reopens). */
  trigger?: HTMLElement | null;
  /** A quiet line under the sizes: what Claude guessed, and why. */
  footer?: React.ReactNode;
  /** It belongs to a new task being written: a click in it keeps the task open. */
  composer?: boolean;
  /** Where the keyboard goes back to when it closes (the button that opened it, if not given). */
  returnFocus?: HTMLElement | null;
}) {
  const { ref, style, ready } = useFloating(anchor, "end");
  const [active, setActive] = useState(value ?? 2);
  const id = useId();
  useDismiss(ref, onClose, true, trigger);
  useLeaveGently(ref);

  // The list takes the keyboard once it's visible; when it goes, the keyboard goes back where it was.
  useEffect(() => {
    if (!ready) return;
    ref.current?.focus({ preventScroll: true });
    return () => {
      const back = returnFocus ?? trigger;
      if (back?.isConnected && (document.activeElement === document.body || document.activeElement === null)) back.focus({ preventScroll: true });
    };
  }, [ready, ref, trigger, returnFocus]);

  const pick = (size: number) => {
    onClose();
    onPick(size);
  };
  const onKeyDown = (e: React.KeyboardEvent) => {
    const moves: Record<string, number> = { ArrowDown: active + 1, ArrowUp: active - 1, Home: 0, End: SIZES.length - 1 };
    if (e.key in moves) {
      e.preventDefault();
      setActive((moves[e.key] + SIZES.length) % SIZES.length);
    } else if (e.key === "Enter" || e.key === " ") {
      e.preventDefault();
      pick(active);
    } else if (e.key === "Tab") {
      e.preventDefault();
      onClose();
    }
  };

  return createPortal(
    <div
      ref={ref}
      role="listbox"
      aria-label={tr("How big is it?")}
      aria-activedescendant={`${id}-${active}`}
      tabIndex={-1}
      data-floating=""
      data-editing={composer ? "true" : undefined}
      onKeyDown={onKeyDown}
      style={style}
      className="fixed z-[140] w-[316px] max-w-[calc(100vw-16px)] animate-pop-in rounded-lg bg-elevated p-1.5 shadow-float outline-none"
    >
      <p aria-hidden="true" className="mx-2.5 mt-1.5 mb-1 text-caption font-medium text-ink-3">
        {tr("How big is it?")}
      </p>
      {SIZES.map((name, i) => {
        const on = value === i;
        return (
          <div
            key={name}
            id={`${id}-${i}`}
            role="option"
            aria-selected={on}
            onPointerEnter={() => setActive(i)}
            onClick={() => pick(i)}
            className={`grid h-9 cursor-pointer grid-cols-[32px_minmax(0,1fr)_auto] items-center gap-3 rounded-sm px-2.5 transition-colors duration-(--duration-fast) pointer-coarse:h-11 ${
              on ? "bg-surface-3" : active === i ? "bg-surface-2" : ""
            }`}
          >
            <span className={`${SIZE_TAG} ${on ? "bg-ink text-surface" : "text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)]"}`}>{name}</span>
            <span className={`truncate text-body text-ink ${on ? "font-semibold" : "font-medium"}`}>{tr(SIZE_WORDS[i])}</span>
            <span className="text-footnote whitespace-nowrap text-ink-3">{tr(SIZE_TIMES[i])}</span>
          </div>
        );
      })}
      {footer && <p className="mx-1 mt-1.5 mb-0.5 border-t border-line px-1.5 pt-2.5 pb-1 text-caption text-ink-3">{footer}</p>}
    </div>,
    document.body,
  );
}

/**
 * A task's size as a button: the tag, a little larger to the touch, with what it means as its tooltip. A click opens
 * "How big is it?"; the size picked there is the person's own (Claude never guesses over it).
 */
export function SizeButton({
  size,
  by,
  done = false,
  onPick,
  className = "",
}: {
  size: number | null | undefined;
  by?: SizeBy | null;
  done?: boolean;
  onPick: (size: number) => void;
  className?: string;
}) {
  const [open, setOpen] = useState<DOMRect | null>(null);
  const button = useRef<HTMLButtonElement>(null);
  const s = isSize(size) ? size : null;
  const guessed = s !== null && by === "ai";
  return (
    <>
      <button
        ref={button}
        type="button"
        aria-haspopup="listbox"
        aria-expanded={!!open}
        aria-label={
          s === null
            ? tr("Size: none. Set it")
            : guessed
              ? tr("Size {size}: {word}, Claude's guess. Change", { size: SIZES[s], word: tr(SIZE_WORDS[s]) })
              : tr("Size {size}: {word}. Change", { size: SIZES[s], word: tr(SIZE_WORDS[s]) })
        }
        data-tip={open ? undefined : s === null ? tr("How big is it?") : sizeTip(s)}
        onClick={(e) => {
          e.stopPropagation();
          setOpen(open ? null : e.currentTarget.getBoundingClientRect());
        }}
        className={`group/size tap relative grid h-[26px] flex-none place-items-center rounded-[7px] px-1 ${className}`}
      >
        <span
          className={`${SIZE_TAG} ${sizeTagInk(s, done)} transition-[box-shadow,color] duration-(--duration-fast) group-hover/size:text-ink group-hover/size:shadow-[inset_0_0_0_1px_var(--ink-3)] ${
            open ? "text-ink! shadow-[inset_0_0_0_1px_var(--ink-3)]!" : ""
          }`}
        >
          {s === null ? "–" : SIZES[s]}
        </span>
      </button>
      {open && (
        <SizePicker
          anchor={open}
          value={s}
          trigger={button.current}
          onPick={onPick}
          onClose={() => setOpen(null)}
          footer={guessed ? tr("Claude's guess. Your pick replaces it.") : undefined}
        />
      )}
    </>
  );
}
