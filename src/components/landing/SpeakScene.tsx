"use client";

import { useLayoutEffect, useMemo, useRef } from "react";
import { SIZES } from "@/lib/sizes";
import { SIZE_TAG, sizeTagInk } from "../sizeTagStyle";
import { SKY_BANDS, type SkyEngine } from "../sky/engine";
import { murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { buttonClass, Checkbox } from "../ui";
import { endArrival, skyIntoList } from "../voice/arrival";
import { Line } from "../voice/Line";
import { SpokenWords } from "../voice/SpokenWords";
import { FOUND, SAID, speakAt, THERE } from "./scenes";

/** Speak's round buttons (VoiceScreen): the black one, and the quiet one beside it. */
const PILL = "min-w-[112px] gap-2 px-5";
/** The voice the sky hears: acted out (murmur), never the microphone. */
const voice = new Float32Array(SKY_BANDS);
const keep = () => {};

/**
 * 1 · Speak: the sky opens and hears a day said out loud, and the words are written under it. Done, and the stars of the
 * sky settle into today's list as the new tasks. The words and the landing are the app's own (voice/SpokenWords.tsx,
 * voice/arrival.ts).
 */
export function SpeakScene({ t, paused }: { t: number; paused: boolean }) {
  const s = speakAt(t);
  const scene = useRef<HTMLDivElement>(null);
  const engine = useRef<SkyEngine | null>(null);
  const clock = useRef(t);
  const phase = useRef(s.phase);

  useLayoutEffect(() => {
    clock.current = t;
  });

  // Each task that gets into the list: the sky answers.
  useLayoutEffect(() => {
    if (s.sorted && s.phase === "talk") engine.current?.flare(0.5);
  }, [s.sorted]);

  // The sky turns into the tasks.
  useLayoutEffect(() => {
    const was = phase.current;
    phase.current = s.phase;
    if (was === "sort" && s.phase === "list" && engine.current) skyIntoList(engine.current.dots(), [...scene.current!.querySelectorAll<HTMLElement>("[data-new]")]);
  }, [s.phase]);
  useLayoutEffect(() => endArrival, []);

  const words = useMemo(() => SAID.slice(0, s.heard).map((text, i) => ({ key: `w${i}`, text, sure: true })), [s.heard]);

  return (
    <div ref={scene} className="wl-speak" data-phase={s.phase}>
      <div className="wl-sky">
        <Sky mode={s.sky} paused={paused} listen={() => (speakAt(clock.current).talking ? murmur(performance.now() / 1000, voice) : null)} engine={engine} className="size-full" />
      </div>
      <div className="wl-said">
        <span className="wl-listening" data-on={!s.heard}>
          Listening…
        </span>
        <SpokenWords words={words} lines={2} />
      </div>
      <Line text={s.sorted ? `${s.sorted} ${s.sorted > 1 ? "tasks" : "task"} in your list` : ""} className="wl-count" />

      <div className="wl-list">
        <b className="wl-list-head font-display">Today</b>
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
            <span className={`wl-tag ${SIZE_TAG} ${sizeTagInk(task.size, false)}`}>{SIZES[task.size]}</span>
          </div>
        ))}
      </div>

      <div className="wl-ctl">
        <span className="wl-buttons">
          <span className={`${buttonClass("secondary", "lg")} ${PILL}`}>Cancel</span>
          <span className={`${buttonClass("primary", "lg")} ${PILL} wl-press`} data-press={s.press}>
            Done
          </span>
        </span>
        <span className="wl-toast bg-ink text-footnote text-surface shadow-float" data-on={s.added}>
          Added 3 tasks
          <span className="flex h-7 items-center rounded-full bg-surface/12 px-3 font-semibold">Undo</span>
        </span>
      </div>
    </div>
  );
}
