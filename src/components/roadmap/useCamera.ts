"use client";

/*
 * How near the Roadmap is looked at from, and the way there: the − and + beside it (and on the keyboard), two fingers on
 * a screen or a trackpad, Ctrl or ⌘ with the wheel, a double click. What is under the pointer stays under it, and every
 * step of it is drawn and scrolled in one go, so nothing jumps.
 */
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type RefObject } from "react";
import { flushSync } from "react-dom";
import { reducedMotion } from "../motion";
import { at, framing, heightAt, heightOf, NEAREST, spotAt, youAt, type Plan, type Spot } from "./layout";
import { between, mix } from "./road";

/** How near (0: from afar), where the page is scrolled to (as last drawn), whether it is on its way, and whether you are
 *  out of sight (above the window: -1; under it: 1). */
type Look = { z: number; top: number; moving: boolean; away: -1 | 0 | 1 };

/** As near as it was left, while the app is open. */
let kept = 0;

/** Where you stand, as a place on the way. */
const YOU: Spot = { i: 0, f: 0 };
/** How long a move takes. */
const MOVE = 580;
/** Off softly, and a long soft landing. */
const ease = (t: number) => mix(t * t * (3 - 2 * t), 1 - (1 - t) ** 3, 0.55);
/** Twice as far apart under two fingers comes so much nearer. */
const PINCH = 1.05;

type GestureEvent = UIEvent & { scale: number; clientY: number };

export function useCamera({
  plan,
  goal,
  step,
  flying: frame,
  H,
  foot,
  pageOf,
  top,
  go,
}: {
  /** The plan on the page now, which may be on its way from one to the next (useShift.ts); and the one it goes to. */
  plan: Plan | null;
  goal: Plan | null;
  /** Takes that way on by one frame; and the frame asked for while the map moves by itself, so both go in the same one. */
  step: RefObject<((time: number) => void) | null>;
  flying: RefObject<number>;
  /** The window's height, and how much of it something at its foot covers. */
  H: number;
  foot: number;
  /** The page the way is drawn on. */
  pageOf: () => HTMLElement | null;
  top: () => number;
  go: (y: number) => void;
}) {
  const [look, setLook] = useState<Look>(() => ({ z: kept, top: 0, moving: false, away: 0 }));
  /** Whether the person has chosen how near it is by hand, since a goal was last opened. */
  const hands = useRef(false);
  /** What a move works with, as it is now. */
  const live = useRef({ z: look.z, plan, goal, H, foot });
  useLayoutEffect(() => {
    Object.assign(live.current, { plan, goal, H, foot });
  });

  const awayAt = useCallback((y: number, z: number): Look["away"] => {
    const { plan, H, foot } = live.current;
    if (!plan) return 0;
    const you = youAt(plan, z) - y;
    return you < -plan.F.ring ? -1 : you > H - foot + plan.F.ring ? 1 : 0;
  }, []);

  /** From so near, with a place on the way so far down the window. */
  const show = useCallback(
    (z: number, spot: Spot, w: number, moving: boolean) => {
      if (!live.current.plan) return;
      const place = () => {
        const { plan, H, foot } = live.current;
        return between(heightOf(plan!, z, spot) - w, 0, Math.max(0, heightAt(plan!, z) + foot - H));
      };
      live.current.z = z;
      if (hands.current) kept = z;
      const y = place();
      flushSync(() => {
        step.current?.(performance.now());
        setLook({ z, top: y, moving, away: awayAt(y, z) });
      });
      // (The plan may have come a frame further with it.)
      go(place());
    },
    [go, awayAt, step],
  );

  /** Where it is going, while it goes there by itself. */
  const aim = useRef<number | null>(null);
  const stop = useCallback(() => {
    cancelAnimationFrame(frame.current);
    frame.current = 0;
    aim.current = null;
  }, [frame]);
  useEffect(() => stop, [stop]);

  /** Goes there: so near, and that place so far down the window. */
  const fly = useCallback(
    (to: number, spot: Spot, down: number, ms = MOVE) => {
      const { plan, z } = live.current;
      if (!plan) return;
      stop();
      const from = heightOf(plan, z, spot) - top();
      // (At once, but after what is being drawn now.)
      if (!ms || reducedMotion() || (Math.abs(to - z) < 0.001 && Math.abs(down - from) < 1)) return queueMicrotask(() => show(to, spot, down, false));
      aim.current = to;
      const start = performance.now();
      const tick = (now: number) => {
        const t = between((now - start) / ms, 0, 1);
        const e = ease(t);
        show(mix(z, to, e), spot, mix(from, down, e), t < 1);
        if (t < 1) frame.current = requestAnimationFrame(tick);
        else stop();
      };
      frame.current = requestAnimationFrame(tick);
    },
    [show, stop, top, frame],
  );

  /** A step nearer (1) or further off (-1): round you, or round the middle of the window when you are out of sight; or
   *  round the point pointed at. */
  const nudge = useCallback(
    (dir: 1 | -1, point?: number) => {
      const { plan, z, H, foot } = live.current;
      if (!plan) return;
      const now = aim.current ?? z;
      const to = between(dir > 0 ? Math.floor(now + 0.02) + 1 : Math.ceil(now - 0.02) - 1, 0, NEAREST);
      if (to === now && !aim.current) return;
      hands.current = true;
      // From afar all of it is in the window, and you in your place.
      if (to === 0) return fly(0, YOU, Math.min(plan.you, H - foot - plan.F.ring - 24));
      const you = youAt(plan, z) - top();
      const seen = you > 0 && you < H - foot;
      const w = point ?? (seen ? you : (H - foot) / 2);
      fly(to, point === undefined && seen ? YOU : spotAt(plan, z, top() + w), w);
    },
    [fly, top],
  );

  /** Back to where you are; there already, all of the way from afar. */
  const today = useCallback(() => {
    const { plan, z, H, foot } = live.current;
    if (!plan) return;
    const down = Math.min(plan.you, H - foot - plan.F.ring - 24);
    hands.current = true;
    fly(z && Math.abs(youAt(plan, z) - top() - down) < 6 ? 0 : z, YOU, down);
  }, [fly, top]);

  /** The way to one of the goals ahead, all of it in the window: from you up to its name. Nearer than that already, it only
   *  comes into sight. `still`: at once. */
  const frameWay = useCallback(
    (key: string, still = false) => {
      const { plan, goal, z, H, foot } = live.current;
      const all = plan && goal && framing(goal, key, foot);
      if (!all) return;
      const ms = still ? 0 : MOVE;
      if (z < all.z) return fly(all.z, YOU, all.down, ms);
      const sign: Spot = { i: all.i + 1, f: 0 };
      const w = heightOf(plan, z, sign) - top();
      if (w < 24 || w > H - foot - 40) fly(z, sign, between(w, 60, (H - foot) * 0.4), ms);
    },
    [fly, top],
  );

  /** Something behind you comes into sight, from as near as it is looked at. */
  const reveal = useCallback(
    (key: string) => {
      const { plan, z, H, foot } = live.current;
      const x = plan?.behind.find((x) => x.key === key);
      if (!plan || !x) return;
      const you = youAt(plan, z);
      const w = you + at(x.at, z) - top();
      if (w < 40 || w > H - foot - 40) fly(z, spotAt(plan, z, you + at(x.at, z)), (H - foot) * 0.6);
    },
    [fly, top],
  );

  /** The lines right behind you open under you: near enough for each to have its words, and you step up for them. */
  const back = useCallback(() => {
    const { plan, z, H, foot } = live.current;
    if (!plan) return;
    hands.current = true;
    fly(Math.max(z, 1), YOU, Math.min(plan.you, (H - foot) * 0.36));
  }, [fly]);

  // Two fingers, the wheel with Ctrl or ⌘, a double click; and the mouse takes hold of the road where there is nothing to click.
  const ready = !!plan;
  useEffect(() => {
    const page = pageOf();
    const map = page?.parentElement;
    if (!ready || !page || !map) return;
    const loud = { passive: false } as const;
    /** How far down the window a point is. */
    const down = (y: number) => y - page.getBoundingClientRect().top - top();
    /** After the wheel it glides on to where that brings it. */
    let glide: { to: number; spot: Spot; w: number; last: number } | null = null;
    const slide = (now: number) => {
      if (!glide) return;
      const { z } = live.current;
      const next = mix(z, glide.to, 1 - Math.exp(-Math.min(50, now - glide.last) / 75));
      glide.last = now;
      const there = Math.abs(glide.to - next) < 0.004;
      show(there ? glide.to : next, glide.spot, glide.w, !there);
      if (there) return void ((glide = null), stop());
      frame.current = requestAnimationFrame(slide);
    };
    const onWheel = (e: WheelEvent) => {
      if (!e.ctrlKey && !e.metaKey) return void ((glide = null), stop());
      e.preventDefault();
      const { plan, z } = live.current;
      if (!plan || !e.deltaY) return;
      hands.current = true;
      const by = between(e.deltaY * (e.deltaMode ? 16 : 1), -40, 40) * -0.011;
      const w = down(e.clientY);
      const to = between((glide?.to ?? z) + by * PINCH, 0, NEAREST);
      if (reducedMotion()) return show(to, spotAt(plan, z, top() + w), w, false);
      const running = !!glide;
      if (!running) stop();
      glide = { to, spot: spotAt(plan, z, top() + w), w, last: running ? glide!.last : performance.now() };
      if (!running) frame.current = requestAnimationFrame(slide);
    };

    /** Held between two fingers. */
    let held: { z: number; gap: number; spot: Spot; w: number } | null = null;
    const two = (e: TouchEvent) => {
      const [a, b] = [e.touches[0], e.touches[1]];
      return { gap: Math.max(20, Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY)), w: down((a.clientY + b.clientY) / 2) };
    };
    const hold = (gap: number, w: number) => {
      const { plan, z } = live.current;
      hands.current = true;
      glide = null;
      stop();
      held = plan && { z, gap, w, spot: spotAt(plan, z, top() + w) };
    };
    const pull = (gap: number, w: number) => held && show(between(held.z + Math.log2(gap / held.gap) * PINCH, 0, NEAREST), held.spot, w, true);
    const letGo = () => {
      if (!held) return;
      held = null;
      setLook((was) => ({ ...was, moving: false }));
    };
    // (A finger's events all go to what it came down on, also once that is gone from the map: they are heard there then.)
    const under = new Map<EventTarget, () => void>();
    const follow = (t: EventTarget) => {
      if (under.has(t)) return;
      const lost = (e: Event) => {
        if (!map.contains(t as Node)) (e.type === "touchmove" ? onTouchMove : onTouchEnd)(e as TouchEvent);
      };
      for (const x of ["touchmove", "touchend", "touchcancel"]) t.addEventListener(x, lost, loud);
      under.set(t, () => {
        for (const x of ["touchmove", "touchend", "touchcancel"]) t.removeEventListener(x, lost);
      });
    };
    const forget = () => {
      for (const off of under.values()) off();
      under.clear();
    };
    const onTouchStart = (e: TouchEvent) => {
      if (e.target) follow(e.target);
      if (e.touches.length === 2) {
        const { gap, w } = two(e);
        hold(gap, w);
      } else {
        glide = null;
        stop();
        setLook((was) => (was.moving ? { ...was, moving: false } : was));
      }
    };
    const onTouchMove = (e: TouchEvent) => {
      if (!held || e.touches.length < 2) return;
      if (e.cancelable) e.preventDefault();
      const { gap, w } = two(e);
      pull(gap, w);
    };
    const onTouchEnd = (e: TouchEvent) => {
      if (e.touches.length < 2) letGo();
      if (!e.touches.length) forget();
    };
    // (A trackpad in Safari has events of its own; on a phone they come along with the fingers', which do the work.)
    let pad = false;
    const onGesture = (e: Event) => {
      const g = e as GestureEvent;
      e.preventDefault();
      if (e.type === "gesturestart") {
        pad = !held;
        if (pad) hold(1, down(g.clientY));
      } else if (pad && held) pull(Math.max(0.05, g.scale), held.w);
      if (e.type === "gestureend" && pad) {
        pad = false;
        letGo();
      }
    };

    const free = (t: EventTarget | null) => t instanceof Element && !t.closest("button, a, input, textarea");
    const onDouble = (e: MouseEvent) => {
      if (free(e.target)) nudge(e.shiftKey ? -1 : 1, down(e.clientY));
    };
    let grip: { y: number; top: number; id: number } | null = null;
    const onDown = (e: PointerEvent) => {
      if (e.pointerType === "mouse" && e.button === 0 && free(e.target)) grip = { y: e.clientY, top: top(), id: e.pointerId };
    };
    const onMove = (e: PointerEvent) => {
      if (!grip || e.pointerId !== grip.id) return;
      const by = e.clientY - grip.y;
      if (!map.hasAttribute("data-held")) {
        if (Math.abs(by) < 4) return;
        stop();
        map.setAttribute("data-held", "");
        map.setPointerCapture(e.pointerId);
      }
      go(grip.top - by);
    };
    const onUp = () => {
      grip = null;
      map.removeAttribute("data-held");
    };

    map.addEventListener("wheel", onWheel, loud);
    map.addEventListener("touchstart", onTouchStart, { passive: true });
    map.addEventListener("touchmove", onTouchMove, loud);
    map.addEventListener("touchend", onTouchEnd);
    map.addEventListener("touchcancel", onTouchEnd);
    for (const x of ["gesturestart", "gesturechange", "gestureend"]) map.addEventListener(x, onGesture, loud);
    map.addEventListener("dblclick", onDouble);
    map.addEventListener("pointerdown", onDown);
    map.addEventListener("pointermove", onMove);
    map.addEventListener("pointerup", onUp);
    map.addEventListener("pointercancel", onUp);
    return () => {
      forget();
      map.removeEventListener("wheel", onWheel);
      map.removeEventListener("touchstart", onTouchStart);
      map.removeEventListener("touchmove", onTouchMove);
      map.removeEventListener("touchend", onTouchEnd);
      map.removeEventListener("touchcancel", onTouchEnd);
      for (const x of ["gesturestart", "gesturechange", "gestureend"]) map.removeEventListener(x, onGesture);
      map.removeEventListener("dblclick", onDouble);
      map.removeEventListener("pointerdown", onDown);
      map.removeEventListener("pointermove", onMove);
      map.removeEventListener("pointerup", onUp);
      map.removeEventListener("pointercancel", onUp);
    };
  }, [ready, pageOf, top, go, show, stop, nudge, frame]);

  /** The page was scrolled by hand: what is far from the window isn't drawn, and the way back shows once you are out of sight. */
  const scrolled = useCallback(
    (y: number) => {
      if (frame.current) return;
      const { z, H } = live.current;
      const away = awayAt(y, z);
      setLook((was) => (was.moving || (was.away === away && Math.abs(was.top - y) < H * 0.35) ? was : { ...was, top: y, away }));
    },
    [awayAt, frame],
  );

  return useMemo(() => ({ ...look, hands, fly, nudge, today, frameWay, reveal, back, scrolled, you: YOU }), [look, fly, nudge, today, frameWay, reveal, back, scrolled]);
}
export type Camera = ReturnType<typeof useCamera>;
