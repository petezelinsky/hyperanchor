"use client";

import { useEffect, useRef, type RefObject } from "react";
import { watchVersion } from "@/lib/newVersion";

/** Where the page was as it went, for the one that comes in its place: its address, and how far down. */
const PLACE = "hyperanchor:place";

// (Both are let go when they are slow to come: the person is reading by then.)
/** The version the site has now (src/app/version). */
async function ask() {
  const res = await fetch("/version", { cache: "no-store", signal: AbortSignal.timeout(2000) });
  const version = res.ok ? await res.text() : "";
  return /^[\da-f]{12}$/.test(version) ? version : null;
}
/** Reads the files named in `text`, and those they name in turn, into the browser's cache. Whether they are all there. */
async function readFiles(text: string, signal: AbortSignal, seen = new Set<string>()): Promise<boolean> {
  const named = (text.match(/static\/chunks\/[^"'\\\s]+\.(?:js|css)[^"'\\\s]*/g) ?? []).filter((file) => !seen.has(file) && seen.add(file));
  const read = named.map(async (file) => {
    const res = await fetch(`/_next/${file}`, { signal });
    return res.ok && readFiles(await res.text(), signal, seen);
  });
  return (await Promise.all(read)).every(Boolean);
}
/** Whether that version answers for this page, with all it is made of at hand: the screen is empty for no more than a blink. */
async function ready() {
  const signal = AbortSignal.timeout(4000);
  const page = await fetch(window.location.href, { cache: "no-store", signal });
  return page.ok && readFiles(await page.text(), signal);
}

/** A window, a menu or a question is open, or words stand somewhere that nothing keeps yet (an open task's are saved as they are typed). */
const occupied = () =>
  !!document.querySelector("[data-floating], [aria-modal='true']") ||
  Array.from(document.querySelectorAll<HTMLInputElement | HTMLTextAreaElement>("textarea, input:not([type='checkbox'], [type='range'])")).some(
    (field) => field.value.trim() && !field.closest("[data-task-row]"),
  );

/** Scrolls down to `top` once the page is as long again and has stopped growing (after five seconds, as far as it goes). */
function goBackTo(top: number, list: HTMLElement | null) {
  let was = -1;
  let turns = 50;
  const timer = setInterval(() => {
    const room = Math.max(list ? list.scrollHeight - list.clientHeight : 0, document.documentElement.scrollHeight - window.innerHeight);
    if (--turns && (room < top || room !== was)) return void (was = room);
    clearInterval(timer);
    list?.scrollTo({ top });
    window.scrollTo({ top });
  }, 100);
  return () => clearInterval(timer);
}

/**
 * Keeps a page left open up to date: once the site has a newer version than the page's own (`version`), the page is loaded
 * again, on the same view and as far down as it was (lib/newVersion.ts says when). `atRest`: the app has nothing under way
 * that would be lost; `untouched` says how long ago the page was last touched, in ms. `list`: what scrolls on computers.
 */
export function useNewVersion(version: string, list: RefObject<HTMLElement | null>, atRest: (untouched: number) => boolean) {
  const app = useRef(atRest);
  app.current = atRest;
  useEffect(() => {
    let kept: Storage;
    try {
      kept = window.sessionStorage;
    } catch {
      return; // nowhere to keep that it came again: better not at all than over and over
    }
    const [at, top] = (kept.getItem(PLACE) ?? "").split(" ");
    kept.removeItem(PLACE);
    const stay = top && at === window.location.search ? goBackTo(Number(top), list.current) : () => {};
    if (!version) return stay;

    const watch = watchVersion({
      mine: version,
      ask,
      ready,
      atRest: (untouched) => !occupied() && app.current(untouched),
      kept,
      come: () => {
        // (The Roadmap finds the person's place on the road by itself.)
        const top = Math.round(Math.max(list.current?.scrollTop ?? 0, window.scrollY));
        if (top && window.history.scrollRestoration === "auto") kept.setItem(PLACE, `${window.location.search} ${top}`);
        window.location.reload();
      },
    });
    const seen = () => (document.hidden ? watch.left() : watch.back());
    const touched = () => {
      stay();
      watch.touched();
    };
    if (document.hidden || !document.hasFocus()) watch.left();
    else watch.touched();
    document.addEventListener("visibilitychange", seen);
    window.addEventListener("blur", watch.left);
    window.addEventListener("focus", watch.back);
    const touches = ["pointerdown", "keydown", "wheel", "touchmove"] as const;
    for (const t of touches) window.addEventListener(t, touched, { capture: true, passive: true });
    return () => {
      stay();
      watch.stop();
      document.removeEventListener("visibilitychange", seen);
      window.removeEventListener("blur", watch.left);
      window.removeEventListener("focus", watch.back);
      for (const t of touches) window.removeEventListener(t, touched, { capture: true });
    };
  }, [version, list]);
}
