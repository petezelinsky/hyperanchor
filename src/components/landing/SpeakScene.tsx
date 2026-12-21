"use client";

import { Fragment, memo, useCallback, useLayoutEffect, useRef, type CSSProperties } from "react";
import { CheckIcon } from "../icons";
import { reducedMotion } from "../motion";
import { SKY_BANDS, type SkyListen } from "../sky/engine";
import { MURMUR_PACE, murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { buttonClass, Checkbox } from "../ui";
import { FOUND, SAID, SKY_SMALL, SPEAK, STEP, speakAt } from "./scenes";

/** Speak's round buttons (VoiceScreen): the black one, and the quiet one beside it. */
const PILL = "min-w-[112px] gap-2 px-5";
const PARTS = ["task", "by", "day"] as const;
/** Every word said, in order, with the line and the part of it it belongs to. */
const WORDS = SAID.flatMap((line, j) => PARTS.flatMap((part) => line[part].map((word) => ({ word, line: j, part }))));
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
 * 1 · Speak, as on a computer: the sky opens and hears a day said out loud, lighting up with the words as they are
 * written under it; it works, and when the tasks are found it flares and moves up beside them, smaller, while the words
 * fly into their rows. They are in the list already: there is nothing left to press.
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

const Speak = memo(function Speak({ phase, sky, hint, heard, press, landing, added, listen, paused }: ReturnType<typeof speakAt> & { listen: SkyListen; paused: boolean }) {
  const scene = useRef<HTMLDivElement>(null);
  const was = useRef(phase);
  const runs = useRef<{ left: number; width: number }[]>([]);
  const said = WORDS.slice(0, heard);

  // The words become the tasks the moment they are found.
  useLayoutEffect(() => {
    if (was.current === "think" && phase === "found" && scene.current && !reducedMotion()) fly(scene.current);
    was.current = phase;
  }, [phase]);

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
  }, [heard]);

  return (
    <div ref={scene} className="wl-speak" data-phase={phase} data-landing={landing}>
      <div className="wl-sky">
        <Sky mode={sky} size={phase === "found" ? SKY_SMALL : 1} paused={paused} listen={listen} className="size-full" />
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
            <span data-to={`day-${j}`} className="wl-fly wl-found-day">
              {task.day}
            </span>
          </div>
        ))}
      </div>

      <p data-said="" className="wl-said">
        <span className="wl-hint" data-on={hint}>
          Listening…
        </span>
        {SAID.map((_, j) => {
          const part = (name: (typeof PARTS)[number]) => said.filter((w) => w.line === j && w.part === name).map((w) => w.word);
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

      {/* One thing at a time: under the words while it listens and works, right under the tasks once they have landed. */}
      <div className="wl-foot wl-listen" data-on={phase === "listen"}>
        <span className={`${buttonClass("secondary", "lg")} ${PILL}`}>Cancel</span>
        <span className={`${buttonClass("primary", "lg")} ${PILL} wl-press`} data-press={press}>
          Done
        </span>
      </div>
      <div className="wl-foot wl-busy" data-on={phase === "think"}>
        Finding tasks…
      </div>
      <div className="wl-foot wl-added" data-on={added}>
        <CheckIcon size={12} />
        Added {FOUND.length} tasks
      </div>
    </div>
  );
});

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

/** The sky flares and starts up first; then the words set off after it, a line at a time (ms). */
const LIFT = 110;
const NEXT = 90;

/**
 * Each task's words start where they were said and fly into its row, as Speak's do. A font isn't the same shape at two
 * sizes (its spacing tightens as it grows), so a row's words are measured against the same words as they were said:
 * the flight starts at exactly their width, and nothing jumps. Until a line sets off it stands as it was said.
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
      const sy = size / parseFloat(getComputedStyle(to).fontSize);
      let sx = sy * fit;
      if (q === 0) {
        sx = Math.min(sy * 1.15, Math.max(sy * 0.85, a.width / b.width));
        fit = sx / sy;
      }
      const dx = (a.left - b.left) / k;
      const dy = (a.top + a.height / 2 - b.top - (b.height * sy) / 2) / k;
      const wait = LIFT + j * NEXT;
      from.animate({ visibility: ["visible", "visible"] }, wait);
      to.animate({ opacity: [0, 0] }, wait);
      const flight: KeyframeAnimationOptions = { duration: 780, delay: wait, easing: "cubic-bezier(.62,0,.18,1)", fill: "backwards" };
      to.animate([{ transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) scale(${sx.toFixed(4)}, ${sy.toFixed(4)})` }, { transform: "none" }], flight);
      // A day goes quiet as it lands. (The color by itself: in one animation with it the flight could not go to the
      // compositor. And by its name: it turns with the theme.)
      if (part === "day") to.animate([{ color: "var(--ink)", offset: 0 }, { color: "var(--ink)", offset: 0.62 }], flight);
    });
  });
}
