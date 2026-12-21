"use client";

import { memo, useId, useLayoutEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
import { ArrowRightIcon, CheckIcon, SparkIcon } from "../icons";
import { buttonClass } from "../ui";
import { FILL_MS, GOAL, PLANNED, TODAY, roadAt, roadMap } from "./scenes";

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
/** The goals ahead, a lane each (they stand side by side, `lane` of five): it turns to its goal at `y`, dotted where
 *  nothing is planned yet, and draws itself after `d` in `t` (s). */
const GOALS = [
  { name: "Lisbon fund", lane: 0, y: 92, dots: true, d: 0.35, t: 0.95 },
  { name: "Half-marathon", lane: 1, y: 128, dots: false, d: 0.25, t: 0.85 },
  { name: "10 dishes", lane: 2, y: 166, dots: true, d: 0.15, t: 0.75 },
];
/** The goal you are heading for: its lane in ink, its steps planned part of the way, dots after that. */
const LEAD = { name: "Portfolio site", lane: 3, y: GOAL, d: 0.05, t: 0.75 };
/** The road behind you: how far down each lane has come since November, a step done on it as a dot… */
const PAST = [298, 338, 318, 348];
const DONE = [
  [0, 291],
  [1, 292],
  [1, 305],
  [1, 316],
  [1, 329],
  [2, 294],
  [2, 308],
  [3, 301],
  [3, 313],
  [3, 324],
  [3, 337],
  [4, 318],
  [4, 333],
  [4, 347],
];
/** …and the goal reached, on the fifth. */
const REACHED = 298;

/**
 * 3 · The Roadmap: one road that goes up. The map draws itself from today up to every goal, the next step is ticked off
 * in the chip (and gets its dot on the road behind you), and Claude plans the part of the lane with no steps yet: its
 * three steps show there as ideas, and the lane fills through them once they are added.
 */
export function RoadScene({ t }: { t: number }) {
  return <Road {...roadAt(t)} />;
}

const Road = memo(function Road(s: ReturnType<typeof roadAt>) {
  const card = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(440);
  // an id for the masks the dotted lanes draw themselves through, fit for url(#…)
  const id = `wl-map${useId().replace(/[^\w-]/g, "")}`;
  const { x, ring, name, lane, reach, steps } = roadMap(width);
  const lead = x(LEAD.lane);

  useLayoutEffect(() => {
    const el = card.current;
    if (!el) return;
    const fit = () => setWidth(el.clientWidth);
    fit();
    const seen = new ResizeObserver(fit);
    seen.observe(el);
    return () => seen.disconnect();
  }, []);

  // A dotted line can't draw itself by its dashes: it shows through a solid one that does (a mask per lane), until all
  // of them stand.
  const dotted = s.drawn ? [] : [...GOALS.filter((g) => g.dots), LEAD];
  const through = (i: number) => (s.drawn ? undefined : `url(#${id}-${i})`);
  const timing = (at: number, ms?: number) => ({ "--d": `${at.toFixed(3)}s`, ...(ms ? { "--t": `${ms}s` } : null) }) as CSSProperties;
  // a goal's ring opens as the line is about to touch it, its name a moment after
  const lands = (g: { lane: number; y: number; d: number; t: number }) => g.d + g.t * reach(g.lane, TODAY, g.y, 6);

  return (
    <div ref={card} className="wl-card wl-road" data-on={s.on}>
      {/* (drawn half a pixel in, where a line one pixel wide is one pixel) */}
      <svg className="wl-map" width={width} height={H} viewBox={`-0.5 -0.5 ${width} ${H}`} aria-hidden="true">
        <defs>
          {dotted.map((g) => (
            <mask key={g.lane} id={`${id}-${g.lane}`} maskUnits="userSpaceOnUse" x="0" y="0" width={width} height={H}>
              <path className="wl-draw" pathLength={1} d={lane(g.lane, TODAY, g.y)} fill="none" stroke="white" strokeWidth={6} style={timing(g.d, g.t)} />
            </mask>
          ))}
        </defs>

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
        <path className="wl-today" d={`M58 ${TODAY}H${width}`} />
        {PAST.map((y, i) => (
          <path key={i} className="wl-lane wl-past" d={`M${x(i)} ${TODAY + 1}V${y}`} />
        ))}
        <path className="wl-lane wl-past" d={lane(4, H, REACHED)} />
        {DONE.map(([i, y]) => (
          <circle key={`${i},${y}`} className="wl-week-dot" cx={x(i)} cy={y} r={1.6} />
        ))}
        <circle className="wl-reached-disc" cx={ring} cy={REACHED} r={5.6} />
        <path className="wl-reached-tick" d={`M${ring - 2.5} ${REACHED + 0.2}l1.8 1.8 3.4-3.7`} />
        <text className="wl-name wl-reached" x={name} y={REACHED} dy=".35em">
          Read 12 books
        </text>

        {GOALS.map((g) =>
          g.dots ? (
            <path key={g.name} className="wl-lane wl-dots" d={lane(g.lane, TODAY, g.y)} mask={through(g.lane)} />
          ) : (
            <path key={g.name} className="wl-lane wl-draw" pathLength={1} d={lane(g.lane, TODAY, g.y)} style={timing(g.d, g.t)} />
          ),
        )}
        <g mask={through(LEAD.lane)}>
          <path className="wl-lane wl-lead wl-dots" d={lane(LEAD.lane, PLANNED, LEAD.y)} />
          <path className="wl-lane wl-lead" d={`M${lead} ${TODAY}V${PLANNED}`} />
        </g>
        <path
          className="wl-fill"
          pathLength={1}
          d={lane(LEAD.lane, PLANNED, LEAD.y)}
          data-on={s.steps === "on"}
          style={{ "--t": `${FILL_MS}ms` } as CSSProperties}
        />
        {steps.map((step, i) => (
          <circle
            key={i}
            className="wl-new-step"
            cx={step.x}
            cy={step.y}
            r={3}
            data-st={s.steps}
            style={{ "--i": i, "--d": `${Math.round(step.at * FILL_MS)}ms` } as CSSProperties}
          />
        ))}

        {GOALS.map((g) => (
          <g key={g.name}>
            <circle className="wl-ring wl-land" cx={ring} cy={g.y} r={4.2} style={timing(lands(g))} />
            <text className="wl-name wl-say" x={name} y={g.y} dy=".35em" style={timing(lands(g) + 0.06)}>
              {g.name}
            </text>
          </g>
        ))}
        <g className="wl-goal" data-on={s.arrived}>
          <circle className="wl-ring wl-lead wl-land" cx={ring} cy={LEAD.y} r={5} style={timing(lands(LEAD))} />
          <circle className="wl-core wl-land" cx={ring} cy={LEAD.y} r={2} style={timing(lands(LEAD) + 0.06)} />
        </g>
        <text className="wl-name wl-lead wl-say" x={name} y={LEAD.y} dy=".35em" style={timing(lands(LEAD) + 0.06)}>
          {LEAD.name}
        </text>

        {/* (under the arrow, which is drawn last: the step's dot comes out from there) */}
        <circle className="wl-week-dot wl-step" cx={lead} cy={TODAY + 10} r={1.6} data-st={s.dot} />
        <path className="wl-arrow" transform={`translate(${lead} ${TODAY})`} d="M0 -10 6.4 6.6 0 3.3 -6.4 6.6Z" />
      </svg>

      {/* The next step, as the Roadmap says it: one of today is ticked off right there, a later one waits by its arrow. */}
      <div className="wl-chip">
        <ChipStep at={s.next ? "past" : "now"} title="Write the About page" day="Today">
          <span className="wl-chip-box" data-on={s.ticked}>
            <CheckIcon size={11} />
          </span>
        </ChipStep>
        <ChipStep at={s.next ? "now" : "next"} title="Pick six projects" day="Tomorrow">
          <ArrowRightIcon size={16} />
        </ChipStep>
      </div>

      <div className="wl-tip" data-st={s.tip}>
        <SparkIcon size={14} />
        <span className="wl-tip-text">
          <span className="wl-tip-wait">
            Planning<span className="wl-tip-more"> the next steps</span>…
          </span>
          <span className="wl-tip-found">Suggested by Claude</span>
        </span>
        <span className={`${buttonClass("primary", "sm")} wl-add wl-press`} data-press={s.press}>
          Add 3 steps
        </span>
      </div>
    </div>
  );
});

/** A step in the chip: when it is done it leaves upward, and the next one comes up from below. */
function ChipStep({ at, title, day, children }: { at: "past" | "now" | "next"; title: string; day: string; children: ReactNode }) {
  return (
    <span className="wl-chip-step" data-at={at}>
      <span className="wl-chip-mark">{children}</span>
      <span>
        <b>{title}</b>
        <small>
          {day} · {LEAD.name}
        </small>
      </span>
    </span>
  );
}
