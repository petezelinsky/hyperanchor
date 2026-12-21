"use client";

/*
 * The Roadmap's page in its window: how much room it has, what its type measures, and where it is scrolled to. On a
 * computer the work area scrolls; on a phone, the page itself.
 */
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { measureWith, type Measure } from "./type";

/** (`inner`: the work area scrolls, not the window.) */
export type Page = { W: number; H: number; inner: boolean; m: Measure };

export function usePage(scroller: React.RefObject<HTMLElement | null>) {
  /** The page; and a mark with the height of the window's part under the app's bar (phones) in the big type's font. */
  const box = useRef<HTMLDivElement>(null);
  const probe = useRef<HTMLElement>(null);
  const [size, setSize] = useState<Omit<Page, "m"> | null>(null);
  const [m, setMeasure] = useState<Measure | null>(null);

  useLayoutEffect(() => {
    const [el, mark] = [box.current, probe.current];
    if (!el || !mark) return;
    const read = () => {
      const inner = scrolls(scroller.current);
      const [W, H] = [el.clientWidth, inner ? scroller.current!.clientHeight : mark.offsetHeight];
      setSize((was) => (was && was.W === W && was.H === H && was.inner === inner ? was : { W, H, inner }));
    };
    read();
    const seen = new ResizeObserver(read);
    for (const x of [el, mark, scroller.current]) if (x) seen.observe(x);
    return () => seen.disconnect();
  }, [scroller]);

  // Words are measured with the fonts the page really has: again when one more comes in.
  useLayoutEffect(() => {
    const read = () => {
      if (!box.current || !probe.current) return;
      setMeasure(measureWith({ small: getComputedStyle(box.current).fontFamily, big: getComputedStyle(probe.current).fontFamily }, probe.current));
    };
    read();
    document.fonts?.addEventListener("loadingdone", read);
    return () => document.fonts?.removeEventListener("loadingdone", read);
  }, []);

  // Where it is scrolled to, as last seen: a page that has just grown shorter is pulled back by the browser before
  // anyone can ask where it was.
  const seen = useRef(0);
  const read = useCallback(() => (seen.current = scrolls(scroller.current) ? scroller.current!.scrollTop : window.scrollY), [scroller]);
  useEffect(() => {
    const el = scroller.current;
    el?.addEventListener("scroll", read, { passive: true });
    window.addEventListener("scroll", read, { passive: true });
    return () => {
      el?.removeEventListener("scroll", read);
      window.removeEventListener("scroll", read);
    };
  }, [scroller, read]);
  const top = useCallback(() => seen.current, []);
  const go = useCallback(
    (y: number) => {
      if (scrolls(scroller.current)) scroller.current!.scrollTop = y;
      else window.scrollTo(0, y);
      read();
    },
    [scroller, read],
  );
  // Left scrolled, a phone's page would open the next one half way down.
  useEffect(
    () => () => {
      if (!scrolls(scroller.current)) window.scrollTo(0, 0);
    },
    [scroller],
  );

  const page = useMemo<Page | null>(() => (size && m ? { ...size, m } : null), [size, m]);
  return { box, probe, page, top, go };
}

/** Whether the work area scrolls (computers) rather than the page (phones). */
const scrolls = (el: HTMLElement | null) => !!el && getComputedStyle(el).overflowY === "auto";
