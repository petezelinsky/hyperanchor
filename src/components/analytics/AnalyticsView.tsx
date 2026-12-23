"use client";

import { useLayoutEffect, useMemo, useRef, useState } from "react";
import type { WeekStart } from "@/lib/dates";
import { num, tr, trn } from "@/lib/i18n";
import type { Period } from "@/lib/stats";
import type { Task } from "@/lib/types";
import { DoneChart } from "./DoneChart";
import { Effort } from "./Effort";
import { Head } from "./Head";
import { DayInside, MonthInside, SizeInside } from "./Inside";
import { analytics, reading, type Unit, type When } from "./numbers";
import { Rhythm } from "./Rhythm";
import { periodWords } from "./words";

/** The page before any task has come: nothing done on any day, however long ago. */
const LONG_AGO = "2000-01-01";
const NOTHING = (): Task[] => [];

/** The page folds as it gets narrower than each of these (px): what changes there is in analytics.css. */
const FOLDS = [920, 808, 640, 580];

/**
 * Analytics: one screen on a computer, made to be read at a glance. First the period's result, how it compares, and four
 * plain numbers; then, sharing the rest of the screen half and half, the chart and, under it, the effort of the period
 * beside the rhythm of the last sixteen weeks. Pointing at anything in the three charts says what it holds, and a click
 * tells more of it in a small window right there; only a button in it that says so leads on, to the day or the month. The
 * page's name, its dates, the period switch and the arrows are in the bar above.
 *
 * It is one page that changes, never a new one: another period's bars grow and shrink into their new heights. Until that
 * period's tasks have come, the last one stays (dimmed); at the very first, the page stands there with nothing on it.
 */
export function AnalyticsView({
  period,
  offset,
  todayKey,
  weekStart,
  firstDay,
  ready,
  byDate,
  onOpenDay,
  onOpenMonth,
  onPlan,
  onBack,
}: {
  period: Period;
  offset: number;
  todayKey: string;
  weekStart: WeekStart;
  /** The earliest day the person has a task on: days before it don't count against them. */
  firstDay: string | null;
  /** The period's tasks have come from the server (until then its numbers would be half there). */
  ready: boolean;
  byDate: (key: string) => Task[];
  onOpenDay: (key: string) => void;
  /** A month of the year (its first day), and where it stands beside today. */
  onOpenMonth: (key: string, when: When) => void;
  /** Goes to where this period gets planned (Week or Month). */
  onPlan: () => void;
  /** Goes to the period running now. */
  onBack: () => void;
}) {
  const read = (first: string | null, tasks: (key: string) => Task[]) => ({
    page: analytics(period, offset, todayKey, first, tasks),
    ...periodWords(period, offset, todayKey),
  });
  // (weekStart: the date helpers read it.)
  const asked = useMemo(() => (ready ? read(firstDay, byDate) : null), [ready, period, offset, todayKey, weekStart, firstDay, byDate]);
  const [last, setLast] = useState(asked);
  if (asked && asked !== last) setLast(asked);
  const { page, name, dates } = asked ?? last ?? read(LONG_AGO, NOTHING);

  // What leads to another period here (a month of the year, the way back) goes with this one: the keyboard goes on from
  // the page, not from the top of the window.
  const area = useRef<HTMLDivElement>(null);
  const stay = () => area.current?.focus({ preventScroll: true });

  // The layout follows the page's own width, not the window's: a sidebar on either side, or a narrow window, folds it the
  // same way. It is measured here, before the first paint, and not left to a CSS container: every style in one is worked
  // out anew each time its width changes, which would be each frame while a sidebar moves.
  const ruler = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const line = ruler.current!;
    const fold = () => (area.current!.dataset.under = FOLDS.filter((w) => line.clientWidth < w).join(" "));
    fold();
    const ro = new ResizeObserver(fold);
    ro.observe(line);
    return () => ro.disconnect();
  }, []);

  // What a mark holds, in brief: a day, a month of the year, or a size.
  const numbers = useMemo(() => reading(todayKey, firstDay, byDate), [todayKey, weekStart, firstDay, byDate]);
  const day = (u: Unit, close: () => void) => (
    <DayInside
      unit={u}
      todayKey={todayKey}
      tasks={byDate(u.key)}
      onOpen={() => {
        close();
        onOpenDay(u.key);
      }}
      onClose={close}
    />
  );
  const month = (u: Unit, close: () => void) => (
    <MonthInside
      unit={u}
      todayKey={todayKey}
      read={numbers}
      byDate={byDate}
      onOpen={() => {
        close();
        stay();
        onOpenMonth(u.key, u.when);
      }}
      onClose={close}
    />
  );

  return (
    <div ref={area} tabIndex={-1} className="an">
      {/* (As wide as the page, and of no height: how high the page is doesn't count.) */}
      <div ref={ruler} className="self-stretch" />
      <div className="an-col" data-state={asked ? "here" : last ? "held" : "blank"} aria-busy={!asked} inert={!asked}>
        <Head page={page} name={name} />
        {/* (Keyed by the kind of period: a week's bars turn into another week's, not into a year's.) */}
        <DoneChart
          key={page.view}
          page={page}
          todayKey={todayKey}
          dates={dates}
          inside={page.view === "year" ? month : day}
          onPlan={onPlan}
          onBack={() => {
            stay();
            onBack();
          }}
        />
        <div className="an-two">
          <Effort total={page.total} inside={(size, close) => <SizeInside size={size} page={page} byDate={byDate} onClose={close} />} />
          <Rhythm page={page} todayKey={todayKey} inside={day} />
        </div>
      </div>
      <p role="status" className="sr-only">
        {asked ? `${name}: ${num(page.total.done)} ${trn(page.total.done, "task done", "tasks done")}` : tr("Loading")}
      </p>
    </div>
  );
}
