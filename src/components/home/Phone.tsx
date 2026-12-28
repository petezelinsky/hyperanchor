"use client";

import dynamic from "next/dynamic";
import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { SkyMark } from "../sky/SkyMark";
import { speechOf, type Speech } from "./speech";

/** The tasks on the phone, in the reader's language. */
export type PhoneWords = Record<"reply" | "parcel" | "internet" | "plants" | "papers" | "said" | "milk" | "dentist" | "tickets" | "tap" | "book", string> & { parts: string[] };

/** The sky and the voice come in when they are about to be needed. */
const speakScene = () => import("./Speak").then((m) => m.Speak);
const Speak = dynamic(speakScene, { ssr: false });

// ── What it plays ──

/** The parts of the page, from the top down; the phone shows each one as its words come up. */
const DAY = 0;
const SPEAK = 1;
const SPLIT = 2;
const FOCUS = 3;
const HOME = 4;
const AGAIN = 5;

/** The moments (ms) at which each part goes a step on. A finger comes down a little before what it does. */
const stepsOf = (part: number, speech: Speech) =>
  [
    [1500, 1800, 2700],
    [400, 750, 750 + speech.land, 750 + speech.land + 1500, 750 + speech.land + 5200],
    [800, 1100, 2700, 3000, 4300, 4600],
    [250, 2600, 2900, 3700],
    [250, 2700, 4900],
    [250, 2100, 2400],
  ][part];

type Task = { id: string; size?: string; done?: boolean; day?: string; isNew?: boolean; press?: boolean };
const SIZE: Record<string, string> = { reply: "S", parcel: "S", internet: "XS", plants: "S", papers: "XL", milk: "XS", dentist: "S", tickets: "M", tap: "M", book: "XS" };
const PART_SIZE = ["XS", "S", "M", "S"];
const tasks = (ids: string[], more: Partial<Record<string, Partial<Task>>> = {}): Task[] => ids.map((id) => ({ id, size: SIZE[id], ...more[id] }));

/** The day's list at a step of a part. */
function dayAt(part: number, step: number) {
  const day = { date: "Wed, Dec 23", open: [] as Task[], done: tasks(["internet", "plants"]), earlier: null as Task[] | null, press: "", got: 2, of: 5 };
  if (part === DAY) {
    if (step < 3) return { ...day, open: tasks(["reply", "parcel", "internet", "papers"], { internet: { done: step >= 2, press: step === 1 } }), done: tasks(["plants"]), got: step >= 2 ? 2 : 1 };
    return { ...day, open: tasks(["reply", "parcel", "papers"]) };
  }
  if (part === SPEAK) {
    const rest = ["reply", "parcel", "papers"];
    if (step < 3) return { ...day, open: tasks(rest), press: step === 1 ? "speak" : "" };
    const fresh = { isNew: true };
    return { ...day, open: tasks(["milk", "dentist", "tickets", ...rest], { milk: fresh, dentist: { ...fresh, day: "Tomorrow" }, tickets: { ...fresh, day: "Friday" } }), of: 6 };
  }
  if (part === AGAIN) {
    const left = ["papers", "tap", "book"];
    const next = { ...day, date: "Thu, Dec 24", done: [], got: 0 };
    if (step < 3) return { ...next, open: tasks(["dentist"]), earlier: tasks(left, { papers: { day: "Yesterday" }, tap: { day: "Yesterday" }, book: { day: "Mon, Dec 21" } }), press: step === 2 ? "move" : "", of: 1 };
    return { ...next, open: tasks(["dentist", ...left]), of: 4 };
  }
  return { ...day, open: tasks(["papers", "milk", "reply", "parcel"]), of: 6 };
}

/** The big task's parts: only offered, then its own; the first one gets done. */
function partsAt(part: number, step: number) {
  if (part < SPLIT) return { offer: true, open: false, press: "", done: 0 };
  if (part > SPLIT) return { offer: false, open: false, press: "", done: 1 };
  return { offer: step < 4, open: step >= 2, press: ["", "offer", "", "split", "", "part", ""][step], done: step >= 6 ? 1 : 0 };
}

/** What's left on the Home Screen as the day goes by. */
const HOURS = [
  { time: "9:41", left: ["papers", "milk", "reply", "parcel"] },
  { time: "13:05", left: ["papers", "parcel"] },
  { time: "18:30", left: ["papers"] },
];

// ── Signs ──

const Sign = ({ d, size = 16, line = 1.5, children }: { d?: string; size?: number; line?: number; children?: React.ReactNode }) => (
  <svg width={size} height={size} viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth={(line * 16) / size} strokeLinecap="round" strokeLinejoin="round">
    {d ? <path d={d} /> : children}
  </svg>
);
const CHEVRON = { left: "M10 3.5 5.5 8l4.5 4.5", right: "M6 3.5 10.5 8 6 12.5", down: "M3.5 6 8 10.5 12.5 6" };
const PLUS = "M8 3v10M3 8h10";
const TO = "M3 8h10M9 4l4 4-4 4";
const FOCUS_SIGN = "M2.5 5.75v-2a1.25 1.25 0 0 1 1.25-1.25h2M10.25 2.5h2a1.25 1.25 0 0 1 1.25 1.25v2M13.500 10.25v2a1.25 1.25 0 0 1-1.25 1.25h-2M5.75 13.500h-2a1.25 1.25 0 0 1-1.250-1.250v-2M5.500 8h5";
const SPARK = "M8 2.200c.5 3.400 2.400 5.300 5.800 5.800-3.400.5-5.300 2.400-5.800 5.800-.5-3.400-2.400-5.300-5.800-5.800C5.600 7.500 7.500 5.600 8 2.200Z";

/** A finger, for the moment it touches something. */
const Finger = ({ on }: { on: boolean }) => (on ? <i className="hp-finger" /> : null);

/** A task's circle: its parts drawn round it, filled and ticked once done. */
const Circle = ({ done = false, part = 0, dashed = false, size = 18 }: { done?: boolean; part?: number; dashed?: boolean; size?: number }) => (
  <svg className="hp-circle" data-done={done} width={size} height={size} viewBox="0 0 18 18" fill="none" strokeWidth={(1.5 * 18) / size} strokeLinecap="round" strokeLinejoin="round">
    <circle className="r" cx="9" cy="9" r="8.200" strokeDasharray={dashed ? "2.600 2.600" : undefined} />
    <circle className="a" cx="9" cy="9" r="8.200" pathLength="100" strokeDasharray={`${part * 100} 100`} transform="rotate(-90 9 9)" />
    <circle className="f" cx="9" cy="9" r="9" />
    <path className="k" d="M5.300 9.300 7.900 11.800 12.700 6.500" />
  </svg>
);

const Round = ({ children, className = "" }: { children: React.ReactNode; className?: string }) => <span className={`hp-round ${className}`}>{children}</span>;

// ── The app's page ──

function Day({ part, step, words, look }: { part: number; step: number; words: PhoneWords; look: Look }) {
  const day = dayAt(part, step);
  const parts = partsAt(part, step);
  const list = useRef<HTMLDivElement>(null);
  // (under Speak's screen the list takes its new shape unseen)
  useRowsMove(list, look, [day.open, day.earlier ?? [], day.done].map((l) => l.map((t) => t.id).join()).join("|"), part === SPEAK && step >= 2);
  const name = (id: string) => words[id as "reply"];
  const row = (t: Task, earlier = false) => {
    const split = t.id === "papers" && !earlier;
    return (
      <li key={t.id} data-id={t.id} data-new={t.isNew ? "" : undefined} data-done={t.done || undefined} className={`hp-row ${earlier ? "hp-was" : ""}`}>
        <div className="hp-line">
          <span className="hp-box">
            <Circle done={t.done} part={split || (t.id === "papers" && part > SPLIT) ? parts.done / 4 : 0} />
            <Finger on={!!t.press} />
          </span>
          <span className="hp-name">
            <span data-title="">{name(t.id)}</span>
            {earlier && <small>{t.day}</small>}
          </span>
          {split && (
            <span className="hp-chip" data-offer={parts.offer || undefined}>
              {parts.offer ? (
                <>
                  <Sign d={SPARK} size={14} line={1.2} />
                  Split into 4
                </>
              ) : (
                <>
                  {parts.done} of 4
                  <Sign d={CHEVRON[parts.open ? "down" : "right"]} size={11} line={1.3} />
                </>
              )}
              <Finger on={parts.press === "offer"} />
            </span>
          )}
          <span className="hp-gap" />
          {!earlier && t.day && (
            <span data-day="" className="hp-when">
              {t.day}
            </span>
          )}
          {earlier ? (
            <span className="hp-bring">
              Today
              <Sign d={TO} size={13} line={1.3} />
            </span>
          ) : (
            <span className="hp-size">{t.size}</span>
          )}
        </div>
        {split && part === SPLIT && (
          <div className="hp-parts" data-open={parts.open}>
            <div>
              {words.parts.map((p, i) => (
                <div key={i} className="hp-part" data-done={i < parts.done || undefined}>
                  <span className="hp-box">
                    <Circle size={16} dashed={parts.offer} done={i < parts.done} />
                    <Finger on={parts.press === "part" && i === 0} />
                  </span>
                  <span className="hp-name">{p}</span>
                  <span className="hp-size">{PART_SIZE[i]}</span>
                </div>
              ))}
              <div className="hp-answer" data-open={parts.offer}>
                <div>
                  <span className="hp-pill hp-black hp-small" data-press={parts.press === "split"}>
                    Split
                    <Finger on={parts.press === "split"} />
                  </span>
                  <span className="hp-small">Keep as one</span>
                </div>
              </div>
            </div>
          </div>
        )}
      </li>
    );
  };
  return (
    <div className="hp-day" data-first={part === DAY || undefined}>
      <div className="hp-top">
        <Round className="hp-menu">
          <i />
        </Round>
        <span className="hp-switch">
          <b>Day</b>
          <span>Week</span>
          <span>Month</span>
        </span>
      </div>
      <div className="hp-date">
        <span className="hp-arrows">
          <Sign d={CHEVRON.left} size={18} />
          <Sign d={CHEVRON.right} size={18} />
        </span>
        <b>Today</b>
        <span>{day.date}</span>
        <span className="hp-ring">
          <svg width="14" height="14" viewBox="0 0 14 14" fill="none" strokeWidth="2.400">
            <circle cx="7" cy="7" r="5.700" className="r" />
            <circle cx="7" cy="7" r="5.700" className="a" pathLength="100" strokeDasharray={`${(day.got / day.of) * 100} 100`} transform="rotate(-90 7 7)" />
          </svg>
          {day.got}/{day.of}
        </span>
      </div>
      <div ref={list} className="hp-list">
        <ul>{day.open.map((t) => row(t))}</ul>
        {day.earlier && (
          <>
            <div data-id="earlier" className="hp-group">
              <span className="hp-sign">
                <Sign d={CHEVRON.down} size={11} line={1.3} />
              </span>
              From earlier days
              <span className="hp-move">
                Move all to today
                <Sign d={TO} size={13} line={1.3} />
                <Finger on={day.press === "move"} />
              </span>
            </div>
            <ul>{day.earlier.map((t) => row(t, true))}</ul>
          </>
        )}
        {day.done.length > 0 && (
          <>
            <div data-id="done" className="hp-group">
              <span className="hp-sign">
                <Sign d={CHEVRON.down} size={11} line={1.3} />
              </span>
              Done
              <span>{day.done.length}</span>
            </div>
            <ul>{day.done.map((t) => row({ ...t, done: true }))}</ul>
          </>
        )}
      </div>
      <div className="hp-bar">
        <div className="hp-toast" data-on={part === SPEAK && step === 4}>
          Added 3 tasks
          <b>Undo</b>
        </div>
        <Round>
          <Sign d={FOCUS_SIGN} size={20} />
        </Round>
        <span className="hp-field">
          <Sign d={PLUS} size={18} />
          New task
        </span>
        <Round>
          <SkyMark size={24} />
          <Finger on={day.press === "speak"} />
        </Round>
      </div>
    </div>
  );
}

/** What looks at where everything on the phone stands, right before it plays on. */
type Look = React.RefObject<Set<() => void>>;

/** The rows of a list, and where each one is, in the phone's own px (how large the page shows it makes no difference). */
const placesIn = (list: HTMLElement | null) => new Map([...(list?.querySelectorAll<HTMLElement>("[data-id]") ?? [])].map((el) => [el.dataset.id!, { el, y: el.offsetTop }]));

/**
 * When the list has another `order`, a row that stands elsewhere now goes there from the place it had, and one that is
 * new comes in where it stands. (What opens inside a row moves the ones under it by itself.)
 */
function useRowsMove(list: React.RefObject<HTMLDivElement | null>, look: Look, order: string, unseen = false) {
  const was = useRef<ReturnType<typeof placesIn>>(null);
  useEffect(() => {
    const all = look.current;
    const see = () => void (was.current = placesIn(list.current));
    all.add(see);
    return () => void all.delete(see);
  }, [look, list]);
  useLayoutEffect(() => {
    const before = was.current;
    was.current = null;
    if (!before || unseen || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    for (const [id, { el, y }] of placesIn(list.current)) {
      const from = before.get(id);
      if (!from) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 280, easing: "ease-out" });
      else if (Math.abs(from.y - y) > 0.5) el.animate([{ transform: `translateY(${from.y - y}px)` }, { transform: "none" }], { duration: 480, easing: "cubic-bezier(.3,1.1,.4,1)" });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- it is the order that moves them
  }, [order]);
}

// ── Focus: one task on the whole screen ──

function Focus({ on, step, words }: { on: boolean; step: number; words: PhoneWords }) {
  const deck = [words.reply, words.parcel, words.milk, words.parts[1]];
  const gone = on && step >= 4 ? 1 : 0;
  const [left, setLeft] = useState(25 * 60);
  useEffect(() => {
    if (!on) return;
    setLeft(25 * 60);
    const id = setInterval(() => setLeft((s) => s - 1), 1000);
    return () => clearInterval(id);
  }, [on]);
  return (
    <div className="hp-focus" data-on={on}>
      <Round className="hp-x">
        <Sign d="M4 4l8 8M12 4l-8 8" size={18} line={1.600} />
      </Round>
      <div className="hp-where">
        <i style={{ "--k": (2 + gone) / 6 } as React.CSSProperties} />
        {3 + gone} of 6
      </div>
      <div className="hp-deck">
        {deck.map((title, i) => (
          <div key={title} className="hp-card" data-at={i - gone}>
            <Circle size={24} done={i === 0 && on && step >= 3} />
            <span data-struck={(i === 0 && on && step >= 3) || undefined}>{title}</span>
            {i === gone && (
              <svg className="hp-edge" aria-hidden="true">
                <rect x="1" y="1" rx="23" ry="23" pathLength="100" />
              </svg>
            )}
          </div>
        ))}
      </div>
      <div className="hp-timer">
        <span className="hp-tape">
          <i />
        </span>
        {String(Math.floor(left / 60)).padStart(2, "0")}:{String(left % 60).padStart(2, "0")}
        <Sign d={CHEVRON.down} size={14} line={1.300} />
      </div>
      <div className="hp-two hp-wide">
        <span className="hp-pill">Later</span>
        <span className="hp-pill hp-black" data-press={on && step === 2}>
          <Sign d="M3.500 8.400 6.600 11.400 12.500 5" size={15} line={1.800} />
          Done
          <Finger on={on && step === 2} />
        </span>
      </div>
      <div className="hp-jot">
        <Sign d={PLUS} size={16} line={1.300} />
        Jot something down for later
      </div>
    </div>
  );
}

// ── The Home Screen: the number on the icon, and the widget ──

function Home({ hour, words, look }: { hour: (typeof HOURS)[number]; words: PhoneWords; look: Look }) {
  const list = useRef<HTMLDivElement>(null);
  useRowsMove(list, look, hour.left.join());
  const blank = (n: number) => Array.from({ length: n }, (_, i) => <i key={i} />);
  return (
    <div className="hp-home">
      <div className="hp-widget">
        <div>
          <b>
            Today
            <svg width="18" height="18" viewBox="0 0 18 18" fill="none" strokeWidth="2.500">
              <circle cx="9" cy="9" r="7.500" className="r" />
              <circle cx="9" cy="9" r="7.500" className="a" pathLength="100" strokeDasharray={`${((6 - hour.left.length) / 6) * 100} 100`} transform="rotate(-90 9 9)" />
            </svg>
          </b>
          <span>{6 - hour.left.length} of 6 done</span>
        </div>
        <div ref={list}>
          {hour.left.map((id) => (
            <p key={id} data-id={id}>
              <i />
              {words[id as "reply"]}
            </p>
          ))}
        </div>
      </div>
      <div className="hp-icons">
        <span className="hp-icon">
          {/* The app's own icon (app/icon.svg). */}
          <svg viewBox="-14 0 208 208" fill="currentColor">
            <path d="M0 0L48 0L48 56L58 56A58 58 0 0 1 113.43 96.94A10 10 0 0 0 132.99 94L132.99 56L180.99 56L180.99 208L132.99 208L132.99 152L122.99 152A58 58 0 0 1 67.56 111.06A10 10 0 0 0 48 114L48 152L0 152Z" />
          </svg>
          <b key={hour.left.length}>{hour.left.length}</b>
          <small>Hyperanchor</small>
        </span>
        {blank(11)}
      </div>
      <div className="hp-dock">{blank(4)}</div>
    </div>
  );
}

// ── The phone ──

/** Whether less motion is asked for: then every part stands as it ends. */
function useStill() {
  const [still, setStill] = useState(false);
  useEffect(() => {
    const mq = window.matchMedia("(prefers-reduced-motion: reduce)");
    const update = () => setStill(mq.matches);
    update();
    mq.addEventListener("change", update);
    return () => mq.removeEventListener("change", update);
  }, []);
  return still;
}

/** Whether the words stand beside the phone (home.css), and not above it. */
const beside = () => window.matchMedia("(width >= 64rem)").matches;

/**
 * The part of the page being read: beside the phone (computers) the words that have come into the middle of the window,
 * above it (phones) those that have come out from behind it. A part only passed on the way to another isn't played.
 */
function usePart(look: Look) {
  const [part, setPart] = useState(DAY);
  useEffect(() => {
    const copies = [...document.querySelectorAll<HTMLElement>("[data-beat] > [data-copy]")];
    let raf = 0;
    let settle = 0;
    const read = () => {
      raf = 0;
      const aside = beside();
      const edge = aside ? window.innerHeight * 0.7 : (document.querySelector(".hp-phone")?.getBoundingClientRect().top ?? 0) - 24;
      let on = DAY;
      copies.forEach((el, i) => {
        const { top, height } = el.getBoundingClientRect();
        if ((aside ? top + height / 2 : top) < edge) on = i;
      });
      clearTimeout(settle);
      settle = window.setTimeout(() => {
        look.current.forEach((see) => see());
        setPart(on);
      }, 90);
    };
    const ask = () => void (raf ||= requestAnimationFrame(read));
    read();
    window.addEventListener("scroll", ask, { passive: true });
    window.addEventListener("resize", ask);
    return () => {
      cancelAnimationFrame(raf);
      clearTimeout(settle);
      window.removeEventListener("scroll", ask);
      window.removeEventListener("resize", ask);
    };
  }, [look]);
  return part;
}

/** How far a part has played: from its beginning each time it comes up. */
function useStep(part: number, times: number[], still: boolean, look: Look) {
  const [at, setAt] = useState({ part: DAY, step: 0 });
  useEffect(() => {
    if (still) return;
    setAt({ part, step: 0 });
    const timers = times.map((ms, i) =>
      setTimeout(() => {
        look.current.forEach((see) => see());
        setAt({ part, step: i + 1 });
      }, ms),
    );
    return () => timers.forEach(clearTimeout);
    // (the times are the part's own)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [part, still]);
  if (still) return times.length;
  return at.part === part ? at.step : 0;
}

/**
 * The phone that stands still while the page goes by: an iPhone drawn in the page's own ink, with the app on it (the iOS
 * app's Day, Speak, Focus, its icon and its widget). It plays the part of the page that is being read, once, and stands
 * as that ends. Nothing on it can be pressed: to a screen reader it is a picture, for the words say it all.
 */
export function Phone({ words, label }: { words: PhoneWords; label: string }) {
  const look = useRef(new Set<() => void>());
  const part = usePart(look);
  const still = useStill();
  const speech = useMemo(() => speechOf(words.said), [words.said]);
  const step = useStep(part, stepsOf(part, speech), still, look);
  // The spoken part is asked for while the first one is read.
  useEffect(() => {
    const id = setTimeout(speakScene, 1200);
    return () => clearTimeout(id);
  }, []);
  // On the Home Screen the hours go by; from there the app opens again on the next day.
  const next = part === AGAIN && step >= 1;
  const hour = HOURS[part === HOME ? Math.max(0, step - 1) : part === AGAIN ? 2 : 0];
  const speaks = part === SPEAK && step >= 2 && !still;
  return (
    <div className="hp-phone" role="img" aria-label={label}>
      <div className="hp-case" aria-hidden="true" inert>
        <div className="hp-screen">
          <Home hour={hour} words={words} look={look} />
          <div className="hp-app" data-away={(part === HOME && step >= 1) || (part === AGAIN && !next) || undefined}>
            <Day part={part} step={step} words={words} look={look} />
            {speaks && <Speak speech={speech} landed={step >= 3} />}
            <Focus on={part === FOCUS && step >= 1} step={step} words={words} />
          </div>
          <div className="hp-status">
            <b>{next ? HOURS[0].time : hour.time}</b>
            <i />
            <svg width="78" height="13" viewBox="0 0 78 13" fill="currentColor">
              <rect x="0" y="8" width="3.200" height="4.500" rx=".9" />
              <rect x="5" y="5.600" width="3.200" height="6.900" rx=".9" />
              <rect x="10" y="3" width="3.200" height="9.500" rx=".9" />
              <rect x="15" y=".4" width="3.200" height="12.100" rx=".9" />
              <path d="M32.500 2.600c2.400 0 4.600.9 6.300 2.500l1.100-1.200A10.600 10.600 0 0 0 32.500 1a10.600 10.600 0 0 0-7.400 2.900l1.100 1.200a9.100 9.100 0 0 1 6.300-2.500Zm0 3.700c1.400 0 2.700.5 3.700 1.500l1.100-1.200a7 7 0 0 0-9.600 0l1.100 1.200c1-1 2.300-1.500 3.700-1.500Zm0 6.200 2.300-2.500a3.400 3.400 0 0 0-4.600 0Z" />
              <rect x="47.500" y=".9" width="24" height="11.200" rx="3.400" fill="none" stroke="currentColor" strokeOpacity=".4" />
              <rect x="49" y="2.400" width="21" height="8.200" rx="2.100" />
              <path d="M73 4.600v3.800c.8-.3 1.300-1 1.300-1.900s-.5-1.600-1.300-1.900Z" opacity=".45" />
            </svg>
          </div>
          <span className="hp-line-home" />
        </div>
      </div>
    </div>
  );
}
