"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Sky } from "../sky/Sky";
import { endArrival, skyIntoList } from "../voice/arrival";
import { SpokenWords } from "../voice/SpokenWords";
import { Row } from "./ios";
import { useSeen, useStill } from "./play";
import { useTalk } from "./useTalk";
import type { Words } from "./words";

/** How long the list stands before the sky listens again (ms). */
const REST = 6800;

/**
 * Speak, as large as the page: the sky listens, the words come up under it as they are said, and then its own stars
 * settle into the list as the tasks they have become, each with its day (voice/arrival.ts, as in the app). The voice is
 * acted out: no microphone is ever asked for.
 */
export default function SpeakScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const seen = useSeen(box, 0.4);
  const still = useStill();
  const [round, setRound] = useState(0);
  // With reduced motion the list simply stands there.
  if (still) return <div ref={box} className="hp-hear" data-phase="list">{list(w)}</div>;
  return (
    <div ref={box} className="hp-hear-box">
      {seen ? <Talk key={round} w={w} onOver={() => setRound((r) => r + 1)} /> : <div className="hp-hear" />}
    </div>
  );
}

const list = (w: Words) => (
  <div className="hp-found i-part">
    {w.found.map(([title, day, size]) => (
      <Row key={title} title={title} day={day} size={size} isNew />
    ))}
    <span className="i-toast">
      {w.added}
      <b>{w.undo}</b>
    </span>
  </div>
);

function Talk({ w, onOver }: { w: Words; onOver: () => void }) {
  const box = useRef<HTMLDivElement>(null);
  const [landed, setLanded] = useState(false);
  const { speech, t, listen, engine, words } = useTalk(w.said);
  const over = useRef(onOver);
  over.current = onOver;
  useEffect(() => {
    const id = setTimeout(() => over.current(), speech.land + REST);
    return () => {
      clearTimeout(id);
      endArrival();
    };
  }, [speech]);
  const phase = t < speech.done ? "talk" : t < speech.land ? "sort" : "list";
  // The sky turns into the tasks.
  useLayoutEffect(() => {
    if (phase !== "list" || landed) return;
    const el = box.current!;
    if (engine.current) skyIntoList(engine.current.dots(), [...el.querySelectorAll<HTMLElement>("[data-new]")], el.closest<HTMLElement>(".hp-night") ?? undefined, true);
    setLanded(true);
  }, [phase, landed, engine]);
  return (
    <div ref={box} className="hp-hear" data-phase={phase}>
      <div className="hp-sky">{!landed && <Sky mode={phase === "talk" ? "voice" : "think"} listen={listen} engine={engine} className="size-full" />}</div>
      <div className="hp-said">
        <span data-on={t < speech.heard[0] - 200}>{w.listening}</span>
        <SpokenWords words={words} lines={3} />
      </div>
      {list(w)}
    </div>
  );
}
