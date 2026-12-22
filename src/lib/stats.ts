import { addDays, dayDiff, parseYmd, startOfWeek, ymd } from "./dates";

/** The periods Analytics shows. */
export type Period = "week" | "month" | "year";

/** The first and last day of the week, month or year `offset` periods away from today's (offset ≤ 0). */
export function periodBounds(period: Period, offset: number, todayKey: string): { start: Date; end: Date } {
  const today = parseYmd(todayKey);
  const [y, m] = [today.getFullYear(), today.getMonth()];
  if (period === "month") return { start: new Date(y, m + offset, 1), end: new Date(y, m + offset + 1, 0) };
  if (period === "year") return { start: new Date(y + offset, 0, 1), end: new Date(y + offset, 11, 31) };
  const start = addDays(startOfWeek(today), offset * 7);
  return { start, end: addDays(start, 6) };
}

/** How many periods away from today's the one with the day `key` in it is (see `periodBounds`). */
export function periodOffset(period: Period, key: string, todayKey: string): number {
  const d = parseYmd(key);
  const today = parseYmd(todayKey);
  if (period === "week") return dayDiff(startOfWeek(d), startOfWeek(today)) / 7;
  const years = d.getFullYear() - today.getFullYear();
  return period === "year" ? years : years * 12 + d.getMonth() - today.getMonth();
}

/** The day `n` periods on from `key`: the same day of the week, or the same date as far as that month has one. */
export function periodShift(period: Period, key: string, n: number): string {
  const d = parseYmd(key);
  if (period === "week") return ymd(addDays(d, n * 7));
  const last = new Date(d.getFullYear(), d.getMonth() + (period === "year" ? n * 12 : n) + 1, 0);
  return ymd(new Date(last.getFullYear(), last.getMonth(), Math.min(d.getDate(), last.getDate())));
}
