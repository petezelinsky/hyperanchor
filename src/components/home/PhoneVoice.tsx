"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Sky } from "../sky/Sky";
import { endArrival, skyIntoList } from "../voice/arrival";
import { SpokenWords } from "../voice/SpokenWords";
import { LEAD } from "./HeroPhones";
import { Answers, Prompt } from "./pages";
import { useTalk } from "./useTalk";
import type { Words } from "./words";

/**
 * Speak, on the phone beside the day: the sky listens, the words come up under it, the line over the buttons counts the
 * tasks. `press`: Done; `lands`: the sky's stars go over to the other phone and settle on the titles of the rows that open
 * for them there. In between the sky is at rest.
 */
export default function PhoneVoice({ w, speaks, press, lands }: { w: Words; speaks: boolean; press: boolean; lands: boolean }) {
  if (speaks) return <Talk w={w} press={press} lands={lands} />;
  return (
    <div className="i-night">
      <div className="i-sky">
        <Sky mode="rest" className="size-full" />
      </div>
      <div className="i-told">
        <Prompt w={w} />
      </div>
      <Answers w={w} />
    </div>
  );
}

function Talk({ w, press, lands }: { w: Words; press: boolean; lands: boolean }) {
  const box = useRef<HTMLDivElement>(null);
  const [gone, setGone] = useState(false);
  const { t, listen, engine, words, sorted } = useTalk(w.said, LEAD);
  useEffect(() => () => endArrival(), []);
  useLayoutEffect(() => {
    if (!lands || gone) return;
    const from = box.current!.closest<HTMLElement>(".i-phone")!;
    const to = from.parentElement!.querySelector<HTMLElement>(".hp-day")!;
    const page = to.querySelector<HTMLElement>(".i-screen")!;
    const rows = [...to.querySelectorAll<HTMLElement>("[data-new]")];
    if (engine.current && rows.length) {
      // (it is dark on the phone they leave, and on the black edge of the one they come to)
      const [left, body, screen] = [from, to, page].map((el) => el.getBoundingClientRect());
      const on = (r: DOMRect, x: number, y: number) => x > r.left && x < r.right && y > r.top && y < r.bottom;
      skyIntoList(engine.current.dots(), rows, page, true, (x, y) => (on(body, x, y) ? !on(screen, x, y) : on(left, x, y)));
    }
    setGone(true);
  }, [lands, gone, engine]);
  return (
    <div ref={box} className="i-night">
      <div className="i-sky">{!gone && <Sky mode={t < 0 ? "rest" : press ? "think" : "voice"} listen={listen} engine={engine} className="size-full" />}</div>
      <div className="i-told" data-off={press || undefined}>
        <Prompt w={w} off={words.length > 0} />
        <SpokenWords words={words} lines={4} />
      </div>
      <span className="i-count" data-off={press || undefined}>
        {w.counted[sorted] ?? ""}
      </span>
      <Answers w={w} press={press} />
    </div>
  );
}
