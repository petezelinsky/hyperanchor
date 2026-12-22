"use client";

import { useEffect, useState } from "react";

/*
 * Where everything in Speak stands, in px. The screen opens as the whole window: the sky in the middle, the words under
 * it. With the first phrase the sky gets smaller and goes up, and the to-do list comes into sight under it; the app makes
 * room for the two above its work area (`height`: TaskApp.tsx), so both sides measure here.
 */

/** A window at least this tall has a place for the sky; in a shorter one (a phone on its side) the words come first. */
export const TALL = 500;
/** Narrower than this the page has no sidebar and scrolls as a whole (Tailwind's md). */
const WIDE = 768;
/** A line of what is said, and the app's own bar on a phone (which the sky covers). */
export const WORDS_LINE = 32;
export const PHONE_BAR = 52;
/** How far up from the bottom of the window the foot reaches (Done), in a tall window and in a short one. */
const FOOT = 126;
const FOOT_SHORT = 84;
/** The same over the list, where the foot is lower. */
const FOOT_OVER = 92;

export type Room = {
  w: number;
  h: number;
  tall: boolean;
  phone: boolean;
  /** The whole window: how large the sky is and where it begins, how many lines of words fit under it, and the foot. */
  sky: number;
  skyTop: number;
  wordsUnder: number;
  most: number;
  foot: number;
  /** Over the list: the same of the sky there, where the words begin and how many lines of them there are. */
  small: number;
  smallTop: number;
  wordsTop: number;
  lines: number;
  /** How far down the sky and the words reach over the list, the room the app leaves above its work area, the foot. */
  reach: number;
  height: number;
  footOver: number;
};

export function roomFor(w: number, h: number): Room {
  const tall = h >= TALL;
  const phone = w < WIDE;
  const foot = tall ? FOOT : FOOT_SHORT;
  const skyTop = tall ? 0.138 * h : 0.06 * h;
  // As large as leaves room under it for three lines of words above the foot.
  const sky = Math.max(120, Math.min(400, 0.445 * h, (h - skyTop - foot - 3 * WORDS_LINE) / 1.07, w - 40));
  const wordsUnder = skyTop + sky * 1.07;
  const most = Math.max(1, Math.min(4, Math.floor((h - wordsUnder - foot) / WORDS_LINE)));
  const small = phone ? Math.max(104, Math.min(160, 0.19 * h)) : Math.max(112, Math.min(208, 0.23 * h));
  const smallTop = phone ? 10 : 14;
  const lines = h < 640 ? 1 : 2;
  const wordsTop = smallTop + small + 6;
  // (a short window keeps the list whole: the words stand at its foot, beside Done)
  const reach = tall ? wordsTop + lines * WORDS_LINE + 10 : 0;
  const height = phone ? Math.max(0, reach - PHONE_BAR) : reach;
  return { w, h, tall, phone, sky, skyTop, wordsUnder, most, foot, small, smallTop, wordsTop, lines, reach, height, footOver: FOOT_OVER };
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
