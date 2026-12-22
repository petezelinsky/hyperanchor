"use client";

/*
 * Claude's steps for where a goal has nothing planned ("Plan next steps"). They are only offered: nothing is kept until
 * the person adds them. An offer lasts while the app is open: leaving the Roadmap and coming back finds it where it was,
 * and an answer that comes while another page is open waits here.
 */
import { useCallback, useMemo, useSyncExternalStore } from "react";
import { m } from "@/lib/i18n";
import { dayKey, daysToPlan, type Ahead, type Idea } from "./world";

/** Asking (`think`), the steps on offer, or why there are none (in English: the key for tr()). `spent`: the day whose AI
 *  tokens are all used, so there is nothing to try again before the next one. */
export type Plan = { phase: "think" } | { phase: "offer"; ideas: Idea[] } | { phase: "error"; problem: string; spent?: string };

const PROBLEMS: Record<string, string> = {
  limit: m("That’s all of today’s AI tokens. More tomorrow."),
  busy: m("Claude is busy right now. Try again in a moment."),
  failed: m("Claude couldn’t plan these weeks. Try again."),
  offline: m("You’re offline. Try again when you’re back."),
};

/** By goal (their ids are nobody else's, so another account in the same tab never meets them). */
let kept: ReadonlyMap<string, Plan> = new Map();
const NONE: ReadonlyMap<string, Plan> = new Map();
const watchers = new Set<() => void>();
function set(id: string, p: Plan | null) {
  const next = new Map(kept);
  if (p) next.set(id, p);
  else next.delete(id);
  kept = next;
  for (const w of watchers) w();
}
const watch = (w: () => void) => {
  watchers.add(w);
  return () => void watchers.delete(w);
};

/** Whether Claude is thinking of steps, or some wait for the person's word: they are nowhere but on this page. */
export const stepsOnOffer = () => [...kept.values()].some((p) => p.phase !== "error");

/** Asks Claude for a few steps for the first days of a goal's way with nothing planned. */
async function askFor(g: Ahead, todayKey: string, waiting: () => Set<string>) {
  const days = daysToPlan(g);
  if (!days || kept.get(g.id)?.phase === "think") return;
  const asked: Plan = { phase: "think" };
  set(g.id, asked);
  /** (Nobody waits for the answer once an earlier offer is back: an Undo while Claude was thinking.) */
  const answer = (p: Plan) => kept.get(g.id) === asked && set(g.id, p);
  try {
    // Steps added a moment ago are saved first, so Claude is told of them.
    for (let i = 0; i < 30 && waiting().size; i++) await new Promise((done) => setTimeout(done, 100));
    const res = await fetch(`/api/goals/${g.id}/plan`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ today: todayKey, from: dayKey(days.from), to: dayKey(days.to) }),
    });
    if (res.status === 401) {
      // Signed out: back to the sign-in screen.
      window.location.reload();
      return;
    }
    const body = (await res.json().catch(() => null)) as { steps?: Idea[]; error?: string } | null;
    if (res.ok && body?.steps?.length) answer({ phase: "offer", ideas: body.steps });
    else {
      const why = res.ok ? "failed" : (body?.error ?? "failed");
      answer({ phase: "error", problem: PROBLEMS[why] ?? PROBLEMS.failed, ...(why === "limit" ? { spent: todayKey } : {}) });
    }
  } catch {
    answer({ phase: "error", problem: PROBLEMS.offline });
  }
}

/** `waiting`: the tasks with changes the server hasn't heard of yet. */
export function usePlans(todayKey: string, waiting: () => Set<string>) {
  const all = useSyncExternalStore(
    watch,
    () => kept,
    () => NONE,
  );
  // (A new day has tokens of its own.)
  const plans = useMemo(() => new Map([...all].filter(([, p]) => p.phase !== "error" || !p.spent || p.spent === todayKey)), [all, todayKey]);
  const ask = useCallback((g: Ahead) => void askFor(g, todayKey, waiting), [todayKey, waiting]);
  /** The offer taken (its steps are tasks now) or waved away. */
  const drop = useCallback((id: string) => set(id, null), []);
  /** On offer again (the steps taken were taken back). */
  const offer = useCallback((id: string, ideas: Idea[]) => set(id, { phase: "offer", ideas }), []);

  /** The steps on offer, by goal, for the map. */
  const ideas = useMemo(() => {
    const out = new Map<string, Idea[]>();
    for (const [id, p] of plans) if (p.phase === "offer") out.set(id, p.ideas);
    return out;
  }, [plans]);

  return { plans, ideas, ask, drop, offer };
}
