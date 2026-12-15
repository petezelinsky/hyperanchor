"use client";

import { useId, useLayoutEffect, useRef, useState, type CSSProperties } from "react";
import { CheckIcon, SparkIcon } from "../icons";
import { buttonClass } from "../ui";
import { roadAt, roadMap } from "./scenes";

/** The card's height; its width is measured (the goals' column moves in on a narrow card). */
const H = 356;
/** Up the side: the months ahead and the year where it turns, today, and a month behind. */
const MONTHS = [
  ["Jun", 91],
  ["May", 126],
  ["Apr", 160],
  ["Mar", 195],
  ["Feb", 226],
] as const;
/** The goals ahead: a lane at `x` turns to its goal at `y`, dotted where nothing is planned yet; how it draws (s). */
const GOALS = [
  { name: "Lisbon fund", x: 84, y: 92, dots: true, d: 0.35, t: 0.95, land: 1.3 },
  { name: "Half-marathon", x: 98, y: 128, dots: false, d: 0.25, t: 0.85, land: 1.1 },
  { name: "10 dishes", x: 112, y: 166, dots: true, d: 0.15, t: 0.75, land: 0.9 },
];
/** The goal you are heading for: its lane in ink, its steps planned up to `planned`, dots after that. */
const LEAD = { name: "Portfolio site", x: 126, y: 204, planned: 242 };
/** The road behind you: each lane since November, a step done on it as a dot, and the goal reached. */
const PAST = [
  [84, 298],
  [98, 338],
  [112, 318],
  [126, 348],
];
const DONE = [
  [84, 291],
  [98, 292],
  [98, 305],
  [98, 316],
  [98, 329],
  [112, 294],
  [112, 308],
  [126, 301],
  [126, 313],
  [126, 324],
  [126, 337],
  [140, 318],
  [140, 333],
  [140, 347],
];
const TODAY = 280;
const REACHED = 298;

/**
 * 3 · The Roadmap: one road that goes up. The map draws itself from today up to every goal, the next step is ticked off
 * in the chip (and gets its dot on the road behind you), and Claude plans the part of the lane with no steps yet.
 */
export function RoadScene({ t }: { t: number }) {
  const s = roadAt(t);
  const card = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(440);
  // an id for the masks the dotted lanes draw themselves through, fit for url(#…)
  const id = `wl-map${useId().replace(/[^\w-]/g, "")}`;
  const { ring, lane, steps } = roadMap(width);
  const lead = lane(LEAD.x, LEAD.planned, LEAD.y);

  useLayoutEffect(() => {
    const el = card.current;
    if (!el) return;
    const fit = () => setWidth(el.clientWidth);
    fit();
    const seen = new ResizeObserver(fit);
    seen.observe(el);
    return () => seen.disconnect();
  }, []);

  // A dotted line can't draw itself by its dashes: it shows through a solid one that does (a mask per lane, by its x).
  const dotted = [
    ...GOALS.filter((g) => g.dots).map((g) => ({ x: g.x, d: lane(g.x, TODAY, g.y), at: g.d, ms: g.t })),
    { x: LEAD.x, d: lead, at: 0.3, ms: 0.45 },
  ];
  const through = (x: number) => `url(#${id}-${x})`;
  const timing = (at: number, ms?: number) => ({ "--d": `${at}s`, ...(ms ? { "--t": `${ms}s` } : null) }) as CSSProperties;

  return (
    <div ref={card} className="wl-card wl-road" data-on={s.drawn}>
      <svg className="wl-map" width={width} height={H} aria-hidden="true">
        <defs>
          {dotted.map((m) => (
            <mask key={m.x} id={`${id}-${m.x}`} maskUnits="userSpaceOnUse" x="0" y="0" width={width} height={H}>
              <path className="wl-draw" pathLength={1} d={m.d} fill="none" stroke="white" strokeWidth={6} style={timing(m.at, m.ms)} />
            </mask>
          ))}
        </defs>

        <g className="wl-base">
          {MONTHS.map(([month, y]) => (
            <text key={month} x={48} y={y} dy=".35em" textAnchor="end">
              {month}
            </text>
          ))}
          <text x={48} y={258} dy=".35em" textAnchor="end" className="wl-year">
            2027
          </text>
          <text x={48} y={TODAY} dy=".35em" textAnchor="end" className="wl-now">
            Today
          </text>
          <text x={48} y={330} dy=".35em" textAnchor="end">
            Nov
          </text>
          <path className="wl-today" d={`M58 ${TODAY + 0.5}H${width}`} />
          {PAST.map(([x, y]) => (
            <path key={x} className="wl-lane wl-past" d={`M${x} ${TODAY + 1}V${y}`} />
          ))}
          <path className="wl-lane wl-past" d={lane(140, 356, REACHED)} />
          {DONE.map(([x, y]) => (
            <circle key={`${x},${y}`} className="wl-week-dot" cx={x} cy={y} r={1.6} />
          ))}
          <circle className="wl-reached-disc" cx={ring} cy={REACHED} r={5.6} />
          <path className="wl-reached-tick" d={`M${ring - 2.5} ${REACHED + 0.2}l1.8 1.8 3.4-3.7`} />
          <text className="wl-name wl-reached" x={ring + 16} y={REACHED} dy=".35em">
            Read 12 books
          </text>
        </g>

        {GOALS.map((g) =>
          g.dots ? (
            <path key={g.name} className="wl-lane wl-dots" d={lane(g.x, TODAY, g.y)} mask={through(g.x)} />
          ) : (
            <path key={g.name} className="wl-lane wl-draw" pathLength={1} d={lane(g.x, TODAY, g.y)} style={timing(g.d, g.t)} />
          ),
        )}
        <path className="wl-lane wl-lead wl-dots" d={lead} mask={through(LEAD.x)} />
        <path className="wl-fill" pathLength={1} d={lead} data-on={s.filled} />
        <path className="wl-lane wl-lead wl-draw" pathLength={1} d={`M${LEAD.x} ${TODAY}V${LEAD.planned}`} style={timing(0.05, 0.25)} />
        {steps.map(([x, y], i) => (
          <circle key={i} className="wl-new-step" cx={x} cy={y} r={3} data-on={s.filled} style={timing([0.2, 0.42, 0.62][i])} />
        ))}
        <circle className="wl-week-dot wl-step" cx={LEAD.x} cy={TODAY + 10} r={2.2} data-on={s.stepDone} />

        {GOALS.map((g) => (
          <g key={g.name}>
            <circle className="wl-ring wl-land" cx={ring} cy={g.y} r={4.2} style={timing(g.land)} />
            <text className="wl-name wl-say" x={ring + 16} y={g.y} dy=".35em" style={timing(g.land + 0.1)}>
              {g.name}
            </text>
          </g>
        ))}
        <circle className="wl-ring wl-lead wl-land" cx={ring} cy={LEAD.y} r={5} style={timing(0.75)} />
        <circle className="wl-core wl-land" cx={ring} cy={LEAD.y} r={2} style={timing(0.81)} />
        <text className="wl-name wl-lead wl-say" x={ring + 16} y={LEAD.y} dy=".35em" style={timing(0.85)}>
          {LEAD.name}
        </text>
        <path className="wl-arrow wl-base" transform={`translate(${LEAD.x} ${TODAY})`} d="M0 -10 6.4 6.6 0 3.3 -6.4 6.6Z" />
      </svg>

      <div className="wl-chip">
        <span className="wl-chip-box" data-on={s.ticked}>
          <CheckIcon size={11} />
        </span>
        <span className="wl-chip-steps" data-on={s.next}>
          <span>
            <b>Write the About page</b>
            <small>Today · {LEAD.name}</small>
          </span>
          <span>
            <b>Pick six projects</b>
            <small>Tomorrow · {LEAD.name}</small>
          </span>
        </span>
      </div>

      <div className="wl-tip" data-st={s.tip}>
        <SparkIcon size={14} />
        <span className="wl-tip-text">
          <span className="wl-tip-wait">
            Planning<span className="wl-tip-more"> the next steps</span>…
          </span>
          <span className="wl-tip-found">Suggested by Claude</span>
        </span>
        <span className={`${buttonClass("primary", "sm")} wl-add rounded-full!`} data-press={s.press}>
          Add 3 steps
        </span>
      </div>
    </div>
  );
}
