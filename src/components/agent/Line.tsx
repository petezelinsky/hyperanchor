"use client";

import { useImperativeHandle, useLayoutEffect, useRef, useState, type Ref, type RefObject } from "react";
import { WISH_MAX } from "@/lib/agent";
import { tr } from "@/lib/i18n";
import { EnterIcon } from "../icons";
import { motion, reducedMotion } from "../motion";
import { thick, type Spot } from "./cursor";

/** What the page needs to know of the line: where the cursor stands in it, and the agent's words there. */
export type LineHandle = { spot: () => Spot | null; said: () => HTMLElement | null };

/** How big the type is: as big as the words let it be. Over a plan it is a title, on an empty page a headline. */
const sizeOf = (words: string, big: boolean) => (big && words.length <= 48 ? "xl" : big && words.length <= 96 ? "l" : words.length <= 130 ? "m" : "s");

/**
 * The one line of the page, where the person and the agent take turns: what the agent says stands in it in gray, and the
 * person writes over it in black. There is no box around it and no button by it; the cursor shows where one writes.
 *
 * It is a plain text field that shows neither its words nor its caret, only what is picked out in it. The words one sees are
 * the same ones once more, laid out alike over it: they give the field its height, and the cursor its place (`spot`), which
 * no browser tells of its own fields.
 */
export function Line({
  ref,
  field,
  value,
  says,
  big,
  busy,
  from,
  untouched,
  onWrite,
  onSend,
  onDown,
  onEscape,
  onTurn,
}: {
  ref: Ref<LineHandle>;
  field: RefObject<HTMLTextAreaElement | null>;
  /** The person's words. */
  value: string;
  /** The agent's, which stand there while there are none of the person's. */
  says: string | null;
  /** An empty page: the line is all there is on it. */
  big: boolean;
  /** The words are being carried out. */
  busy: boolean;
  /** Where the words were picked, for them to fly here from. */
  from: RefObject<{ rect: DOMRect; size: number } | null>;
  untouched: boolean;
  onWrite: (words: string) => void;
  onSend: () => void;
  onDown: () => boolean;
  onEscape: () => void;
  /** The caret moved, or the field got or lost the keyboard. */
  onTurn: () => void;
}) {
  const line = useRef<HTMLDivElement>(null);
  const copy = useRef<HTMLSpanElement>(null);
  const words = useRef<HTMLSpanElement>(null);
  const size = sizeOf(value || says || "", big);

  useImperativeHandle(ref, () => ({
    said: () => words.current,
    spot() {
      const el = field.current;
      const text = copy.current?.firstChild;
      if (!el || !text) return null;
      const here = document.activeElement === el;
      // On a phone the line is not written in until it is touched: the cursor shows that it can be.
      const away = !(here && document.hasFocus()) && !busy && window.matchMedia("(pointer: fine)").matches;
      const at = (r: DOMRect, x: number): Spot => ({ x, mid: r.top + r.height / 2, tall: r.height * 0.8, away });
      const range = document.createRange();
      const box = (i: number) => {
        range.setStart(text, i);
        range.setEnd(text, i + 1);
        return range.getClientRects()[0];
      };
      const before = (r: DOMRect) => at(r, r.left - thick(r.height * 0.8) - r.height * 0.04);
      if (!el.value) {
        const r = words.current?.getClientRects()[0] ?? box(0);
        return r ? before(r) : null;
      }
      // Some of the words are picked out: they show it themselves.
      if (here && el.selectionStart !== el.selectionEnd) return null;
      const i = here ? el.selectionStart : el.value.length;
      const next = box(i);
      if (!i) return next ? before(next) : null;
      // (at the very end it keeps a little off the last letter; between two it stands on the seam)
      if (next) return at(next, next.left + (i < el.value.length ? -thick(next.height * 0.8) / 2 : next.height * 0.03));
      const last = box(i - 1);
      return last ? at(last, last.right) : null;
    },
  }));

  // The caret moved without a key or a click of its own (a phone's keyboard, "select all" in a menu).
  const turned = useRef(onTurn);
  turned.current = onTurn;
  useLayoutEffect(() => {
    const look = () => document.activeElement === field.current && turned.current();
    document.addEventListener("selectionchange", look);
    return () => document.removeEventListener("selectionchange", look);
  }, [field]);

  // Words picked from the row under the line come up into it; those that get another size go over to it.
  const was = useRef<number>(0);
  useLayoutEffect(() => {
    const el = line.current;
    if (!el) return;
    const now = parseFloat(getComputedStyle(el).fontSize);
    const then = was.current;
    was.current = now;
    const picked = from.current;
    from.current = null;
    if (!value || reducedMotion()) return;
    const { move, base, out } = motion();
    if (picked && busy) {
      const to = el.getBoundingClientRect();
      const k = picked.size / now;
      el.animate([{ transform: `translate(${picked.rect.left - to.left}px, ${picked.rect.top + picked.rect.height / 2 - to.top - (to.height * k) / 2}px) scale(${k})` }, { transform: "none" }], { duration: move, easing: out });
    } else if (then && then !== now) el.animate([{ transform: `scale(${then / now})` }, { transform: "none" }], { duration: busy ? move : base, easing: out });
  }, [size, value, busy, from]);

  return (
    <div ref={line} data-size={size} className="ag-line">
      {says && !value && (
        <p aria-hidden="true" className="ag-says">
          <span ref={words} key={says}>
            {says}
          </span>
        </p>
      )}
      <textarea
        ref={field}
        rows={1}
        value={value}
        readOnly={busy}
        onChange={(e) => onWrite(e.target.value)}
        onKeyDown={(e) => {
          if (e.nativeEvent.isComposing) return;
          if (e.key === "Enter" && !e.shiftKey) {
            e.preventDefault();
            onSend();
          } else if (e.key === "Escape") {
            e.preventDefault();
            onEscape();
          } else if (e.key === "ArrowDown" && !value && onDown()) e.preventDefault();
        }}
        onFocus={() => onTurn()}
        onBlur={() => onTurn()}
        data-untouched={untouched ? "" : undefined}
        aria-label={tr("What should be planned?")}
        maxLength={WISH_MAX}
        enterKeyHint="send"
      />
      <div className="ag-copy">
        <span ref={copy} aria-hidden="true">
          {`${value}\u200b`}
        </span>
        {value.trim() && !busy && (
          <button type="button" tabIndex={-1} onClick={onSend} aria-label={tr("Send")} data-tip={tr("Send")} className="ag-return tap">
            <EnterIcon />
          </button>
        )}
      </div>
    </div>
  );
}
