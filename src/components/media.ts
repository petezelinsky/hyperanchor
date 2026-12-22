"use client";

import { useEffect, useLayoutEffect, useState } from "react";

/*
 * How much room there is, asked in script the way the styles ask it: in rem, like Tailwind's `md:` and `max-md:`, so the
 * two change over at the same width in a browser set to larger letters too.
 */
export const PHONE = "(width < 48rem)";
/** A finger is what the page is used with. */
export const TOUCH = "(pointer: coarse)";

export const matches = (query: string) => typeof window !== "undefined" && window.matchMedia(query).matches;

/** Whether a media query matches, kept up to date as the window changes. */
export function useMedia(query: string) {
  const [on, setOn] = useState(() => matches(query));
  useEffect(() => {
    const mq = window.matchMedia(query);
    const update = () => setOn(mq.matches);
    update();
    mq.addEventListener("change", update);
    return () => mq.removeEventListener("change", update);
  }, [query]);
  return on;
}

/**
 * Something worked out from an element's size, kept up to date as it changes and known before it is first seen. `read`
 * gives a plain value (a number, a yes or no): the page is drawn again only when that changes.
 */
export function useMeasured<T extends string | number | boolean | null>(el: HTMLElement | null, read: (el: HTMLElement) => T, first: T): T {
  const [value, setValue] = useState(first);
  useLayoutEffect(() => {
    if (!el) return;
    const measure = () => setValue(read(el));
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- `read` is the same question every time
  }, [el]);
  return value;
}

/**
 * Whether the page a view stands on (the work area) has `px` of width for it; null until that's known, before the view is
 * first seen. By the page, not by the view itself: a scroll bar coming and going doesn't change its width. A phone's page
 * never has it: there a view is laid out for a finger, however wide.
 */
export const useRoom = (view: HTMLElement | null, px: number) =>
  useMeasured<boolean | null>(view?.closest("main") ?? null, (page) => !matches(PHONE) && page.offsetWidth >= px, null);
