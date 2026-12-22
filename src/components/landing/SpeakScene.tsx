"use client";

import { memo, useCallback, useLayoutEffect, useMemo, useRef } from "react";
import { SIZES } from "@/lib/sizes";
import { SIZE_TAG, sizeTagInk } from "../sizeTagStyle";
import { SKY_BANDS, type SkyEngine, type SkyListen } from "../sky/engine";
import { MURMUR_PACE, murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { buttonClass, Checkbox } from "../ui";
import { endArrival, skyIntoList } from "../voice/arrival";
import { Line } from "../voice/Line";
import { SpokenWords } from "../voice/SpokenWords";
import { FOUND, SAID, SPEAK, STEP, speakAt, THERE } from "./scenes";

/** Speak's round buttons (VoiceScreen): the black one, and the quiet one beside it. */
const PILL = "min-w-[112px] gap-2 px-5";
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
 * 1 · Speak: the sky opens and hears a day said out loud, lighting up with the words as they are written under it. Done,
 * and its stars settle into today's list as the new tasks. The words and the landing are the app's own
 * (voice/SpokenWords.tsx, voice/arrival.ts).
 */
export function SpeakScene({ t, paused, leaving }: { t: number; paused: boolean; leaving: boolean }) {
  // The sky asks once a frame, between the clock's ticks too; a clock that stands still says nothing.
  const clock = useRef({ t, at: 0 });
  useLayoutEffect(() => {
    clock.current = { t, at: performance.now() };
  }, [t]);
  const listen = useCallback<SkyListen>(() => {
    const since = performance.now() - clock.current.at;
    return since > 4 * STEP ? null : hear(clock.current.t + Math.min(STEP, since));
  }, []);
  return <Speak {...speakAt(t)} listen={listen} paused={paused} leaving={leaving} />;
}

type SpeakProps = ReturnType<typeof speakAt> & { listen: SkyListen; paused: boolean; leaving: boolean };

const Speak = memo(function Speak({ phase, sky, hint, heard, sorted, press, added, listen, paused, leaving }: SpeakProps) {
  const scene = useRef<HTMLDivElement>(null);
  const engine = useRef<SkyEngine | null>(null);
  const before = useRef(phase);

  // Each task that gets into the list: the sky answers.
  useLayoutEffect(() => {
    if (sorted && phase === "talk") engine.current?.flare(0.5);
  }, [sorted]);

  // The sky turns into the tasks. (The scene leaves before they are there: the stars go with it.)
  useLayoutEffect(() => {
    const was = before.current;
    before.current = phase;
    if (was === "sort" && phase === "list" && engine.current) skyIntoList(engine.current.dots(), [...scene.current!.querySelectorAll<HTMLElement>("[data-new]")]);
  }, [phase]);
  useLayoutEffect(() => endArrival, [leaving]);

  const words = useMemo(() => SAID.slice(0, heard).map((text, i) => ({ key: `w${i}`, text, sure: true })), [heard]);

  return (
    <div ref={scene} className="wl-speak" data-phase={phase}>
      <div className="wl-sky">
        <Sky mode={sky} paused={paused} listen={listen} engine={engine} className="size-full" />
      </div>
      <div className="wl-said">
        <span className="wl-hint" data-on={hint}>
          Listening…
        </span>
        <SpokenWords words={words} lines={2} />
      </div>
      <Line text={sorted ? `${sorted} ${sorted > 1 ? "tasks" : "task"} in your list` : ""} className="wl-count" />

      <div className="wl-spoken-list">
        <b className="wl-spoken-head font-display">Today</b>
        {FOUND.map((task) => (
          <div key={task.title} data-new="" className="wl-spoken">
            <span className="wl-box">
              <Checkbox checked={false} onToggle={keep} label={task.title} size={18} />
            </span>
            <span className="wl-spoken-text">
              <span data-title="" className="wl-spoken-title">
                {task.title}
              </span>
            </span>
            <span data-day="" className="wl-spoken-day">
              {task.day}
            </span>
          </div>
        ))}
        {THERE.map((task) => (
          <div key={task.title} className="wl-spoken">
            <span className="wl-box">
              <Checkbox checked={false} onToggle={keep} label={task.title} size={18} />
            </span>
            <span className="wl-spoken-text">{task.title}</span>
            <span className={`${SIZE_TAG} ${sizeTagInk(task.size, false)}`}>{SIZES[task.size]}</span>
          </div>
        ))}
      </div>

      <div className="wl-ctl">
        <span className="wl-buttons">
          <span className={`${buttonClass("secondary", "lg")} ${PILL}`}>Cancel</span>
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
