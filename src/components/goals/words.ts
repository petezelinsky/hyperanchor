import { addDays, dayShort, formatDayMonth, formatShort, midSentence, MONTHS, MONTHS_SHORT, parseYmd, relativeDay, shortRange, startOfWeek, yearAfter, dayName, ymd } from "@/lib/dates";
import type { Due } from "@/lib/goals";
import { num, tr } from "@/lib/i18n";

/** A deadline in a few letters, for the corner of a card: "No rush", "~ Jan", "~ 2027", "Jan 14". */
export function dueShort(d: Due, todayKey: string) {
  if (!d.due) return tr("No rush");
  const date = parseYmd(d.due);
  const y = date.getFullYear();
  const now = parseYmd(todayKey).getFullYear();
  if (d.dueKind === "year") return `~ ${y}`;
  if (d.dueKind === "month") return `~ ${MONTHS_SHORT[date.getMonth()]}${y > now + 1 ? ` ${y}` : ""}`;
  return `${formatShort(date)}${y !== now ? yearAfter(y) : ""}`;
}

/** The same in words, beside the slider: "No rush", "Around January", "Sometime next year", "By January 14". */
export function dueLong(d: Due, todayKey: string) {
  if (!d.due) return tr("No rush");
  const date = parseYmd(d.due);
  const y = date.getFullYear();
  const now = parseYmd(todayKey).getFullYear();
  if (d.dueKind === "year") return y === now + 1 ? tr("Sometime next year") : y === now ? tr("Sometime this year") : tr("Sometime in {year}", { year: y });
  if (d.dueKind === "month") return tr("Around {month}", { month: `${midSentence(MONTHS[date.getMonth()])}${y > now + 1 ? ` ${y}` : ""}` });
  return tr("By {date}", { date: `${formatDayMonth(date)}${y !== now ? yearAfter(y) : ""}` });
}

/** When a goal was reached, short: "Nov 24". */
export function reachedOn(iso: string, todayKey: string) {
  const d = new Date(iso);
  return `${formatShort(d)}${d.getFullYear() !== parseYmd(todayKey).getFullYear() ? yearAfter(d.getFullYear()) : ""}`;
}

/** A week by its first day: "This week", "Last week", or its days ("Nov 9 – 15"). */
export function weekName(start: string, todayKey: string) {
  const s = parseYmd(start);
  const now = startOfWeek(parseYmd(todayKey));
  const back = Math.round((now.getTime() - s.getTime()) / (7 * 864e5));
  return back === 0 ? tr("This week") : back === 1 ? tr("Last week") : shortRange(s, addDays(s, 6), parseYmd(todayKey).getFullYear());
}

/** The first day of the week a day is in. */
export const weekKey = (day: string) => ymd(startOfWeek(parseYmd(day)));

/** A day as a step's row names it: "Today", "Tomorrow", else the weekday ("Thursday"); further off, the date. */
export function stepDay(day: string, todayKey: string) {
  const rel = relativeDay(day, todayKey);
  if (rel) return rel;
  const d = parseYmd(day);
  const far = Math.abs(d.getTime() - parseYmd(todayKey).getTime()) > 6.5 * 864e5;
  return far ? formatShort(d) : dayName(d);
}

/** The weekday a step was done on, short: "Tue". */
export const doneDay = (day: string) => dayShort(parseYmd(day));

/** "30 min" */
export const minutes = (n: number) => tr("{n} min", { n: num(n) });
