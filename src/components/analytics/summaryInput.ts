import { dayShort, dowIndex, formatShort, MONTHS_SHORT, weekdayNames, ymd } from "@/lib/dates";
import type { Period } from "@/lib/stats";
import type { SummaryInput } from "@/lib/summary";
import type { Task } from "@/lib/types";
import { analytics, days, type Tally } from "./numbers";
import { periodWords } from "./words";

/** What the server is asked for: a summary of a whole period, named by its days. */
export type PeriodInput = SummaryInput & { period: Period; start: string; end: string };

/** What the AI summary is written from: the page's own numbers, and the titles of what got done and of what is open. */
export function summaryInput(view: Period, offset: number, todayKey: string, firstDay: string | null, byDate: (key: string) => Task[]): PeriodInput {
  const page = analytics(view, offset, todayKey, firstDay, byDate);
  const { total, previous } = page;
  const tried = (t: Tally) => t.done + t.open;
  const tasks = Array.from(days(page.start, page.end), (date) => byDate(ymd(date)).map((task) => ({ task, date }))).flat();
  const weekdays = weekdayNames("short").map((day) => ({ day, done: 0, planned: 0 }));
  for (const { task, date } of tasks) {
    if (task.done) weekdays[dowIndex(date)].done += 1;
    if (task.done || ymd(date) <= todayKey) weekdays[dowIndex(date)].planned += 1;
  }
  return {
    period: view,
    start: ymd(page.start),
    end: ymd(page.end),
    label: periodWords(view, offset, todayKey).dates,
    current: page.current,
    today: todayKey,
    done: total.done,
    planned: tried(total),
    upcoming: total.planned,
    activeDays: total.active,
    elapsedDays: total.days,
    previous: tried(previous) ? { done: previous.done, planned: tried(previous) } : null,
    series: page.units.map(({ start, when, tally }) =>
      view === "year"
        ? { label: MONTHS_SHORT[start.getMonth()], done: tally.done, planned: tried(tally) }
        : { label: `${dayShort(start)} ${formatShort(start)}${when === "now" ? " (today)" : ""}`, done: tally.done, planned: tried(tally) + tally.planned },
    ),
    weekdays: view === "week" ? [] : weekdays,
    doneTitles: tasks.filter(({ task }) => task.done).slice(-40).map(({ task }) => task.title),
    openTitles: tasks
      .filter(({ task, date }) => !task.done && ymd(date) <= todayKey)
      .slice(-25)
      .reverse()
      .map(({ task, date }) => ({ title: task.title, date: formatShort(date) })),
  };
}
