"use client";

import { useCallback, useRef, useState, type ReactNode } from "react";
import { flushSync } from "react-dom";
import { tr } from "@/lib/i18n";
import { SidebarEdge, useSidebarWidth } from "../SidebarEdge";
import { useDismiss } from "../ui";
import { vars } from "./Pointed";

/** How wide its edge can make the sidebar, and how wide it is until someone does. */
const WIDTH = { min: 320, max: 600, normal: 380 };
/** What the page keeps to itself while the sidebar stands beside it (summary.css has the same number). */
const PAGE = 660;
const OPEN_KEY = "hyperanchor:summary";

/** Beside the page, over it (a window with no room for both), or in a sheet (a phone). */
export type Place = "beside" | "over" | "sheet";

/**
 * Where the AI summary is (null: not measured yet), and whether it is open. Beside the page it stays the way it was left
 * on this computer; over the page, and on a phone, it opens only when it is asked for, and closes when Analytics leaves
 * the screen (`on`). `area` goes to the element that holds the page and the sidebar (measured on a computer alone: a
 * phone has the sheet, however wide it is).
 */
export function useSummaryDock(phone: boolean, on: boolean) {
  const [beside, setBeside] = useState<boolean | null>(null);
  const [left, setLeft] = useState(() => {
    try {
      return localStorage.getItem(OPEN_KEY) === "open";
    } catch {
      return false;
    }
  });
  const [asked, setAsked] = useState(false);
  if (asked && !on) setAsked(false);
  const place: Place | null = phone ? "sheet" : beside === null ? null : beside ? "beside" : "over";
  const open = place === "beside" ? left : asked;
  const now = useRef({ place, open });
  now.current = { place, open };

  const area = useCallback(
    (el: HTMLElement | null) => {
      if (!el || phone) return;
      const measure = () => {
        const room = el.offsetWidth >= PAGE + WIDTH.min;
        setBeside(room);
        if (room) setAsked(false);
      };
      measure();
      // (Drawn before the browser paints the new width: the page is never seen squeezed.)
      const observer = new ResizeObserver(() => flushSync(measure));
      observer.observe(el);
      return () => observer.disconnect();
    },
    [phone],
  );

  /** Opens or closes it (the other way round, unless told); the keyboard goes along, into it and back to its button. */
  const show = useCallback((next?: boolean) => {
    const panel = () => document.getElementById("ai-summary-panel");
    const to = next ?? !now.current.open;
    const inside = document.activeElement?.closest(".an-dock");
    setLeft(to);
    setAsked(to && now.current.place !== "beside");
    if (now.current.place === "sheet") return;
    try {
      localStorage.setItem(OPEN_KEY, to ? "open" : "closed");
    } catch {}
    requestAnimationFrame(() => {
      // (The bar is there twice, for computers and for phones: the button that can be seen.)
      const button = () => Array.from(document.querySelectorAll<HTMLElement>("[data-summary-toggle]")).find((b) => b.offsetParent);
      if (to) panel()?.focus({ preventScroll: true });
      else if (inside) button()?.focus({ preventScroll: true });
    });
  }, []);

  return { place, open, area, show };
}

/**
 * The sidebar of the AI summary, on the right of Analytics on a computer. Closed, it is out of sight past the window's
 * edge and out of reach. Beside the page, the page makes room for it as it glides in; over the page, a click beside it
 * or Escape closes it. Its edge drags, as the other sidebar's does: it is as wide as the person makes it, within what the
 * window has room for.
 */
export function SummaryDock({ place, open, onClose, children }: { place: Place; open: boolean; onClose: () => void; children: ReactNode }) {
  const [width, setWidth] = useSidebarWidth("hyperanchor:summary-width", WIDTH);
  const dock = useRef<HTMLDivElement>(null);
  useDismiss(dock, onClose, open && place === "over", null, false);
  return (
    <>
      {place === "over" && <div data-open={open} className="an-scrim" />}
      <div ref={dock} data-place={place} data-open={open} inert={!open} style={vars({ "--w": `${width}px` })} className="an-dock">
        <SidebarEdge side="left" label={tr("AI summary width")} limits={WIDTH} width={width} onWidth={setWidth} />
        {children}
      </div>
    </>
  );
}
