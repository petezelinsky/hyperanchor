"use client";

import dynamic from "next/dynamic";
import { useMemo, useRef } from "react";
import { Iphone, Status, Tabs } from "./ios";
import { DayPage, GoalsPage, SpeakPage } from "./pages";
import { useSteps } from "./play";
import { speechOf } from "./speech";
import type { Words } from "./words";

/** The sky and the voice come after the page: nobody waits for them. */
const Voice = dynamic(() => import("./PhoneVoice"), { ssr: false });
/** What to do there is read before the first word is said (ms). */
export const LEAD = 2600;

/**
 * One story on three phones, unhurried: on the left a day is said out loud; its words become tasks of today, in the
 * middle; one of those is ticked, and on the right the goal it belongs to is a day further. Each moment by how long after
 * the one before it comes (ms); `talk`: how long the sentence takes to say, which is another time in every language.
 */
const story = (talk: number) => ({
  speak: 900,
  press: LEAD + talk,
  lands: 520,
  empty: 1800,
  tick: 3000,
  further: 1100,
  again: 6400,
});
type Moment = keyof ReturnType<typeof story>;
const MOMENTS = Object.keys(story(0)) as Moment[];

export function HeroPhones({ w, label }: { w: Words; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const times = useMemo(() => {
    let at = 0;
    return Object.values(story(speechOf(w.said).press)).map((ms) => (at += ms));
  }, [w.said]);
  const { step } = useSteps(box, times, { rest: 1600, share: 0.12, end: 0 });
  const is = (from: Moment, to?: Moment) => step > MOMENTS.indexOf(from) && !(to && step > MOMENTS.indexOf(to));
  return (
    <div ref={box} className="hp-phones" role="img" aria-label={label}>
      <div aria-hidden="true" inert>
        <Iphone className="hp-says hp-night">
          <Status />
          <SpeakPage w={w}>
            <Voice w={w} speaks={is("speak", "empty")} press={is("press")} lands={is("lands")} />
          </SpeakPage>
        </Iphone>
        <Iphone className="hp-day">
          <Status />
          <DayPage w={w} came={is("lands", "again")} ticked={is("tick", "again")} />
          <Tabs on="tasks" />
        </Iphone>
        <Iphone className="hp-goal hp-night">
          <Status />
          <GoalsPage w={w} done={is("further", "again") ? 12 : 11} />
          <Tabs on="goals" />
        </Iphone>
      </div>
    </div>
  );
}
