"use client";

import dynamic from "next/dynamic";
import { useMemo, useRef } from "react";
import { Iphone, Status, Tabs } from "./ios";
import { AgentPage, DayPage, GoalsPage, RoadPage } from "./pages";
import { useSteps } from "./play";
import { speechOf } from "./speech";
import type { Words } from "./words";

/** The sky, the night and the voice come after the page: nobody waits for them. */
const PhoneVoice = dynamic(() => import("./PhoneVoice"), { ssr: false });
const LEAD = 2900;

/**
 * The phone's way through the app, unhurried: three things said out loud and there they are; a day of yoga; the road to
 * every goal; the agent, and a lighter day; and round again. Each moment by how long after the one before it comes (ms);
 * `talk`: how long the sentence takes to say, which is another time in every language.
 */
const story = (talk: number) => ({
  speak: 2600,
  night: 700,
  press: LEAD + talk,
  lands: 420,
  clear: 3200,
  goals: 3400,
  dayed: 2200,
  road: 3600,
  agent: 6400,
  moved: 2800,
  calm: 2200,
  again: 3600,
});
type Moment = keyof ReturnType<typeof story>;
const MOMENTS = Object.keys(story(0)) as Moment[];

/** The iPhone in the middle of the page, with the app on it going its way by itself. */
export function HeroPhone({ w, label }: { w: Words; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const times = useMemo(() => {
    let at = 0;
    return Object.values(story(speechOf(w.said).press)).map((ms) => (at += ms));
  }, [w.said]);
  const { step } = useSteps(box, times, { rest: 1100, share: 0.120, end: 0 });
  const is = (from: Moment, to?: Moment) => step > MOMENTS.indexOf(from) && !(to && step > MOMENTS.indexOf(to));
  const page = !is("goals") || is("again") ? "day" : is("agent") ? "agent" : is("road") ? "road" : "goals";
  // (a page goes back to its beginning only when it is out of sight)
  return (
    <div ref={box} className="hp-phone" role="img" aria-label={label}>
      <div aria-hidden="true" inert>
        <Iphone>
          <Status night={is("night", "lands")} />
          <div className="i-pages">
            <div data-on={page === "day" || undefined}>
              <DayPage w={w} speak={is("speak", "night")} came={is("lands", "road")} toast={is("lands", "goals")} />
            </div>
            <div data-on={page === "goals" || undefined}>
              <GoalsPage w={w} done={is("dayed", "agent") ? 12 : 11} />
            </div>
            <div data-on={page === "road" || undefined}>
              <RoadPage w={w} laid={is("road", "again")} />
            </div>
            <div data-on={page === "agent" || undefined}>
              <AgentPage w={w} awake={is("agent")} moved={is("moved")} glad={is("moved", "calm")} />
            </div>
          </div>
          <Tabs on={({ day: "tasks", goals: "goals", road: "goals", agent: "agent" } as const)[page]} />
          {is("night", "clear") && <PhoneVoice w={w} press={is("press")} lands={is("lands")} />}
        </Iphone>
      </div>
    </div>
  );
}
