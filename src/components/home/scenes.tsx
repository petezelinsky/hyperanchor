"use client";

import { useEffect, useRef, useState, type CSSProperties } from "react";
import { Circle, Face, Size } from "./ios";
import { DayBars, Island, Notice, Road } from "./pages";
import { useFace, useRound, useSeen, useSteps, useStill } from "./play";
import type { Words } from "./words";

/* The small things on the cards. Each tells its story once, when it is first looked at, and then stays as it ends. */

/** A day that is too full: three of its tasks go to quieter ones, and the agent is glad of it. */
export function AgentScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step } = useSteps(box, [700, 2800, 5600], { share: 0.6 });
  useFace(box, step > 0);
  const moved = step > 1;
  return (
    <div ref={box} className="hp-agent i-part">
      <Face size={72} glad={step === 2} style={{ "--open": step ? 1 : 0.367, "--y": 0.9 } as CSSProperties} />
      <DayBars days={w.days} moved={moved} />
    </div>
  );
}

/** Thirty days to tick. The twelfth is ticked for you; the rest, whoever feels like it can tick here and now. */
export function DaysScene({ w, words }: { w: Words; words: { tick: string; reached: string } }) {
  const box = useRef<HTMLDivElement>(null);
  const seen = useSeen(box, 0.6);
  const still = useStill();
  const [done, setDone] = useState(11);
  useEffect(() => {
    if (!seen || still || done !== 11) return;
    const id = setTimeout(() => setDone(12), 1400);
    return () => clearTimeout(id);
  }, [seen, still, done]);
  // All thirty: the goal is reached, and a while later it is the twelfth day again.
  useEffect(() => {
    if (done < 30) return;
    const id = setTimeout(() => setDone(12), 4200);
    return () => clearTimeout(id);
  }, [done]);
  return (
    <div ref={box} className="hp-days i-part">
      <p>
        <b key={done}>{done}</b> {done >= 30 ? words.reached : w.ofDays}
      </p>
      <button type="button" aria-label={words.tick} onClick={() => setDone((d) => Math.min(30, d + 1))}>
        {Array.from({ length: 30 }, (_, i) => (
          <i key={i} data-is={i < done ? "done" : i === done ? "now" : undefined} />
        ))}
      </button>
    </div>
  );
}

/** Every goal turns off the one road; the nearest is in ink. */
export function RoadScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step } = useSteps(box, [500], { share: 0.5 });
  return (
    <div ref={box} className="hp-road i-part">
      <Road w={w} laid={step > 0} far={3} brief />
    </div>
  );
}

/** A task too large to begin, in four parts: they are drawn, then they are there, and the first of them is done. */
export function SplitScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step } = useSteps(box, [2400, 4600], { share: 0.6 });
  const split = step > 0;
  const one = step > 1;
  return (
    <div ref={box} className="hp-split i-part">
      <div className="i-row">
        <div className="i-line">
          <span className="i-box">
            <Circle part={one ? 0.25 : 0} />
          </span>
          <span className="i-name">{w.move}</span>
          <i className="i-gap" />
          <Size>XL</Size>
        </div>
        {w.parts.map((part, i) => (
          <div key={part} className="i-piece" data-done={(one && i === 0) || undefined}>
            <span className="i-box">
              <Circle size={16.5} dashed={!split} done={one && i === 0} />
            </span>
            <span className="i-name">{part}</span>
            <i className="i-gap" />
            <Size>{["M", "S", "L", "S"][i]}</Size>
          </div>
        ))}
      </div>
    </div>
  );
}

/** The one task in hand, where it stays in sight whatever else the phone is used for: the Dynamic Island. */
export function FocusScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const seen = useSeen(box, 0.3);
  const still = useStill();
  const left = useRound(seen && !still, 25, 3);
  return (
    <div ref={box} className="hp-focus i-part">
      <Island w={w} left={left} />
    </div>
  );
}

/** Two of the app's reminders: the day ahead is there, and quietly the one before what has a time comes in over it. */
export function RemindScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step } = useSteps(box, [1400], { share: 0.6 });
  return (
    <div ref={box} className="hp-notes i-part">
      <div data-on={step > 0 || undefined}>
        <div>
          <Notice title={w.soon[0]} text={w.soon[1]} when={w.now} />
        </div>
      </div>
      <Notice title={w.morning[0]} text={w.morning[1]} when="8:00" />
    </div>
  );
}
