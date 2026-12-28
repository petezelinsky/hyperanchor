"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { SKY_BANDS, type SkyEngine, type SkyListen } from "../sky/engine";
import { MURMUR_PACE, murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { endArrival, skyIntoList } from "../voice/arrival";
import { SpokenWords } from "../voice/SpokenWords";
import { Row } from "./ios";
import { useSeen, useStill } from "./play";
import { speechOf } from "./speech";
import type { Words } from "./words";

const voice = new Float32Array(SKY_BANDS);
/** A stretch of the acted-out voice (murmur.ts) with a syllable to every beat. */
const TAKE = 3246;
const TICK = 50;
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
  const speech = useMemo(() => speechOf(w.said), [w.said]);
  const [round, setRound] = useState(0);
  // With reduced motion the list simply stands there.
  if (still) return <div ref={box} className="hp-hear" data-phase="list">{list(w)}</div>;
  return (
    <div ref={box} className="hp-hear-box">
      {seen ? <Talk key={round} w={w} speech={speech} onOver={() => setRound((r) => r + 1)} /> : <div className="hp-hear" />}
    </div>
  );
}

const list = (w: Words) => (
  <div className="hp-found i-part">
    {w.found.map(([title, day, size]) => (
      <Row key={title} title={title} day={day} size={size} isNew />
    ))}
    <span className="hp-said-toast">
      {w.added}
      <b>{w.undo}</b>
    </span>
  </div>
);

function Talk({ w, speech, onOver }: { w: Words; speech: ReturnType<typeof speechOf>; onOver: () => void }) {
  const [t, setT] = useState(0);
  const began = useRef(0);
  const engine = useRef<SkyEngine | null>(null);
  const box = useRef<HTMLDivElement>(null);
  const [landed, setLanded] = useState(false);
  const over = useRef(onOver);
  over.current = onOver;
  useEffect(() => {
    began.current = performance.now();
    const id = setInterval(() => {
      const now = performance.now() - began.current;
      setT(now);
      if (now > speech.land + REST) over.current();
    }, TICK);
    return () => {
      clearInterval(id);
      endArrival();
    };
  }, [speech]);

  const listen = useCallback<SkyListen>(() => {
    const now = performance.now() - began.current;
    const k = speech.beats.filter((at) => now >= at).length - 1;
    const part = k < 0 ? 1 : ((now - speech.beats[k]) / 1000) * MURMUR_PACE;
    return part < 1 ? murmur((TAKE + k + part + 1e-6) / MURMUR_PACE, voice) : null;
  }, [speech]);

  const heard = speech.heard.filter((at) => t >= at).length;
  const sorted = speech.sorted.filter((at) => t >= at).length;
  const phase = t < speech.done ? "talk" : t < speech.land ? "sort" : "list";
  useEffect(() => {
    if (sorted) engine.current?.flare(0.5);
  }, [sorted]);
  // The sky turns into the tasks.
  useLayoutEffect(() => {
    if (phase !== "list" || landed) return;
    const el = box.current!;
    if (engine.current) skyIntoList(engine.current.dots(), [...el.querySelectorAll<HTMLElement>("[data-new]")], el.closest<HTMLElement>(".hp-night") ?? undefined);
    setLanded(true);
  }, [phase, landed]);

  const words = useMemo(() => speech.words.slice(0, heard).map((text, i) => ({ key: `w${i}`, text, sure: true })), [speech, heard]);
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
