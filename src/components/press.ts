"use client";

/*
 * A press on the page, from its start to its end. What it leaves behind (a task being written, a title, the picked row)
 * is put away as it ends, not as it begins: that moves the lists, and what was pressed would no longer be under the
 * pointer as it comes up. So its click finds everything where it was; first what it leaves is put away, then what was
 * clicked answers.
 */

/** What waits for the end of the press under way (null: there is none). */
let waiting: ((clicked: boolean) => void)[] | null = null;
let timer = 0;

/** How long after a finger has left the screen its click may still come (ms). On what isn't a control Safari sends none. */
const CLICK = 400;

function end(clicked: boolean) {
  clearTimeout(timer);
  const all = waiting;
  waiting = null;
  all?.forEach((run) => run(clicked));
}

/** Runs as the press under way ends, or at once if there is none. `clicked`: not when it went on to scroll the page. */
export function afterPress(run: (clicked: boolean) => void) {
  if (waiting) waiting.push(run);
  else run(true);
}

/**
 * Whether a field that lost the keyboard was left for good: by the keys, or with a phone's keyboard put away (its ✓).
 * Not for something of its own, a window over the page or another app, after which it goes on; and a press says for
 * itself what it leaves (TaskApp).
 */
export function isLeft(e: React.FocusEvent) {
  const to = e.relatedTarget;
  if (waiting) return false;
  return to ? !e.currentTarget.contains(to) && !to.closest("[data-floating]") : document.activeElement !== e.target;
}

/** Follows the presses on the page, until it is called off. */
export function watchPresses() {
  const off = new AbortController();
  const on = <K extends keyof WindowEventMap>(type: K, heard: (e: WindowEventMap[K]) => void) =>
    window.addEventListener(type, heard, { capture: true, passive: true, signal: off.signal });
  let mouse = false;
  on("pointerdown", (e) => {
    if (!e.isPrimary) return;
    end(false);
    waiting = [];
    mouse = e.pointerType === "mouse";
  });
  on("click", () => end(true));
  on("pointerup", (e) => e.isPrimary && (timer = window.setTimeout(() => end(true), mouse ? 0 : CLICK)));
  // The mouse's other button: its menu opens as it goes down.
  on("contextmenu", () => mouse && end(true));
  on("pointercancel", (e) => e.isPrimary && end(false));
  // The button came up where the page couldn't hear it (on a scroll bar, over another window).
  on("pointermove", (e) => waiting && mouse && !e.buttons && end(false));
  on("keydown", () => mouse && end(false));
  return () => {
    off.abort();
    end(false);
  };
}
