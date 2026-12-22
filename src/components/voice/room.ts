"use client";

import { useEffect, useState } from "react";

/*
 * Where everything on Speak's screen stands, in px: the sky in the middle, the words under it, and at the foot what has
 * been added so far and the buttons. It stands like this for the whole talk: nothing moves to make room for anything.
 */

/** A window at least this tall has room for all of it; in a shorter one (a phone on its side) it stands closer. */
const TALL = 500;
/** A line of what is said. */
export const WORDS_LINE = 32;
/** The line under the words that says how many tasks are in the list: how high it is, and how far over the buttons. */
export const COUNT_LINE = 20;
/** The buttons: how high they are, and how far their lower edge is from the foot of the window (tall, short). */
export const BUTTONS = 44;
const BUTTONS_UP = [66, 22];
const COUNT_UP = [16, 8];
/** Between the words and the line under them. */
const APART = [12, 6];

export type Room = {
  w: number;
  h: number;
  /** How large the sky is, and where it begins. */
  sky: number;
  skyTop: number;
  /** Where the words begin, and how many lines of them there are. */
  wordsTop: number;
  lines: number;
  /** From the foot of the window: where the count stands, and the buttons. */
  count: number;
  buttons: number;
};

export function roomFor(w: number, h: number): Room {
  const short = h >= TALL ? 0 : 1;
  const buttons = BUTTONS_UP[short];
  const count = buttons + BUTTONS + COUNT_UP[short];
  const foot = count + COUNT_LINE + APART[short];
  const skyTop = h * (short ? 0.05 : 0.13);
  // As large as leaves room under it for three lines of words.
  const sky = Math.max(110, Math.min(400, 0.445 * h, (h - skyTop - foot - 3 * WORDS_LINE) / 1.07, w - 40));
  const wordsTop = skyTop + sky * 1.07;
  const lines = Math.max(1, Math.min(4, Math.floor((h - wordsTop - foot) / WORDS_LINE)));
  return { w, h, sky, skyTop, wordsTop, lines, count, buttons };
}

/** The same, kept up to date as the window changes. */
export function useRoom(): Room {
  const [room, setRoom] = useState(() => (typeof window === "undefined" ? roomFor(1280, 800) : roomFor(window.innerWidth, window.innerHeight)));
  useEffect(() => {
    const on = () => setRoom((was) => (was.w === window.innerWidth && was.h === window.innerHeight ? was : roomFor(window.innerWidth, window.innerHeight)));
    on();
    window.addEventListener("resize", on);
    return () => window.removeEventListener("resize", on);
  }, []);
  return room;
}
