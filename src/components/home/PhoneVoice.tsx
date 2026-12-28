"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Sky } from "../sky/Sky";
import { endArrival, skyIntoList } from "../voice/arrival";
import { SpokenWords } from "../voice/SpokenWords";
import { Finger } from "./ios";
import { nightfall, type Room } from "./night";
import { useTalk } from "./useTalk";
import type { Words } from "./words";

/** Where everything stands on a screen of 440 × 956 points (ios/Hyperanchor/Features/Voice/SpeakRoom.swift); `from`: the Speak button's middle. */
const ROOM: Room = { width: 440, height: 957, from: { x: 399, y: 845 }, sky: { x: 220, y: 324 }, radius: 200 };
const GROUND = "#141414";
/** The night falls, and what to do here is read, before the first word is said (ms). */
const LEAD = 1100;

/**
 * Speak, on the phone: the night comes out of the button, the sky listens, the words come up under it, the line over the
 * buttons counts the tasks. `press`: Done is under the finger; `lands`: it gets light, and the sky's stars settle on the
 * titles of the new rows in the list beneath, which are there by then.
 */
export default function PhoneVoice({ w, press, lands }: { w: Words; press: boolean; lands: boolean }) {
  const box = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [dark, setDark] = useState(false);
  const [landed, setLanded] = useState(false);
  const { t, listen, engine, words, sorted } = useTalk(w.said, LEAD);
  useEffect(() => nightfall(canvas.current!, ROOM, GROUND, () => setDark(true)), []);
  useEffect(() => () => endArrival(), []);
  useLayoutEffect(() => {
    if (!lands || landed) return;
    const page = box.current!.closest(".i-screen")!;
    const rows = [...page.querySelectorAll<HTMLElement>("[data-new]")];
    if (engine.current && rows.length) {
      // (the stars of the dark set off in the ink of the page they come to)
      const ink = Number(/\d+/.exec(getComputedStyle(rows[0]).color)?.[0] ?? 0) / 255;
      const stars = engine.current.dots();
      for (let i = 0; i < stars.length; i += 5) {
        stars[i + 3] *= stars[i + 4];
        stars[i + 4] = ink;
      }
      skyIntoList(stars, rows, rows[0].closest<HTMLElement>(".i-pages > div") ?? undefined, true);
    }
    setLanded(true);
  }, [lands, landed, engine]);
  return (
    <div ref={box} className="i-night hp-night" data-dark={dark || undefined} data-lands={lands || undefined}>
      <canvas ref={canvas} />
      <div className="i-sky">{!landed && <Sky mode={t < 0 ? "rest" : press ? "think" : "voice"} listen={listen} engine={engine} className="size-full" />}</div>
      <div className="i-told" data-off={press || undefined}>
        <p className="i-prompt" data-off={words.length > 0 || undefined}>
          <b>{w.prompt[0]}</b>
          <span>{w.prompt[1]}</span>
        </p>
        <SpokenWords words={words} lines={4} />
      </div>
      <span className="i-count" data-off={press || undefined}>
        {w.counted[sorted] ?? ""}
      </span>
      <div className="i-answers" data-off={lands || undefined}>
        <span>{w.cancel}</span>
        <span data-press={press || undefined}>
          {w.ready}
          <Finger on={press && !lands} />
        </span>
      </div>
    </div>
  );
}
