import { arriveOnRender, reducedMotion } from "../motion";

/*
 * The one cursor of the Agent's page. It stands in the line, where the person writes, and it is the agent's hand, too: once a
 * wish is sent it goes down the page, writes the tasks into their rows one after another, and then its sentence into the
 * line. It glides from place to place, and nothing else on the page marks where things happen.
 */

/** A place on the screen: where its left edge stands, the middle of the words there, and how tall it is by them. */
export type Spot = { x: number; mid: number; tall: number; /** Nobody writes there now: it waits, pale. */ away?: boolean };

/** How thick it is: about the stem of a letter as tall. */
export const thick = (tall: number) => Math.max(2, tall * 0.075);
/** How quickly it follows the person: two thirds of the way in this many milliseconds, however far. */
const GLIDE = 42;
/** How long a row that was asked for takes to be on the page, at the most. */
const SEEN_MS = 60;
/** Its height in a row, and the tallest a title of one line is. */
const ROW_TALL = 20;
const ROW_LINE = 30;

const sleep = (ms: number) => new Promise((done) => setTimeout(done, ms));
/** An animation to its end (a page put aside meanwhile stops them: then only its time is waited for). */
const played = (a: Animation, ms: number) => Promise.race([a.finished.catch(() => {}), sleep(ms)]);
/** How far along it is: 0 before it starts, 1 once it is over. */
const along = (a: Animation) => a.effect?.getComputedTiming().progress ?? 1;
const between = (a: Spot, b: Spot, k: number): Spot => ({ x: a.x + (b.x - a.x) * k, mid: a.mid + (b.mid - a.mid) * k, tall: a.tall + (b.tall - a.tall) * k });
const apart = (a: Spot, b: Spot) => Math.abs(a.x - b.x) + Math.abs(a.mid - b.mid) + Math.abs(a.tall - b.tall);

/** `bar` is the cursor, drawn 10 by 100 px at the corner of `sheet`; `rest` says where it stands when the agent isn't writing. */
export function cursorOn(sheet: HTMLElement, bar: HTMLElement, rest: () => Spot | null) {
  let at: Spot | null = null;
  /** Where the agent is writing, if it is; and its way there, on which it is until the first letter. */
  let hand: (() => Spot | null) | null = null;
  let way: { from: Spot | null; since: number; ms: number } | null = null;
  let frame = 0;
  let then = 0;
  let until = 0;

  const draw = ({ x, mid, tall }: Spot, sharp: boolean) => {
    const ratio = window.devicePixelRatio || 1;
    const px = (n: number) => (sharp ? Math.round(n * ratio) / ratio : n);
    bar.style.transform = `translate(${px(x)}px, ${px(mid - tall / 2)}px) scale(${px(thick(tall)) / 10}, ${px(tall) / 100})`;
  };
  const step = (now: number) => {
    frame = 0;
    const theirs = hand?.() ?? null;
    const spot = theirs ?? rest();
    bar.style.visibility = spot ? "visible" : "hidden";
    if (spot) {
      const corner = sheet.getBoundingClientRect();
      const to = { x: spot.x - corner.left, mid: spot.mid - corner.top, tall: spot.tall };
      const was = at;
      if (!was || reducedMotion()) at = to;
      else if (theirs && way) {
        // The agent's hand gets there in its time, and then keeps to the edge of what it writes.
        const t = way.ms ? Math.min(1, Math.max(0, now - way.since) / way.ms) : 1;
        at = way.from ? between(way.from, to, 1 - (1 - t) ** 3) : to;
      } else at = between(was, to, 1 - Math.exp(-Math.min(64, now - then) / GLIDE));
      const there = apart(at, to) < 0.4;
      if (there) at = to;
      // It blinks where it stands, and from the beginning each time it has moved.
      const moved = !was || apart(was, at) > 0.2;
      const still = there && !moved && !theirs;
      draw(at, there && !theirs);
      bar.toggleAttribute("data-away", !!spot.away);
      if (still !== bar.hasAttribute("data-still")) bar.toggleAttribute("data-still", still);
      if (!still || now < until) frame = requestAnimationFrame(step);
    } else at = null;
    then = now;
  };
  /** Something may have moved: it looks where it should be, for as long as things go on moving. */
  const wake = (ms = 0) => {
    until = Math.max(until, performance.now() + ms);
    if (frame) return;
    then = performance.now();
    frame = requestAnimationFrame(step);
  };
  /** The agent takes it, to be there in `ms`. */
  const take = (where: () => Spot | null, ms: number) => {
    hand = where;
    way = { from: at, since: performance.now(), ms };
    wake();
  };
  const back = () => {
    hand = null;
    way = null;
    wake();
  };

  /** Goes over the words of a row, and they come out (or, on the way back, go) under it. Resolves as it gets to their end. */
  const trace = async (row: HTMLElement, ms: number, backwards = false) => {
    const title = row.querySelector<HTMLElement>("[data-title]");
    if (!title || title.offsetHeight > ROW_LINE) return;
    const range = document.createRange();
    range.selectNodeContents(title);
    const room = title.clientWidth;
    const words = Math.min(room, range.getBoundingClientRect().width);
    const to = (w: number) => ({ clipPath: `inset(-4px ${room - w}px -4px 0)` });
    const time = ms * Math.min(1.3, Math.max(0.6, words / 180));
    const delay = Math.min(110, ms * 0.4);
    const play = title.animate(backwards ? [to(words), to(0)] : [to(0), to(words)], { duration: time, delay, easing: "linear", fill: "both" });
    take(() => {
      if (!title.isConnected) return null;
      const r = title.getBoundingClientRect();
      const far = along(play);
      return { x: r.left + words * (backwards ? 1 - far : far) + 1, mid: r.top + r.height / 2, tall: ROW_TALL };
    }, delay);
    await played(play, delay + time + 300);
    if (!backwards) play.cancel();
  };

  return {
    wake,
    /** The agent is done, or the person writes over its words: back to where it rests. */
    back,
    /** Writes a task into its row, as that comes to the page with the next render (or changes there). */
    write: (id: string, ms: number) =>
      new Promise<void>((done) => {
        let there = false;
        arriveOnRender(id, (row) => {
          there = true;
          void trace(row, ms).then(done);
        });
        // Out of sight there is nothing to see, or to wait for. (By the clock: a tab put aside draws no frames.)
        void sleep(SEEN_MS).then(() => there || done());
      }),
    /** Takes the words of a row away, back from their end, before the row goes. */
    async erase(id: string, ms: number) {
      const row = sheet.querySelector<HTMLElement>(`[data-task-row="${id}"]`);
      const r = row?.getBoundingClientRect();
      if (row && r && r.bottom > 0 && r.top < window.innerHeight) await trace(row, ms * 0.7, true);
    },
    /** Stands at the end of a row's words while it travels to another day. */
    async follow(id: string, ms: number) {
      const title = sheet.querySelector<HTMLElement>(`[data-task-row="${id}"] [data-title]`);
      if (!title) return;
      const range = document.createRange();
      range.selectNodeContents(title);
      take(() => {
        if (!title.isConnected) return null;
        const r = title.getBoundingClientRect();
        return { x: Math.min(r.right, range.getBoundingClientRect().right) + 1, mid: r.top + r.height / 2, tall: ROW_TALL };
      }, ms * 0.4);
      await sleep(ms);
    },
    /**
     * Writes the agent's words into the line, over as many lines as they take, and goes back to their beginning: it is the
     * person's turn. (Their ink is one strip along all the lines, drawn out as far as the cursor is: agent.css.)
     */
    async say(words: HTMLElement) {
      const ms = Math.min(1000, Math.max(300, (words.textContent ?? "").length * 13));
      const delay = at ? Math.min(220, 60 + Math.abs(at.mid) * 0.4) : 80;
      words.dataset.written = "";
      const play = words.animate([{ backgroundSize: "0% 100%" }, { backgroundSize: "100% 100%" }], { duration: ms, delay, easing: "linear", fill: "both" });
      const mine = () => {
        if (!words.isConnected) return null;
        const lines = [...words.getClientRects()];
        let left = lines.reduce((sum, r) => sum + r.width, 0) * along(play);
        const line = lines.find((r) => left <= r.width + 0.5 || ((left -= r.width), false)) ?? lines.at(-1);
        return line ? { x: line.left + left + 1, mid: line.top + line.height / 2, tall: line.height * 0.8 } : null;
      };
      take(mine, delay);
      await played(play, delay + ms + 300);
      play.cancel();
      delete words.dataset.written;
      await sleep(160);
      if (hand === mine) back();
    },
    stop: () => cancelAnimationFrame(frame),
  };
}
export type Cursor = ReturnType<typeof cursorOn>;
