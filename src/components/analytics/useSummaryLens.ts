"use client";

import { useEffect, useRef, type MouseEvent, type RefObject } from "react";
import { LiquidLens } from "../lens";

/** What lies over the charts to be pointed at, and what is only read aloud: none of it is seen. */
const UNSEEN = ".an-cells, .an-band, .an-said, .sr-only";

/**
 * The ring of liquid glass that the press on the summary's button sends over the page and the sidebar together (on a
 * phone, over the sheet). Its picture is taken when the pointer or the keyboard comes to the button; a phone has
 * neither, so there it is taken once the sheet has settled with the button in it (`sheet`). Closing the summary, or
 * another period, ends the ring at once (`of`: the period on screen; `open`).
 */
export function useSummaryLens(panel: RefObject<HTMLElement | null>, { of, open, sheet }: { of: string; open: boolean; sheet: boolean }) {
  const lens = useRef<LiquidLens | null>(null);
  useEffect(() => {
    const made = new LiquidLens(() => panel.current?.closest<HTMLElement>("[role='dialog'], [data-lens]") ?? null, UNSEEN);
    lens.current = made;
    return () => made.destroy();
  }, [panel]);
  useEffect(() => () => lens.current?.cancel(), [of, open]);
  useEffect(() => {
    if (!sheet) return;
    const t = setTimeout(() => void lens.current?.prepare(), 700);
    return () => clearTimeout(t);
  }, [sheet, of]);

  return {
    /** For the button: the ring starts where the mouse presses it (held: deeper), and goes if the press is taken back. */
    near: {
      onPointerEnter: (e: React.PointerEvent) => void (e.pointerType === "mouse" && lens.current?.prepare()),
      onFocus: (e: React.FocusEvent) => void (e.currentTarget.matches(":focus-visible") && lens.current?.prepare()),
      onPointerDown: (e: React.PointerEvent) => void (e.pointerType === "mouse" && !e.button && lens.current?.press(e.clientX, e.clientY)),
      onPointerLeave: () => lens.current?.drop(),
    },
    /** The button was pressed: the ring rolls out from there; from its middle, if that was a key. */
    play: (e: MouseEvent<HTMLElement>) => {
      const l = lens.current;
      if (!l) return;
      if (l.held()) return l.release();
      const r = e.currentTarget.getBoundingClientRect();
      if (e.detail) l.tap(e.clientX, e.clientY);
      else l.tap(r.left + r.width / 2, r.top + r.height / 2);
    },
  };
}
