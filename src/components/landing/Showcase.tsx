"use client";

import { useEffect, useRef, useState } from "react";
import { PauseIcon, PlayIcon } from "../icons";
import "./landing.css";
import { RoadScene } from "./RoadScene";
import { ROAD, SIZING, SPEAK, STEP, WEEK } from "./scenes";
import { SpeakScene } from "./SpeakScene";
import { TasksScene } from "./TasksScene";
import { WeekScene } from "./WeekScene";

// Each scene is drawn from its own clock `t` (ms since it began; see scenes.ts), so it can be replayed, frozen where it
// is, or shown finished (reduced motion) just by choosing `t`.
const SLIDES = [
  { name: "Speak", title: "Say your day out loud", text: "Speak for a minute. Your words become tasks, each one on its own day.", ms: SPEAK.end, Scene: SpeakScene },
  { name: "Task sizes", title: "A size on every task", text: "Claude reads a new task and guesses how long it will take. One tap changes it.", ms: SIZING.end, Scene: TasksScene },
  { name: "Roadmap", title: "One road to every goal", text: "Every goal has its lane on one map. Where the plan runs out, Claude suggests the next steps.", ms: ROAD.end, Scene: RoadScene },
  { name: "Analytics", title: "See how the week went", text: "What got done, how much effort it took, and a short summary written by Claude.", ms: WEEK.end, Scene: WeekScene },
];
const finished = (i: number) => SLIDES[i].ms - STEP;

/**
 * The slide on show and its moment; `run` tells one showing of a scene from the next (a scene starts afresh each time).
 * The slide fading out keeps the moment it left at.
 */
type Clock = { slide: number; t: number; run: number; prev: number; prevAt: number; prevRun: number; fade: number };

/**
 * The sign-in page's showcase: four scenes from the app's pages (Speak, task sizes, the Roadmap, Analytics), one at a
 * time on the app's canvas, each with a caption. It moves on by itself and holds a scene (it plays again) while focus is
 * inside it; the dots pick a scene, the button beside them pauses all motion on the page. With reduced motion every
 * scene is shown finished and only changes when asked. It plays only while it can be seen.
 */
export function Showcase() {
  const [clock, setClock] = useState<Clock>({ slide: 0, t: 0, run: 0, prev: -1, prevAt: 0, prevRun: 0, fade: 0 });
  const [still, setStill] = useState(false);
  const [paused, setPaused] = useState(false);
  const [held, setHeld] = useState(false);
  const [onScreen, setOnScreen] = useState(true);
  const ref = useRef<HTMLDivElement>(null);
  const { slide, t, run, prev, prevAt, prevRun } = clock;

  useEffect(() => {
    const mq = window.matchMedia("(prefers-reduced-motion: reduce)");
    const sync = () => {
      setStill(mq.matches);
      if (mq.matches) setClock((c) => ({ ...c, t: finished(c.slide), run: c.run + 1, prev: -1 }));
    };
    sync();
    mq.addEventListener("change", sync);
    return () => mq.removeEventListener("change", sync);
  }, []);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    let visible = true;
    const sync = () => setOnScreen(visible && !document.hidden);
    const io = new IntersectionObserver(([entry]) => {
      visible = entry.isIntersecting;
      sync();
    });
    io.observe(el);
    document.addEventListener("visibilitychange", sync);
    return () => {
      io.disconnect();
      document.removeEventListener("visibilitychange", sync);
    };
  }, []);

  // Paused also stops the headline's rotating word and the scenes' loops (`data-motion`, see globals.css).
  useEffect(() => {
    const root = document.documentElement;
    if (paused) root.dataset.motion = "paused";
    else delete root.dataset.motion;
    return () => {
      delete root.dataset.motion;
    };
  }, [paused]);

  useEffect(() => {
    if (still || paused || !onScreen) return;
    const id = setInterval(() => {
      setClock((c) => {
        const next = { ...c, t: c.t + STEP };
        // The slide that faded out is dropped once its fade is over.
        if (next.prev >= 0 && (next.fade += STEP) >= 600) Object.assign(next, { prev: -1, fade: 0 });
        if (next.t < SLIDES[c.slide].ms) return next;
        // Held: the scene plays again instead of moving on.
        if (held) return { ...next, t: 0, run: c.run + 1 };
        return { slide: (c.slide + 1) % SLIDES.length, t: 0, run: c.run + 1, prev: c.slide, prevAt: finished(c.slide), prevRun: c.run, fade: 0 };
      });
    }, STEP);
    return () => clearInterval(id);
  }, [still, paused, onScreen, held]);

  // Without autoplay (paused, reduced motion) a chosen scene is shown finished, with no cross-fade.
  const pick = (i: number) =>
    setClock((c) =>
      i === c.slide
        ? c
        : still || paused
          ? { slide: i, t: finished(i), run: c.run + 1, prev: -1, prevAt: 0, prevRun: 0, fade: 0 }
          : { slide: i, t: 0, run: c.run + 1, prev: c.slide, prevAt: c.t, prevRun: c.run, fade: 0 },
    );
  // Pausing freezes the scene where it is; playing again starts it over.
  const togglePause = () => {
    setClock((c) => (paused ? { ...c, t: 0, run: c.run + 1, prev: -1 } : { ...c, prev: -1 }));
    setPaused(!paused);
  };
  const moving = !still && !paused && !held;

  return (
    <div
      ref={ref}
      role="region"
      aria-roledescription="carousel"
      aria-label="What Hyperanchor does"
      onFocus={() => setHeld(true)}
      onBlur={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget)) setHeld(false);
      }}
      className="@container relative isolate flex min-h-[640px] min-w-0 flex-1 flex-col overflow-hidden rounded-card bg-canvas px-5 pt-12 pb-20 sm:px-8 lg:min-h-[620px] lg:pt-16 lg:pb-24"
    >
      {/* On big screens the scenes grow with the panel instead of floating small in it. */}
      <div
        aria-live={moving ? "off" : "polite"}
        className="grid flex-1 grid-cols-1 grid-rows-[minmax(0,1fr)] place-items-center @[52rem]:scale-[1.12] @[64rem]:scale-[1.25]"
      >
        {(prev >= 0 ? [prev, slide] : [slide]).map((i) => {
          const { title, text, Scene } = SLIDES[i];
          const leaving = i !== slide;
          return (
            <div
              key={i}
              role="group"
              aria-roledescription="slide"
              aria-label={`${i + 1} of ${SLIDES.length}`}
              aria-hidden={leaving || undefined}
              data-st={leaving ? "out" : "in"}
              className={`wl-slide flex w-full max-w-[440px] flex-col items-center text-center [grid-area:1/1] ${leaving ? "pointer-events-none" : ""}`}
            >
              <div key={leaving ? prevRun : run} inert className="wl-scene">
                <Scene t={leaving ? prevAt : t} paused={paused} />
              </div>
              <h2 className="mt-9 font-display text-title-2 font-semibold">{title}</h2>
              {/* Room for the longest caption, so the scenes stand still from one to the next. */}
              <p className="mt-2 min-h-11 max-w-[340px] text-callout text-balance text-ink-2 @max-md:min-h-[66px]">{text}</p>
            </div>
          );
        })}
      </div>

      {/* A dot answers a finger above and below it, never beside it, where its neighbour is. */}
      <div className="absolute inset-x-0 bottom-7 flex justify-center gap-0.5 lg:bottom-8">
        {SLIDES.map((s, i) => (
          <button
            key={s.name}
            type="button"
            onClick={() => pick(i)}
            aria-label={`Show slide ${i + 1} of ${SLIDES.length}: ${s.name}`}
            aria-current={i === slide || undefined}
            className="relative flex h-6 items-center rounded-full px-1 before:absolute before:inset-x-0 before:-inset-y-2.5 before:content-['']"
          >
            <span
              className={`relative block h-1.5 overflow-hidden rounded-full bg-ink-3 transition-[width] duration-(--duration-base) ease-out ${i === slide ? "w-7" : "w-1.5"}`}
            >
              {i === slide && (
                <span
                  className="absolute inset-0 origin-left rounded-full bg-ink transition-transform duration-[50ms] ease-linear"
                  style={{ transform: `scaleX(${moving ? Math.min(1, t / s.ms) : 1})` }}
                />
              )}
            </span>
          </button>
        ))}
      </div>
      {!still && (
        <button
          type="button"
          onClick={togglePause}
          aria-label={paused ? "Play the slideshow" : "Pause the slideshow"}
          className="tap absolute right-4 bottom-7 flex size-6 items-center justify-center rounded-full text-ink-3 transition-colors hover:text-ink sm:right-6 lg:bottom-8"
        >
          {paused ? <PlayIcon size={11} /> : <PauseIcon size={11} />}
        </button>
      )}
    </div>
  );
}
