"use client";

/*
 * The page's address. Another page is a new step in the browser's history; another day on the same page only replaces the
 * address: at once, or, while days go by one after another (an arrow held down), once they pause. Safari takes a hundred
 * changes in ten seconds and throws at the next one, which would bring the whole page down, and Next.js writes each of
 * ours a second time.
 */

/** Changes closer together than this come one after another (ms). */
const PAUSE = 300;

let last = 0;
let timer: ReturnType<typeof setTimeout> | undefined;
/** The last change, while it waits for the pause. */
let waiting: (() => void) | null = null;

/** Another address for the same page. */
export function replaceAddress(to: string, state: object) {
  const inARow = Date.now() - last < PAUSE;
  last = Date.now();
  keepAddress();
  waiting = () => {
    keepAddress();
    window.history.replaceState(state, "", to);
  };
  if (inARow) timer = setTimeout(waiting, PAUSE);
  else waiting();
}

/** Another page: the one before it stays in the history as it was last seen. */
export function pushAddress(to: string, state: object) {
  waiting?.();
  window.history.pushState(state, "", to);
}

/** The address stays as it is: it is right already, or the browser is going back to another one. */
export function keepAddress() {
  clearTimeout(timer);
  waiting = null;
}
