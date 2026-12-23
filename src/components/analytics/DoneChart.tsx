"use client";

import { useMemo, type ReactNode } from "react";
import { m, num, tr } from "@/lib/i18n";
import type { Period } from "@/lib/stats";
import { Bar } from "./Bar";
import type { Page, Unit } from "./numbers";
import { Pointed, vars } from "./Pointed";
import { axis, often, PERIODS, told } from "./words";

/** Nothing in the period yet: what to say, and the way to plan it (or back to now). */
const NONE_YET: Record<Period, string> = {
  week: m("Nothing planned this week yet."),
  month: m("Nothing planned this month yet."),
  year: m("Nothing planned this year yet."),
};
const PLAN: Record<Period, string> = { week: m("Plan your week"), month: m("Plan your month"), year: m("Plan your month") };

/**
 * The period as bars, one a day (a month, for a year): done in ink, what isn't an empty outline, each with its number on
 * top. A month has too many bars for that (and a very busy year too long numbers), so there light lines carry the scale,
 * its numbers beside the chart. The average is a dashed line behind the bars. Pointing at a bar says what it holds;
 * opened, it tells more of that day, or that month of the year, right there.
 */
export function DoneChart({
  page,
  todayKey,
  dates,
  inside,
  onPlan,
  onBack,
}: {
  page: Page;
  todayKey: string;
  /** The period's dates, for the chart's description. */
  dates: string;
  /** What a bar holds, in brief. */
  inside: (u: Unit, close: () => void) => ReactNode;
  onPlan: () => void;
  onBack: () => void;
}) {
  const { view, units, scale, pace, current, total } = page;
  const up = (n: number) => (n / scale.top) * 100;
  const title = view === "year" ? tr("Done per month") : tr("Done per day");
  const marks = useMemo(
    () => units.map((u) => ({ ...told(u, todayKey, view === "year"), top: ((u.tally.done + u.tally.open + u.tally.planned) / scale.top) * 100, bare: u.when === "before" })),
    [units, todayKey, view, scale],
  );
  const left = total.open + total.planned > 0;
  const ruled = view === "month" || scale.top >= 1000;
  const lines = ruled ? Array.from({ length: Math.floor(scale.top / scale.step) + 1 }, (_, i) => i * scale.step) : [];

  /** A week says how much of the day it was ("5/8"); a year, only what got done; ahead, what is planned. */
  const number = ({ when, tally: t }: Unit) => {
    const all = t.done + t.open + t.planned;
    if (ruled || !all) return null;
    if (when === "ahead" && !t.done) return <small>{num(all)}</small>;
    if (view === "year" || t.done === all) return t.done ? num(t.done) : null;
    return (
      <>
        {num(t.done)}
        <small>/{num(all)}</small>
      </>
    );
  };

  return (
    <section aria-labelledby="an-done" className="an-card an-done" data-view={view} data-ruled={ruled}>
      <div className="an-h">
        <h2 id="an-done">{title}</h2>
        <ul aria-hidden="true" className="an-legend">
          {(left || !!pace) && (
            <li>
              <i />
              {tr("Done")}
            </li>
          )}
          {left && (
            <li>
              <i data-as="open" />
              {tr("Open")}
            </li>
          )}
          {!!pace && (
            <li>
              <i data-as="average" />
              {tr("Average")}
            </li>
          )}
        </ul>
      </div>
      <div className="an-plot" style={vars({ "--digits": num(lines.at(-1) ?? 0).length })}>
        <Pointed
          label={`${view === "year" ? tr("Tasks done per month") : tr("Tasks done per day")}, ${dates}.${pace ? ` ${tr("Average")} ${often(pace)}.` : ""}`}
          marks={marks}
          start={units.findIndex((u) => u.when === "now")}
          inside={(i, close) => inside(units[i], close)}
        >
          {lines.map((n) => (
            <span key={n} aria-hidden="true" className="an-line" style={vars({ "--y": up(n) })}>
              <span>{num(n)}</span>
            </span>
          ))}
          {!!pace && <span aria-hidden="true" className="an-avg" style={vars({ "--y": up(pace) })} />}
          <div aria-hidden="true" className="an-bars">
            {units.map((u, i) => (
              <Bar key={i} at={i / units.length} done={up(u.tally.done)} open={up(u.tally.open + u.tally.planned)}>
                {number(u)}
              </Bar>
            ))}
          </div>
        </Pointed>
        <div aria-hidden="true" className="an-x">
          {units.map((u, i) => {
            const { wide, short } = axis(u, view, todayKey);
            return (
              <span key={i} data-now={u.when === "now"} data-short={short}>
                <span>{wide}</span>
              </span>
            );
          })}
        </div>
        {!left && !total.done && (
          <p className="an-none">
            {current ? tr(NONE_YET[view]) : tr("Nothing was planned then.")}{" "}
            <button type="button" onClick={current ? onPlan : onBack}>
              {tr(current ? PLAN[view] : PERIODS[view].back)}
            </button>
          </p>
        )}
      </div>
    </section>
  );
}
