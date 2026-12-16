"use client";

/*
 * Claude's steps for where a goal's plan runs out ("Plan next steps" in the panel). They are only offered: nothing is
 * kept until the person adds them, and an offer lasts while the Roadmap is open.
 */
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { m } from "@/lib/i18n";
import { dayKey, type Ahead, type Idea } from "./world";

/** Asking (`think`), the steps on offer, or why there are none (in English: the key for tr()). */
export type Plan = { phase: "think" } | { phase: "offer"; ideas: Idea[] } | { phase: "error"; problem: string };

const PROBLEMS: Record<string, string> = {
  limit: m("That’s all of today’s AI tokens. More tomorrow."),
  busy: m("Claude is busy right now. Try again in a moment."),
  failed: m("Claude couldn’t plan these weeks. Try again."),
  offline: m("You’re offline. Try again when you’re back."),
};

export function usePlans(todayKey: string) {
  const [plans, setPlans] = useState<ReadonlyMap<string, Plan>>(() => new Map());
  const alive = useRef(true);
  useEffect(() => {
    alive.current = true;
    return () => {
      alive.current = false;
    };
  }, []);
  const set = useCallback((id: string, p: Plan | null) => {
    if (!alive.current) return;
    setPlans((old) => {
      const next = new Map(old);
      if (p) next.set(id, p);
      else next.delete(id);
      return next;
    });
  }, []);

  /** Asks Claude for a few steps for the stretch of a goal with nothing planned, from the day after its last step. */
  const ask = useCallback(
    async (g: Ahead) => {
      if (g.gapFrom === null) return;
      set(g.id, { phase: "think" });
      try {
        const res = await fetch(`/api/goals/${g.id}/plan`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ today: todayKey, from: dayKey(g.gapFrom + 1), to: dayKey(g.tip - 1) }),
        });
        if (res.status === 401) {
          // Signed out: back to the sign-in screen.
          window.location.reload();
          return;
        }
        const body = (await res.json().catch(() => null)) as { steps?: Idea[]; error?: string } | null;
        if (res.ok && body?.steps?.length) set(g.id, { phase: "offer", ideas: body.steps });
        else set(g.id, { phase: "error", problem: PROBLEMS[res.ok ? "failed" : (body?.error ?? "failed")] ?? PROBLEMS.failed });
      } catch {
        set(g.id, { phase: "error", problem: PROBLEMS.offline });
      }
    },
    [todayKey, set],
  );
  /** The offer taken (its steps are tasks now) or waved away. */
  const drop = useCallback((id: string) => set(id, null), [set]);

  /** The steps on offer, by goal, for the map. */
  const ideas = useMemo(() => {
    const out = new Map<string, Idea[]>();
    for (const [id, p] of plans) if (p.phase === "offer") out.set(id, p.ideas);
    return out;
  }, [plans]);

  return { plans, ideas, ask, drop };
}
