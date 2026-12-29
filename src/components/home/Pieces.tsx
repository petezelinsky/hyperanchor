"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { clamp } from "../sky/noise";
import { between, COUNT, dayAt, focus, goal, late, lighter, NARROW, type Piece, type Stage, voice, week, WIDE } from "./pieces";
import { useSeen, useStill } from "./play";

/** The five things they show, how long each is looked at once it stands there, and how long the way to it takes (ms). */
const SHOWS = [voice, week, lighter, goal, focus];
const STAYS = [4800, 2600, 2600, 3900, 5200];
const WAY = 1750;
/** (what a page without scripts shows: a moment of the voice) */
const MOMENT = 1.32;

const shape = ({ x, y, w, h, turn, ink }: Piece) => ({
  x: (-w / 2).toFixed(2),
  y: (-h / 2).toFixed(2),
  width: w.toFixed(2),
  height: h.toFixed(2),
  rx: (Math.min(w, h) / 2).toFixed(2),
  transform: `translate(${x.toFixed(2)} ${y.toFixed(2)})${turn ? ` rotate(${turn.toFixed(2)})` : ""}`,
  fillOpacity: ink,
});

/**
 * What Hyperanchor does, told by thirty pieces that are the same ones from beginning to end: a voice; its words as the
 * tasks of a week; what is too much for today on the days with room; the days of a goal; and a while for one thing alone.
 * `says`: the line under each.
 */
export function Pieces({ says, days, one, label }: { says: string[]; days: string[]; one: string; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const pieces = useRef<(SVGRectElement | null)[]>([]);
  const seen = useSeen(box, 0.25);
  const still = useStill();
  const [stage, setStage] = useState<Stage>(WIDE);
  const [live, setLive] = useState(false);
  const [now, setNow] = useState(0);
  // Where the story is: what they show, what they come from, and since when each (ms of its own clock, which stops out of sight).
  const at = useRef({ to: 0, from: -1, since: 0, before: 0, clock: 0 });
  const pointer = useRef({ x: 0, on: 0, want: 0 });

  useEffect(() => {
    const el = box.current!;
    const look = () => setStage(el.clientWidth < 600 ? NARROW : WIDE);
    look();
    setLive(true);
    const ro = new ResizeObserver(look);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const show = useCallback((to: number) => {
    const a = at.current;
    if (to === a.to) return;
    Object.assign(a, { to, from: a.to, before: a.since, since: a.clock });
    setNow(to);
  }, []);

  useEffect(() => {
    const draw = (whole = false) => {
      const { to, from, since, before, clock } = at.current;
      const t = clock - since;
      const p = pointer.current;
      const one = (k: number, i: number, ms: number) => (k === 0 ? voice(i, ms / 1000 + MOMENT, stage, p.on * Math.exp(-(((i - 14.5) * (stage.narrow ? 12.1 : 36) - p.x) ** 2) / (2 * (stage.W / 13) ** 2))) : SHOWS[k](i, ms / 1000, stage));
      for (let i = 0; i < COUNT; i++) {
        const el = pieces.current[i];
        if (!el) continue;
        // (what a thing does by itself begins once it is there)
        const b = one(to, i, whole ? (to ? 1e5 : 0) : from < 0 ? t : Math.max(0, t - WAY * 0.8));
        const way = whole || from < 0 ? 1 : clamp((t - late(i, to)) / WAY, 0, 1);
        const s = shape(way < 1 ? between(one(from, i, clock - before), b, way, stage) : b);
        for (const [name, value] of Object.entries(s)) el.setAttribute(name === "fillOpacity" ? "fill-opacity" : name, name === "fillOpacity" ? (0.12 + 0.88 * (value as number)).toFixed(3) : String(value));
      }
    };
    if (still) return draw(true);
    if (!seen) return draw();
    let raf = 0;
    let last = 0;
    const frame = (time: number) => {
      const a = at.current;
      a.clock += last ? Math.min(100, time - last) : 0;
      last = time;
      const p = pointer.current;
      p.on += (p.want - p.on) * 0.08;
      if (a.clock - a.since > STAYS[a.to] + (a.from < 0 ? 0 : WAY)) show((a.to + 1) % SHOWS.length);
      draw();
      raf = requestAnimationFrame(frame);
    };
    raf = requestAnimationFrame(frame);
    return () => cancelAnimationFrame(raf);
  }, [seen, still, stage, now, show]);

  return (
    <div
      ref={box}
      className="hp-pieces"
      data-live={live || undefined}
      data-narrow={stage.narrow || undefined}
      onPointerMove={(e) => {
        if (e.pointerType === "touch") return;
        const r = e.currentTarget.getBoundingClientRect();
        Object.assign(pointer.current, { x: ((e.clientX - r.left) / r.width - 0.5) * stage.W, want: 1 });
      }}
      onPointerLeave={() => (pointer.current.want = 0)}
    >
      <svg viewBox={`0 0 ${stage.W} ${stage.H}`} role="img" aria-label={label}>
        {Array.from({ length: COUNT }, (_, i) => (
          <rect key={i} ref={(el) => void (pieces.current[i] = el)} {...shape(voice(i, MOMENT, WIDE))} />
        ))}
        <g className="hp-days-under" data-on={now === 1 || now === 2 || undefined}>
          {days.map((day, i) => (
            <text key={day} x={dayAt(i, stage)} y={stage.H - (stage.narrow ? 12 : 10)} data-today={i === 3 || undefined}>
              {day}
            </text>
          ))}
        </g>
        <Clock on={now === 4} still={still} stage={stage} one={one} />
      </svg>
      <p className="hp-caption">
        {says.map((line, i) => (
          <span key={line} data-on={i === now || undefined}>
            {line}
          </span>
        ))}
      </p>
      <div className="hp-steps">
        {says.map((line, i) => (
          <button key={line} type="button" aria-label={line} aria-current={i === now || undefined} onClick={() => show(i)} />
        ))}
      </div>
    </div>
  );
}

/** The time left, in the middle of the minutes, over the one thing it is for. */
function Clock({ on, still, stage, one }: { on: boolean; still: boolean; stage: Stage; one: string }) {
  const [left, setLeft] = useState(24 * 60 + 57);
  useEffect(() => {
    if (!on || still) return;
    setLeft(24 * 60 + 57);
    const id = setInterval(() => setLeft((s) => s - 1), 1000);
    return () => clearInterval(id);
  }, [on, still]);
  return (
    <g className="hp-clock" data-on={on || undefined}>
      <text x={stage.W / 2} y={stage.H / 2 + (stage.narrow ? 9 : 15)}>{`${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}`}</text>
      <text x={stage.W / 2} y={stage.H / 2 + (stage.narrow ? 31 : 42)}>
        {one}
      </text>
    </g>
  );
}
