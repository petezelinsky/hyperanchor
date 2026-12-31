"use client";

import dynamic from "next/dynamic";
import { useRef, type CSSProperties, type ReactNode } from "react";
import { Face, Row } from "./ios";
import { Dots, Notice, Road } from "./pages";
import { useFace, useRound } from "./play";
import type { Words } from "./words";

/* The cards on the ring of the first screen (Ring.tsx): one thing each, large enough to be understood at a glance. */

/** The sky and the voice come after the page: nobody waits for them. */
const Voice = dynamic(() => import("./RingVoice"), { ssr: false });
/** How long it is quiet before the first word (ms). */
export const LEAD = 1300;

const Top = ({ children, note }: { children: ReactNode; note?: ReactNode }) => (
  <div className="hp-w-top">
    <b>{children}</b>
    {note && <span>{note}</span>}
  </div>
);
const Keys = ({ words, press }: { words: string[]; press?: boolean }) => (
  <div className="hp-w-keys">
    <span>{words[0]}</span>
    <span data-press={press || undefined}>{words[1]}</span>
  </div>
);

/** A day, said out loud. */
export const VoiceCard = ({ w, speaks, said }: { w: Words; speaks: boolean; said?: boolean }) => (
  <div className="hp-w-voice">
    <Top>{w.speak}</Top>
    <Voice w={w} speaks={speaks} said={!!said} />
    <noscript>
      <p>{w.said}</p>
    </noscript>
  </div>
);

/** Today: what was said for it comes in over the others, and one of them is done. */
export const TodayCard = ({ w, landed, ticked }: { w: Words; landed?: boolean; ticked?: boolean }) => (
  <div className="hp-w-today">
    <Top note={w.date}>{w.today}</Top>
    <div className="hp-w-new" data-on={landed || undefined}>
      <div>
        <Row title={w.found[0][0]} size={w.found[0][2]} />
      </div>
    </div>
    <Row title={w.yoga} size="S" done={ticked} />
    <Row title={w.client} size="S" />
    <Row title={w.slides} size="L" />
    <Row title={w.bills} size="XS" />
  </div>
);

/** One small thing every day, and how far that has come. */
export const GoalCard = ({ w, done }: { w: Words; done: number }) => (
  <div className="hp-w-goal">
    <Top note={w.until}>{w.yoga}</Top>
    <p>
      <b key={done}>{done}</b>
      <span>{w.ofDays}</span>
    </p>
    <Dots done={done} />
  </div>
);

/** The morning's reminder, on a phone nobody has unlocked yet. */
export const MorningCard = ({ w, rang }: { w: Words; rang?: boolean }) => (
  <div className="hp-w-morning" data-on={rang || undefined}>
    <span>{w.date}</span>
    <b>8:00</b>
    <Notice title={w.morning[0]} text={w.morning[1]} when={w.now} />
  </div>
);

export const RoadCard = ({ w, drawn }: { w: Words; drawn?: boolean }) => (
  <div className="hp-w-road">
    <Top>{w.roadmap}</Top>
    <Road w={w} drawn={!!drawn} />
  </div>
);

/** How much there is on each day of the month: what is over is quiet, what is ahead is in ink. */
const LOAD = [2, 3, 1, 4, 0, 1, 3, 2, 4, 2, 1, 0, 2, 3, 3, 1, 4, 2, 0, 1, 3, 2, 3, 1, 0, 1, 2, 4, 3, 2, 1];
const TODAY = 28;
export const MonthCard = ({ w, filled }: { w: Words; filled?: boolean }) => (
  <div className="hp-w-month" data-on={filled || undefined}>
    <Top>{w.month}</Top>
    <div>
      {w.letters.map((letter, i) => (
        <span key={i}>{letter}</span>
      ))}
      {LOAD.map((n, i) => (
        <i key={i} data-is={i + 1 === TODAY ? "now" : i + 1 < TODAY ? "past" : undefined} style={{ gridColumnStart: i ? undefined : 2, "--n": n, "--i": i } as CSSProperties}>
          {i + 1}
        </i>
      ))}
    </div>
  </div>
);

/** One thing, and the time there is for it. */
const MINUTES = 25;
export function FocusCard({ w, runs }: { w: Words; runs: boolean }) {
  const left = useRound(runs, MINUTES, 378);
  const [m, s] = left.split(":").map(Number);
  return (
    <div className="hp-w-focus">
      <Top note={w.thirdOf}>{w.focus}</Top>
      <div>
        <svg viewBox="0 0 100 100" fill="none" strokeWidth="2.600" strokeLinecap="round">
          <circle cx="50" cy="50" r="48.500" />
          <circle cx="50" cy="50" r="48.500" pathLength="100" strokeDasharray={`${(((m * 60 + s) / (MINUTES * 60)) * 100).toFixed(2)} 100`} transform="rotate(-90 50 50)" />
        </svg>
        <b>{left}</b>
        <span>{w.client}</span>
      </div>
      <Keys words={[w.later, w.done]} />
    </div>
  );
}

/** The agent sees that the day is too full, and is glad once it isn't. */
export function AgentCard({ w, agreed, eased }: { w: Words; agreed?: boolean; eased?: boolean }) {
  const box = useRef<HTMLDivElement>(null);
  useFace(box);
  return (
    <div ref={box} className="hp-w-agent" data-on={eased || undefined}>
      <Face size={132} glad={eased} />
      <p>
        {w.agent.map((sentences, i) => (
          <span key={i}>
            {sentences.map((sentence) => (
              <i key={sentence} className="hp-whole">
                {sentence}{" "}
              </i>
            ))}
          </span>
        ))}
      </p>
      <Keys words={w.move3} press={agreed && !eased} />
    </div>
  );
}
