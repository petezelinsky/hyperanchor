"use client";

import { Fragment, memo, useCallback, useLayoutEffect, useRef, type CSSProperties } from "react";
import { SIZES } from "@/lib/sizes";
import { reducedMotion } from "../motion";
import { SIZE_TAG, sizeTagInk } from "../sizeTagStyle";
import { SKY_BANDS, type SkyEngine, type SkyListen } from "../sky/engine";
import { MURMUR_PACE, murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { buttonClass, Checkbox } from "../ui";
import { fallInto } from "../voice/arrival";
import { FOUND, SAID, SKY_SMALL, SPEAK, STEP, speakAt, THERE } from "./scenes";

/** Speak's round buttons (VoiceScreen): the black one, and the quiet one beside it. */
const PILL = "min-w-[112px] gap-2 px-5";
/** The number of the first word of each line. */
const FIRST = SAID.map((_, j) => SAID.slice(0, j).reduce((n, line) => n + line.length, 0));
const keep = () => {};

/** When each syllable of the words is said (ms): a word is written down a moment after its last one. */
const SYLLABLES = [2, 2, 1, 1, 2, 2, 1, 2, 1, 1, 1, 1, 2].flatMap((count, i) =>
  Array.from({ length: count }, (_, k) => SPEAK.words[i] - 150 - (count - 1 - k) * 140),
);
/** A stretch of the acted-out voice (murmur) whose louder syllables fall on the stressed ones here: slides, den-, next, Mon-. */
const TAKE = 3246;
const voice = new Float32Array(SKY_BANDS);

/** What the sky hears at `t`, never the microphone: the words, a syllable after another, and silence between them. */
function hear(t: number) {
  const k = SYLLABLES.filter((at) => t >= at).length - 1;
  const part = k < 0 ? 1 : ((t - SYLLABLES[k]) / 1000) * MURMUR_PACE;
  return part < 1 ? murmur((TAKE + k + part + 1e-6) / MURMUR_PACE, voice) : null;
}

/**
 * 1 · Speak: the sky opens and hears a day said out loud, lighting up with the words as they are written under it. At
 * the first pause it moves up, smaller, today's list comes into sight, and what was said falls out of the stars into it,
 * a task a phrase, while the talk goes on. The tasks arrive as they do in the app (voice/arrival.ts).
 */
export function SpeakScene({ t, paused }: { t: number; paused: boolean }) {
  // The sky asks once a frame, between the clock's ticks too; a clock that stands still says nothing.
  const clock = useRef({ t, at: 0 });
  useLayoutEffect(() => {
    clock.current = { t, at: performance.now() };
  }, [t]);
  const listen = useCallback<SkyListen>(() => {
    const since = performance.now() - clock.current.at;
    return since > 4 * STEP ? null : hear(clock.current.t + Math.min(STEP, since));
  }, []);
  return <Speak {...speakAt(t)} listen={listen} paused={paused} />;
}

const Speak = memo(function Speak({ phase, sky, hint, heard, coming, landed, press, added, listen, paused }: ReturnType<typeof speakAt> & { listen: SkyListen; paused: boolean }) {
  const scene = useRef<HTMLDivElement>(null);
  const engine = useRef<SkyEngine | null>(null);
  const before = useRef(landed);
  const runs = useRef<{ left: number; width: number }[]>([]);

  // A task falls into its place, and the sky flares.
  useLayoutEffect(() => {
    const was = before.current;
    before.current = landed;
    const row = scene.current?.querySelector<HTMLElement>(`[data-new="${landed - 1}"]`);
    const sky = scene.current?.querySelector(".wl-sky")?.getBoundingClientRect();
    if (landed <= was || !row || !sky || reducedMotion()) return;
    fallInto(row, { x: sky.left + sky.width / 2, y: sky.top + sky.height / 2, r: (sky.width * SKY_SMALL) / 2 }, true);
    engine.current?.flare();
  }, [landed]);

  // A line stays centred as it grows: when a word lands on it, the line glides over instead of jumping.
  useLayoutEffect(() => {
    const lines = scene.current?.querySelectorAll<HTMLElement>("[data-run]");
    if (!lines) return;
    const last = runs.current;
    runs.current = Array.from(lines, (run, i) => {
      const now = { left: run.offsetLeft, width: run.offsetWidth };
      const was = last[i];
      if (was && was.width > 0 && now.width > was.width && !reducedMotion())
        run.animate([{ transform: `translateX(${(was.left - now.left).toFixed(1)}px)` }, { transform: "none" }], {
          duration: 420,
          easing: "cubic-bezier(.2,.8,.2,1)",
          composite: "add",
        });
      return now;
    });
  }, [heard]);

  return (
    <div ref={scene} className="wl-speak" data-phase={phase}>
      <div className="wl-sky">
        <Sky mode={sky} size={phase === "listen" ? 1 : SKY_SMALL} paused={paused} listen={listen} engine={engine} className="size-full" />
      </div>

      <p className="wl-said">
        <span className="wl-said-line wl-hint" data-on={hint}>
          Listening…
        </span>
        {SAID.map((line, j) => {
          const said = line.slice(0, Math.max(0, heard - FIRST[j]));
          return (
            // (a line stays until the next one begins)
            <span key={j} className="wl-said-line" data-on={said.length > 0 && phase !== "done" && !(heard > FIRST[j + 1])}>
              <span data-run="" className="wl-said-run">
                {/* each word comes into focus as it arrives (Speak's word-in) */}
                {said.map((word, i) => (
                  <Fragment key={i}>
                    {i > 0 && " "}
                    <span className="wl-word">{word}</span>
                  </Fragment>
                ))}
              </span>
            </span>
          );
        })}
      </p>

      <div className="wl-spoken-list">
        <b className="wl-spoken-head font-display">Today</b>
        {FOUND.map((task, j) => {
          const at = landed > j ? "in" : coming > j ? "wait" : "off";
          return (
            <div key={task.title} data-new={j} className="wl-spoken" data-st={at} style={{ "--i": j } as CSSProperties}>
              <span className="wl-box">
                <Checkbox checked={false} onToggle={keep} label={task.title} size={18} />
              </span>
              <span className="wl-spoken-text">
                <span data-title="" className="wl-spoken-title">
                  {task.title}
                </span>
                {at === "wait" && <span className="star-line" />}
              </span>
              <span data-day="" className="wl-spoken-day">
                {task.day}
              </span>
            </div>
          );
        })}
        {THERE.map((task, j) => (
          <div key={task.title} className="wl-spoken" data-st="in" style={{ "--i": coming + j } as CSSProperties}>
            <span className="wl-box">
              <Checkbox checked={false} onToggle={keep} label={task.title} size={18} />
            </span>
            <span className="wl-spoken-text">{task.title}</span>
            <span className={`${SIZE_TAG} ${sizeTagInk(task.size, false)}`}>{SIZES[task.size]}</span>
          </div>
        ))}
      </div>

      <div className="wl-ctl">
        <span className="wl-cancel">
          <span className={`${buttonClass("secondary", "lg")} ${PILL}`}>Cancel</span>
        </span>
        <span className="wl-done">
          <span className={`${buttonClass("primary", "lg")} ${PILL} wl-press`} data-press={press}>
            Done
          </span>
        </span>
        <span className="wl-toast bg-ink text-footnote text-surface shadow-float" data-on={added}>
          Added {FOUND.length} tasks
          <span className="flex h-7 items-center rounded-full bg-surface/12 px-3 font-semibold">Undo</span>
        </span>
      </div>
    </div>
  );
});
