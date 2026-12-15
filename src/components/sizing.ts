"use client";

import { useEffect, useRef } from "react";
import { dayDiff, parseYmd } from "@/lib/dates";
import { isSize, sameTitle, SIZE_BATCH } from "@/lib/sizes";
import type { SplitPart, Task } from "@/lib/types";
import { parseSplit } from "@/lib/validate";
import { HttpError, request } from "./useTasks";

/*
 * Claude's size guesses, as the page asks for them (the server: /api/tasks/size). Two kinds: a new task's, while it is
 * written (`guessSize`), and the tasks on screen that have no size yet, a few dozen at a time in the background
 * (`useSizeGuesses`). Guesses have a small budget of their own each day: once the server says it is used up, or busy,
 * the page waits a while before asking again, and a title already guessed is answered from memory.
 */

/**
 * What Claude guessed for a title: a size (0 to 5), a task of the person's it is like (or null), and for a big task of
 * several jobs the parts it offers (or null).
 */
export type Guess = { size: number; like: { title: string; date: string } | null; split: SplitPart[] | null };

// Until when nothing is asked (the day's guesses used up, or the server busy): shared by both kinds of guess.
let heldUntil = 0;
const hold = (ms: number) => {
  heldUntil = Math.max(heldUntil, Date.now() + ms);
};
/** How long to wait after a refusal: the day's guesses used up (429) wait longest, a busy server (503) a little. */
const waitFor = (status: number) => (status === 429 ? 30 * 60_000 : status === 503 ? 3 * 60_000 : 60_000);

// Titles already guessed in this visit (the same words are never asked twice).
const known = new Map<string, Guess>();

/** Claude's guess for a task being written, or null (no title, no network, or no answer just now). */
export async function guessSize(title: string, signal: AbortSignal): Promise<Guess | null> {
  const key = sameTitle(title);
  if (!key) return null;
  const hit = known.get(key);
  if (hit) return hit;
  if (Date.now() < heldUntil) return null;
  try {
    const res = (await request("/api/tasks/size", { method: "POST", body: JSON.stringify({ title: title.trim() }), signal })) as (Guess & { split?: unknown }) | null;
    if (!res || !isSize(res.size)) return null;
    const guess: Guess = { size: res.size, like: res.like && typeof res.like.title === "string" ? res.like : null, split: parseSplit(res.split ?? null) ?? null };
    if (known.size > 300) known.clear();
    known.set(key, guess);
    return guess;
  } catch (e) {
    if (e instanceof HttpError && (e.status === 429 || e.status === 503)) hold(waitFor(e.status));
    return null;
  }
}

/**
 * Sizes the tasks loaded on the page that have none yet, in the background: the days nearest today first, up to
 * SIZE_BATCH at a time, one request after another. The server keeps each size as Claude's guess (and never over a size
 * the person picked), with the parts it offers for a big task; `sized` shows them here. Each task is asked about once a
 * visit; a task still waiting to be saved waits (the server doesn't know it yet).
 */
export function useSizeGuesses({
  on,
  tasks,
  todayKey,
  waitingIds,
  sized,
}: {
  /** Guesses are wanted (the person hasn't turned them off) and possible (the server has an Anthropic key). */
  on: boolean;
  tasks: Record<string, Task>;
  todayKey: string;
  waitingIds: () => Set<string>;
  sized: (sizes: Record<string, number>, splits: Record<string, SplitPart[]>) => void;
}) {
  const latest = useRef({ on, tasks, todayKey, waitingIds, sized });
  latest.current = { on, tasks, todayKey, waitingIds, sized };
  const asked = useRef(new Set<string>());
  const busy = useRef(false);
  // A run that came while a request was out: it runs once that request is back.
  const missed = useRef(false);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);

  useEffect(() => {
    const later = (ms: number) => {
      clearTimeout(timer.current);
      timer.current = setTimeout(() => void run(), ms);
    };
    async function run() {
      const l = latest.current;
      if (!l.on) return;
      if (busy.current) return void (missed.current = true);
      if (document.visibilityState === "hidden") return;
      if (Date.now() < heldUntil) return later(heldUntil - Date.now() + 1000);
      const waiting = l.waitingIds();
      const today = parseYmd(l.todayKey);
      let held = 0;
      const todo = Object.values(l.tasks).filter((t) => {
        if (isSize(t.size) || asked.current.has(t.id) || !t.title.trim()) return false;
        if (waiting.has(t.id)) return void held++, false;
        return true;
      });
      if (!todo.length) {
        // A task the server doesn't have yet is asked about once it does.
        if (held) later(4000);
        return;
      }
      const away = (t: Task) => dayDiff(parseYmd(t.date), today);
      // Today, then the days ahead and behind it by how near they are (ahead first when it's a tie).
      todo.sort((a, b) => Math.abs(away(a)) - Math.abs(away(b)) || away(b) - away(a));
      const batch = todo.slice(0, SIZE_BATCH).map((t) => t.id);
      busy.current = true;
      try {
        const res = (await request("/api/tasks/size", { method: "POST", body: JSON.stringify({ ids: batch }) })) as {
          sizes?: Record<string, number>;
          splits?: Record<string, unknown>;
          error?: string;
        } | null;
        // Asked once a visit; when the answer stopped short (an error), the ones left unsized are asked again later.
        for (const id of batch) if (!res?.error || (res.sizes && id in res.sizes)) asked.current.add(id);
        const splits: Record<string, SplitPart[]> = {};
        for (const [id, split] of Object.entries(res?.splits ?? {})) {
          const offer = parseSplit(split);
          if (offer) splits[id] = offer;
        }
        if (res?.sizes) latest.current.sized(res.sizes, splits);
        // Some were sized, the rest not (the day's guesses ran out midway, say): those wait as a refusal would.
        if (res?.error) {
          const wait = waitFor(res.error === "limit" ? 429 : res.error === "busy" ? 503 : 0);
          hold(wait);
          later(wait + 1000);
        } else if (todo.length > batch.length || missed.current) later(400);
      } catch (e) {
        const status = e instanceof HttpError ? e.status : 0;
        // Claude couldn't size these (422, 502): they aren't asked about again this visit. Anything else: later.
        if (status === 422 || status === 502) {
          for (const id of batch) asked.current.add(id);
          later(400);
        } else if (status !== 401) {
          hold(waitFor(status));
          later(waitFor(status) + 1000);
        }
      } finally {
        busy.current = false;
        missed.current = false;
      }
    }
    if (!on) return;
    // A moment after the tasks change (a load, a new task), so a burst of changes makes one request.
    later(1200);
    const onVisible = () => document.visibilityState === "visible" && later(1200);
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      clearTimeout(timer.current);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }, [on, tasks]);
}
