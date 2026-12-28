"use client";

import dynamic from "next/dynamic";
import { useEffect, useMemo, useRef, useState } from "react";
import { Face, Iphone, Status } from "./ios";
import { AgentPage, DayPage, GoalsPage, Island, Notice, RoadPage, Says } from "./pages";
import { useFace, useRound, useSteps } from "./play";
import { speechOf } from "./speech";
import type { Words } from "./words";

/** The sky, the night and the voice come after the page: nobody waits for them. */
const PhoneVoice = dynamic(() => import("./PhoneVoice"), { ssr: false });
const LEAD = 1100;

/**
 * The way through the app: three things said out loud and there they are, one ticked off, a day of yoga, the road to every
 * goal, the agent's advice, and round again. Each moment by how long after the one before it comes (ms); `talk`: how
 * long the sentence takes to say, which is another time in every language.
 */
const story = (talk: number) => ({
  speak: 1500,
  night: 260,
  press: LEAD + talk,
  lands: 280,
  clear: 2000,
  tick: 1500,
  ticked: 300,
  gone: 900,
  toGoals: 1300,
  goals: 250,
  day: 1150,
  dayed: 300,
  turn: 1600,
  road: 300,
  toAgent: 2900,
  agent: 250,
  move: 2050,
  moved: 300,
  calm: 1600,
  toDay: 1500,
  again: 250,
});
type Moment = keyof ReturnType<typeof story>;
const MOMENTS = Object.keys(story(0)) as Moment[];

/**
 * The phone in the middle, going through the iPhone app by itself. What comes of the app outside it (the morning's
 * reminder, Focus in the Dynamic Island, the agent's word, a week of work) comes out from behind it once the page is on
 * its way down, and is gone again at its top: the first screen is the phone's alone.
 */
export function HeroPhone({ w, label }: { w: Words; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const agent = useRef<HTMLDivElement>(null);
  const times = useMemo(() => {
    let at = 0;
    return Object.values(story(speechOf(w.said).press)).map((ms) => (at += ms));
  }, [w.said]);
  const { step, seen, still } = useSteps(box, times, { rest: 500, share: 0.12, end: 0 });
  const is = (from: Moment, to?: Moment) => step > MOMENTS.indexOf(from) && !(to && step > MOMENTS.indexOf(to));
  const [out, setOut] = useState(false);
  useEffect(() => {
    let raf = 0;
    const look = () => {
      raf = 0;
      setOut(window.scrollY > 90 && box.current!.getBoundingClientRect().top < window.innerHeight * 0.500);
    };
    const ask = () => void (raf ||= requestAnimationFrame(look));
    look();
    window.addEventListener("scroll", ask, { passive: true });
    window.addEventListener("resize", ask);
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener("scroll", ask);
      window.removeEventListener("resize", ask);
    };
  }, []);
  const left = useRound(seen && !still, 25, 3);
  useFace(agent);
  const page = !is("goals") || is("again") ? "day" : is("agent") ? "agent" : is("road") ? "road" : "goals";
  const day = !is("again");
  return (
    <div ref={box} className="hp-show" role="img" aria-label={label}>
      <div className="hp-side i-part" aria-hidden="true" data-out={out || undefined}>
        <div className="hp-sat hp-sat-a">
          <Notice title={w.morning[0]} text={w.morning[1]} when="8:00" />
        </div>
        <div className="hp-sat hp-sat-b">
          <Island w={w} left={left} />
        </div>
        <div className="hp-sat hp-sat-c">
          <div ref={agent} className="hp-says">
            <Face size={74} />
            <Says words={w.full} />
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
          <Status night={is("night", "lands")} />
          <div className="i-pages">
            <div data-on={page === "day" || undefined}>
              <DayPage
                w={w}
                speak={is("speak", "night")}
                came={day && is("lands")}
                toast={is("lands", "tick")}
                touched={is("tick", "ticked")}
                ticked={day && is("ticked")}
                gone={day && is("gone")}
                tap={is("toGoals", "goals") ? "goals" : undefined}
              />
            </div>
            <div data-on={page === "goals" || undefined}>
              <GoalsPage w={w} done={is("dayed") ? 12 : 11} touched={is("day", "dayed")} turning={is("turn", "road")} />
            </div>
            <div data-on={page === "road" || undefined}>
              <RoadPage w={w} laid={is("road") && day} tap={is("toAgent", "agent") ? "agent" : undefined} />
            </div>
            <div data-on={page === "agent" || undefined}>
              <AgentPage w={w} awake={is("agent")} press={is("move", "moved")} moved={is("moved")} glad={is("moved", "calm")} tap={is("toDay", "again") ? "tasks" : undefined} />
            </div>
          </div>
          {is("night", "clear") && <PhoneVoice w={w} press={is("press")} lands={is("lands")} />}
        </Iphone>
      </div>
    </div>
  );
}

/** What was done on the days of a week, and what is open: Analytics, small. */
const WeekBars = ({ days }: { days: string[] }) => (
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
