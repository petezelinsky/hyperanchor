"use client";

import { memo, type CSSProperties } from "react";
import { SparkIcon } from "../icons";
import { BARS, RHYTHM, RISE, WEEK_DONE, weekAt } from "./scenes";

const DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

/**
 * 4 · Analytics, the week: the number counts up, the last sixteen weeks come out a star a day beside it, the days rise
 * as bars, and Claude writes a line about the week.
 */
export function WeekScene({ t }: { t: number }) {
  return <Week {...weekAt(t)} />;
}

const Week = memo(function Week(s: ReturnType<typeof weekAt>) {
  return (
    <div className="wl-card wl-week" data-on={s.shown}>
      <div className="wl-week-top">
        <div>
          <span className="wl-week-label">This week</span>
          <div className="wl-week-count">
            <b className="font-display">{s.count}</b>
            <span>tasks done</span>
          </div>
          <span className="wl-week-delta" data-on={s.compared}>
            {/* Analytics' arrow beside a comparison */}
            <svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="M6 10V2M2.5 5.5 6 2l3.5 3.5" />
            </svg>
            20 more than this time last week
          </span>
        </div>
        <div className="wl-rhythm">
          <span className="wl-week-label">16 weeks, a star a day</span>
          <div className="an-rh-g wl-stars" data-on={s.stars}>
            <Stars />
          </div>
        </div>
      </div>

      <div className="wl-chart">
        {BARS.map(([done, open], c) => (
          <div key={c} className="wl-bar">
            <div style={{ transitionDuration: `${RISE.ms}ms`, transitionDelay: `${c * RISE.next}ms` }}>
              {open > 0 && <i className="wl-open" style={{ "--n": open } as CSSProperties} />}
              <i style={{ "--n": done } as CSSProperties} />
            </div>
          </div>
        ))}
        <div className="wl-avg">
          <span>avg 6.5</span>
        </div>
      </div>
      <div className="wl-days">
        {DAYS.map((day) => (
          <span key={day}>{day}</span>
        ))}
        <b>Today</b>
      </div>

      <div className="wl-summary" data-st={s.summary}>
        <span className="wl-spark" data-press={s.press}>
          <SparkIcon size={15} />
        </span>
        <div className="wl-summary-text">
          <p className="wl-summary-idle">
            <b>AI summary</b>
            <span className="wl-summary-dot"> · </span>a few words about your week
          </p>
          <div className="wl-summary-wait">
            <i data-motion="" className="skeleton" />
            <i data-motion="" className="skeleton" />
            <i data-motion="" className="skeleton" />
          </div>
          <p className="wl-summary-line">A strong week: {WEEK_DONE} done, twice last week’s, and most of it before Friday.</p>
        </div>
      </div>
    </div>
  );
});

/** A star a day, a week a column; the fullest days twinkle, each at its own pace. */
const Stars = memo(function Stars() {
  return RHYTHM.flatMap((week, w) =>
    [...week].map((level, r) => (
      <i
        key={`${w}-${r}`}
        data-s={level}
        style={{ "--w": w, "--r": r, ...(level === "4" ? { "--tw": `${4.2 + ((w * 7 + r) % 5) * 0.7}s`, "--td": `${-((w * 13 + r * 5) % 11) * 0.6}s` } : null) } as CSSProperties}
      />
    )),
  );
});
