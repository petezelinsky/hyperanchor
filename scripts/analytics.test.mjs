// The days Analytics counts (src/lib/dates.ts, src/components/analytics/numbers.ts): every one of a period, also in the
// places where the clocks go forward at midnight and a day begins at one. Run with `npm test`.
import { test } from "node:test";
import assert from "node:assert/strict";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
const { addDays, parseYmd, setWeekStart, startOfWeek, ymd } = await import("../src/lib/dates.ts");
const { analytics, analyticsRange, days, doneOfSize, reading } = await import("../src/components/analytics/numbers.ts");

/** A day with one task, done. */
const done = (date) => [{ date, title: "Task", done: true, size: 1 }];
const page = (view, today) => analytics(view, 0, today, "2020-01-01", done);

// Clocks forward at midnight: Cairo on April 24, 2026, Santiago on September 6, Havana on March 8.
for (const [zone, night] of [["Africa/Cairo", "2026-04-24"], ["America/Santiago", "2026-09-06"], ["America/Havana", "2026-03-08"], ["Europe/Warsaw", "2026-03-29"]])
  test(`no day is lost or counted twice around ${night} in ${zone}`, () => {
    process.env.TZ = zone;
    for (const weekStart of [0, 1]) {
      setWeekStart(weekStart);
      const week = page("week", night);
      assert.equal(week.units.length, 7);
      const month = page("month", night);
      const last = new Date(2026, Number(night.slice(5, 7)), 0).getDate();
      assert.deepEqual(month.units.map((u) => u.key), Array.from({ length: last }, (_, i) => `${night.slice(0, 8)}${String(i + 1).padStart(2, "0")}`));
      const year = page("year", "2026-12-31");
      assert.equal(year.total.done, 365);
      for (const p of [week, month]) {
        assert.deepEqual(p.units.filter((u) => u.when === "now").map((u) => u.key), [night]);
        assert.deepEqual(p.rhythm.map((w) => w.days.length), Array(16).fill(7));
        assert.equal(p.rhythm.flatMap((w) => w.days).filter((s) => s.when === "now").length, 1);
      }
      assert.equal(ymd(startOfWeek(parseYmd(night))), week.units[0].key);
      assert.equal(ymd(addDays(parseYmd(night), 1)) > night, true);
    }
    setWeekStart(1);
  });

test("the page has all sixteen weeks of the rhythm loaded, and the period before", () => {
  process.env.TZ = "Europe/Warsaw";
  for (const today of ["2026-12-01", "2026-12-13", "2026-12-31", "2027-01-01"])
    for (const view of ["week", "month", "year"])
      for (const offset of [0, -1, -5]) {
        const p = analytics(view, offset, today, "2020-01-01", done);
        const [from, to] = analyticsRange(view, offset, today);
        const stars = p.rhythm.flatMap((w) => w.days);
        assert.ok(from <= stars[0].key && to >= stars.at(-1).key, `${view} ${offset} of ${today}: the rhythm`);
        assert.ok(from <= p.units[0].key && to >= ymd(p.end), `${view} ${offset} of ${today}: the period`);
      }
});

test("what a mark opens on agrees with the page: a month's days with its bar, a size's tasks with its count", () => {
  process.env.TZ = "Europe/Warsaw";
  const today = "2026-12-23";
  // So many tasks a day as its date divided by four, of the sizes in turn; the last of a day is left open.
  const byDate = (date) => Array.from({ length: Math.floor(Number(date.slice(8)) / 4) }, (_, i, all = Number(date.slice(8)) / 4) => ({ id: `${date}-${i}`, date, title: "Task", done: date < today && i < Math.floor(all) - 1, size: i % 6 }));
  const year = analytics("year", 0, today, "2026-03-02", byDate);
  const { star } = reading(today, "2026-03-02", byDate);
  for (const month of year.units) {
    const stars = Array.from(days(month.start, month.end), star);
    assert.equal(stars.length, new Date(2026, month.start.getMonth() + 1, 0).getDate());
    for (const what of ["done", "open", "planned", "effort", "days", "active"]) assert.equal(stars.reduce((n, s) => n + s.tally[what], 0), month.tally[what], `${month.key}: ${what}`);
  }
  for (let size = 0; size < 6; size++) {
    const tasks = doneOfSize(size, year.start, year.end, byDate);
    assert.equal(tasks.length, year.total.levels[size], `size ${size}`);
    assert.ok(tasks.every((t, i) => t.done && t.size === size && (!i || t.date <= tasks[i - 1].date)), "the latest first");
  }
});
