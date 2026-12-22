"use client";

import dynamic from "next/dynamic";
import { startTransition, useEffect, useRef, useState, type CSSProperties, type SyntheticEvent } from "react";
import { PauseIcon, PlayIcon } from "../icons";
import { holdWords } from "./RotatingWord";
import type { SceneName } from "./Scene";
import { ROAD, SIZING, SPEAK, STEP, WEEK } from "./scenes";

/**
 * The scenes come in a chunk of their own, with Speak's sky and their styles (landing.css), which only the sign-in
 * page asks for: the app, drawn at the same address once signed in, never loads them. The server draws the first scene
 * with it and names the chunk in the page's head, so it comes in beside the page's own code. No Suspense boundary
 * (`loading`) around it: React would send a scene that big after the page, behind a script, and a browser that runs no
 * scripts would never show it. If the chunk can't be had, the slides go on with their words alone, and so does the page.
 */
const Scene = dynamic(() => import("./Scene").then((m) => m.Scene, () => () => null));

/** A scene's box: the page's own, so nothing moves when the scene comes in. */
const BOX = "wl-scene relative flex h-[380px] w-full items-center text-left @container/wl-scene";
const SLIDE = "wl-slide flex w-full max-w-[440px] flex-col items-center text-center [grid-area:1/1]";

// Each scene is drawn from its own clock `t` (ms since it began; see scenes.ts), so it can be replayed, frozen where it
// is, or shown finished (reduced motion) just by choosing `t`. `card`: it stands on the stage's card (.wl-sheet).
const SLIDES: { scene: SceneName; name: string; title: string; text: string; ms: number; card: boolean }[] = [
  { scene: "speak", name: "Speak", title: "Say your day out loud", text: "Speak for a minute. What you say goes into your list as tasks, each one for its own day.", ms: SPEAK.end, card: false },
  { scene: "sizes", name: "Task sizes", title: "A size on every task", text: "Claude reads a new task and guesses how long it will take. One tap changes it.", ms: SIZING.end, card: true },
  { scene: "road", name: "Roadmap", title: "One road to every goal", text: "Your next step is right in front of you, your goals are up the road. Where the plan runs out, Claude suggests what to do.", ms: ROAD.end, card: true },
  { scene: "week", name: "Analytics", title: "See how the week went", text: "What got done, how much effort it took, and a short summary written by Claude.", ms: WEEK.end, card: true },
];
const finished = (i: number) => SLIDES[i].ms - STEP;
/** Where the first scene waits, listening, until the showcase is looked at (at first a phone shows only its top). */
const WAIT = SPEAK.listen + 2 * STEP;
/** Scenes that gave way are dropped once they have surely left (their way out takes 220 ms, landing.css). */
const LEAVE = 600;
/** The scenes are asked for this long after the page began to arrive (ms): once what is beside them is all but there. */
const ARRIVED = 350;
const REDUCED = "(prefers-reduced-motion: reduce)";

/** One showing of a scene: its slide, the moment it is at, which showing it is (it starts afresh each time), and the
 *  card it stands on, called after the first showing on it (0: on no card). */
type Showing = { slide: number; t: number; run: number; sheet: number };
/** The scene on show, and those that gave way, each at the moment it left at, while they go (more than one only when
 *  dots are picked faster than a scene leaves). */
type Clock = { on: Showing; gone: Showing[] };

/**
 * What the server draws: the first scene, finished. It is what a person who asked for less motion sees from the start,
 * as does anyone whose browser runs no scripts; anyone else sees the scene play from its beginning once the scenes are
 * in, and until then its place stays empty (landing.css).
 */
const STAND_IN: Clock = { on: { slide: 0, t: finished(0), run: 0, sheet: 0 }, gone: [] };

/** Shows slide `i` from its moment `t`; the scene on show gives way to it. A card stays for the next scene that needs one. */
function turnTo({ on, gone }: Clock, i: number, t = 0): Clock {
  const run = on.run + 1;
  return { on: { slide: i, t, run, sheet: SLIDES[i].card ? on.sheet || run : 0 }, gone: [...gone, on] };
}

/** The scene on show as it starts out: from its beginning, or finished (reduced motion). */
function afresh(c: Clock, still: boolean): Clock {
  const t = still ? finished(c.on.slide) : 0;
  return t === c.on.t && !c.gone.length ? c : { ...turnTo(c, c.on.slide, t), gone: [] };
}

/** `ms` later: the scene goes on, and at its end the next one comes; a held one plays again. */
function later(c: Clock, ms: number, held: boolean): Clock {
  const t = c.on.t + ms;
  if (t < SLIDES[c.on.slide].ms) return { ...c, on: { ...c.on, t } };
  return turnTo(c, held ? c.on.slide : (c.on.slide + 1) % SLIDES.length);
}

/**
 * The sign-in page's showcase: four scenes from the app's pages (Speak, task sizes, the Roadmap, Analytics), one at a
 * time on the app's canvas, the pictures alone (each one's caption is for screen readers). It moves on by itself and
 * holds a scene (it plays again) while keyboard focus is in it; the dots pick a scene, the button beside them pauses all
 * motion on the page and lets it go on. With reduced motion every scene is shown finished and only changes when asked.
 * It plays only while it is looked at: where only its top shows, the first scene stands listening until the rest comes
 * into view.
 */
export function Showcase() {
  const [clock, setClock] = useState(STAND_IN);
  // Until the scenes are in, the showcase stands as the server drew it.
  const [scenesIn, setScenesIn] = useState(false);
  const [still, setStill] = useState(true);
  const [paused, setPaused] = useState(false);
  const [held, setHeld] = useState(false);
  const [onScreen, setOnScreen] = useState(false);
  const [watched, setWatched] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const eye = useRef<HTMLSpanElement>(null);
  const dots = useRef<HTMLDivElement>(null);
  const { on, gone } = clock;
  const { slide } = on;

  // Once the scenes are in: with reduced motion each stands finished, otherwise the one on show plays from its start.
  const start = (reduced: boolean) => {
    setStill(reduced);
    setClock((c) => afresh(c, reduced));
  };

  // The scenes are asked for once the page has come alive, which never waits for them (see the scene's box below), and
  // has all but arrived: the dots' own way in, which began with the page's, tells how far along that is. They come in as
  // they start, in one go: the finished scene is never seen to jump back, nor is a sky drawn only to be drawn again.
  useEffect(() => {
    const [arrival] = dots.current?.getAnimations() ?? [];
    const at = arrival ? Number(arrival.currentTime) : ARRIVED;
    const come = () =>
      startTransition(() => {
        setScenesIn(true);
        start(window.matchMedia(REDUCED).matches);
      });
    const id = setTimeout(come, Math.max(0, ARRIVED - at));
    return () => clearTimeout(id);
  }, []);
  useEffect(() => {
    if (!scenesIn) return;
    const mq = window.matchMedia(REDUCED);
    const sync = () => start(mq.matches);
    sync();
    mq.addEventListener("change", sync);
    return () => mq.removeEventListener("change", sync);
  }, [scenesIn]);

  // It plays only while it is on screen in a tab that is shown (a tab opened in the background starts out hidden), and
  // looked at: `eye` marks the height in the panel that has to be in view, under the first scene's words.
  useEffect(() => {
    const el = ref.current;
    const mark = eye.current;
    if (!el || !mark) return;
    const seen = new Map<Element, boolean>();
    const sync = () => {
      setOnScreen(seen.get(el) !== false && !document.hidden);
      setWatched(seen.get(mark) !== false);
    };
    const io = new IntersectionObserver((entries) => {
      for (const e of entries) seen.set(e.target, e.isIntersecting);
      sync();
    });
    io.observe(el);
    io.observe(mark);
    document.addEventListener("visibilitychange", sync);
    sync();
    return () => {
      io.disconnect();
      document.removeEventListener("visibilitychange", sync);
    };
  }, []);

  // Paused also stops the scenes' loops (`data-motion`, see globals.css) and the headline's turning word.
  useEffect(() => {
    if (!paused) return;
    const root = document.documentElement;
    root.dataset.motion = "paused";
    const letGo = holdWords();
    return () => {
      delete root.dataset.motion;
      letGo();
    };
  }, [paused]);

  // The clock keeps real time, as the moves inside the scenes do; a moment the browser was busy is not jumped over.
  const playing = !still && !paused && onScreen && (watched || (slide === 0 && on.t < WAIT));
  useEffect(() => {
    if (!playing) return;
    let last = performance.now();
    const id = setInterval(() => {
      const now = performance.now();
      const ms = Math.min(now - last, 4 * STEP);
      last = now;
      setClock((c) => later(c, ms, held));
    }, STEP);
    return () => clearInterval(id);
  }, [playing, held]);

  useEffect(() => {
    if (!gone.length) return;
    const id = setTimeout(() => setClock((c) => (c.gone === gone ? { ...c, gone: [] } : c)), LEAVE);
    return () => clearTimeout(id);
  }, [gone]);

  // Without autoplay (paused, reduced motion) a chosen scene is shown finished.
  const pick = (i: number) =>
    setClock((c) => (i === c.on.slide ? c : still ? { ...turnTo(c, i, finished(i)), gone: [] } : turnTo(c, i, paused ? finished(i) : 0)));
  // Pausing freezes the scene where it is, and playing goes on from there; one that stands finished plays from its start.
  const togglePause = () => {
    if (paused) setClock((c) => (c.on.t < finished(c.on.slide) ? c : turnTo(c, c.on.slide)));
    setPaused(!paused);
    setHeld(false);
  };
  // Keyboard focus holds the scene on show, so it doesn't move on while someone finds their way round it; a click
  // doesn't (browsers outside macOS focus a clicked button, but show it only for the keyboard: :focus-visible).
  const hold = (e: SyntheticEvent) => setHeld(e.target instanceof Element && e.target.matches(":focus-visible"));
  const rotating = !still && !paused && !held;
  // The dot's time runs evenly from tick to tick; one that plays again runs back first, a new one starts at its start.
  const flowing = on.t > 0 || gone.at(-1)?.slide === slide;

  const showings = [...gone, on];
  // The cards they stand on: one stays while a scene on it gives way to another.
  const sheets = [...new Set(showings.map((s) => s.sheet))].filter(Boolean);

  return (
    <div
      ref={ref}
      role="region"
      aria-roledescription="carousel"
      aria-label="What Hyperanchor does"
      data-stand-in={!scenesIn || undefined}
      onFocus={hold}
      onKeyDown={() => setHeld(true)}
      onBlur={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget)) setHeld(false);
      }}
      className="@container relative isolate flex min-h-[640px] min-w-0 flex-1 flex-col overflow-hidden rounded-card bg-canvas px-3 pt-12 pb-20 min-[360px]:px-5 sm:px-8 lg:min-h-[560px] lg:pt-16 lg:pb-24"
    >
      {/* On big screens the scenes grow with the panel instead of floating small in it. */}
      <div
        aria-live={rotating ? "off" : "polite"}
        className="relative grid flex-1 grid-cols-1 grid-rows-[minmax(0,1fr)] place-items-center @[52rem]:scale-[1.12] @[64rem]:scale-[1.25]"
      >
        <span ref={eye} aria-hidden="true" className="pointer-events-none absolute top-1/2 left-1/2 translate-y-[122px]" />
        {sheets.map((sheet) => (
          <div key={`sheet-${sheet}`} aria-hidden="true" data-st={sheet === on.sheet ? "in" : "out"} className={`${SLIDE} pointer-events-none`}>
            <div className={BOX}>
              <div className="wl-sheet" />
            </div>
          </div>
        ))}
        {showings.map((shown) => {
          const { scene } = SLIDES[shown.slide];
          const leaving = shown !== on;
          return (
            <div
              key={shown.run}
              aria-hidden="true"
              data-scene={scene}
              data-st={leaving ? "out" : "in"}
              className={`${SLIDE} ${leaving ? "pointer-events-none" : ""}`}
            >
              {/* The server draws the scene here, and so does the browser once the scenes are in. Until then the box
                  keeps what the server drew: React leaves the inside of an element given its HTML as it is, so the
                  page comes alive without the scenes. They then draw the box afresh, in a transition, so the drawn
                  scene stays until they can. */}
              {scenesIn || typeof window === "undefined" ? (
                <div key="scene" inert className={BOX}>
                  <Scene name={scene} t={shown.t} paused={paused} leaving={leaving} />
                </div>
              ) : (
                <div inert className={BOX} dangerouslySetInnerHTML={{ __html: "" }} suppressHydrationWarning />
              )}
            </div>
          );
        })}
        {/* The pictures alone: the caption is for screen readers, which say it once, also when the scene plays again. */}
        <div key={`caption-${slide}`} role="group" aria-roledescription="slide" aria-label={`${slide + 1} of ${SLIDES.length}`} className="sr-only">
          <h2>{SLIDES[slide].title}</h2>
          <p>{SLIDES[slide].text}</p>
        </div>
      </div>

      {/* A dot answers a finger above and below it; on a touch screen it is a finger wide too (in the narrowest panel the
          pause button moves out a little to leave the last one its width). Without scripts there is nothing for the
          dots or the pause button to do, and with reduced motion nothing to pause. */}
      <div
        ref={dots}
        className="absolute inset-x-0 bottom-7 flex justify-center gap-0.5 motion-safe:animate-[fade_var(--duration-data)_var(--ease-out)_350ms_both] noscript:hidden lg:bottom-8"
      >
        {SLIDES.map((s, i) => {
          const current = i === slide;
          // (a dot that is left goes with the time its scene had come to)
          const last = showings.findLast((shown) => shown.slide === i);
          return (
            <button
              key={s.name}
              type="button"
              onClick={() => pick(i)}
              aria-label={`Show slide ${i + 1} of ${SLIDES.length}: ${s.name}`}
              aria-current={current || undefined}
              className="group/dot relative flex h-6 items-center rounded-full px-1 before:absolute before:inset-x-0 before:-inset-y-2.5 before:content-[''] pointer-coarse:px-[19px]"
            >
              <span
                className={`relative block h-1.5 overflow-hidden rounded-full transition-[width,background-color] duration-(--duration-base) ease-out ${current ? "w-7 bg-ink-4 forced-colors:bg-[GrayText]" : "w-1.5 bg-ink-3 group-hover/dot:bg-ink forced-colors:bg-[CanvasText]"}`}
              >
                {/* The scene's time: the dot grows along its track as the scene plays (again while it is held) and stops
                    when paused. */}
                <span
                  className={`wl-time absolute inset-0 rounded-full bg-ink forced-colors:bg-[CanvasText] [transform:translateX(calc((var(--p)_-_1)*(100%_-_6px)))] ${current ? `opacity-100 ${flowing ? "[transition:opacity_160ms,transform_100ms_linear]" : "[transition:opacity_160ms]"}` : "opacity-0 [transition:opacity_240ms]"}`}
                  style={{ "--p": last ? Math.min(1, last.t / finished(i)) : 1 } as CSSProperties}
                />
              </span>
            </button>
          );
        })}
      </div>
      <button
        type="button"
        onClick={togglePause}
        aria-label={paused ? "Play the slideshow" : "Pause the slideshow"}
        className="tap absolute right-4 bottom-7 grid size-6 animate-[fade_var(--duration-data)_var(--ease-out)_350ms_both] place-items-center rounded-full text-ink-3 transition-colors hover:text-ink motion-reduce:hidden noscript:hidden @max-[19rem]:right-3 sm:right-6 lg:bottom-8"
      >
        {[PauseIcon, PlayIcon].map((Icon, i) => (
          <Icon
            key={i}
            size={11}
            className={`transition-[opacity,scale] duration-(--duration-fast) ease-out [grid-area:1/1] ${paused === (i === 1) ? "" : "scale-60 opacity-0"}`}
          />
        ))}
      </button>
    </div>
  );
}
