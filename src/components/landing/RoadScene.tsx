"use client";

import { memo, useId, useLayoutEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import { SparkIcon } from "../icons";
import { Passed, You } from "../roadmap/Drawing";
import { lengths, mix, ribbon, spot, straight, way } from "../roadmap/road";
import { tracking } from "../roadmap/type";
import { buttonClass } from "../ui";
import { GOALS, roadAt, roadMap, STEPS } from "./scenes";

/** The card's height (landing.css); its width is measured (a narrow card sets the next step in two lines, as a phone does). */
const H = 356;
/** The next step's ring and the arrow that is you, and a check behind you: their radius. */
const RING = 14;
const DONE = 8;
/** The edge of a road with nothing planned on it, as on the page. */
const EDGE = 1.5;

/** The roads as shapes, and the line each one draws itself along: wide near you, narrow far off. */
function roads({ x, end, goals, next, you }: ReturnType<typeof roadMap>) {
  const road = (y: number) => mix(4, 10.5, Math.max(0, y / you));
  const turn = (y: number) => mix(15, 24, y / goals[0]);
  const to = (i: number, from: number) => way(x, from, goals[i], end, turn(goals[i]));
  /** Where the plan ends: just over the next step's ring. */
  const planned = next - RING - 9;
  const rest = to(0, planned);
  const len = lengths(rest);
  return {
    gray: [1, 2].map((i) => ({ i, line: line(to(i, next)), d: ribbon(to(i, next), road) })),
    lead: { line: line(to(0, you)), d: ribbon(to(0, you), road), empty: ribbon(to(0, you), (y) => road(y) - 2 * EDGE) },
    plan: ribbon(straight(x, you, planned), road),
    rest: { line: line(rest), d: ribbon(rest, road) },
    /** The three steps that Claude adds stand along the rest of the way, evenly. */
    steps: [0.14, 0.42, 0.7].map((at) => spot(rest, len, at * len[len.length - 1])),
    back: ribbon(straight(x, H + 10, you), () => 5),
  };
}
const line = (points: (readonly [number, number])[]) => `M${points.map((p) => p.join(" ")).join("L")}`;

/** A place in the drawing, for what moves in it. */
const at = (x: number, y: number, scale = 1): CSSProperties => ({ transform: `translate(${x}px, ${y}px) scale(${scale})` });
const timing = (d: number, t?: number) => ({ "--d": `${d}s`, ...(t ? { "--t": `${t}s` } : null) }) as CSSProperties;

/** Words with their middle at `y`. Letters with a straight stem carry air on their left: they are set that much further out. */
function Words({ x, y, size, lines, className }: { x: number; y: number; size: number; lines: readonly string[]; className: string }) {
  return (
    <text className={className} y={y} style={{ fontSize: size, letterSpacing: `${tracking(size)}em` }}>
      {lines.map((words, i) => (
        <tspan key={words} x={x - (/^[HLPp]/.test(words) ? 0.06 : 0.015) * size} dy={i ? "1.12em" : ".36em"}>
          {words}
        </tspan>
      ))}
    </text>
  );
}

/**
 * 3 · The Roadmap: one road that goes up from you, and a way off it to every goal. It draws itself from where you stand,
 * the next step is ticked off right on it and passes behind you, and Claude plans the part of the way with no steps yet.
 */
export function RoadScene({ t }: { t: number }) {
  return <Road {...roadAt(t)} />;
}

const Road = memo(function Road(s: ReturnType<typeof roadAt>) {
  const card = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(440);
  // an id for the masks the roads draw themselves through, fit for url(#…)
  const id = `wl-road${useId().replace(/[^\w-]/g, "")}`;
  const map = useMemo(() => roadMap(width), [width]);
  const { gray, lead, plan, rest, steps, back } = useMemo(() => roads(map), [map]);
  const { x, names, right, goals, next, you, past, big, wide } = map;

  useLayoutEffect(() => {
    const el = card.current;
    if (!el) return;
    const fit = () => setWidth(el.clientWidth);
    fit();
    const seen = new ResizeObserver(fit);
    seen.observe(el);
    return () => seen.disconnect();
  }, []);

  // A road is a shape, so it can't draw itself by its dashes: it shows through a line along its middle that does, until
  // it stands.
  const mask = (name: string, d: string, draw: string, style?: CSSProperties) => (
    <mask id={`${id}-${name}`} maskUnits="userSpaceOnUse" x="0" y="0" width={width} height={H}>
      <path className={draw} pathLength={1} d={d} style={style} data-on={s.added} />
    </mask>
  );
  const through = (name: string, stands: boolean) => (stands ? undefined : `url(#${id}-${name})`);

  return (
    <div ref={card} className="wl-card wl-road" data-on={s.on}>
      <svg className="wl-map" width={width} height={H} aria-hidden="true">
        <defs>
          {!s.drawn && gray.map((g) => <g key={g.i}>{mask(`${g.i}`, g.line, "wl-draw", timing(0.3 + g.i * 0.1, 0.65 + g.i * 0.15))}</g>)}
          {!s.drawn && mask("lead", lead.line, "wl-draw", timing(0.1, 0.8))}
          {!s.filled && mask("rest", rest.line, "wl-plan")}
        </defs>

        <path className="wl-behind" d={back} />
        {gray.map((g) => (
          <path key={g.i} className="wl-gray" d={g.d} mask={through(`${g.i}`, s.drawn)} />
        ))}
        <g mask={through("lead", s.drawn)}>
          <path className="wl-ink" d={lead.d} />
          <path className="wl-empty" d={lead.empty} />
          <path className="wl-ink" d={plan} />
        </g>
        <path className="wl-ink" d={rest.d} mask={through("rest", s.filled)} />
        {steps.map(([sx, sy], i) => (
          <circle key={i} className="wl-new-step" cx={sx} cy={sy} r={5} data-on={s.added} style={timing([0.2, 0.32, 0.44][i])} />
        ))}

        {GOALS.map((g, i) => (
          <g key={g.name} className="wl-come" style={timing([0.62, 0.9, 1.14][i])}>
            <Words x={names} y={goals[i]} size={g.size} lines={[g.name]} className={i ? "wl-name" : "wl-name wl-first"} />
            <text className="wl-quiet wl-date" x={right} y={goals[i]} dy=".36em" textAnchor="end">
              {g.date}
            </text>
          </g>
        ))}

        {/* Behind you: a step done before, and the one just ticked off, which comes down the road and takes its place. */}
        <g className="wl-move" style={at(0, s.next ? past[1] : past[0])}>
          <Passed x={x} y={0} r={DONE} />
          <text className="wl-quiet" x={names} dy=".36em">
            {STEPS.before}
          </text>
        </g>
        <g className="wl-swap" data-st={s.next ? "in" : "above"} style={timing(0.2)}>
          <text className="wl-quiet" x={names} y={past[0]} dy=".36em">
            {STEPS.now.join(" ")}
          </text>
        </g>
        <g className="wl-move" style={at(x, s.next ? past[0] : next, s.next ? DONE / RING : 1)}>
          <g className="wl-land" style={timing(0.3)}>
            <g className="wl-tick" data-st={s.next ? "past" : s.ticked ? "on" : "off"}>
              <circle r={RING - 1.75} />
              <path pathLength={1} d="M-6.1.5-2 4.5 6.1-4.2" />
            </g>
          </g>
        </g>
        <You x={x} y={you} r={RING} />
        <text className="wl-today" x={names} y={you} dy=".36em">
          Today
        </text>

        {/* In front of you: the next step, and the one after it, which takes its place. */}
        <g className="wl-come" style={timing(0.36)}>
          <g className="wl-swap" data-st={s.next ? "below" : "in"}>
            <Words x={names} y={next} size={big} lines={wide ? [STEPS.now.join(" ")] : STEPS.now} className="wl-name wl-first" />
          </g>
        </g>
        <g className="wl-swap" data-st={s.next ? "in" : "above"} style={timing(0.16)}>
          <Words x={names} y={next} size={big} lines={wide ? [STEPS.next.join(" ")] : STEPS.next} className="wl-name wl-first" />
        </g>
        <g style={at(x, next)}>
          <circle className="wl-open" r={RING - 1.75} data-on={s.next} />
        </g>
      </svg>

      {/* On the part with nothing planned, as an opened goal says it. */}
      <div className="wl-tip" data-st={s.tip} style={{ top: map.tip - 16, left: names, right: width - right }}>
        <SparkIcon size={14} />
        <span className="wl-tip-text">
          <span className="wl-tip-wait">
            Planning<span className="wl-tip-more"> the next steps</span>…
          </span>
          <span className="wl-tip-found">
            Suggested<span className="wl-tip-by"> by Claude</span>
          </span>
        </span>
        <span className={`${buttonClass("primary", "sm")} wl-add wl-press`} data-press={s.press}>
          Add 3 steps
        </span>
      </div>
    </div>
  );
});
