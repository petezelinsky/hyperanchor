"use client";

import { useEffect, useLayoutEffect, useRef, type RefObject } from "react";
import { SkyEngine, type SkyListen, type SkyState } from "./engine";

/**
 * The starry sky (engine.ts) as a canvas that fills the box it is given; the stars come out as it mounts. `listen` is
 * asked once a frame while `mode` is "voice" (whichever was passed last), `size` makes the circle smaller (the dots keep
 * theirs), `shown` false folds the stars back into the middle, `paused` holds them still where they are. `engine`: the
 * sky itself, while it is there, for whoever wants to make it flare.
 */
export function Sky({
  mode = "rest",
  size = 1,
  shown = true,
  paused = false,
  listen,
  engine: lent,
  className = "",
}: Partial<SkyState> & { listen?: SkyListen; engine?: RefObject<SkyEngine | null>; className?: string }) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const own = useRef<SkyEngine | null>(null);
  const engine = lent ?? own;
  const heard = useRef(listen);
  useLayoutEffect(() => {
    heard.current = listen;
  });
  useLayoutEffect(() => {
    const el = canvas.current;
    if (!el) return;
    const sky = new SkyEngine(el, { mode, size, shown, paused });
    sky.listen = () => heard.current?.() ?? null;
    engine.current = sky;
    return () => {
      sky.destroy();
      engine.current = null;
    };
    // Made once: what changes after that goes through set().
  }, []);
  useEffect(() => {
    engine.current?.set({ mode, size, shown, paused });
  }, [mode, size, shown, paused]);
  return <canvas ref={canvas} aria-hidden="true" className={`block ${className}`} />;
}
