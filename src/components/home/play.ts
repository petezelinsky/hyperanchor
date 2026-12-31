"use client";

import { useEffect, useRef, useState, type RefObject } from "react";

/* How the main page's pictures play: each only while it is looked at, from its beginning; with reduced motion it stands as it ends. */

const REDUCED = "(prefers-reduced-motion: reduce)";

/** Whether less motion is asked for, or the page was told to hold still (the button in its foot). */
export function useStill() {
  const [still, setStill] = useState(false);
  useEffect(() => {
    const mq = window.matchMedia(REDUCED);
    const root = document.documentElement;
    const look = () => setStill(mq.matches || root.dataset.motion === "paused");
    look();
    const seen = new MutationObserver(look);
    seen.observe(root, { attributes: true, attributeFilter: ["data-motion"] });
    mq.addEventListener("change", look);
    return () => {
      seen.disconnect();
      mq.removeEventListener("change", look);
    };
  }, []);
  return still;
}

/** How much of `ref` is in sight, in a tab that is shown: nothing, a part, or enough to begin (`share` of it, or of the window). */
function useSight(ref: RefObject<Element | null>, share: number) {
  const [sight, setSight] = useState<"none" | "part" | "seen">("none");
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    let now: typeof sight = "none";
    const say = () => setSight(now === "seen" && document.hidden ? "part" : now);
    const io = new IntersectionObserver(
      ([e]) => {
        const enough = e.intersectionRatio >= share || e.intersectionRect.height >= window.innerHeight * share;
        now = !e.isIntersecting ? "none" : enough ? "seen" : "part";
        say();
      },
      { threshold: [0, share / 2, share, Math.min(1, share * 1.500), 1] },
    );
    io.observe(el);
    document.addEventListener("visibilitychange", say);
    return () => {
      io.disconnect();
      document.removeEventListener("visibilitychange", say);
    };
  }, [ref, share]);
  return sight;
}

/** Whether `ref` is in sight. */
export const useSeen = (ref: RefObject<Element | null>, share = 0.35) => useSight(ref, share) === "seen";

/**
 * A story told in steps: how many of the moments in `times` (ms) have passed since `ref` came into sight. It waits at its
 * beginning; half out of sight it stops where it is and then goes on; gone, it is back at the beginning. After the last
 * step it rests `rest` ms and begins again (0: it has been told, and stays as it ends). `end`: where it stands with reduced motion and before the page
 * is alive (else after its last step).
 */
export function useSteps(ref: RefObject<Element | null>, times: readonly number[], { rest = 0, share = 0.35, end = times.length }: { rest?: number; share?: number; end?: number } = {}) {
  const sight = useSight(ref, share);
  const still = useStill();
  const [step, setStep] = useState(end);
  const [round, setRound] = useState(0);
  const at = useRef(0);
  useEffect(() => {
    if (still) return setStep(end);
    const go = (to: number) => {
      at.current = to;
      setStep(to);
    };
    go(sight === "none" && (rest || at.current < times.length) ? 0 : at.current);
    if (sight !== "seen") return;
    const from = at.current;
    const past = from ? times[from - 1] : 0;
    const timers = times.slice(from).map((ms, i) => setTimeout(() => go(from + i + 1), ms - past));
    if (rest)
      timers.push(
        setTimeout(() => {
          at.current = 0;
          setRound((r) => r + 1);
        }, times[times.length - 1] - past + rest),
      );
    return () => timers.forEach(clearTimeout);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- the times are the story's own
  }, [sight, still, round]);
  return { step, seen: sight === "seen", still };
}

/**
 * The agent's face lives: it blinks now and then, and its eyes go to the pointer while that moves. (Their place is two
 * CSS variables on the face, --x and --y; when the pointer rests they are given back to the picture it stands in.) With
 * `all`, several faces under `ref` are one, and take them from there.
 */
export function useFace(ref: RefObject<HTMLElement | null>, awake = true, all = false) {
  const still = useStill();
  const seen = useSeen(ref, 0.050);
  useEffect(() => {
    const faces = ref.current?.querySelectorAll<SVGElement>(".i-face") ?? [];
    const shown = faces[faces.length >> 1];
    const face = all ? ref.current : shown;
    if (!face || !shown || still || !seen || !awake) return;
    let blink = 0;
    let open = 0;
    let rest = 0;
    const next = () => {
      blink = window.setTimeout(() => {
        face.style.setProperty("--open", "0.367");
        open = window.setTimeout(() => face.style.setProperty("--open", "1"), 130);
        next();
      }, 3200 + Math.random() * 3600);
    };
    next();
    const look = (e: PointerEvent) => {
      if (e.pointerType === "touch") return;
      const { left, top, width, height } = shown.getBoundingClientRect();
      const dx = e.clientX - left - width / 2;
      const dy = e.clientY - top - height / 2;
      const far = Math.hypot(dx, dy) || 1;
      const pull = Math.min(1, far / 260);
      face.style.setProperty("--x", ((dx / far) * pull).toFixed(3));
      face.style.setProperty("--y", ((dy / far) * pull).toFixed(3));
      clearTimeout(rest);
      rest = window.setTimeout(() => {
        face.style.removeProperty("--x");
        face.style.removeProperty("--y");
      }, 2600);
    };
    window.addEventListener("pointermove", look, { passive: true });
    return () => {
      [blink, open, rest].forEach(clearTimeout);
      window.removeEventListener("pointermove", look);
      face.style.removeProperty("--open");
      face.style.removeProperty("--x");
      face.style.removeProperty("--y");
    };
  }, [ref, still, seen, awake, all]);
}

/** Seconds left of a round of `minutes`, as the app writes them, counted down while it is in sight. */
export function useRound(running: boolean, minutes = 25, from = 3) {
  const [left, setLeft] = useState(minutes * 60 - from);
  useEffect(() => {
    if (!running) return;
    const id = setInterval(() => setLeft((s) => (s > 1 ? s - 1 : minutes * 60)), 1000);
    return () => clearInterval(id);
  }, [running, minutes]);
  return `${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}`;
}
