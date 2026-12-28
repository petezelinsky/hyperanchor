"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { SKY_BANDS, type SkyEngine, type SkyListen } from "../sky/engine";
import { MURMUR_PACE, murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { endArrival, skyIntoList } from "../voice/arrival";
import { SpokenWords } from "../voice/SpokenWords";
import type { Speech } from "./speech";

const voice = new Float32Array(SKY_BANDS);
/** A stretch of the acted-out voice (murmur.ts) with a syllable to every beat. */
const TAKE = 3246;
const TICK = 50;

/**
 * Speak on the main page's phone, as the app has it: the sky listens, the words are written under it as they are said, a
 * line counts the tasks they have become. Then (`landed`) the sky's own stars settle into the list as those tasks
 * (voice/arrival.ts). The voice is acted out: no microphone is ever asked for.
 */
export function Speak({ speech, landed }: { speech: Speech; landed: boolean }) {
  const [t, setT] = useState(0);
  const began = useRef(0);
  const engine = useRef<SkyEngine | null>(null);
  const box = useRef<HTMLDivElement>(null);
  const [gone, setGone] = useState(false);
  useEffect(() => {
    began.current = performance.now();
    const id = setInterval(() => setT(performance.now() - began.current), TICK);
    return () => clearInterval(id);
  }, []);

  const listen = useCallback<SkyListen>(() => {
    const now = performance.now() - began.current;
    const k = speech.beats.filter((at) => now >= at).length - 1;
    const part = k < 0 ? 1 : ((now - speech.beats[k]) / 1000) * MURMUR_PACE;
    return part < 1 ? murmur((TAKE + k + part + 1e-6) / MURMUR_PACE, voice) : null;
  }, [speech]);

  const heard = speech.heard.filter((at) => t >= at).length;
  const sorted = speech.sorted.filter((at) => t >= at).length;
  const talking = t < speech.done;
  useEffect(() => {
    if (sorted) engine.current?.flare(0.5);
  }, [sorted]);

  // The list stands under this screen by now, the new tasks in it: the stars go to their letters from where they are.
  useLayoutEffect(() => {
    if (!landed) return;
    const rows = [...(box.current?.parentElement?.querySelectorAll<HTMLElement>("[data-new]") ?? [])];
    if (engine.current) skyIntoList(engine.current.dots(), rows);
    setGone(true);
  }, [landed]);
  useEffect(() => endArrival, []);

  const words = useMemo(() => speech.words.slice(0, heard).map((text, i) => ({ key: `w${i}`, text, sure: true })), [speech, heard]);
  return (
    <div ref={box} className="hp-speak" data-phase={gone ? "gone" : talking ? "talk" : "sort"}>
      <div className="hp-sky">
        <Sky mode={talking ? "voice" : "think"} listen={listen} engine={engine} className="size-full" />
      </div>
      <div className="hp-said">
        <span className="hp-hint" data-on={t < speech.heard[0] - 200}>
          Listening…
        </span>
        <SpokenWords words={words} lines={4} />
      </div>
      <div className="hp-count" data-on={sorted > 0}>
        {sorted || 1} {sorted > 1 ? "tasks" : "task"} in your list
      </div>
      <div className="hp-two">
        <span className="hp-pill">Cancel</span>
        <span className="hp-pill hp-black" data-press={t >= speech.press && t < speech.done}>
          Done
        </span>
      </div>
    </div>
  );
}
