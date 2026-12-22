"use client";

/*
 * The Roadmap's page in its window: how much room it has, what its type measures, and where it is scrolled to. On a
 * computer the map scrolls in its own box, beside the panel; on a phone, the page itself.
 */
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { measureWith, type Measure } from "./type";

/** The room for the map and the panel together; how much of the map's own box its scroll bar takes. (`inner`: the map
 *  scrolls, not the window.) */
export type Page = { W: number; H: number; bar: number; inner: boolean; m: Measure };

export function usePage() {
  /** All of it; the map's box; and a mark with the height of the window's part under the app's bar (phones) in the big type's font. */
  const box = useRef<HTMLDivElement>(null);
  const map = useRef<HTMLDivElement>(null);
  const probe = useRef<HTMLElement>(null);
  const [size, setSize] = useState<Omit<Page, "m"> | null>(null);
  const [m, setMeasure] = useState<Measure | null>(null);

  useLayoutEffect(() => {
    // (The app's work area is asked for here: opened right at the Roadmap, a ref to it would still be empty now.)
    const [el, mark, out] = [box.current, probe.current, box.current?.closest("main")];
    if (!el || !mark) return;
    const read = () => {
      const inner = scrolls(map.current);
      const [W, H, bar] = [el.clientWidth, inner && out ? out.clientHeight : mark.offsetHeight, inner ? map.current!.offsetWidth - map.current!.clientWidth : 0];
      setSize((was) => (was && was.W === W && was.H === H && was.bar === bar && was.inner === inner ? was : { W, H, bar, inner }));
    };
    read();
    const seen = new ResizeObserver(read);
    for (const x of [el, mark, out]) if (x) seen.observe(x);
    return () => seen.disconnect();
  }, []);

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
  const heard = useRef<((y: number) => void) | null>(null);
  const read = useCallback(() => (seen.current = scrolls(map.current) ? map.current!.scrollTop : window.scrollY), []);
  useEffect(() => {
    const el = map.current;
    const hear = () => heard.current?.(read());
    el?.addEventListener("scroll", hear, { passive: true });
    window.addEventListener("scroll", hear, { passive: true });
    return () => {
      el?.removeEventListener("scroll", hear);
      window.removeEventListener("scroll", hear);
    };
  }, [read]);
  const top = useCallback(() => seen.current, []);
  const go = useCallback(
    (y: number) => {
      if (scrolls(map.current)) map.current!.scrollTop = y;
      else window.scrollTo(0, y);
      read();
    },
    [read],
  );
  // Left scrolled, a phone's page would open the next one half way down.
  useEffect(() => {
    const el = map.current;
    return () => {
      if (!scrolls(el)) window.scrollTo(0, 0);
    };
  }, []);

  const page = useMemo<Page | null>(() => (size && m ? { ...size, m } : null), [size, m]);
  return { box, map, probe, page, top, go, heard };
}

/** Whether the map's box scrolls (computers) rather than the page (phones). */
const scrolls = (el: HTMLElement | null) => !!el && getComputedStyle(el).overflowY === "auto";
