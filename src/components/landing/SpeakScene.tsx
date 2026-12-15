"use client";

import { Fragment, useLayoutEffect, useRef, type CSSProperties } from "react";
import { SIZES } from "@/lib/sizes";
import { CheckIcon } from "../icons";
import { reducedMotion } from "../motion";
import { SIZE_TAG, sizeTagInk } from "../sizeTagStyle";
import { SKY_BANDS } from "../sky/engine";
import { murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { SkyMark } from "../sky/SkyMark";
import { buttonClass, Checkbox } from "../ui";
import { FOUND, SAID, SKY_SMALL, speakAt } from "./scenes";

/** Speak's round buttons (VoiceScreen): the black one, and the quiet one beside it. */
const PILL = "min-w-[112px] gap-2 rounded-full! px-5";
const QUIET = `${buttonClass("secondary", "lg")} ${PILL}`;
const LOUD = `${buttonClass("primary", "lg")} ${PILL} wl-press`;
const PARTS = ["task", "by", "day"] as const;
/** Every word said, in order, with the line and the part of it it belongs to. */
const WORDS = SAID.flatMap((line, j) => PARTS.flatMap((part) => line[part].map((word) => ({ word, line: j, part }))));
/** The voice the sky hears: acted out (murmur), never the microphone. */
const voice = new Float32Array(SKY_BANDS);
const keep = () => {};

/**
 * 1 · Speak, as on a computer: the sky opens and hears a day said out loud, and the words are written under it; it
 * works, and when the tasks are found it flares and moves up beside them, smaller, while the words fly into their rows.
 */
export function SpeakScene({ t, paused }: { t: number; paused: boolean }) {
  const s = speakAt(t);
  const scene = useRef<HTMLDivElement>(null);
  const clock = useRef(t);
  const phase = useRef(s.phase);
  const runs = useRef<{ left: number; width: number }[]>([]);
  const up = s.phase === "found" || s.phase === "added";
  const heard = WORDS.slice(0, s.heard);

  useLayoutEffect(() => {
    clock.current = t;
  });

  // The words become the tasks the moment they are found.
  useLayoutEffect(() => {
    const was = phase.current;
    phase.current = s.phase;
    if (was === "think" && s.phase === "found" && scene.current && !reducedMotion()) fly(scene.current);
  }, [s.phase]);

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
          size={up ? SKY_SMALL : 1}
          paused={paused}
          listen={() => (speakAt(clock.current).talking ? murmur(performance.now() / 1000, voice) : null)}
          className="size-full"
        />
      </div>

      <div className="wl-found">
        {FOUND.map((task, j) => (
          <div key={task.title} className="wl-found-row" style={{ "--i": j } as CSSProperties}>
            <span className="wl-found-card" />
            <span className="wl-box">
              <Checkbox checked={false} onToggle={keep} label={task.title} size={18} />
            </span>
            <span className="wl-found-title">
              {task.lead && <span className="wl-found-lead">{task.lead}</span>}
              <span data-to={`task-${j}`} className="wl-fly">
                {task.title}
              </span>
            </span>
            <span className="wl-found-meta">
              <span data-to={`day-${j}`} className="wl-fly wl-found-day">
                {task.day}
              </span>
              <span className={`wl-tag ${SIZE_TAG} ${sizeTagInk(task.size, false)}`}>{SIZES[task.size]}</span>
            </span>
          </div>
        ))}
      </div>

      <p data-said="" className="wl-said">
        <span className="wl-hint" data-on={s.phase === "listen" && s.heard === 0}>
          Listening…
        </span>
        {SAID.map((_, j) => {
          const part = (name: (typeof PARTS)[number]) => heard.filter((w) => w.line === j && w.part === name).map((w) => w.word);
          const [task, by, day] = PARTS.map(part);
          return (
            <span key={j} className="wl-said-line">
              <span data-run="" className="wl-said-run">
                <Words words={task} data-from={`task-${j}`} className="wl-said-task" />
                {by.length > 0 && " "}
                <Words words={by} className="wl-said-by" />
                {day.length > 0 && " "}
                <Words words={day} data-from={`day-${j}`} className="wl-said-day" />
              </span>
            </span>
          );
        })}
      </p>

      <div className="wl-ctl">
        <div className="wl-listen" data-on={s.phase === "listen"}>
          <span className={QUIET}>Cancel</span>
          <span className={LOUD} data-press={s.pressDone}>
            Done
          </span>
        </div>
        <div className="wl-busy" data-on={s.phase === "think"}>
          Finding tasks…
        </div>
      </div>
      <div className="wl-ctl wl-up">
        <div className="wl-act" data-on={s.phase === "found"}>
          <span className={QUIET}>
            <SkyMark />
            Speak again
          </span>
          <span className={LOUD} data-press={s.pressAdd}>
            Add 3 tasks
          </span>
        </div>
        <div className="wl-ok" data-on={s.phase === "added"}>
          <CheckIcon size={14} />3 tasks added
        </div>
      </div>
    </div>
  );
}

/** Words as they are written: each comes into focus as it arrives (Speak's word-in). */
function Words({ words, className, ...rest }: { words: string[]; className: string; "data-from"?: string }) {
  if (!words.length) return null;
  return (
    <span className={className} {...rest}>
      {words.map((word, i) => (
        <Fragment key={i}>
          {i > 0 && " "}
          <span className="wl-word">{word}</span>
        </Fragment>
      ))}
    </span>
  );
}

/**
 * Each task's words start where they were said and fly into its row, as Speak's do. A font isn't the same shape at two
 * sizes (its spacing tightens as it grows), so a row's words are measured against the same words as they were said:
 * the flight starts at exactly their width, and nothing jumps.
 */
function fly(scene: HTMLElement) {
  // the page may show the scene larger than it is laid out (the stage grows on big screens)
  const k = scene.getBoundingClientRect().width / (scene.offsetWidth || 1);
  const said = scene.querySelector<HTMLElement>("[data-said]");
  if (!(k > 0) || !said) return;
  const size = parseFloat(getComputedStyle(said).fontSize);
  FOUND.forEach((_, j) => {
    let fit = 1;
    ["task", "day"].forEach((part, q) => {
      const from = scene.querySelector<HTMLElement>(`[data-from="${part}-${j}"]`);
      const to = scene.querySelector<HTMLElement>(`[data-to="${part}-${j}"]`);
      if (!from || !to) return;
      const a = from.getBoundingClientRect();
      const b = to.getBoundingClientRect();
      if (!a.width || !b.width) return;
      const ink = getComputedStyle(to);
      const color = getComputedStyle(from).color;
      const sy = size / parseFloat(ink.fontSize);
      let sx = sy * fit;
      if (q === 0) {
        sx = Math.min(sy * 1.15, Math.max(sy * 0.85, a.width / b.width));
        fit = sx / sy;
      }
      const dx = (a.left - b.left) / k;
      const dy = (a.top + a.height / 2 - b.top - (b.height * sy) / 2) / k;
      to.animate(
        [
          { transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) scale(${sx.toFixed(4)}, ${sy.toFixed(4)})`, color, offset: 0 },
          { color, offset: 0.62 },
          { transform: "none", color: ink.color, offset: 1 },
        ],
        { duration: 780, delay: j * 90 + q * 50, easing: "cubic-bezier(.62,0,.18,1)", fill: "backwards" },
      );
    });
  });
}
