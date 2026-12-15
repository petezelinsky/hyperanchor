"use client";

import { useEffect, useMemo } from "react";
import { dayShort, formatShort, MONTHS, MONTHS_SHORT, parseYmd, shortRange, startOfWeek, weekdayNames, ymd } from "@/lib/dates";
import { dayStats, monthStats, periodBounds, summarize, weekdayStats, type DayStat, type Period } from "@/lib/stats";
import type { SummaryInput } from "@/lib/summary";
import type { Task } from "@/lib/types";
import { m, num, tr, trn } from "@/lib/i18n";
import { AiSummary, preloadSummaries, type Dock } from "./AiSummary";
import { DoneChart } from "./DoneChart";
import { Effort } from "./Effort";
import { fmt1 } from "./format";
import { analytics, type Page, type View } from "./numbers";
import { Rhythm } from "./Rhythm";

/** A period's names, as whole phrases (each language builds them its own way). */
const THIS: Record<View, string> = { week: m("This week"), month: m("This month"), year: m("This year") };
const LAST: Record<View, string> = { week: m("Last week"), month: m("Last month"), year: m("Last year") };

/** The one comparison under the result: the first period here, or more, fewer or the same as the one before. */
const VS: Record<View, { first: string; now: readonly [string, string, string]; before: readonly [string, string, string] }> = {
  week: {
    first: m("The first week here"),
    now: [m("{n} more than this time last week"), m("{n} fewer than this time last week"), m("The same as this time last week")],
    before: [m("{n} more than the week before"), m("{n} fewer than the week before"), m("The same as the week before")],
  },
  month: {
    first: m("The first month here"),
    now: [m("{n} more than this time last month"), m("{n} fewer than this time last month"), m("The same as this time last month")],
    before: [m("{n} more than the month before"), m("{n} fewer than the month before"), m("The same as the month before")],
  },
  year: {
    first: m("The first year here"),
    now: [m("{n} more than this time last year"), m("{n} fewer than this time last year"), m("The same as this time last year")],
    before: [m("{n} more than the year before"), m("{n} fewer than the year before"), m("The same as the year before")],
  },
};

/** The up arrow beside the comparison (turned over for fewer). */
function Arrow() {
  return (
    <svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M6 10V2M2.5 5.5 6 2l3.5 3.5" />
    </svg>
  );
}

/**
 * The words a number can have under it in any period, unseen under the first number: the four columns take the width
 * of the widest, so in this language they stand in the same place in a week, a month and a year.
 */
function Widest() {
  const lines = [
    tr("through yesterday"),
    tr("so far"),
    tr("on average"),
    tr("of {n} so far", { n: num(365) }),
    tr("{each} of 5 per task", { each: fmt1(4.5) }),
    tr("on days gone by"),
  ];
  return (
    <span aria-hidden="true" className="an-stat-w">
      {lines.map((line) => (
        <span key={line}>{line}</span>
      ))}
    </span>
  );
}

/** The period's result, one comparison under it, and four plain numbers beside it: one block, a hairline between them. */
function Head({ page, name }: { page: Page; name: string }) {
  const { view, current, total, versus, pace, leftOpen } = page;
  const words = VS[view];
  const vs =
    versus.kind === "early"
      ? { text: tr("Before you started"), dir: "" }
      : versus.kind === "first"
        ? { text: tr(words.first), dir: "" }
        : (() => {
            const [more, fewer, same] = words[versus.kind];
            const n = num(Math.abs(versus.diff));
            return versus.diff > 0 ? { text: tr(more, { n }), dir: "up" } : versus.diff < 0 ? { text: tr(fewer, { n }), dir: "down" } : { text: tr(same), dir: "" };
          })();
  const stats =
    view === "year"
      ? [{ k: tr("Per week"), v: pace === null ? "–" : num(Math.round(pace)), s: current ? tr("so far") : tr("on average") }]
      : [{ k: tr("Per day"), v: pace === null ? "–" : fmt1(pace), s: current ? tr("through yesterday") : tr("on average") }];
  stats.push(
    { k: tr("Active days"), v: num(total.active), s: current ? tr("of {n} so far", { n: num(total.days) }) : tr("of {n}", { n: num(total.days) }) },
    {
      k: tr("Effort"),
      v: total.sized ? num(total.effort) : total.done ? "–" : "0",
      s: !total.done ? tr("nothing done") : !total.sized ? tr("no sizes yet") : tr("{each} of 5 per task", { each: fmt1(total.effort / total.sized) }),
    },
    { k: tr("Left open"), v: num(leftOpen), s: tr("on days gone by") },
  );
  return (
    <section aria-label={name} className="an-card an-head">
      <div className="an-res">
        <p className="an-k">{name}</p>
        <p className="an-big">
          <b>{num(total.done)}</b>
          <span>{trn(total.done, "task done", "tasks done")}</span>
        </p>
        <p className="an-vs" data-dir={vs.dir}>
          {vs.dir && <Arrow />}
          <span>{vs.text}</span>
        </p>
      </div>
      <dl className="an-stats">
        {stats.map((s, i) => (
          <div key={s.k} className="an-stat">
            <dt>{s.k}</dt>
            <dd>
              <b>{s.v}</b>
              <span>{s.s}</span>
              {i === 0 && <Widest />}
            </dd>
          </div>
        ))}
      </dl>
    </section>
  );
}

/**
 * Analytics: one screen on a computer, made to be read at a glance. First the period's result, how it compares, and
 * four plain numbers (pace, active days, effort, left open) in one block; then, sharing the rest of the screen half and
 * half, the chart (a bar a day, a month for a year: done in the sky's light, left open in gray, planned paler, the
 * average dashed, today named) and, under it, the effort of the period by size beside the rhythm of the last sixteen
 * weeks, a star a day. Pointing at a bar says what it held; a click opens that day (that month, from a year). Another
 * period arrives as one page, softly; until its tasks have come from the server, the page shows its shape. The page's
 * name, its dates, the period switch and the arrows are in the bar above; so is the button that opens the AI summary, a
 * sidebar on the right (AiSummary).
 */
export function AnalyticsView({
  period,
  offset,
  todayKey,
  firstDay,
  ready,
  ai,
  account,
  byDate,
  onOffset,
  onDrill,
  onOpenDay,
  onPlan,
  dock,
}: {
  period: Period;
  offset: number;
  todayKey: string;
  /** The earliest day the person has a task on: days before it don't count against them. */
  firstDay: string | null;
  /** The period's tasks have come from the server (until then its numbers would be half there). */
  ready: boolean;
  /** The server has the AI: the summary is offered. */
  ai: boolean;
  /** The signed-in account (what's remembered on this device is kept per account). */
  account: string;
  byDate: (key: string) => Task[];
  onOffset: (o: number) => void;
  onDrill: (p: Period, offset: number) => void;
  onOpenDay: (key: string) => void;
  /** Not used here any more (the page lists no tasks); kept so the app's call stays the same. */
  onToggle?: (t: Task) => void;
  onMove?: (t: Task, date: string) => void;
  /** Goes to where this period gets planned (Week or Month). */
  onPlan: () => void;
  /** Where the AI summary is shown, and whether it is open (the app's sidebar on the right, or a sheet on a phone). */
  dock: Dock;
}) {
  // Analytics shows weeks, months and years; a day (from before) is read as its week.
  const view: View = period === "day" ? "week" : period;
  const page = useMemo(() => analytics(view, offset, todayKey, firstDay, byDate), [view, offset, todayKey, firstDay, byDate]);
  const today = parseYmd(todayKey);

  // The summaries of the week, month and year around today and of the period before the one shown, asked for at once:
  // switching or stepping back finds them there.
  useEffect(() => {
    if (!ai) return;
    const t = parseYmd(todayKey);
    const before = `${view}:${ymd(periodBounds(view, offset - 1, todayKey).start)}`;
    preloadSummaries(account, [`week:${ymd(startOfWeek(t))}`, `month:${ymd(new Date(t.getFullYear(), t.getMonth(), 1))}`, `year:${t.getFullYear()}-01-01`, before]);
  }, [ai, account, todayKey, view, offset]);

  const { start, end, current } = page;
  const label = view === "week" ? shortRange(start, end, today.getFullYear()) : view === "month" ? `${MONTHS[start.getMonth()]} ${start.getFullYear()}` : String(start.getFullYear());
  const name = current ? tr(THIS[view]) : offset === -1 ? tr(LAST[view]) : label;
  const empty = !page.total.done && !page.total.open && !page.total.planned;

  // What the summary is written from: the page's own numbers and the titles of what was done and what's still open.
  const summaryInput = useMemo((): SummaryInput & { start: string; end: string } => {
    // Days before the person's first task aren't theirs to be measured on.
    const fromStart = (list: DayStat[]) => (firstDay ? list.map((d) => (d.key < firstDay ? { ...d, elapsed: false } : d)) : list);
    const days = fromStart(dayStats(periodBounds(view, offset, todayKey), todayKey, byDate));
    const prev = summarize(fromStart(dayStats(periodBounds(view, offset - 1, todayKey), todayKey, byDate)));
    const sum = summarize(days);
    const short = weekdayNames("short");
    return {
      period: view,
      start: ymd(start),
      end: ymd(end),
      label,
      current,
      today: todayKey,
      done: sum.completed,
      planned: sum.planned,
      upcoming: sum.upcoming,
      activeDays: sum.activeDays,
      elapsedDays: sum.elapsedDays,
      previous: prev.planned ? { done: prev.completed, planned: prev.planned } : null,
      series:
        view === "year"
          ? monthStats(days).map((s) => ({ label: MONTHS_SHORT[s.month], done: s.done, planned: s.planned }))
          : days.map((d) => ({ label: `${dayShort(d.date)} ${formatShort(d.date)}${d.isToday ? " (today)" : ""}`, done: d.done, planned: d.total })),
      weekdays: view === "week" ? [] : weekdayStats(days).map((w) => ({ day: short[w.index], done: w.done, planned: w.planned })),
      doneTitles: days.flatMap((d) => d.tasks.filter((t) => t.done).map((t) => t.title)).slice(-40),
      openTitles: sum.open.slice(0, 25).map((o) => ({ title: o.task.title, date: formatShort(o.day.date) })),
    };
  }, [view, offset, start, end, label, current, todayKey, firstDay, byDate]);

  const monthOffset = (d: Date) => (d.getFullYear() - today.getFullYear()) * 12 + (d.getMonth() - today.getMonth());

  return (
    // White, like the task pages, edge to edge of the work area. The layout follows the width of this area, not of the
    // window: a sidebar on either side or a narrow window folds it the same way.
    <div className="an">
      {/* The summary draws itself into the sidebar on the right (or a sheet): it is about the period on screen. */}
      {ai && <AiSummary key={`${view}:${ymd(start)}`} input={summaryInput} done={ready ? page.total.done : null} noun={view} name={name} account={account} dock={dock} />}
      {!ready ? (
        <Shape key="shape" />
      ) : (
        <div key={`${view}:${offset}`} className="an-col">
          <Head page={page} name={name} />
          <DoneChart
            page={page}
            todayKey={todayKey}
            label={label}
            empty={empty}
            onOpen={(u) => (view === "year" ? onDrill("month", monthOffset(u.start)) : onOpenDay(u.key))}
            onPlan={onPlan}
            onBack={() => onOffset(0)}
          />
          <div className="an-two">
            <Effort total={page.total} current={current} />
            <Rhythm weeks={page.rhythm.weeks} todayKey={todayKey} />
          </div>
        </div>
      )}
    </div>
  );
}

/** The page before its tasks have come: its shape, with a soft band of light passing over it. */
function Shape() {
  return (
    <div aria-hidden="true" className="an-col an-shape">
      {/* (The block's own parts, each the height of its line, so it is as tall as the block in every layout.) */}
      <div className="an-card an-head">
        <div className="an-res">
          {/* (The big number's line is --big-lh tall: its bar stands in the middle of it.) */}
          <span className="skeleton" style={{ width: 72, height: 11, marginTop: 3.5 }} />
          <span className="skeleton" style={{ width: 150, height: 44, marginTop: "calc(5.5px + (var(--big-lh) - 44px) / 2)", borderRadius: 10 }} />
          <span className="skeleton" style={{ width: 210, height: 11, margin: "calc(8.5px + (var(--big-lh) - 44px) / 2) 0 4.5px" }} />
        </div>
        <dl className="an-stats">
          {[56, 64, 48, 60].map((w, i) => (
            // (Each bar sits in the line of what it stands for, so the lines keep their real heights.)
            <div key={i} className="an-stat">
              <dt>
                <span className="skeleton" style={{ display: "inline-block", verticalAlign: "middle", width: w, height: 10, animationDelay: `${i * 60}ms` }} />
              </dt>
              <dd>
                <b>
                  <span className="skeleton" style={{ display: "inline-block", verticalAlign: "middle", width: 36, height: 22, borderRadius: 7, animationDelay: `${i * 60 + 30}ms` }} />
                </b>
                <span>
                  <span className="skeleton" style={{ display: "inline-block", verticalAlign: "middle", width: w + 30, height: 10, animationDelay: `${i * 60 + 60}ms` }} />
                </span>
                {i === 0 && <Widest />}
              </dd>
            </div>
          ))}
        </dl>
      </div>
      <div className="an-card an-chart">
        {/* (The chart's heading stands 4px in from the plot: the same edge as the other cards' headings.) */}
        <span className="skeleton" style={{ width: 110, height: 13, margin: "5px 0 0 4px" }} />
        <div className="an-plot">
          <div className="an-area" style={{ display: "flex", alignItems: "flex-end", gap: "8%", padding: "0 3%" }}>
            {[46, 72, 38, 88, 60, 30, 52].map((h, i) => (
              <span key={i} className="skeleton" style={{ flex: 1, height: `${h}%`, borderRadius: "7px 7px 0 0", animationDelay: `${i * 60}ms` }} />
            ))}
          </div>
        </div>
      </div>
      <div className="an-two">
        <div className="an-card an-mix">
          <span className="skeleton" style={{ width: 64, height: 13, marginTop: 5 }} />
          <span className="skeleton" style={{ width: "62%", height: 11, marginTop: 11 }} />
        </div>
        <div className="an-card an-rh-card">
          <span className="skeleton" style={{ width: 64, height: 13, marginTop: 5 }} />
          <span className="skeleton" style={{ width: "58%", height: 11, marginTop: 11 }} />
        </div>
      </div>
    </div>
  );
}
