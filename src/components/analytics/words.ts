import { dayDiff, dayName, dayShort, formatShort, MONTHS, MONTHS_SHORT, parseYmd, relativeDay, shortRange, yearAfter } from "@/lib/dates";
import { m, num, tr, trn } from "@/lib/i18n";
import { periodBounds, type Period } from "@/lib/stats";
import type { SummaryPeriod } from "@/lib/summaries";
import type { Unit } from "./numbers";

/** Each period's names and the ways around it, as whole phrases (each language builds them its own way). */
export const PERIODS: Record<Period, Record<"now" | "last" | "prev" | "next" | "back", string>> = {
  week: { now: m("This week"), last: m("Last week"), prev: m("Previous week"), next: m("Next week"), back: m("Back to this week") },
  month: { now: m("This month"), last: m("Last month"), prev: m("Previous month"), next: m("Next month"), back: m("Back to this month") },
  year: { now: m("This year"), last: m("Last year"), prev: m("Previous year"), next: m("Next year"), back: m("Back to this year") },
};

/** A period by its dates: "Dec 7 – 13", "December 2026", "2026" (with the year where it isn't this one). */
export function datesOf(period: SummaryPeriod, start: Date, end: Date, thisYear: number) {
  const year = start.getFullYear();
  if (period === "year") return String(year);
  if (period === "month") return `${MONTHS[start.getMonth()]} ${year}`;
  if (period === "week") return shortRange(start, end, thisYear);
  return `${formatShort(start)}${year !== thisYear ? yearAfter(year) : ""}`;
}

/** A period's dates; the same without their year, for a phone's bar; and its name: "This week", "Last month", or its dates. */
export function periodWords(view: Period, offset: number, todayKey: string): { dates: string; short: string; name: string } {
  const { start, end } = periodBounds(view, offset, todayKey);
  const dates = datesOf(view, start, end, parseYmd(todayKey).getFullYear());
  const short = view === "month" ? MONTHS[start.getMonth()] : datesOf(view, start, end, end.getFullYear());
  return { dates, short, name: offset === 0 ? tr(PERIODS[view].now) : offset === -1 ? tr(PERIODS[view].last) : dates };
}

/**
 * So many a day or a month, the way the language on screen writes it: to a tenth, and from a hundred on, whole ("3.5" or
 * "3,5", "1,152"). Hardly any is still some ("<0.1").
 */
export const often = (n: number) => (n > 0 && n < 0.05 ? `<${num(0.1)}` : num(n < 100 ? Math.round(n * 10) / 10 : Math.round(n)));

/** What a bar or a star says when it is pointed at: its day (or, in a year, its month), and what that holds, a line each. */
export function told(u: Unit, todayKey: string, month = false): { name: string; lines: string[] } {
  const { start, when, tally: t } = u;
  const now = when === "now";
  const name = !month
    ? (relativeDay(u.key, todayKey) ?? `${dayName(start)}, ${formatShort(start)}`)
    : now
      ? tr("{month}, so far", { month: MONTHS[start.getMonth()] })
      : MONTHS[start.getMonth()];
  if (when === "before") return { name, lines: [tr("Before you started")] };

  const lines: string[] = [];
  if (now && !month && t.open) lines.push(tr("{done} of {total} done", { done: num(t.done), total: num(t.done + t.open) }));
  else {
    if (t.done) lines.push(trn(t.done, "{n} task done", "{n} tasks done"));
    if (t.open) lines.push(now ? trn(t.open, "{n} open", "{n} open") : trn(t.open, "{n} left open", "{n} left open"));
  }
  if (t.planned) lines.push(trn(t.planned, "{n} task planned", "{n} tasks planned"));
  if (!lines.length) lines.push(when !== "past" ? tr("Nothing planned yet") : month ? tr("Nothing done") : tr("A day off"));
  return { name, lines };
}

/**
 * A bar's name under the chart, and the shorter one a phone has room for: "Mon 7" ("Mon"), "Dec" ("D"); in a month, a
 * date every week, clear of today's name (further from it on a phone, where the days stand closer).
 */
export function axis({ start, when }: Unit, view: Period, todayKey: string): { wide: string; short: string } {
  const same = (name: string) => ({ wide: name, short: name });
  if (view === "year") {
    const name = MONTHS_SHORT[start.getMonth()];
    return { wide: name, short: name.charAt(0).toUpperCase() };
  }
  if (when === "now") return same(relativeDay(todayKey, todayKey) ?? "");
  if (view === "week") return { wide: `${dayShort(start)} ${start.getDate()}`, short: dayShort(start) };
  const date = start.getDate() % 7 === 1 ? String(start.getDate()) : "";
  const apart = Math.abs(dayDiff(start, parseYmd(todayKey)));
  return { wide: apart > 1 ? date : "", short: apart > 3 ? date : "" };
}
