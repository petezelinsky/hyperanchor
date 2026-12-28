"use client";

import { matches, TOUCH } from "./media";

/*
 * A light answer in the hand, where the browser can give one (Android's can; an iPhone's have no way to). Only for what
 * a finger has just done, one touch, one answer; what comes by itself never does.
 */

/** Added, ticked off, sent to another place, lifted to be carried: each has its own feel (ms). */
const FEEL = { add: 8, done: 12, move: 8, lift: 14 } as const;

export function buzz(what: keyof typeof FEEL) {
  if (matches(TOUCH)) navigator.vibrate?.(FEEL[what]);
}
