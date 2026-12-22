"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { Goal, Obstacle } from "@/lib/types";
import { readWaved, saveWaved } from "../prefs";
import { HttpError, request } from "../useTasks";

/** After a try that found the service away or today's budget for looks used up, the next waits this long. */
const PAUSE_MS = 5 * 60_000;
/** Goals just changed are looked at once they have settled: a date moved and put back with Undo is no change at all, and
 *  what is in the way doesn't change under one's hands. */
const SETTLE_MS = 9_000;
/** A look covers one goal (the server says when more wait): at most this many in a row. */
const ROUNDS = 12;

/** What a look is about: the open goals' words and dates. When it changes, Claude may need to look again. */
const printOf = (goals: Goal[]) =>
  goals
    .filter((g) => !g.reachedAt)
    .map((g) => [g.id, g.title, g.description, g.due ?? "", g.dueKind ?? ""].join("\u001f"))
    .sort()
    .join("\u001e");

type Run = { busy: boolean; again: boolean; pausedUntil: number; read: boolean; asked: string };
const fresh = (): Run => ({ busy: false, again: false, pausedUntil: 0, read: false, asked: "" });
const NONE: ReadonlySet<string> = new Set();
/** Counted from the plan here (snags.ts), not named by Claude: the server doesn't know it. */
const isOwn = (o: Obstacle) => o.id.startsWith("own:");
const byDay = (a: Obstacle, b: Obstacle) => (a.day < b.day ? -1 : a.day > b.day ? 1 : a.id < b.id ? -1 : 1);

/**
 * The obstacles Claude sees on the way to the goals, for the Roadmap. They are read as soon as there are goals to read
 * them for (`read`: the server has Claude, the person hasn't turned looks off, the goals are loaded), so the Roadmap
 * opens with them in place. While the Roadmap is open and the goals are saved (`look`), the server is also asked to look
 * again at goals that are new or changed; it decides which need it and pays for it from its own small budget. An
 * obstacle that isn't the person's can be taken off (`remove`) and put back (`restore`); the next look is told. What the
 * plan itself says is in the way is waved away on this device only (`waved`). Problems stay quiet: the Roadmap simply
 * shows what there is.
 */
export function useObstacles({ read, look, goals, todayKey, account }: { read: boolean; look: boolean; goals: Goal[]; todayKey: string; account: string }) {
  const [list, setList] = useState<Obstacle[]>([]);
  // Taken off here. A list that was on its way from the server before the removal got there doesn't bring them back.
  const [off, setOff] = useState<ReadonlySet<string>>(NONE);
  const print = printOf(goals);
  // What the latest render wants, for a look that runs after it.
  const want = useRef({ read, look, key: `${print}|${todayKey}`, today: todayKey });
  want.current = { read, look, key: `${print}|${todayKey}`, today: todayKey };
  const st = useRef<Run>(fresh());

  // Another account in the same tab starts from nothing (a look still on its way for the last one is let go).
  useEffect(() => {
    setList([]);
    setOff(NONE);
    st.current = fresh();
  }, [account]);

  const run = useCallback(async () => {
    const s = st.current;
    if (s.busy) {
      s.again = true;
      return;
    }
    const w = want.current;
    if (!w.read || (s.read && (!w.look || s.asked === w.key))) return;
    s.busy = true;
    const mine = () => st.current === s;
    try {
      // What there is, at once (cheap), before asking for a new look.
      if (!s.read) {
        const r = (await request("/api/goals/obstacles")) as { obstacles?: Obstacle[] } | null;
        if (!mine()) return;
        if (r?.obstacles) setList(r.obstacles);
        s.read = true;
      }
      if (!want.current.look || Date.now() < s.pausedUntil) return;
      for (let i = 0; i < ROUNDS; i++) {
        let r: { obstacles?: Obstacle[]; more?: boolean } | null;
        try {
          r = (await request("/api/goals/obstacles", { method: "POST", body: JSON.stringify({ today: w.today }) })) as typeof r;
        } catch (e) {
          // Claude wouldn't look at this goal (it waits until its words change): the others still get their look.
          if (e instanceof HttpError && e.status === 422 && mine()) continue;
          throw e;
        }
        if (!mine()) return;
        if (r?.obstacles) setList(r.obstacles);
        if (!r?.more) break;
        // The Roadmap was left with goals still waiting: they are looked at when it opens again.
        if (!want.current.look) return;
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

  const changed = useRef({ print, at: 0 });
  useEffect(() => {
    // (Goals that have only just been loaded aren't a change.)
    if (changed.current.print !== print) changed.current = { print, at: st.current.read ? Date.now() : 0 };
    if (!read) return;
    const timer = setTimeout(() => void run(), st.current.read ? Math.max(900, changed.current.at + SETTLE_MS - Date.now()) : 0);
    return () => clearTimeout(timer);
  }, [read, look, print, todayKey, run]);

  // What is said about one obstacle reaches the server in the order it was said: an Undo right after "Not an obstacle"
  // waits for the removal to get there, so the two can't arrive the other way round.
  const told = useRef(new Map<string, Promise<void>>());
  const tell = useCallback((id: string, removed: boolean) => {
    const sent = (told.current.get(id) ?? Promise.resolve()).then(() => request(`/api/goals/obstacles/${id}`, { method: "PATCH", body: JSON.stringify({ removed }) }));
    const last = sent.then(
      () => {},
      () => {},
    );
    told.current.set(id, last);
    void last.then(() => {
      if (told.current.get(id) === last) told.current.delete(id);
    });
    return sent;
  }, []);

  const [waved, setWaved] = useState(NONE);
  useEffect(() => setWaved(new Set(readWaved())), [account]);
  const wave = useCallback((id: string, off: boolean) => {
    const ids = [...readWaved().filter((x) => x !== id), ...(off ? [id] : [])];
    saveWaved(ids);
    setWaved(new Set(ids));
  }, []);

  /** Takes an obstacle off the Roadmap: gone at once here, then on the server. Resolves false when the server couldn't
   *  be told (it is back on the line then). */
  const remove = useCallback(async (o: Obstacle) => {
    if (isOwn(o)) {
      wave(o.id, true);
      return true;
    }
    const s = st.current;
    setOff((prev) => new Set(prev).add(o.id));
    try {
      await tell(o.id, true);
      return true;
    } catch (e) {
      // Gone on the server already (a new look replaced it, or its goal went): nothing to put back.
      if (e instanceof HttpError && e.status === 404) return true;
      if (st.current === s)
        setOff((prev) => {
          const next = new Set(prev);
          next.delete(o.id);
          return next;
        });
      return false;
    }
  }, [tell, wave]);

  /** Puts back an obstacle that was taken off (Undo). */
  const restore = useCallback(async (o: Obstacle) => {
    if (isOwn(o)) return wave(o.id, false);
    const s = st.current;
    try {
      await tell(o.id, false);
    } catch {
      // The server doesn't have it any more, or can't be reached: it stays off.
      return;
    }
    if (st.current !== s) return;
    // (A list read in between came without it.)
    setList((prev) => (prev.some((x) => x.id === o.id) ? prev : [...prev, o].sort(byDay)));
    setOff((prev) => {
      const next = new Set(prev);
      next.delete(o.id);
      return next;
    });
  }, [tell, wave]);

  const obstacles = useMemo(() => (off.size ? list.filter((o) => !off.has(o.id)) : list), [list, off]);
  return { obstacles, waved, remove, restore };
}
