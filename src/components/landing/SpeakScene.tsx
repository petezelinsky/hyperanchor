"use client";

import { Fragment, useLayoutEffect, useRef, type CSSProperties } from "react";
import { SIZES } from "@/lib/sizes";
import { reducedMotion } from "../motion";
import { SIZE_TAG, sizeTagInk } from "../sizeTagStyle";
import { SKY_BANDS, type SkyEngine } from "../sky/engine";
import { murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { buttonClass, Checkbox } from "../ui";
import { fallInto } from "../voice/arrival";
import { FOUND, SAID, SKY_SMALL, speakAt, THERE } from "./scenes";

/** Speak's round buttons (VoiceScreen): the black one, and the quiet one beside it. */
const PILL = "min-w-[112px] gap-2 px-5";
/** The number of the first word of each line. */
const FIRST = SAID.map((_, j) => SAID.slice(0, j).reduce((n, line) => n + line.length, 0));
/** The voice the sky hears: acted out (murmur), never the microphone. */
const voice = new Float32Array(SKY_BANDS);
const keep = () => {};

/**
 * 1 · Speak: the sky opens and hears a day said out loud, and the words are written under it. At the first pause it moves
 * up, smaller, today's list comes into sight, and what was said falls out of the stars into it, a task a phrase, while
 * the talk goes on. The tasks arrive as they do in the app (voice/arrival.ts).
 */
export function SpeakScene({ t, paused }: { t: number; paused: boolean }) {
  const s = speakAt(t);
  const scene = useRef<HTMLDivElement>(null);
  const engine = useRef<SkyEngine | null>(null);
  const clock = useRef(t);
  const landed = useRef(s.landed);
  const runs = useRef<{ left: number; width: number }[]>([]);

  useLayoutEffect(() => {
    clock.current = t;
  });

  // A task falls into its place, and the sky flares.
  useLayoutEffect(() => {
    const was = landed.current;
    landed.current = s.landed;
    const row = scene.current?.querySelector<HTMLElement>(`[data-new="${s.landed - 1}"]`);
    const sky = scene.current?.querySelector(".wl-sky")?.getBoundingClientRect();
    if (s.landed <= was || !row || !sky || reducedMotion()) return;
    fallInto(row, { x: sky.left + sky.width / 2, y: sky.top + sky.height / 2, r: (sky.width * SKY_SMALL) / 2 }, true);
    engine.current?.flare();
  }, [s.landed]);

  // A line stays centred as it grows: when a word lands on it, the line glides over instead of jumping.
  useLayoutEffect(() => {
    const lines = scene.current?.querySelectorAll<HTMLElement>("[data-run]");
    if (!lines) return;
    const before = runs.current;
    runs.current = Array.from(lines, (run, i) => {
      const now = { left: run.offsetLeft, width: run.offsetWidth };
      const was = before[i];
      if (was && was.width > 0 && now.width > was.width && !reducedMotion())
        run.animate([{ transform: `translateX(${(was.left - now.left).toFixed(1)}px)` }, { transform: "none" }], {
          duration: 420,
          easing: "cubic-bezier(.2,.8,.2,1)",
          composite: "add",
        });
      return now;
    });
  }, [s.heard]);

  return (
    <div ref={scene} className="wl-speak" data-phase={s.phase}>
      <div className="wl-sky">
        <Sky
          mode={s.sky}
          size={s.phase === "listen" ? 1 : SKY_SMALL}
          paused={paused}
          listen={() => (speakAt(clock.current).talking ? murmur(performance.now() / 1000, voice) : null)}
          engine={engine}
          className="size-full"
        />
      </div>

      <p className="wl-said">
        <span className="wl-said-line text-ink-3" data-on={s.heard === 0}>
          Listening…
        </span>
        {SAID.map((line, j) => {
          const said = line.slice(0, Math.max(0, s.heard - FIRST[j]));
          return (
            // (a line stays until the next one begins)
            <span key={j} className="wl-said-line" data-on={said.length > 0 && s.phase !== "done" && !(s.heard > FIRST[j + 1])}>
              <span data-run="" className="wl-said-run">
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

      <div className="wl-list">
        <b className="wl-list-head font-display">Today</b>
        {FOUND.map((task, j) => {
          const at = s.landed > j ? "in" : s.coming > j ? "wait" : "off";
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
          <div key={task.title} className="wl-spoken" data-st="in" style={{ "--i": s.coming + j } as CSSProperties}>
            <span className="wl-box">
              <Checkbox checked={false} onToggle={keep} label={task.title} size={18} />
            </span>
            <span className="wl-spoken-text">{task.title}</span>
            <span className={`wl-tag ${SIZE_TAG} ${sizeTagInk(task.size, false)}`}>{SIZES[task.size]}</span>
          </div>
        ))}
      </div>

      <div className="wl-ctl">
        <span className="wl-cancel">
          <span className={`${buttonClass("secondary", "lg")} ${PILL}`}>Cancel</span>
        </span>
        <span className="wl-done">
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
