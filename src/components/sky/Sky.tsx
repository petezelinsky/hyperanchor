"use client";

import { useEffect, useLayoutEffect, useRef } from "react";
import { SkyEngine, type SkyListen, type SkyMode } from "./engine";

/**
 * The starry sky (engine.ts) as a canvas that fills the box it is given; the stars come out as it mounts. `listen` is
 * asked once a frame while `mode` is "voice" (whichever was passed last), `size` makes the circle smaller (the dots keep
 * theirs), `shown` false folds the stars back into the middle, `paused` holds them still where they are.
 */
export function Sky({
  mode = "rest",
  size = 1,
  shown = true,
  paused = false,
  listen,
  className = "",
}: {
  mode?: SkyMode;
  size?: number;
  shown?: boolean;
  paused?: boolean;
  listen?: SkyListen;
  className?: string;
}) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const engine = useRef<SkyEngine | null>(null);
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
