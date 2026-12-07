"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import type { Goal, Obstacle } from "@/lib/types";
import { HttpError, request } from "../useTasks";

/** After a try that found the service away or today's budget for looks used up, the next waits this long. */
const PAUSE_MS = 5 * 60_000;
/** A look covers a few goals at a time (the server says when more wait): at most this many in a row. */
const ROUNDS = 6;

/** What a look is about: the open goals' words and dates. When it changes, Claude may need to look again. */
const printOf = (goals: Goal[]) =>
  goals
    .filter((g) => !g.reachedAt)
    .map((g) => [g.id, g.title, g.description, g.due ?? "", g.dueKind ?? ""].join("\u001f"))
    .sort()
    .join("\u001e");

type Run = { busy: boolean; again: boolean; pausedUntil: number; read: boolean; asked: string };
const fresh = (): Run => ({ busy: false, again: false, pausedUntil: 0, read: false, asked: "" });

/**
 * The obstacles Claude sees on the way to the goals, for the Roadmap. While `on` (the Roadmap is open, the server has
 * Claude, the person hasn't turned looks off, and the goals are saved), it reads them and asks the server to look again
 * at goals that are new or changed; the server decides which need it and pays for it from its own small budget.
 * Problems stay quiet: the Roadmap simply shows what there is.
 */
export function useObstacles({ on, goals, todayKey, account }: { on: boolean; goals: Goal[]; todayKey: string; account: string }) {
  const [obstacles, setObstacles] = useState<Obstacle[]>([]);
  const print = printOf(goals);
  // What the latest render wants, for a look that runs after it.
  const want = useRef({ on, key: `${print}|${todayKey}`, today: todayKey });
  want.current = { on, key: `${print}|${todayKey}`, today: todayKey };
  const st = useRef<Run>(fresh());

  // Another account in the same tab starts from nothing (a look still on its way for the last one is let go).
  useEffect(() => {
    setObstacles([]);
    st.current = fresh();
  }, [account]);

  const run = useCallback(async () => {
    const s = st.current;
    if (s.busy) {
      s.again = true;
      return;
    }
    const w = want.current;
    if (!w.on || (s.read && s.asked === w.key)) return;
    s.busy = true;
    const mine = () => st.current === s;
    try {
      // What there is, at once (cheap), before asking for a new look.
      if (!s.read) {
        const r = (await request("/api/goals/obstacles")) as { obstacles?: Obstacle[] } | null;
        if (!mine()) return;
        if (r?.obstacles) setObstacles(r.obstacles);
        s.read = true;
      }
      if (Date.now() < s.pausedUntil) return;
      for (let i = 0; i < ROUNDS; i++) {
        const r = (await request("/api/goals/obstacles", { method: "POST", body: JSON.stringify({ today: w.today }) })) as {
          obstacles?: Obstacle[];
          more?: boolean;
        } | null;
        if (!mine()) return;
        if (r?.obstacles) setObstacles(r.obstacles);
        if (!r?.more) break;
      }
      s.asked = w.key;
    } catch (e) {
      // No network, the service away, or today's budget for looks used up: a while later. Anything else (refused,
      // failed) waits until the goals change.
      if (!(e instanceof HttpError) || e.status === 429 || e.status === 503) s.pausedUntil = Date.now() + PAUSE_MS;
      else s.asked = w.key;
    } finally {
      s.busy = false;
      if (s.again && mine()) {
        s.again = false;
        void run();
      }
    }
  }, []);

  useEffect(() => {
    if (!on) return;
    // A goal being typed changes with every key: the look waits until it has settled.
    const timer = setTimeout(() => void run(), st.current.read ? 900 : 0);
    return () => clearTimeout(timer);
  }, [on, print, todayKey, run]);

  return obstacles;
}
