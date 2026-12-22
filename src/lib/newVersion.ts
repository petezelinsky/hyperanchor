/*
 * A page left open finds out by itself that the site has a newer version, and comes again with it. This is when: the moment
 * the person is back, or while nobody is at the page, and never in the middle of something. The page's own side of it (its
 * tab, its fields, the reload) is src/components/useNewVersion.ts.
 */

const MINUTE = 60_000;
/** How long after the person went away the page looks for a newer version… */
export const LEFT = MINUTE;
/** …and how long after the last touch, while it is still in front of them. */
export const UNTOUCHED = 10 * MINUTE;
/** Each look after that waits twice as long, up to this. Nor does the page come again for the same version any sooner. */
export const MOST = 60 * MINUTE;
/** What was done this lately may still be taken back, and a line just opened be written on. */
export const LATELY = 3 * MINUTE;
/** Coming back is said twice, by the tab and by its window: one look answers both. */
const ONCE = 5_000;
/** The click that brings a window back to the front may be heard a moment before the window says so. */
const MOMENT = 1_000;
/** The version the page last came again for, and when. */
const CAME = "hyperanchor:came";

/** The files a page says it is made of, or one of those files says it needs. (Vercel keeps them in static/immutable/chunks.) */
export const filesIn = (text: string): string[] => text.match(/static\/(?:\w+\/)?chunks\/[\w.~-]+\.(?:js|css)(?:\?[\w=&.-]+)?/g) ?? [];

export function watchVersion({
  mine,
  ask,
  ready,
  atRest,
  kept,
  come,
}: {
  /** The version this page is. */
  mine: string;
  /** The one the site has now (null: no telling). */
  ask: () => Promise<string | null>;
  /** Gets that one ready to take the page's place (false: it fails just now). */
  ready: () => Promise<boolean>;
  /** Nothing on the page would be lost or cut short. `untouched`: how long ago it was last touched, in ms. */
  atRest: (untouched: number) => boolean;
  /** What outlives a reload (sessionStorage). */
  kept: Pick<Storage, "getItem" | "setItem">;
  /** Loads the page again. */
  come: () => void;
}) {
  let timer: ReturnType<typeof setTimeout> | undefined;
  let touchedAt = -Infinity;
  let askedAt = -Infinity;

  const look = async () => {
    const asked = Date.now();
    if (asked - askedAt < ONCE) return;
    askedAt = asked;
    // (Touched since, while an answer was on its way: the person is at it already.)
    const free = () => touchedAt < asked - MOMENT && atRest(Date.now() - touchedAt);
    const live = await ask();
    if (!live || live === mine || !free()) return;
    // It came for this one already, and got the old one (the site was just changing over, say): not again and again.
    const [version, at] = (kept.getItem(CAME) ?? "").split(" ");
    if (version === live && Date.now() - Number(at) < MOST) return;
    // Tried before this page goes: a site that fails just now doesn't take the place of a page that works, and one still
    // starting up is waited for with the page there, not on an empty screen.
    if (!(await ready()) || !free()) return;
    kept.setItem(CAME, `${live} ${Date.now()}`);
    come();
  };
  /** (No answer, or nowhere to keep that it came: the page stays as it is.) */
  const now = () => void look().catch(() => {});
  const wait = (ms: number) => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      now();
      wait(Math.min(ms * 2, MOST));
    }, ms);
  };

  return {
    /** The person went to another tab or window. */
    left: () => wait(LEFT),
    /** …and is back. */
    back: () => {
      now();
      wait(UNTOUCHED);
    },
    /** A key, a click, a scroll. */
    touched: () => {
      touchedAt = Date.now();
      wait(UNTOUCHED);
    },
    stop: () => clearTimeout(timer),
  };
}
