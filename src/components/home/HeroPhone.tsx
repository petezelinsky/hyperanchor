"use client";

import { useRef } from "react";
import { Face, Iphone, Status } from "./ios";
import { AgentPage, DayPage, GoalsPage, Island, Notice, RoadPage } from "./pages";
import { useFace, useRound, useSteps } from "./play";
import type { Words } from "./words";

/** The way through the app: a call ticked off, a day of yoga, the road to every goal, the agent's advice, and round again. */
const TOUR = [1700, 2000, 2900, 4700, 4950, 6100, 6400, 8000, 8300, 11000, 11250, 13300, 13600, 15200, 16600, 16850] as const;
const [, TICK, TICKED, GONE, TO_GOALS, GOALS, DAY, DAYED, TURN, ROAD, TO_AGENT, AGENT, MOVE, MOVED, CALM, TO_DAY] = Array.from({ length: 17 }, (_, i) => i);

/**
 * The phone in the middle of the first screen, going through the iPhone app by itself, and what comes of the app outside
 * it at its sides: a message in the morning, the round in the Dynamic Island, the agent's word, a week of work.
 */
export function HeroPhone({ w, label }: { w: Words; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const agent = useRef<HTMLDivElement>(null);
  const { step, seen, still } = useSteps(box, TOUR, { rest: 500, share: 0.12, end: 0 });
  const left = useRound(seen && !still, 25, 3);
  useFace(agent);
  const page = step < GOALS || step >= TOUR.length ? "day" : step < ROAD ? "goals" : step < AGENT ? "road" : "agent";
  return (
    <div ref={box} className="hp-show" role="img" aria-label={label}>
      <div className="hp-side i-part" aria-hidden="true">
        <div className="hp-sat hp-sat-a">
          <Notice title={w.morning[0]} text={w.morning[1]} when="8:00" />
        </div>
        <div className="hp-sat hp-sat-b">
          <Island w={w} left={left} />
        </div>
        <div className="hp-sat hp-sat-c">
          <div ref={agent} className="hp-says">
            <Face size={74} />
            <p>
              {w.pace[0]} <em>{w.pace[1]}</em>
            </p>
          </div>
        </div>
        <div className="hp-sat hp-sat-d">
          <div className="hp-week">
            <b>
              20 <span>{w.weekDone}</span>
            </b>
            <WeekBars days={w.week} />
          </div>
        </div>
      </div>
      <div className="hp-rise" aria-hidden="true" inert>
        <Iphone>
          <Status />
          <div className="i-pages">
            <div data-on={page === "day" || undefined}>
              <DayPage w={w} touched={step === TICK} ticked={step >= TICKED && step < TOUR.length} gone={step >= GONE && step < TOUR.length} tap={step === TO_GOALS ? "goals" : undefined} />
            </div>
            <div data-on={page === "goals" || undefined}>
              <GoalsPage w={w} done={step >= DAYED ? 12 : 11} touched={step === DAY} turning={step === TURN} />
            </div>
            <div data-on={page === "road" || undefined}>
              <RoadPage w={w} laid={step >= ROAD && step < TOUR.length} tap={step === TO_AGENT ? "agent" : undefined} />
            </div>
            <div data-on={page === "agent" || undefined}>
              <AgentPage w={w} awake={step >= AGENT} press={step === MOVE} moved={step >= MOVED} glad={step >= MOVED && step < CALM} tap={step === TO_DAY ? "tasks" : undefined} />
            </div>
          </div>
        </Iphone>
      </div>
    </div>
  );
}

/** What was done on the days of a week, and what is open: Analytics, small. */
export const WeekBars = ({ days }: { days: string[] }) => (
  <div className="hp-weekbars">
    {(
      [
        [7, 0],
        [4, 3],
        [7, 0],
        [2, 6],
        [0, 5],
        [0, 3],
        [0, 2],
      ] as const
    ).map(([done, open], i) => (
      <span key={days[i]} data-now={i === 3 || undefined}>
        <i style={{ height: `${(done + open) * 12}px` }}>
          <u style={{ height: `${done * 12}px` }} />
        </i>
        {days[i]}
      </span>
    ))}
  </div>
);
