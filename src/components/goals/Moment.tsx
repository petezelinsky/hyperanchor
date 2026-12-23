"use client";

import { useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type PointerEvent } from "react";
import { createPortal } from "react-dom";
import { formatShort, parseYmd } from "@/lib/dates";
import type { GoalProgress } from "@/lib/goals";
import { num, tr, trn } from "@/lib/i18n";
import type { Goal } from "@/lib/types";
import { Face, Tile } from "./Face";
import { CARD_H, CARD_W } from "./grid";
import { MomentEngine } from "./momentEngine";
import "./moment.css";

/** The card stands on the screen at this size (1: as an open goal), as much of it as the window has room for. */
const LARGEST = 1.3;
const sizeFor = (w: number, h: number) => Math.max(0.7, Math.min(LARGEST, (w - 72) / CARD_W, (h - 190) / CARD_H));

/** The slab the card is: so thick, its round corners in so many layers. */
const THICK = 7;
const LAYERS = Array.from({ length: THICK - 1 }, (_, i) => i + 1 - THICK / 2);

/**
 * The moment a goal is reached (momentEngine.ts says what happens): over everything, its card turns to its other side
 * under a night sky, and then goes to its place on the shelf. A click or a key cuts it short. The page keeps the goal's
 * card out of sight meanwhile, makes room for the goal among those reached when it is asked to (`onHome`, then `home`),
 * and says where its tile stands (`landing`). Where there is no shelf (the Roadmap), none of that is given, and the card
 * goes out.
 */
export function Moment({
  goal,
  progress,
  todayKey,
  ai,
  from = null,
  even = true,
  home = false,
  landing,
  onHome,
  onDone,
}: {
  /** The goal as it is now: reached. */
  goal: Goal;
  progress: GoalProgress;
  todayKey: string;
  ai: boolean;
  /** Its card on the screen, which it starts from; null: the card comes up by itself. */
  from?: DOMRect | null;
  /** Whether its words had the grid's sizes there. */
  even?: boolean;
  home?: boolean;
  landing?: () => HTMLElement | null;
  onHome?: () => void;
  onDone: () => void;
}) {
  const parts = {
    root: useRef<HTMLDivElement>(null),
    veil: useRef<HTMLDivElement>(null),
    sky: useRef<HTMLDivElement>(null),
    place: useRef<HTMLDivElement>(null),
    card: useRef<HTMLDivElement>(null),
    shade: useRef<HTMLElement>(null),
    dusk: useRef<HTMLElement>(null),
    glint: useRef<HTMLElement>(null),
    back: useRef<HTMLDivElement>(null),
    words: useRef<HTMLDivElement>(null),
    sheen: useRef<HTMLElement>(null),
    rim: useRef<HTMLElement>(null),
    tile: useRef<HTMLDivElement>(null),
  };
  const engine = useRef<MomentEngine | null>(null);
  /** Gives the browser's own bars their color back. */
  const lights = useRef(() => {});
  const [size] = useState(() => sizeFor(window.innerWidth, window.innerHeight));
  // What the card becomes on the shelf: a tile of this size (`k`: how much smaller than full its paddings are).
  const [tile, setTile] = useState<{ w: number; h: number; k: string } | null>(null);
  const live = useRef({ onHome, onDone, landing });
  live.current = { onHome, onDone, landing };
  const w = CARD_W * size;
  const h = CARD_H * size;
  const { weeks, inWeeks, total } = progress;

  useLayoutEffect(() => {
    const el = Object.fromEntries(Object.entries(parts).map(([name, ref]) => [name, ref.current!])) as { [K in keyof typeof parts]: NonNullable<(typeof parts)[K]["current"]> };
    const radius = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--radius-card")) || 16;
    const e = new MomentEngine(
      { ...el, count: () => el.back.querySelector("[data-count]"), weeks: () => [...el.back.querySelectorAll<HTMLElement>(".mo-page .gl-sq i")], tile: () => parts.tile.current },
      {
        from: from && { x: from.left, y: from.top, w: from.width, h: from.height },
        w,
        h,
        thick: THICK,
        radius: radius * size,
        steps: total,
        seed: parseInt(goal.id.replace(/\D/g, "").slice(-9), 10) || 1,
        words: num,
        onHome: () => (live.current.onHome ? live.current.onHome() : e.land(null)),
        onDone: () => live.current.onDone(),
      },
    );
    engine.current = e;
    el.root.focus({ preventScroll: true });
    // The browser's own bars go dark with the page (phones).
    const bars = document.querySelector<HTMLMetaElement>('meta[name="theme-color"]');
    const was = bars?.content;
    if (bars) bars.content = getComputedStyle(el.veil).backgroundColor;
    lights.current = () => {
      if (bars && was) bars.content = was;
      lights.current = () => {};
    };
    return () => {
      lights.current();
      e.destroy();
    };
    // (one moment, from its beginning to its end: what it is about doesn't change)
  }, []);

  // The page has made room: where the tile stands is where the card goes.
  useLayoutEffect(() => {
    if (!home) return;
    const el = live.current.landing?.();
    const r = el?.getBoundingClientRect();
    const css = el && getComputedStyle(el);
    if (r && css) setTile({ w: r.width, h: r.height, k: css.getPropertyValue("--gl-k") || "1" });
    lights.current();
    engine.current?.land(r && css ? { x: r.left, y: r.top, w: r.width, h: r.height, radius: parseFloat(css.borderTopLeftRadius) || 0 } : null);
  }, [home]);

  // A key cuts it short, and does nothing else (one that belongs to the browser is the browser's).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      e.stopImmediatePropagation();
      if (e.metaKey || e.ctrlKey || e.altKey || e.key === "Shift") return;
      e.preventDefault();
      if (!e.repeat) engine.current?.skip();
    };
    const onSize = () => engine.current?.resize();
    window.addEventListener("keydown", onKey, true);
    window.addEventListener("resize", onSize);
    return () => {
      window.removeEventListener("keydown", onKey, true);
      window.removeEventListener("resize", onSize);
    };
  }, []);

  // The card leans after the pointer (or a finger) that is over it. A tap or a click anywhere cuts it short; a finger that
  // moved the card about was only playing with it.
  const down = useRef<{ x: number; y: number } | null>(null);
  const lean = (e: PointerEvent) => {
    const x = (e.clientX - window.innerWidth / 2) / (w / 2);
    const y = (e.clientY - window.innerHeight / 2) / (h / 2);
    if (Math.abs(x) < 1.12 && Math.abs(y) < 1.12) engine.current?.point(x, y);
    else engine.current?.rest();
  };

  const face = { id: goal.id, title: goal.title, description: goal.description, due: goal, ai: false, reachedAt: goal.reachedAt, weeks, inWeeks, todayKey };
  const page = (inside: React.ReactNode) => <div className="mo-page">{inside}</div>;
  return createPortal(
    <div
      ref={parts.root}
      role="img"
      aria-label={`${tr("Goal reached")}: ${goal.title}`}
      tabIndex={-1}
      data-floating=""
      className="mo gl-scope"
      style={{ "--mo-s": size, "--mo-thick": `${THICK}px` } as CSSProperties}
      onPointerDown={(e) => {
        e.stopPropagation();
        down.current = { x: e.clientX, y: e.clientY };
      }}
      onPointerMove={lean}
      onPointerLeave={() => engine.current?.rest()}
      onPointerUp={(e) => {
        e.stopPropagation();
        const d = down.current;
        down.current = null;
        if (e.pointerType !== "mouse") engine.current?.rest();
        if (d && Math.hypot(e.clientX - d.x, e.clientY - d.y) < 9) engine.current?.skip();
      }}
      onClick={(e) => e.stopPropagation()}
    >
      <div ref={parts.veil} className="mo-veil" />
      <div ref={parts.sky} className="mo-sky" />
      <div ref={parts.place} className="mo-place" inert>
        <div ref={parts.card} className="mo-card">
          <div className="mo-side" style={{ transform: `translateZ(${THICK / 2}px)` }}>
            {page(<Face {...face} ai={ai && goal.ai} even={even} ticked />)}
            <i ref={parts.shade} className="mo-shade" />
          </div>
          {LAYERS.map((z) => (
            <i key={z} className="mo-corner" style={{ transform: `translateZ(${z}px)` }} />
          ))}
          <i className="mo-edge" style={{ transform: "rotateY(-90deg)" }}>
            <i ref={parts.glint} className="mo-glint" />
          </i>
          <i className="mo-edge right" style={{ transform: "rotateY(90deg)" }} />
          <div ref={parts.back} className="mo-side mo-back gl-won" style={{ transform: `rotateY(180deg) translateZ(${THICK / 2}px)` }}>
            <div ref={parts.words}>
              {page(<Face {...face} won took={{ steps: total, over: total > inWeeks ? tr("since {date}", { date: formatShort(parseYmd(goal.createdAt.slice(0, 10))) }) : trn(weeks.length, "in {n} week", "in {n} weeks") }} />)}
            </div>
            {tile && (
              <div ref={parts.tile} className="mo-tile" style={{ width: tile.w, height: tile.h, transform: `scale(${w / tile.w})`, "--gl-k": tile.k } as CSSProperties}>
                <Tile goal={goal} weeks={weeks.length} inWeeks={inWeeks} todayKey={todayKey} />
              </div>
            )}
            <i ref={parts.sheen} className="mo-sheen" />
            <i ref={parts.dusk} className="mo-shade" />
            <i ref={parts.rim} className="mo-rim" />
          </div>
        </div>
      </div>
    </div>,
    document.body,
  );
}
