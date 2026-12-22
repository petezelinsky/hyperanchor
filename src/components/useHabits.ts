"use client";

import { useEffect, useRef, useState } from "react";
import type { Habit } from "@/lib/suggest";
import { request } from "./useTasks";

type Found = { habits: Habit[]; usual: number; at: number };
const NOTHING: Habit[] = [];
/** How long what was read for a day is good for (ms): after that it is read again, the old shown meanwhile. */
const FRESH = 5 * 60_000;
/** Days leafed through quickly aren't asked about one by one: only the one the person stops on (ms). */
const PAUSE = 150;

const isHabit = (h: unknown): h is Habit => {
  const x = h as Habit | null;
  return !!x && typeof x.key === "string" && typeof x.title === "string" && (x.goalId === null || typeof x.goalId === "string");
};

/**
 * What the person's own history offers for a day (GET /api/tasks/habits; src/lib/suggest.ts): asked for the day on
 * screen (`day`; null when there is none to ask about) and kept while the page is open, so a day looked at again shows
 * at once. Nothing is offered until the answer has come, or when it can't be had (no network, say): the day is whole
 * without it, and it is asked again once the network is back, or the person is. `usual` is how many tasks a day of theirs
 * usually holds (0: not known).
 */
export function useHabits(account: string, day: string | null, todayKey: string): { habits: Habit[]; usual: number } {
  const cache = useRef(new Map<string, Found>());
  const [, redraw] = useState(0);
  const [back, setBack] = useState(0);
  useEffect(() => {
    const again = () => document.visibilityState === "visible" && setBack((n) => n + 1);
    window.addEventListener("online", again);
    document.addEventListener("visibilitychange", again);
    return () => {
      window.removeEventListener("online", again);
      document.removeEventListener("visibilitychange", again);
    };
  }, []);
  const id = day ? `${account} ${todayKey} ${day}` : null;
  useEffect(() => {
    if (!id || !day) return;
    const had = cache.current.get(id);
    if (had && Date.now() - had.at < FRESH) return;
    const timer = setTimeout(() => {
      request(`/api/tasks/habits?day=${day}&today=${todayKey}`)
        .then((res: { habits?: unknown; usual?: unknown } | null) => {
          const habits = Array.isArray(res?.habits) ? res.habits.filter(isHabit) : [];
          cache.current.set(id, { habits, usual: typeof res?.usual === "number" ? res.usual : 0, at: Date.now() });
          redraw((n) => n + 1);
        })
        // Not read (offline, the server is busy): nothing is offered, and nothing is said about it.
        .catch(() => {});
    }, had ? 0 : PAUSE);
    return () => clearTimeout(timer);
  }, [id, day, todayKey, back]);
  const found = id ? cache.current.get(id) : undefined;
  return { habits: found?.habits ?? NOTHING, usual: found?.usual ?? 0 };
}
