"use client";

import { useEffect, useLayoutEffect, useRef, type RefObject } from "react";
import { reducedMotion } from "../motion";
import { Before } from "./Before";
import { useRoom } from "./room";
import type { Speech } from "./useSpeak";

/** The list comes up into place from this far below (px), as the screen over it clears (after so many ms, for so many). */
const RISE = 56;
const RISE_AFTER = 140;
const RISE_MS = 560;
/** Done: the work area glides back up to the top of the window (ms). */
const BACK_MS = 520;
/** After the person has scrolled by hand, the list stays where they left it for this long (ms). */
const THEIRS = 3000;

/**
 * The room above the work area while the person speaks over their list: the sky and the words stand there (VoiceScreen).
 * It opens with the first phrase and closes with Done, and the work area (`column`) glides with it. Meanwhile the list
 * (which scrolls in `scroller`, or with the page on a phone) keeps what has just been said in sight.
 */
export function SpeakRoom({ speech, column, scroller }: { speech: Speech; column: HTMLElement | null; scroller: RefObject<HTMLElement | null> }) {
  const room = useRoom();
  const { stage, spoken } = speech;
  const open = stage === "list";
  const gap = useRef<HTMLDivElement>(null);
  // How it was right before the last change: the stage, how far the list was scrolled, how high the room was.
  const was = useRef({ stage, scroll: 0, height: 0 });
  const at = () => (room.phone ? window.scrollY : (scroller.current?.scrollTop ?? 0));

  useLayoutEffect(() => {
    const from = was.current;
    was.current = { stage, scroll: 0, height: 0 };
    if (!column || from.stage === stage || (!open && from.stage !== "list")) return;
    // (as it glides it reaches past the window's foot, which is no reason for the page to scroll)
    const around = column.parentElement!;
    const glide = (el: Element | null | undefined, y: number, duration: number, easing: string, delay = 0) =>
      el && Math.abs(y) > 0.5 ? el.animate([{ transform: `translateY(${y.toFixed(1)}px)` }, { transform: "none" }], { duration, delay, easing, fill: "backwards" }) : null;
    if (!open && room.phone) window.scrollTo(0, Math.max(0, from.scroll - from.height));
    if (reducedMotion()) return;
    let run: Animation | null;
    if (open) run = glide(column, RISE, RISE_MS, "cubic-bezier(.2,.8,.2,1)", RISE_AFTER);
    else {
      // The bar comes from where it stood; the list may have been scrolled, and comes from where it was.
      const bar = room.phone ? Math.max(0, from.height - from.scroll) : from.height;
      run = glide(column, bar, BACK_MS, "cubic-bezier(.3,.7,.1,1)");
      glide(scroller.current?.firstElementChild, from.height - from.scroll + at() - bar, BACK_MS, "cubic-bezier(.3,.7,.1,1)");
    }
    if (!run) return;
    around.style.overflow = "clip";
    run.onfinish = run.oncancel = () => (around.style.overflow = "");
  }, [stage]);

  // The page must not keep its place by itself as the room opens and closes: the work area glides instead.
  useEffect(() => {
    if (stage === "off") return;
    const root = document.documentElement.style;
    root.overflowAnchor = "none";
    return () => {
      root.overflowAnchor = "";
    };
  }, [stage === "off"]);

  const scrolled = useRef(0);
  useEffect(() => {
    if (!open) return;
    const on = () => (scrolled.current = performance.now());
    window.addEventListener("wheel", on, { passive: true });
    window.addEventListener("touchmove", on, { passive: true });
    return () => {
      window.removeEventListener("wheel", on);
      window.removeEventListener("touchmove", on);
    };
  }, [open]);

  // What has just been said stays in sight: when its row would be under the foot, the list goes on.
  const newest = spoken?.waiting ? "coming" : spoken?.ids.at(-1);
  useEffect(() => {
    if (!open || !newest || performance.now() - scrolled.current < THEIRS) return;
    const row = document.querySelector(`[data-flip="${newest}"], [data-task-row="${newest}"]`)?.getBoundingClientRect();
    if (!row) return;
    const top = (room.phone ? room.reach : (scroller.current?.getBoundingClientRect().top ?? 0)) + 8;
    const foot = window.innerHeight - room.footOver;
    const by = row.bottom > foot ? row.bottom - foot : row.top < top ? row.top - top : 0;
    if (Math.abs(by) < 1) return;
    (room.phone ? window : scroller.current)?.scrollBy({ top: by, behavior: reducedMotion() ? "auto" : "smooth" });
  }, [open, newest]);

  return (
    <>
      <Before when={stage} look={() => void Object.assign(was.current, { scroll: at(), height: gap.current?.offsetHeight ?? 0 })} />
      <div ref={gap} aria-hidden="true" className="flex-none" style={{ height: open ? room.height : 0 }} />
    </>
  );
}
