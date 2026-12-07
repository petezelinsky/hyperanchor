"use client";

import { useEffect, useRef, useState } from "react";
import { dayDiff, dayName, dayShort, formatShort, MONTHS, MONTHS_SHORT, parseYmd, relativeDay } from "@/lib/dates";
import { m, num, tr, trn } from "@/lib/i18n";
import { fmt1 } from "./format";
import type { Page, Unit, View } from "./numbers";

/** Nothing in the period yet: what to say, and the way to plan it (or back to now). */
const NONE_YET: Record<View, string> = {
  week: m("Nothing planned this week yet."),
  month: m("Nothing planned this month yet."),
  year: m("Nothing planned this year yet."),
};
const PLAN: Record<View, string> = { week: m("Plan your week"), month: m("Plan your month"), year: m("Plan your month") };
const BACK: Record<View, string> = { week: m("Back to this week"), month: m("Back to this month"), year: m("Back to this year") };

/** "avg 5.7", "avg 12". */
export const avgText = (avg: number) => (avg >= 10 ? num(Math.round(avg)) : fmt1(avg));

/** A bar's words: its name, what it held (a line or three), and its label under the chart (wide, and on a phone). */
function words(u: Unit, view: View, todayKey: string) {
  const t = u.tally;
  const day = u.start;
  const name =
    view === "year"
      ? u.now
        ? tr("{month}, so far", { month: MONTHS[day.getMonth()] })
        : MONTHS[day.getMonth()]
      : u.now
        ? (relativeDay(todayKey, todayKey) ?? "")
        : `${dayName(day)}, ${formatShort(day)}`;
  const lines: string[] = [];
  if (u.future) lines.push(t.planned ? trn(t.planned, "{n} task planned", "{n} tasks planned") : tr("Nothing planned yet"));
  else if (u.before) lines.push(tr("Before you started"));
  else {
    if (u.now && view !== "year") lines.push(tr("{done} of {total} done", { done: t.done, total: t.done + t.open }));
    else if (t.done) lines.push([trn(t.done, "{n} done", "{n} done"), t.open ? (u.past ? trn(t.open, "{n} left open", "{n} left open") : trn(t.open, "{n} open", "{n} open")) : ""].filter(Boolean).join(" · "));
    else lines.push(u.past ? (view === "year" ? tr("Nothing done") : tr("A day off")) : tr("Nothing done yet"));
    if (t.sized) lines.push(tr("Effort {effort} · {each} a task", { effort: num(t.effort), each: fmt1(t.effort / t.sized) }));
    if (t.planned) lines.push(trn(t.planned, "{n} planned", "{n} planned"));
  }
  let wide = "";
  let short = "";
  if (view === "year") wide = short = MONTHS_SHORT[day.getMonth()];
  else if (view === "week") {
    wide = u.now ? name : `${dayShort(day)} ${day.getDate()}`;
    short = dayShort(day);
  } else {
    const date = day.getDate();
    const near = Math.abs(dayDiff(day, parseYmd(todayKey))) <= 2;
    wide = short = u.now ? name : (date === 1 || date % 7 === 1) && !near ? String(date) : "";
  }
  return { name, lines, wide, short };
}

/**
 * The period as bars: a bar a day (a month, for a year), done in ink, what was left open in gray, what is planned
 * paler; the average of the days gone by as a dashed line; today named and bold. Pointing at a bar (a tap, on a phone)
 * says what it held; a click (a second tap) opens that day, or that month of the year.
 */
export function DoneChart({
  page,
  todayKey,
  label,
  empty,
  onOpen,
  onPlan,
  onBack,
}: {
  page: Page;
  todayKey: string;
  /** The period's name, for the chart's description. */
  label: string;
  /** Nothing in the period, nor in the one before: a sentence over the empty chart. */
  empty: boolean;
  onOpen: (u: Unit) => void;
  onPlan: () => void;
  onBack: () => void;
}) {
  const { view, units, scale, avg } = page;
  const [picked, setPicked] = useState<number | null>(null);
  const pointer = useRef("mouse");
  const box = useRef<HTMLDivElement>(null);
  const pc = (v: number) => Math.round((v / scale.top) * 10000) / 100;

  // A tap elsewhere puts the picked bar's card away.
  useEffect(() => {
    if (picked === null) return;
    const away = (e: PointerEvent) => {
      if (!box.current?.contains(e.target as Node)) setPicked(null);
    };
    document.addEventListener("pointerdown", away, true);
    return () => document.removeEventListener("pointerdown", away, true);
  }, [picked]);

  const ticks: { y: number; l: string }[] = [];
  for (let v = 0; v <= scale.top; v += scale.step) ticks.push({ y: pc(v), l: num(v) });
  const anyOpen = units.some((u) => u.tally.open > 0);
  const anyPlanned = units.some((u) => u.tally.planned > 0);
  const title = view === "year" ? tr("Done per month") : tr("Done per day");
  const described = `${view === "year" ? tr("Tasks done per month") : tr("Tasks done per day")}, ${label}.${avg > 0 ? ` ${tr("Average")} ${avgText(avg)}.` : ""}`;

  return (
    <section aria-label={title} className="an-card an-chart">
      <div className="an-ch-h">
        <h2>{title}</h2>
        <ul aria-hidden="true" className="an-legend">
          <li>
            <i />
            {tr("Done")}
          </li>
          {anyOpen && (
            <li>
              <i className="o" />
              {tr("Open")}
            </li>
          )}
          {anyPlanned && (
            <li>
              <i className="p" />
              {tr("Planned")}
            </li>
          )}
          {avg > 0 && (
            <li>
              <i className="avg" />
              {tr("Average")}
            </li>
          )}
        </ul>
      </div>
      <div className="an-plot" data-per={view}>
        <div className="an-area">
          <div aria-hidden="true" className="an-grid">
            {ticks.map((t) => (
              <span key={t.l} className="an-tick" style={{ bottom: `${t.y}%` }}>
                <em>{t.l}</em>
              </span>
            ))}
          </div>
          <div ref={box} role="group" aria-label={described} className="an-bars">
            {units.map((u, k) => {
              const t = u.tally;
              const w = words(u, view, todayKey);
              const top = t.planned ? "p" : t.open ? "o" : t.done ? "d" : "";
              const where = (k + 0.5) / units.length;
              return (
                <button
                  key={u.key}
                  type="button"
                  className="an-slot"
                  data-now={u.now}
                  data-minor={view === "year" && u.start.getMonth() % 2 === 1 && !u.now}
                  data-picked={picked === k}
                  aria-label={`${w.name}: ${w.lines.join(", ")}`}
                  style={{ "--i": k } as React.CSSProperties}
                  onPointerDown={(e) => {
                    pointer.current = e.pointerType;
                  }}
                  onClick={(e) => {
                    // A touch: the first tap shows what the bar holds, the second opens it.
                    if (e.detail > 0 && pointer.current !== "mouse" && picked !== k) return setPicked(k);
                    setPicked(null);
                    onOpen(u);
                  }}
                  onBlur={() => setPicked((p) => (p === k ? null : p))}
                >
                  <span aria-hidden="true" className="an-stack">
                    {t.planned > 0 && <i className="p" data-top="true" style={{ height: `${pc(t.planned)}%` }} />}
                    {t.open > 0 && <i className="o" data-top={top === "o"} style={{ height: `${pc(t.open)}%` }} />}
                    {t.done > 0 && <i className="d" data-top={top === "d"} style={{ height: `${pc(t.done)}%` }} />}
                  </span>
                  <span aria-hidden="true" className="an-tip" data-edge={where > 0.72 ? "r" : where < 0.2 ? "l" : ""} style={{ bottom: `calc(${pc(t.done + t.open + t.planned)}% + 14px)` }}>
                    <b>{w.name}</b>
                    {w.lines.map((l, i) => (
                      <span key={i}>{l}</span>
                    ))}
                  </span>
                  <span aria-hidden="true" className="an-x">
                    {w.wide === w.short ? (
                      w.wide
                    ) : (
                      <>
                        <span className="l">{w.wide}</span>
                        <span className="s">{w.short}</span>
                      </>
                    )}
                  </span>
                </button>
              );
            })}
          </div>
          {avg > 0 && (
            <span aria-hidden="true" className="an-avg" style={{ bottom: `${pc(avg)}%` }}>
              <em>
                {tr("avg")} {avgText(avg)}
              </em>
            </span>
          )}
          {empty && (
            <div className="an-none">
              <p>
                {page.current ? tr(NONE_YET[view]) : tr("Nothing was planned in {period}.", { period: label })}{" "}
                <button type="button" onClick={page.current ? onPlan : onBack}>
                  {page.current ? tr(PLAN[view]) : tr(BACK[view])}
                </button>
              </p>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}
