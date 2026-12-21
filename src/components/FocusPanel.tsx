"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { progressOf } from "@/lib/parts";
import type { Task } from "@/lib/types";
import { num, tr, trn } from "@/lib/i18n";
import { disintegrate, shootCard, type CardShot } from "./dust";
import { CheckIcon, ChevronDown, MinusIcon, PlusIcon, XIcon } from "./icons";
import { FOCUS_MAX, FOCUS_MIN, FOCUS_MINUTES, readFocusMinutes, saveFocusMinutes } from "./prefs";
import { Button, Checkbox, IconButton, Kbd, Menu, Popover } from "./ui";
import { primeSound, soundTimer } from "./voice/sound";

/** A phone's width: the screen is laid out for the thumb (as in the iPhone app). */
const PHONE = "(max-width: 639px)";

function usePhone() {
  const [phone, setPhone] = useState(() => typeof window !== "undefined" && window.matchMedia(PHONE).matches);
  useEffect(() => {
    const mq = window.matchMedia(PHONE);
    const on = () => setPhone(mq.matches);
    on();
    mq.addEventListener("change", on);
    return () => mq.removeEventListener("change", on);
  }, []);
  return phone;
}

/**
 * Focus mode: the whole screen for one task. The task is a small card, a row of the list grown large: its box and its
 * words, nothing else. It lies on top of a deck; the cards under it, one for each task still waiting, show as two even
 * edges. A finished card turns to dust (dust.ts) and the next one rises into its place at once; Later slips the card
 * to the back. Where the day stands and the timer sit in the bar above (a running timer also draws itself along the
 * card's edge); a thought that comes up goes on the line below.
 * On a phone the screen is laid out for the thumb: a round cross to leave at the top left, the timer right under the
 * card it times, and Done and Later at the foot, two buttons of one width (Done on the right), over the line for a
 * thought; they step aside while a thought is being written.
 */
export function FocusPanel({
  queue,
  done,
  total,
  isToday,
  onDone,
  onLater,
  onExit,
  onCapture,
}: {
  /** What's left, in the order it will come up; the first is the task in focus. Empty once nothing is left. */
  queue: Task[];
  done: number;
  total: number;
  isToday: boolean;
  onDone: (t: Task) => void;
  onLater: (t: Task) => void;
  onExit: () => void;
  /** Adds a task for later without leaving focus. */
  onCapture: (title: string) => void;
}) {
  const deck = queue.slice(0, 3);
  const task = deck[0];
  const leaving = useLeaving(deck, queue);
  const timer = useFocusTimer();
  const phone = usePhone();
  // A thought is being written (on a phone, Done and Later make way for the keyboard).
  const [capturing, setCapturing] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  // The top card's picture, taken as it leaves the page: if it left because it's done, it turns to dust right where it
  // was, in the same frame (a card put off for later sinks to the back instead).
  const gone = useRef<{ id: string; shot: CardShot } | null>(null);
  useLayoutEffect(() => {
    const g = gone.current;
    gone.current = null;
    if (!g || !root.current || queue.some((t) => t.id === g.id)) return;
    disintegrate(root.current, g.shot);
  });
  // "Added for later", said on the line itself for a moment.
  const [kept, setKept] = useState(false);
  useEffect(() => {
    if (!kept) return;
    const id = setTimeout(() => setKept(false), 2000);
    return () => clearTimeout(id);
  }, [kept]);

  // The page behind holds still, and focus moves into the stage.
  useEffect(() => {
    root.current?.focus();
    const s = document.documentElement.style;
    const { overflow } = s;
    s.overflow = "hidden";
    return () => {
      s.overflow = overflow;
    };
  }, []);

  return (
    <div
      ref={root}
      role="dialog"
      aria-modal="true"
      aria-label={tr("Focus")}
      tabIndex={-1}
      className="fixed inset-0 z-[80] flex animate-[fade_var(--duration-base)_var(--ease-out)_both] flex-col bg-canvas outline-none"
    >
      {/* Three parts: on a wide bar the count sits in the very middle; on a phone's, the ends take what they need. */}
      <header className="@container/bar flex-none">
        <div
          className={`grid items-center gap-3 ${
            phone
              ? "h-[60px] grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] px-4"
              : "h-[52px] grid-cols-[auto_minmax(0,1fr)_auto] px-3 md:h-14 md:px-4 @min-[640px]/bar:grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)]"
          }`}
        >
          <div className="flex">
            {phone ? (
              <IconButton size="lg" variant="secondary" label={tr("Leave focus")} onClick={onExit}>
                <XIcon size={16} />
              </IconButton>
            ) : (
              <Button onClick={onExit} data-tip={tr("Leave focus (Esc)")} className="gap-2 pl-2.5">
                <XIcon size={14} />
                {tr("Leave focus")}
                <span className="pointer-coarse:hidden">
                  <Kbd>{tr("Esc")}</Kbd>
                </span>
              </Button>
            )}
          </div>
          <Where done={done} total={total} finished={!task} />
          <div className="flex justify-end">{!phone && <TimerControl timer={timer} />}</div>
        </div>
      </header>

      <main className={`flex min-h-0 flex-1 flex-col items-center justify-center overflow-y-auto px-4 md:px-10 ${phone ? "py-4" : "pb-10"}`}>
        {task ? (
          <>
            <div className="relative w-full max-w-[560px]">
              {deck.map((t, i) => (
                <DeckCard key={t.id} task={t} index={i} onDone={onDone} onGone={(shot) => (gone.current = { id: t.id, shot })} />
              ))}
              {leaving && <DeckCard key={`${leaving.id}-leaving`} task={leaving} index={0} leaving />}
              <Fuse timer={timer} />
            </div>
            {phone ? (
              // The timer right under the card it times (the cards under it show 20px below it).
              <div className="mt-11">
                <TimerControl timer={timer} large />
              </div>
            ) : (
              // The two ways on, quiet, under the deck (the box on the card finishes the task too).
              <div className="mt-12 flex items-center gap-1.5 text-ink-2">
                <Button variant="plain" onClick={() => onDone(task)} className={WAY}>
                  <CheckIcon size={11} />
                  {tr("Done")}
                  <span className="pointer-coarse:hidden">
                    <Kbd>{tr("Space")}</Kbd>
                  </span>
                </Button>
                {queue.length > 1 && (
                  <Button variant="plain" onClick={() => !task.done && onLater(task)} className={WAY}>
                    {tr("Later")}
                    <span className="pointer-coarse:hidden">
                      <Kbd>→</Kbd>
                    </span>
                  </Button>
                )}
              </div>
            )}
          </>
        ) : total > 0 ? (
          <>
            <AllDone isToday={isToday} onExit={onExit} />
            {/* A round still running (or just over) stays in sight, and says when it is up. */}
            {phone && (timer.running || timer.over) && (
              <div className="mt-10">
                <TimerControl timer={timer} large />
              </div>
            )}
          </>
        ) : (
          <p className="text-callout text-ink-2">{tr("Nothing is planned for this day.")}</p>
        )}
      </main>

      {/* A phone: the two ways on, under the thumb, one width each (Done, the main one, on the right). */}
      {phone && task && !capturing && (
        <div className="flex flex-none gap-2.5 px-4 pb-3">
          {queue.length > 1 && (
            <Button size="lg" onClick={() => !task.done && onLater(task)} className="flex-1">
              {tr("Later")}
            </Button>
          )}
          <Button size="lg" variant="primary" onClick={() => onDone(task)} className="flex-1 gap-2">
            <CheckIcon size={13} />
            {tr("Done")}
          </Button>
        </div>
      )}

      {/* A thought that comes up on the way: one quiet line at the foot (N), kept for later without leaving focus. */}
      <form
        className="mx-auto mb-[max(1rem,env(safe-area-inset-bottom))] flex h-10 w-[calc(100%-24px)] max-w-[400px] flex-none items-center max-sm:h-11 max-sm:w-[calc(100%-32px)] max-sm:max-w-none gap-2.5 rounded-sm pr-2 pl-3 text-ink-3 opacity-45 transition-[background-color,box-shadow,color,opacity] duration-(--duration-base) focus-within:bg-surface focus-within:text-ink-2 focus-within:opacity-100 focus-within:shadow-ring-line-2 hover:text-ink-2 hover:opacity-100 md:mb-8"
        onSubmit={(e) => {
          e.preventDefault();
          const input = e.currentTarget.elements.namedItem("thought") as HTMLInputElement;
          const title = input.value.trim();
          if (!title) return;
          onCapture(title);
          input.value = "";
          setKept(true);
        }}
      >
        <span className="flex size-4 flex-none items-center justify-center">{kept ? <CheckIcon size={11} className="animate-pop-in text-ink" /> : <PlusIcon size={14} />}</span>
        <input
          id="focus-capture"
          name="thought"
          placeholder={kept ? tr("Added for later") : tr("Jot something down for later")}
          aria-label={tr("Add a task for later")}
          maxLength={500}
          autoComplete="off"
          enterKeyHint="done"
          className={`peer h-full min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none md:text-footnote ${kept ? "placeholder:text-ink" : "placeholder:text-current"}`}
          onInput={() => kept && setKept(false)}
          onKeyDown={(e) => e.key === "Escape" && e.currentTarget.blur()}
          onFocus={() => setCapturing(true)}
          onBlur={() => setCapturing(false)}
        />
        <span className="peer-focus:hidden pointer-coarse:hidden">
          <Kbd>N</Kbd>
        </span>
        <span role="status" className="sr-only">
          {kept ? tr("Added for later") : ""}
        </span>
      </form>
    </div>
  );
}

/**
 * The two ways on (Done, Later): words on the page at rest; under the pointer each lifts into a white button with an
 * edge, as the buttons of the bar are, so it shows on the page's gray.
 */
const WAY =
  "gap-2 pr-2 pl-2.5 hover:bg-surface! hover:shadow-[0_0_0_1px_var(--line-2),0_1px_2px_rgba(0,0,0,0.05)] active:bg-surface-3! active:shadow-[0_0_0_1px_var(--line-2)]";

/**
 * One card of the deck. The first lies on top and shows its task; the two under it are the same card, a step down and a
 * step smaller each, so their edges show as even strips. When the top one goes, the rest move up into place; as it goes,
 * it hands over its picture (`onGone`), taken while it is still on the page.
 */
function DeckCard({
  task,
  index,
  onDone,
  onGone,
  leaving = false,
}: {
  task: Task;
  index: number;
  onDone?: (t: Task) => void;
  onGone?: (shot: CardShot) => void;
  leaving?: boolean;
}) {
  const top = index === 0;
  const card = useRef<HTMLElement>(null);
  const latest = useRef({ top, onGone });
  latest.current = { top, onGone };
  // Runs while the card is being taken off the page, before it is gone from it.
  useLayoutEffect(
    () => () => {
      const el = card.current;
      if (el && latest.current.top && el.isConnected) latest.current.onGone?.(shootCard(el));
    },
    [],
  );
  const place = leaving
    ? "pointer-events-none absolute inset-x-0 top-0 z-0 animate-[focus-later_var(--duration-move)_var(--ease-out)_both]"
    : top
      ? "relative z-[3]"
      : `absolute inset-0 overflow-hidden ${index === 1 ? "z-[2]" : "z-[1]"}`;
  return (
    <article
      ref={card}
      inert={leaving || !top}
      aria-hidden={leaving || !top || undefined}
      data-deck={leaving ? "leaving" : index}
      style={leaving ? undefined : { transform: `translateY(${index * 10}px) scale(${1 - index * 0.05})` }}
      className={`flex origin-bottom items-start gap-4 rounded-[18px] px-[22px] py-[22px] text-left transition-[transform,background-color,box-shadow] duration-(--duration-move) ease-(--ease-spring) md:gap-[18px] md:px-7 md:py-6 ${place} ${
        top || leaving
          ? "bg-surface shadow-sheet"
          : index === 1
            ? "bg-[color-mix(in_srgb,var(--surface)_78%,var(--canvas))] shadow-[0_0_0_1px_color-mix(in_srgb,var(--ink)_8%,transparent)]"
            : "bg-[color-mix(in_srgb,var(--surface)_50%,var(--canvas))] shadow-[0_0_0_1px_color-mix(in_srgb,var(--ink)_7%,transparent)]"
      }`}
    >
      {/* The box sits level with the middle of the title's first line as the eye reads it (between the height of its
          capitals and of its small letters), which is a little under the middle of the line itself. */}
      <span className={`flex flex-none pt-[2px] transition-opacity duration-(--duration-base) md:pt-[5px] ${top || leaving ? "delay-75" : "opacity-0"}`}>
        <Checkbox size={26} checked={task.done} progress={progressOf(task)} onToggle={() => onDone?.(task)} label={task.done ? tr("“{title}” is done", { title: task.title }) : tr("Mark “{title}” as done", { title: task.title })} />
      </span>
      <h2
        className={`min-w-0 flex-1 text-[22px] leading-[30px] font-semibold tracking-[-0.018em] break-words transition-[color,opacity] duration-(--duration-base) md:text-[24px] md:leading-[34px] md:tracking-[-0.022em] ${
          top || leaving ? "delay-75" : "opacity-0"
        } ${task.done ? "text-ink-3" : "text-ink"}`}
      >
        <span data-done={task.done} className="strike">
          {task.title}
        </span>
      </h2>
    </article>
  );
}

/** Where the day stands: a dot per task (a plain bar for long days), the one in hand outlined, and "3 of 7". */
function Where({ done, total, finished }: { done: number; total: number; finished: boolean }) {
  if (!total) return <span />;
  const at = Math.min(done + 1, total);
  return (
    <span
      role="img"
      aria-label={finished ? tr("All {total} done", { total: num(total) }) : tr("Task {n} of {total}", { n: num(at), total: num(total) })}
      className="flex min-w-0 items-center justify-center gap-2.5 justify-self-center text-footnote font-medium whitespace-nowrap text-ink-3"
    >
      {/* A dot per task while they fit (a dozen in a wide bar, five in a phone's); a plain bar beyond that. */}
      {total <= 12 && (
        <span aria-hidden="true" className={`flex gap-[5px] ${total > 5 ? "@max-[480px]/bar:hidden" : ""}`}>
          {Array.from({ length: total }, (_, i) => (
            <span
              key={i}
              className={`size-1.5 rounded-full transition-[background-color,box-shadow] duration-(--duration-data) ${
                i < done ? "bg-ink" : i === done ? "shadow-[inset_0_0_0_1.5px_var(--ink)]" : "bg-line-2"
              }`}
            />
          ))}
        </span>
      )}
      {total > 5 && (
        <span aria-hidden="true" className={`block h-1 w-24 flex-none overflow-hidden rounded-full bg-line-2 @max-[480px]/bar:w-10 @max-[380px]/bar:hidden ${total <= 12 ? "@min-[480px]/bar:hidden" : ""}`}>
          <span className="block h-full origin-left rounded-full bg-ink transition-transform duration-(--duration-data) ease-out" style={{ transform: `scaleX(${done / total})` }} />
        </span>
      )}
      <span aria-hidden="true" className="tabular">
        {tr("{done} of {total}", { done: num(finished ? total : at), total: num(total) })}
      </span>
    </span>
  );
}

/**
 * An optional timer for a stretch of focus. It lives in the panel, because two things show it: the clock in the bar,
 * and a line that travels round the card in hand. When the time is up a soft sound plays (and phones buzz), and it
 * rests until the next round.
 */
type Timer = {
  minutes: number;
  /** Picks the timer's length (remembered): one of those on offer, or any whole number of minutes set by hand. */
  pick: (minutes: number) => void;
  running: boolean;
  /** Just finished: said for a few seconds. */
  over: boolean;
  /** Milliseconds left of the round, and its whole length. */
  left: number;
  total: number;
  /** Starts a round of the length picked, or of the one given (which is then the length picked). */
  start: (minutes?: number) => void;
  stop: () => void;
};

function useFocusTimer(): Timer {
  const [minutes, setMinutes] = useState(readFocusMinutes);
  const [end, setEnd] = useState<number | null>(null);
  const [now, setNow] = useState(0);
  const [over, setOver] = useState(false);

  useEffect(() => {
    if (!end) return;
    const tick = () => {
      const t = Date.now();
      setNow(t);
      if (t < end) return;
      setEnd(null);
      setOver(true);
      soundTimer();
      navigator.vibrate?.([90, 70, 90]);
    };
    const id = setInterval(tick, 1000);
    // A tab that was asleep catches up the moment it's looked at again.
    document.addEventListener("visibilitychange", tick);
    return () => {
      clearInterval(id);
      document.removeEventListener("visibilitychange", tick);
    };
  }, [end]);
  useEffect(() => {
    if (!over) return;
    const id = setTimeout(() => setOver(false), 10_000);
    return () => clearTimeout(id);
  }, [over]);

  const total = minutes * 60_000;
  const pick = (m: number) => {
    setMinutes(m);
    saveFocusMinutes(m);
  };
  return {
    minutes,
    pick,
    running: end != null,
    over,
    left: end ? Math.max(0, end - now) : total,
    total,
    start: (m = minutes) => {
      // Asked for during the click, so the browser lets the sound play when the time is up.
      primeSound();
      if (m !== minutes) pick(m);
      const t = Date.now();
      setNow(t);
      setOver(false);
      setEnd(t + m * 60_000);
    },
    stop: () => setEnd(null),
  };
}

/**
 * The timer in the bar: a strip of tape with a tick for every second, and the time in figures. One click starts it,
 * another stops it, and the arrow beside it picks its length: one of a few on offer, or a length of one's own, set on
 * the same tape pulled out (LengthDial). While it runs the tape slides under the needle, a tick a second, and each
 * figure rolls over as it changes. `large`: on a phone, under the card, a size up (44px, larger figures).
 */
function TimerControl({ timer, large = false }: { timer: Timer; large?: boolean }) {
  const { minutes, running, over, left } = timer;
  const [menu, setMenu] = useState<{ anchor: DOMRect; trigger: HTMLElement } | null>(null);
  // The tape for a length of one's own, opened from the menu, under the same button.
  const [dial, setDial] = useState<{ anchor: DOMRect; trigger: HTMLElement } | null>(null);
  // The timer's own button: where the keys go on from once a round starts from the dial.
  const toggle = useRef<HTMLButtonElement>(null);
  // A round that starts another way (this button, with the menu or the dial still open) closes them: a running timer
  // has no length to pick.
  useEffect(() => {
    if (!running && !over) return;
    setMenu(null);
    setDial(null);
  }, [running, over]);
  /** The dial closes, and the keys go on from `to`: the button it hung under, or the timer's own once a round runs. */
  const closeDial = (to: HTMLElement | null) => {
    setDial(null);
    if (to?.isConnected) to.focus({ preventScroll: true });
  };
  const custom = !FOCUS_MINUTES.includes(minutes);
  const secs = Math.ceil(left / 1000);
  const clock = `${Math.floor(secs / 60)}:${String(secs % 60).padStart(2, "0")}`;
  const height = large ? "h-11" : "h-9";
  const shell = `flex ${height} flex-none items-center rounded-full bg-surface shadow-[inset_0_0_0_1px_var(--line-2)]`;
  const cell = `tap relative flex ${height} items-center text-ink transition-colors duration-(--duration-fast) hover:bg-surface-3 active:bg-line`;

  if (over)
    return (
      <>
        <button
          type="button"
          onClick={() => timer.start()}
          aria-label={`${trn(minutes, "{n} minute is up", "{n} minutes are up")}. ${tr("Start another round")}`}
          data-tip={trn(minutes, "Start another {n} minute", "Start another {n} minutes")}
          className={`${shell} ${cell} animate-pop-in gap-2 whitespace-nowrap ${large ? "pr-[18px] pl-4 text-callout font-medium" : "pr-3.5 pl-3 text-footnote font-medium"}`}
        >
          <span aria-hidden="true" className="size-1.5 flex-none rounded-full bg-accent" />
          {large ? (
            trn(minutes, "{n} minute is up", "{n} minutes are up")
          ) : (
            <>
              <span className="@max-[420px]/bar:hidden">{trn(minutes, "{n} minute is up", "{n} minutes are up")}</span>
              <span className="@min-[420px]/bar:hidden">{tr("Time’s up")}</span>
            </>
          )}
        </button>
        <span role="status" className="sr-only">
          {trn(minutes, "{n} minute is up", "{n} minutes are up")}
        </span>
      </>
    );

  return (
    <div role="group" aria-label={tr("Timer")} className={shell}>
      <button
        ref={toggle}
        type="button"
        onClick={() => (running ? timer.stop() : timer.start())}
        aria-label={running ? trn(Math.ceil(secs / 60), "Stop the timer, {n} minute left", "Stop the timer, {n} minutes left") : trn(minutes, "Start the timer: {n} minute", "Start the timer: {n} minutes")}
        data-tip={running ? tr("Stop the timer") : trn(minutes, "Start the timer: {n} minute", "Start the timer: {n} minutes")}
        className={`${cell} gap-2.5 ${large ? "pl-4" : "pl-3"} ${running ? `rounded-full ${large ? "pr-[18px]" : "pr-3.5"}` : `rounded-l-full ${large ? "pr-3" : "pr-2.5"}`}`}
      >
        <Tape running={running} />
        <span aria-hidden="true" className={`tabular flex font-display font-semibold tracking-[-0.01em] ${large ? "text-[17px] leading-6" : "text-[15px] leading-5"}`}>
          {[...clock].map((c, i) => (c === ":" ? <span key={i} className="px-px text-ink-3">:</span> : <Figure key={i} value={c} />))}
        </span>
      </button>
      {!running && (
        <button
          type="button"
          aria-haspopup="menu"
          aria-expanded={!!menu}
          aria-label={trn(minutes, "Timer length: {n} minute. Change", "Timer length: {n} minutes. Change")}
          data-tip={tr("Timer length")}
          onClick={(e) => {
            const trigger = e.currentTarget;
            setDial(null);
            setMenu((m) => (m ? null : { anchor: trigger.getBoundingClientRect(), trigger }));
          }}
          className={`${cell} ${large ? "w-10" : "w-8"} justify-center rounded-r-full border-l border-line-2 pr-0.5 text-ink-2!`}
        >
          <ChevronDown size={12} />
        </button>
      )}
      {menu && (
        <Menu
          anchor={menu.anchor}
          trigger={menu.trigger}
          align="end"
          label={tr("Timer length")}
          className="min-w-[148px]"
          onClose={() => setMenu(null)}
          entries={[
            { heading: tr("Timer") },
            ...FOCUS_MINUTES.map((m) => ({ label: tr("{n} min", { n: num(m) }), checked: m === minutes, onSelect: () => timer.pick(m) })),
            { separator: true },
            // A length of one's own; once set, it is named here and ticked.
            { label: custom ? tr("Custom: {n} min", { n: num(minutes) }) : tr("Custom…"), checked: custom || undefined, onSelect: () => setDial(menu) },
          ]}
        />
      )}
      {dial && !running && (
        <Popover anchor={dial.anchor} align="end" label={tr("Timer length")} onClose={() => closeDial(dial.trigger)} className="w-[280px] max-w-[calc(100vw-16px)] p-4 pt-5">
          <LengthDial
            minutes={minutes}
            onChange={timer.pick}
            onStart={(m) => {
              timer.start(m);
              closeDial(toggle.current);
            }}
          />
        </Popover>
      )}
    </div>
  );
}

/** How wide a minute is on the dial's tape, in px. */
const TICK = 8;
const inRange = (m: number) => Math.min(FOCUS_MAX, Math.max(FOCUS_MIN, m));

/** A press that runs while it is held: once at once, then, after a moment, again and again. A key press is one step. */
function useHeld(step: () => void) {
  const latest = useRef(step);
  latest.current = step;
  const stop = useRef(() => {});
  useEffect(() => () => stop.current(), []);
  return {
    onPointerDown: (e: React.PointerEvent) => {
      if (e.button !== 0) return;
      stop.current();
      latest.current();
      let run = 0;
      const wait = window.setTimeout(() => (run = window.setInterval(() => latest.current(), 70)), 380);
      const end = () => {
        clearTimeout(wait);
        clearInterval(run);
        for (const name of ["pointerup", "pointercancel", "blur"]) window.removeEventListener(name, end);
        stop.current = () => {};
      };
      for (const name of ["pointerup", "pointercancel", "blur"]) window.addEventListener(name, end);
      stop.current = end;
    },
    // The pointer has stepped already (above); a click the keyboard makes is the step itself.
    onClick: (e: React.MouseEvent) => {
      if (e.detail === 0) latest.current();
    },
  };
}

/**
 * A length of one's own: the timer's tape, pulled out. A tick a minute under a needle, every fifth taller and the tens
 * numbered; the figure above says where it stands, and the timer in the bar follows as it turns. Pull the tape, roll
 * over it, tap a place on it, or press − and + (held, they run). The keys: ← → a minute (five with Shift), Page Up and
 * Page Down five, Home and End the ends, and figures typed one after another set it outright. Start, or Enter, begins
 * the round; closing the window keeps the length.
 */
function LengthDial({ minutes, onChange, onStart }: { minutes: number; onChange: (minutes: number) => void; onStart: (minutes: number) => void }) {
  // Where the tape stands, in minutes: a whole number at rest, anything in between while it is pulled.
  const [at, setAt] = useState(minutes);
  const [pulled, setPulled] = useState(false);
  const grip = useRef<{ id: number; x: number; at: number; moved: boolean } | null>(null);
  const tape = useRef<HTMLDivElement>(null);
  const typed = useRef({ text: "", time: 0 });
  const value = inRange(Math.round(at));
  // The timer hears of each whole minute as the tape passes it.
  const said = useRef(minutes);
  useEffect(() => {
    if (value === said.current) return;
    said.current = value;
    onChange(value);
  }, [value, onChange]);

  const to = (m: number) => setAt(inRange(Math.round(m)));
  const by = (d: number) => setAt((a) => inRange(Math.round(a) + d));
  const less = useHeld(() => by(-1));
  const more = useHeld(() => by(1));

  // Rolling over the tape turns it, sideways or up and down, whichever the hand does; the page under it holds still.
  useEffect(() => {
    const el = tape.current;
    if (!el) return;
    let rest = 0;
    const onWheel = (e: WheelEvent) => {
      e.preventDefault();
      rest += (Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY) / 24;
      const whole = Math.trunc(rest);
      if (!whole) return;
      rest -= whole;
      setAt((a) => inRange(Math.round(a) + whole));
    };
    el.addEventListener("wheel", onWheel, { passive: false });
    return () => el.removeEventListener("wheel", onWheel);
  }, []);

  const onKeyDown = (e: React.KeyboardEvent) => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    const step = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 5, PageDown: -5 }[e.key];
    if (step) by(e.shiftKey && Math.abs(step) === 1 ? step * 5 : step);
    else if (e.key === "Home") to(FOCUS_MIN);
    else if (e.key === "End") to(FOCUS_MAX);
    else if (/^\d$/.test(e.key)) {
      // Figures typed one after another make a number (4, 5: 45); one that would pass the end starts a new number.
      const now = performance.now();
      const joined = (now - typed.current.time < 1200 ? typed.current.text : "") + e.key;
      const text = Number(joined) > FOCUS_MAX ? e.key : joined;
      typed.current = { text, time: now };
      if (Number(text) >= FOCUS_MIN) to(Number(text));
    } else if (e.key === "Enter" && e.target === tape.current) onStart(value);
    else return;
    e.preventDefault();
  };

  const release = (e: React.PointerEvent<HTMLDivElement>, tap: boolean) => {
    const g = grip.current;
    if (!g || g.id !== e.pointerId) return;
    grip.current = null;
    setPulled(false);
    if (g.moved || !tap) return to(at);
    // A tap on the tape brings that minute under the needle.
    const box = e.currentTarget.getBoundingClientRect();
    to(g.at + (e.clientX - (box.left + box.width / 2)) / TICK);
  };

  const figures = [...String(value)];
  const round = "size-9! text-ink-2! aria-disabled:pointer-events-none aria-disabled:opacity-35";
  return (
    <div onKeyDown={onKeyDown}>
      <div className="flex items-center justify-between">
        <IconButton variant="secondary" label={tr("A minute less")} aria-disabled={value <= FOCUS_MIN} className={round} {...less}>
          <MinusIcon size={14} />
        </IconButton>
        <div aria-hidden="true" className="flex flex-col items-center">
          <span className="tabular flex font-display text-[44px] leading-[46px] font-semibold tracking-[-0.03em]">
            {figures.map((c, i) => (
              <Figure key={figures.length - i} value={c} />
            ))}
          </span>
          <span className="text-footnote text-ink-3">{trn(value, "minute", "minutes")}</span>
        </div>
        <IconButton variant="secondary" label={tr("A minute more")} aria-disabled={value >= FOCUS_MAX} className={round} {...more}>
          <PlusIcon size={14} />
        </IconButton>
      </div>
      <div
        ref={tape}
        role="slider"
        tabIndex={0}
        data-autofocus=""
        aria-label={tr("Timer length")}
        aria-orientation="horizontal"
        aria-valuemin={FOCUS_MIN}
        aria-valuemax={FOCUS_MAX}
        aria-valuenow={value}
        aria-valuetext={trn(value, "{n} minute", "{n} minutes")}
        onPointerDown={(e) => {
          if (e.button !== 0) return;
          e.currentTarget.setPointerCapture(e.pointerId);
          grip.current = { id: e.pointerId, x: e.clientX, at, moved: false };
          setPulled(true);
        }}
        onPointerMove={(e) => {
          const g = grip.current;
          if (!g || g.id !== e.pointerId) return;
          const dx = e.clientX - g.x;
          if (Math.abs(dx) > 3) g.moved = true;
          if (g.moved) setAt(inRange(g.at - dx / TICK));
        }}
        onPointerUp={(e) => release(e, true)}
        onPointerCancel={(e) => release(e, false)}
        className={`relative mt-4 h-10 touch-none rounded-sm outline-offset-2 select-none ${pulled ? "cursor-grabbing" : "cursor-grab"}`}
      >
        {/* The tape fades out towards its ends, as the one in the bar does. */}
        <div aria-hidden="true" className="absolute inset-0 overflow-hidden [mask-image:linear-gradient(90deg,transparent,#000_22%,#000_78%,transparent)]">
          <div
            className="absolute inset-y-0 left-1/2"
            style={{
              width: (FOCUS_MAX - FOCUS_MIN) * TICK + 1,
              transform: `translateX(${-(at - FOCUS_MIN) * TICK - 0.5}px)`,
              transition: pulled ? undefined : "transform var(--duration-base) var(--ease-out)",
              // Three rows of ticks, each hung from the top: the tens, the fives, the minutes.
              backgroundImage: `repeating-linear-gradient(90deg, var(--ink) 0 1px, transparent 1px ${10 * TICK}px), repeating-linear-gradient(90deg, color-mix(in srgb, var(--ink) 50%, transparent) 0 1px, transparent 1px ${5 * TICK}px), repeating-linear-gradient(90deg, color-mix(in srgb, var(--ink) 26%, transparent) 0 1px, transparent 1px ${TICK}px)`,
              backgroundSize: "100% 14px, 100% 10px, 100% 6px",
              backgroundPosition: `${(10 - FOCUS_MIN) * TICK}px 0, ${(5 - FOCUS_MIN) * TICK}px 0, 0 0`,
              backgroundRepeat: "no-repeat",
            }}
          >
            {Array.from({ length: Math.floor(FOCUS_MAX / 10) }, (_, i) => (i + 1) * 10).map((m) => (
              <span key={m} className="tabular absolute top-[22px] -translate-x-1/2 text-caption-2 text-ink-3" style={{ left: (m - FOCUS_MIN) * TICK + 0.5 }}>
                {num(m)}
              </span>
            ))}
          </div>
        </div>
        <span aria-hidden="true" className="absolute -top-0.5 left-1/2 h-[20px] w-[2px] -translate-x-1/2 rounded-full bg-accent" />
      </div>
      <Button variant="primary" onClick={() => onStart(value)} className="mt-4 h-9! w-full">
        {tr("Start")}
      </Button>
    </div>
  );
}

/**
 * The tape: ticks five pixels apart, every fifth one taller, under a needle. Running, it moves a tick a second (so the
 * strip repeats every five); at rest it lies still and pale.
 */
function Tape({ running }: { running: boolean }) {
  return (
    <span aria-hidden="true" className="relative block h-3.5 w-[52px] flex-none @max-[350px]/bar:hidden">
      <span
        className={`absolute inset-0 overflow-hidden [mask-image:linear-gradient(90deg,transparent,#000_26%,#000_74%,transparent)] transition-opacity duration-(--duration-move) ${
          running ? "" : "opacity-45"
        }`}
      >
        <span
          className={`absolute inset-y-0 -right-[25px] left-0 ${running ? "animate-[tape_5s_linear_infinite]" : ""}`}
          style={{
            backgroundImage:
              "repeating-linear-gradient(90deg, var(--ink) 0 1px, transparent 1px 25px), repeating-linear-gradient(90deg, color-mix(in srgb, var(--ink) 34%, transparent) 0 1px, transparent 1px 5px)",
            backgroundSize: "100% 10px, 100% 5px",
            backgroundPosition: "1px 50%, 1px 50%",
            backgroundRepeat: "no-repeat",
          }}
        />
      </span>
      <span
        className={`absolute -inset-y-px left-1/2 w-[2px] -translate-x-1/2 rounded-full transition-colors duration-(--duration-move) ${running ? "bg-accent" : "bg-ink-3"}`}
      />
    </span>
  );
}

/** A figure of the clock: when it changes, the old one leaves upward as the new one comes up from below. */
function Figure({ value }: { value: string }) {
  const last = useRef(value);
  const prev = last.current;
  useEffect(() => {
    last.current = value;
  }, [value]);
  return (
    <span className="relative block overflow-hidden">
      {prev !== value && (
        <span key={`${prev}${value}`} className="absolute inset-0 animate-[figure-out_var(--duration-base)_var(--ease-out)_both]">
          {prev}
        </span>
      )}
      <span key={value} className="block animate-[figure-in_var(--duration-base)_var(--ease-out)_both]">
        {value}
      </span>
    </span>
  );
}

/**
 * The card's corner, and where the line runs: down the middle of the card's own edge, the hairline drawn just outside
 * its box (the first ring of --shadow-sheet), so the edge itself is what fills.
 */
const CARD_RADIUS = 18;
const FUSE_INSET = -0.5;
const FUSE_WIDTH = 2;

/**
 * The timer on the task itself: a line that sets off from the top of the card in hand and travels along its edge
 * clockwise, so the frame closes as the time runs out. Both its ends are round, and its head glows a little. Stopped,
 * the line reels back in; when the time is up, the closed frame sends out one soft ring.
 */
function Fuse({ timer }: { timer: Timer }) {
  const box = useRef<SVGSVGElement>(null);
  const [size, setSize] = useState<{ w: number; h: number } | null>(null);
  useLayoutEffect(() => {
    const el = box.current?.parentElement;
    if (!el) return;
    const measure = () => setSize({ w: el.offsetWidth, h: el.offsetHeight });
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const { running, over } = timer;
  const share = over ? 1 : running ? Math.min(1, 1 - timer.left / timer.total) : 0;
  let d = "";
  if (size) {
    const i = FUSE_INSET;
    const r = CARD_RADIUS - i;
    const [x0, y0, x1, y1] = [i, i, size.w - i, size.h - i];
    d = `M${size.w / 2} ${y0}H${x1 - r}A${r} ${r} 0 0 1 ${x1} ${y0 + r}V${y1 - r}A${r} ${r} 0 0 1 ${x1 - r} ${y1}H${x0 + r}A${r} ${r} 0 0 1 ${x0} ${y1 - r}V${y0 + r}A${r} ${r} 0 0 1 ${x0 + r} ${y0}Z`;
  }
  // A second at a time while it runs (so it glides); quicker when it's reeled back in.
  const glide = running ? "stroke-dashoffset 1s linear" : "stroke-dashoffset 520ms var(--ease-out)";
  const head = `opacity var(--duration-base) var(--ease-out), ${glide}`;
  return (
    <>
      <svg
        ref={box}
        aria-hidden="true"
        width={size?.w ?? 0}
        height={size?.h ?? 0}
        className={`pointer-events-none absolute inset-0 z-[4] overflow-visible transition-opacity duration-500 ${running || over ? "" : "opacity-0"}`}
        fill="none"
        stroke="var(--accent)"
      >
        {size && (
          <>
            {/* (The gap is longer than the path, so the dash can't come round again and leave a dot at the start.) */}
            <path d={d} pathLength={1} strokeWidth={FUSE_WIDTH} strokeLinecap="round" strokeDasharray="1 2" strokeDashoffset={1 - share} style={{ transition: glide }} />
            <g strokeLinecap="round" strokeDasharray="0.0001 1" style={{ opacity: running ? 1 : 0, transition: "opacity var(--duration-base)" }}>
              <path d={d} pathLength={1} strokeWidth={13} strokeDashoffset={-share} className="animate-[fuse-halo_2.4s_ease-in-out_infinite]" style={{ transition: head }} />
              <path d={d} pathLength={1} strokeWidth={5} strokeDashoffset={-share} style={{ transition: head }} />
            </g>
          </>
        )}
      </svg>
      {over && <span aria-hidden="true" className="pointer-events-none absolute inset-0 z-[4] animate-[fuse-over_1.5s_var(--ease-out)_2_both] rounded-[18px]" />}
    </>
  );
}

/**
 * The card that just left the deck because it was put off behind more than two others, kept for a moment as it last
 * looked so it can sink. A card that only moved within the deck isn't one: it travels there itself. (A finished card
 * isn't either: it turns to dust.)
 */
function useLeaving(deck: Task[], queue: Task[]) {
  const [leaving, setLeaving] = useState<Task | null>(null);
  const shown = useRef<Task | undefined>(deck[0]);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const top = deck[0];
  const inDeck = deck.map((t) => t.id).join(" ");
  const waiting = queue.map((t) => t.id).join(" ");
  useEffect(() => () => clearTimeout(timer.current), []);
  useEffect(() => {
    const was = shown.current;
    shown.current = top;
    if (!was || was.id === top?.id || inDeck.split(" ").includes(was.id) || !waiting.split(" ").includes(was.id)) return;
    setLeaving(was);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setLeaving(null), 420);
  }, [top, inDeck, waiting]);
  return leaving;
}

function AllDone({ isToday, onExit }: { isToday: boolean; onExit: () => void }) {
  // The dots above have all filled; this only says where things stand.
  return (
    <div className="flex flex-col items-center text-center">
      <p className="text-title-2 font-semibold tracking-[-0.02em]">{isToday ? tr("That was the last one.") : tr("Everything on this day is done.")}</p>
      <p className="mt-1 text-body text-ink-2">{isToday ? tr("Today’s list is finished.") : tr("Nothing is left open here.")}</p>
      <Button onClick={onExit} className="mt-6">
        {tr("Back to the list")}
      </Button>
    </div>
  );
}
