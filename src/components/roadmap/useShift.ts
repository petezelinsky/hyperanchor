"use client";

/*
 * The Roadmap's plan changes: a step is done or moved, a goal is opened, something comes in the way. The road goes from
 * the old plan to the new one in one soft move (layout.ts, blendPlan), so nothing jumps. When only the window changes,
 * everything is simply in its new place.
 */
import { useEffect, useMemo, useRef, useState } from "react";
import { reducedMotion } from "../motion";
import type { CastOf } from "./cast";
import { blendPlan, sameWay, type Plan, type Seen } from "./layout";
import { between } from "./road";

/** How long it takes; and quick off the mark, with a long soft landing. */
export const SHIFT = 460;
const ease = (t: number) => 1 - (1 - t) ** 3;

/** How much of everything showed, by its key: what leaves goes from there. */
export type SeenBy = ReadonlyMap<string, Seen>;
type Run = { to: Plan | null; cast: CastOf; from: Plan | null; was: SeenBy; t: number };
const NONE: SeenBy = new Map();

export function useShift(plan: Plan | null, cast: CastOf) {
  /** What the page shows now (the page says so after every render). */
  const seen = useRef<SeenBy>(NONE);
  const [run, setRun] = useState<Run>({ to: plan, cast, from: null, was: NONE, t: 1 });
  let now = run;
  if (plan !== run.to || cast !== run.cast) {
    const half = run.from && run.to ? blendPlan(run.from, run.to, ease(run.t)) : run.to;
    if (cast === run.cast) now = { ...run, to: plan };
    else if (plan && half && !reducedMotion() && !sameWay(half, plan)) now = { to: plan, cast, from: half, was: new Map([...run.was, ...seen.current]), t: 0 };
    else now = { to: plan, cast, from: null, was: NONE, t: 1 };
    setRun(now);
  }

  /** The camera's frame while it moves by itself (useCamera.ts): the two then go in the same one. */
  const flying = useRef(0);
  const step = useRef<((time: number) => void) | null>(null);
  const { from, to, t, was } = now;
  useEffect(() => {
    if (!from) return;
    const start = performance.now();
    const go = (time: number) => {
      const t = between((time - start) / SHIFT, 0, 1);
      setRun((r) => (r.from !== from ? r : t < 1 ? { ...r, t } : { ...r, from: null, was: NONE, t: 1 }));
    };
    step.current = go;
    let frame = requestAnimationFrame(function tick() {
      const time = performance.now();
      if (!flying.current) go(time);
      if (time - start < SHIFT) frame = requestAnimationFrame(tick);
      else go(time);
    });
    return () => {
      cancelAnimationFrame(frame);
      step.current = null;
    };
  }, [from]);

  const shown = useMemo(() => (from && to ? blendPlan(from, to, ease(t)) : to), [from, to, t]);
  return { shown, shifting: !!from, was, seen, step, flying };
}
