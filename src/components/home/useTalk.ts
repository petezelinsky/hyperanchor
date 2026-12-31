"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { SKY_BANDS, type SkyEngine, type SkyListen } from "../sky/engine";
import { MURMUR_PACE, murmur } from "../sky/murmur";
import { speechOf } from "./speech";

const voice = new Float32Array(SKY_BANDS);
/** A stretch of the acted-out voice (murmur.ts) with a syllable to every beat. */
const TAKE = 3246;
const TICK = 50;

/**
 * A sentence said to the sky, acted out (no microphone is ever asked for): how far it is by now (`t`, ms, from `lead` ms
 * after this began), what the sky hears of it, and its words as they are written down. It is said while `on`, each time
 * from its beginning.
 */
export function useTalk(said: string, lead = 0, on = true) {
  const speech = useMemo(() => speechOf(said), [said]);
  const began = useRef(0);
  const [t, setT] = useState(-lead);
  const engine = useRef<SkyEngine | null>(null);
  useEffect(() => {
    if (!on) return;
    began.current = performance.now() + lead;
    const say = () => setT(performance.now() - began.current);
    say();
    const id = setInterval(say, TICK);
    return () => clearInterval(id);
  }, [speech, lead, on]);
  const listen = useCallback<SkyListen>(() => {
    const now = performance.now() - began.current;
    const k = speech.beats.filter((at) => now >= at).length - 1;
    const part = k < 0 ? 1 : ((now - speech.beats[k]) / 1000) * MURMUR_PACE;
    return part < 1 ? murmur((TAKE + k + part + 1e-6) / MURMUR_PACE, voice) : null;
  }, [speech]);
  const heard = speech.heard.filter((at) => t >= at).length;
  const sorted = speech.sorted.filter((at) => t >= at).length;
  useEffect(() => {
    if (sorted) engine.current?.flare(0.5);
  }, [sorted]);
  const words = useMemo(() => speech.words.slice(0, heard).map((text, i) => ({ key: `w${i}`, text, sure: true })), [speech, heard]);
  return { speech, t, listen, engine, words, sorted };
}
