// Runs the web's date, sorting, parts and period code (src/lib/*.ts) on fixed days and tasks and writes the results to
// ios/HyperanchorTests/Fixtures/web-fixtures.json, with the Usage page's sums and its chart's scale
// (src/components/usage.ts); the Analytics page's numbers and words and what its summary is written from (numbers.ts,
// words.ts, summaryInput.ts and its blocks in src/components/analytics) on a set of sized tasks to web-analytics.json; the
// Goals page's grid (src/components/goals/grid.ts) and the order of goals reached to web-goals.json; what a day is
// offered (src/lib/suggest.ts, and `Passed` in src/components/prefs.ts) to web-suggest.json; and the Roadmap (its data and
// code are in ios-fixtures-roadmap.mjs) to web-roadmap.json. The iOS unit tests check that the Swift ports produce exactly
// the same numbers and labels. Re-run after changing any of them:
//   node scripts/ios-fixtures.mjs

import { register } from "node:module";
import { writeFile, mkdir } from "node:fs/promises";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";

const root = new URL("../", import.meta.url);
const OUT = new URL("ios/HyperanchorTests/Fixtures/web-fixtures.json", root);

// The web reads dates in the local time zone (a goal reached late in the evening counts for that day where you are):
// one zone for every run keeps the files the same on any machine.
process.env.TZ = "Europe/Warsaw";
// Node can't load the web's TypeScript as it is: web-modules.mjs turns each module into plain JS as it is imported.
register("./web-modules.mjs", import.meta.url);
const dates = await import("../src/lib/dates.ts");
const stats = await import("../src/lib/stats.ts");
const tasksLib = await import("../src/lib/tasks.ts");
const partsLib = await import("../src/lib/parts.ts");
const usageLib = await import("../src/components/usage.ts");

const { addDays, parseYmd, ymd } = dates;

// Analytics' periods, with weeks starting on Monday (the default) and on Sunday (Settings → Week starts on): the days of
// one so many back from now, the day a step like that leads to, and how far back the one with that day in it is.
const periods = [];
for (const weekStart of [1, 0]) {
  dates.setWeekStart(weekStart);
  for (const today of ["2026-10-22", "2026-01-01", "2026-03-31", "2025-12-31", "2024-02-29", "2026-11-15"]) {
    for (const period of ["week", "month", "year"]) {
      for (const offset of [0, -1, -2, -13]) {
        const { start, end } = stats.periodBounds(period, offset, today);
        const shift = stats.periodShift(period, today, offset);
        periods.push({ weekStart, today, period, offset, start: ymd(start), end: ymd(end), shift, back: stats.periodOffset(period, shift, today) });
      }
    }
  }
}
dates.setWeekStart(1);

const dateCases = [];
for (const key of ["2026-10-22", "2026-10-19", "2026-10-25", "2026-01-01", "2025-12-31", "2024-02-29", "2026-03-29", "2027-01-04"]) {
  const d = parseYmd(key);
  dateCases.push({
    key,
    startOfWeek: ymd(dates.startOfWeek(d)),
    dow: dates.dowIndex(d),
    long: dates.formatLong(d),
    medium: dates.formatMedium(d),
    short: dates.formatShort(d),
    relative: dates.relativeDay(key, "2026-10-22"),
    plus40: ymd(addDays(d, 40)),
    minus400: ymd(addDays(d, -400)),
  });
}
const grids = [];
for (const [year, month] of [[2026, 0], [2026, 1], [2026, 2], [2026, 5], [2026, 9], [2026, 11], [2024, 1], [2027, 1]]) {
  const g = dates.monthGrid(year, month);
  grids.push({ year, month: month + 1, start: ymd(g.start), rows: g.rows, end: ymd(g.end) });
}
const ranges = [["2026-10-19", "2026-10-25"], ["2026-09-29", "2026-10-05"], ["2025-12-29", "2026-01-04"]].map(([a, b]) => ({
  start: a,
  end: b,
  label: dates.rangeLabel(parseYmd(a), parseYmd(b)),
}));

const sortSample = [
  ["b", "Zebra", "2026-10-22T09:00:00.000Z"],
  ["a", "apple", "2026-10-22T09:00:00.000Z"],
  ["c", "Éclair", "2026-10-22T08:00:00.000Z"],
  ["d", "eclair", "2026-10-22T10:00:00.000Z"],
  ["e", "banana split", "2026-10-22T07:30:00.000Z"],
  ["f", "zebra", "2026-10-22T06:00:00.000Z"],
].map(([id, title, createdAt]) => ({
  id,
  date: "2026-10-22",
  title,
  description: id === "e" ? "Call Mom first" : "",
  done: false,
  // Two of them were moved by hand: "d" to the top, "a" between "e" (07:30) and "c" (08:00). The rest sort by when they were added.
  position: id === "d" ? 0 : id === "a" ? Date.parse("2026-10-22T07:45:00.000Z") : null,
  createdAt,
  updatedAt: createdAt,
}));
// The in-list filter (the iOS app's; the web searches on the server instead): title or notes contain the query.
const matchesQuery = (t, query) => {
  const q = query.trim().toLowerCase();
  return !q || t.title.toLowerCase().includes(q) || t.description.toLowerCase().includes(q);
};
const sorting = { manual: tasksLib.sortTasks(sortSample).map((t) => t.id) };
const matching = ["", "zeb", "MOM", "  apple ", "x"].map((q) => ({ query: q, ids: sortSample.filter((t) => matchesQuery(t, q)).map((t) => t.id) }));

// A big task's parts (src/lib/parts.ts): whether the task is done and its parts go together (`settleParts`), and a change
// made from a copy that may be behind, worked into the parts the task has now (`mergeParts`).
const part = (id, title, size, done = false, withTask = false) => ({ id, title, size, done, ...(withTask ? { withTask: true } : {}) });
const pa = part("a", "Pack the books", 2);
const pb = part("b", "Book the movers", 1, true);
const pc = part("c", "Change the address", 1);
const pd = part("d", "Pack the kitchen", 3);
const px = part("x", "Water the plants", null);
const tick = (p, withTask = false) => part(p.id, p.title, p.size, true, withTask);
const settleCases = [
  // Ticking a task ticks its open parts along with it; opening it again opens those, not the one done on its own.
  { was: { done: false, parts: [pa, pb, pc] }, change: { done: true } },
  { was: { done: true, parts: [tick(pa, true), pb, tick(pc, true)] }, change: { done: false } },
  // Finished part by part, then opened: every part opens.
  { was: { done: true, parts: [tick(pa), pb, tick(pc)] }, change: { done: false } },
  // Opening a task some of whose parts are open (it can't be done then, but the server may say so).
  { was: { done: true, parts: [pa, pb] }, change: { done: false } },
  // New parts decide.
  { was: { done: false, parts: [pa, pb] }, change: { parts: [tick(pa), pb] } },
  { was: { done: true, parts: [tick(pa), pb] }, change: { parts: [pa, pb] } },
  { was: { done: true, parts: [tick(pa), pb] }, change: { parts: [tick(pa), pb, pd] } },
  // No parts: a task in one piece again, as done as it was (or as said with them).
  { was: { done: false, parts: [pa] }, change: { parts: null } },
  { was: { done: false, parts: [pa] }, change: { parts: [], done: true } },
  { was: { done: false, parts: null }, change: { done: true } },
  { was: { done: false, parts: [pa, pb] }, change: {} },
].map((c) => ({ ...c, result: partsLib.settleParts(c.was, c.change) }));
const mergeCases = [
  // Made from what the task has now: the list it sends.
  { now: [pa, pb, pc], base: [pa, pb, pc], next: [part("a", "Pack all the books", 2), pb, pc] },
  // A part added elsewhere stays, after the one before it there.
  { now: [pa, px, pb, pc], base: [pa, pb, pc], next: [pa, part("b", "Book the movers", 1, false), pc] },
  // A part taken out elsewhere stays out, though this change renamed it.
  { now: [pa, pb], base: [pa, pb, pc], next: [pa, pb, part("c", "Change the address at the bank", 1)] },
  // This change moved parts: its order, with the one added elsewhere woven in.
  { now: [pa, px, pb, pc], base: [pa, pb, pc], next: [pc, pb, pa] },
  // Both changed one part, in different fields: each keeps its own.
  { now: [part("a", "Pack the books", 3), pb], base: [pa, pb], next: [part("a", "Pack the old books", 2), pb, pd] },
  // Every part taken out: those added elsewhere survive.
  { now: [pa, px], base: [pa], next: null },
  { now: [pa], base: [pa], next: null },
  // A box ticked along with its task, then changed by hand: it is its own again; one not changed keeps the mark.
  { now: [tick(pa, true), tick(pc, true)], base: [tick(pa, true), tick(pc, true)], next: [pa, tick(pc, true)] },
  // That taken back (Undo): ticked along with its task again. Ticked by hand instead, it is its own.
  { now: [pa, tick(pc, true)], base: [pa, tick(pc, true)], next: [tick(pa, true), tick(pc, true)] },
  { now: [pa, tick(pc, true)], base: [pa, tick(pc, true)], next: [tick(pa), tick(pc, true)] },
  // The offer taken (from no parts at all).
  { now: null, base: null, next: [pa, pd] },
  // Taken while another device had split it by hand: both lists, this one's first.
  { now: [px], base: null, next: [pa, pd] },
].map((c) => ({ ...c, result: partsLib.mergeParts(c.now, c.base, c.next) }));
// The same change sent twice comes to the same parts.
for (const c of mergeCases) {
  const again = partsLib.mergeParts(c.result, c.base, c.next);
  if (JSON.stringify(again) !== JSON.stringify(c.result)) throw new Error(`mergeParts twice: ${JSON.stringify(c)}`);
}
const parts = { settle: settleCases, merge: mergeCases };

// ── Usage: the last days' sums, and the chart's scale (the allowance, or the busiest day once it went past it) ──
const usage = [
  { limit: 15000, tokens: [0, 3120, 0, 5400, 2210, 8960, 0, 0, 4300, 1250, 6800, 15000, 2900, 1840] },
  // A day over the allowance: its bar is the full height and the allowance's line comes down.
  { limit: 15000, tokens: [0, 3120, 0, 5400, 2210, 8960, 0, 0, 4300, 1250, 6800, 15500, 2900, 1840] },
  { limit: 15000, tokens: [40, 0, 0, 1, 57, 58, 0, 0, 0, 113, 114, 60000, 0, 14999] },
  { limit: 10000, tokens: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
  { limit: 10000, tokens: [700, 1200, 1200] },
].map(({ limit, tokens }) => {
  const days = tokens.map((n, i) => ({ day: ymd(addDays(parseYmd("2026-11-24"), i)), tokens: n, requests: n && Math.floor(n / 1400) + 1 }));
  const scale = usageLib.chartScale(days, limit);
  return { limit, days, bars: tokens.map(scale.bar), line: scale.line, figures: usageLib.usageFigures(days) };
});

await mkdir(new URL("ios/HyperanchorTests/Fixtures/", root), { recursive: true });
await writeFile(OUT, JSON.stringify({ periods, dates: dateCases, grids, ranges, sortSample, sorting, matching, parts, usage }));
console.log(`Wrote ${OUT.pathname}: ${periods.length} periods, ${dateCases.length} dates`);

// ── The Analytics page: its numbers for weeks, months and years, on tasks with sizes; and for some of them its words, and
// what the summary is written from ──
{
  const { analytics, analyticsRange, chartScale } = await import("../src/components/analytics/numbers.ts");
  const { axis, often, periodWords, told } = await import("../src/components/analytics/words.ts");
  const { summaryInput } = await import("../src/components/analytics/summaryInput.ts");
  const { Head } = await import("../src/components/analytics/Head.tsx");
  const { DoneChart } = await import("../src/components/analytics/DoneChart.tsx");
  const { Effort } = await import("../src/components/analytics/Effort.tsx");
  const { Rhythm } = await import("../src/components/analytics/Rhythm.tsx");
  // What a block says once it is drawn: its texts in order, and what one of its attributes says.
  const drawn = (block, props) => {
    const html = renderToStaticMarkup(createElement(block, props));
    const plain = (text) => text.replace(/&#x27;/g, "'").replace(/&lt;/g, "<").replace(/&amp;/g, "&").trim();
    return {
      texts: html.replace(/<[^>]+>/g, "\n").split("\n").map(plain).filter(Boolean),
      all: (name) => Array.from(html.matchAll(new RegExp(` ${name}="([^"]*)"`, "g")), (m) => plain(m[1])),
    };
  };

  // Deterministic pseudo-random tasks (mulberry32).
  let seed = 20261207;
  const rand = () => {
    seed |= 0;
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  // [date, done, size (-1: none)], Jan 2025 through Jan 2027.
  const rows = [];
  for (let d = parseYmd("2025-01-06"); ymd(d) <= "2027-01-31"; d = addDays(d, 1)) {
    const count = Math.max(0, Math.floor(rand() * 7) - (d.getDay() === 0 ? 2 : 0));
    for (let i = 0; i < count; i++) rows.push([ymd(d), rand() < 0.6 ? 1 : 0, rand() < 0.8 ? Math.floor(rand() * 6) : -1]);
  }
  // A week whose tasks done have no sizes, and one with nothing done (Monday to Sunday).
  const week = (from, change) => {
    const days = new Set(Array.from({ length: 7 }, (_, i) => ymd(addDays(parseYmd(from), i))));
    for (const row of rows) if (days.has(row[0])) change(row);
  };
  week("2026-11-02", (row) => (row[2] = -1));
  week("2026-10-26", (row) => (row[1] = 0));
  // A busy day, for the rhythm's brightest star and a taller scale.
  for (let i = 0; i < 14; i++) rows.push(["2026-11-25", 1, i % 6]);

  const byKey = new Map();
  rows.forEach(([date, done, size], i) => {
    if (!byKey.has(date)) byKey.set(date, []);
    byKey.get(date).push({ title: `Task ${i}`, date, done: !!done, size: size < 0 ? null : size });
  });
  const byDate = (key) => byKey.get(key) ?? [];

  const blocks = (page, { name, dates }, todayKey) => {
    const head = drawn(Head, { page, name });
    const chart = drawn(DoneChart, { page, todayKey, dates });
    const effort = drawn(Effort, { total: page.total });
    const rhythm = drawn(Rhythm, { page, todayKey });
    return {
      head: head.texts,
      tips: head.all("data-tip"),
      chart: chart.texts,
      chartLabel: chart.all("aria-label")[0],
      effort: effort.texts,
      effortLabel: effort.all("aria-label")[0],
      rhythm: rhythm.texts,
    };
  };
  const tally = (t) => [t.done, t.open, t.planned, t.effort, t.sized, t.days, t.active, ...t.levels];
  const pages = [];
  const run = (weekStart, todays, offsets, firsts, words = false) => {
    dates.setWeekStart(weekStart);
    for (const today of todays)
      for (const view of ["week", "month", "year"])
        for (const offset of offsets)
          for (const first of firsts) {
            const p = analytics(view, offset, today, first, byDate);
            const stars = p.rhythm.flatMap((w) => w.days);
            const names = periodWords(view, offset, today);
            pages.push({
              weekStart,
              today,
              view,
              offset,
              first,
              range: analyticsRange(view, offset, today),
              start: ymd(p.start),
              end: ymd(p.end),
              current: p.current,
              total: tally(p.total),
              previous: tally(p.previous),
              versus: [p.versus.kind, "diff" in p.versus ? p.versus.diff : 0],
              pace: p.pace,
              leftOpen: p.leftOpen,
              scale: [p.scale.top, p.scale.step],
              units: p.units.map((u) => [ymd(u.start), ymd(u.end), u.when, ...tally(u.tally)]),
              rhythm: {
                from: stars[0].key,
                months: p.rhythm.map((w) => w.month),
                levels: stars.map((s) => s.level ?? "x").join(""),
                done: stars.map((s) => s.tally.done),
              },
              names: [names.dates, names.short, names.name],
              words: words
                ? {
                    bars: p.units.map((u) => {
                      const { name, lines } = told(u, today, view === "year");
                      const { wide, short } = axis(u, view, today);
                      return [name, wide, short, ...lines];
                    }),
                    stars: stars.map((s) => told(s, today)).map(({ name, lines }) => [name, ...lines]),
                    ...blocks(p, names, today),
                    input: summaryInput(view, offset, today, first, byDate),
                  }
                : null,
            });
          }
  };
  // Weeks from Monday (the default) and from Sunday (Settings → Week starts on).
  run(1, ["2026-12-07"], [0, -1, -3], ["2025-01-06"], true);
  run(1, ["2026-11-30", "2026-10-22", "2026-03-11", "2026-01-01", "2025-12-31", "2026-11-15", "2025-01-08"], [0, -1, -3], ["2025-01-06"]);
  // A first day later on, or none yet (today is the first): periods before it, and the first one.
  run(1, ["2026-12-07"], [-8], ["2026-10-14"], true);
  run(1, ["2026-12-07", "2025-01-08"], [0, -1, -2, -13], ["2026-10-14", null]);
  run(0, ["2026-12-07", "2026-11-15"], [0, -1], ["2025-01-06"]);
  dates.setWeekStart(1);

  const scale = [...Array.from({ length: 121 }, (_, i) => i), 150, 199, 201, 250, 333, 999, 1000, 1001, 4999, 9999, 20001, 123456].map((most) => {
    const { top, step } = chartScale(most);
    return [most, top, step];
  });
  const paces = [0, 0.01, 0.049, 0.05, 0.1, 1, 1.25, 2.449, 3.05, 9.95, 12.5, 99.94, 99.95, 99.96, 100, 100.5, 1151.5, 123456.7].map((n) => [n, often(n)]);

  const ANALYTICS = new URL("ios/HyperanchorTests/Fixtures/web-analytics.json", root);
  await writeFile(ANALYTICS, JSON.stringify({ tasks: rows, pages, scale, paces }));
  console.log(`Wrote ${ANALYTICS.pathname}: ${rows.length} tasks, ${pages.length} pages`);
}

// ── The Goals page (src/components/goals/grid.ts, latestReached in src/lib/goals.ts): the grid at every width, the
// row's card size, where the arrows go, and the order of the shelf ──
{
  const grid = await import("../src/components/goals/grid.ts");
  const goalsLib = await import("../src/lib/goals.ts");
  const grids = [];
  for (let span = 0; span <= 1600; span += 7) grids.push([span, ...Object.values(grid.gridOf(span))]);
  for (const span of [32, 286, 287, 561, 562, 836, 837, 1111, 1112, 744.5, 1023.25]) grids.push([span, ...Object.values(grid.gridOf(span))]);
  const rails = [];
  for (let w = 0; w <= 600; w += 3) rails.push([w, grid.railScale(w)]);
  const steps = [];
  for (const cols of [1, 2, 3, 4])
    for (const cards of [0, 1, 2, 3, 5, 7])
      for (const tiles of [0, 1, 2, 4, 6])
        for (const key of ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"])
          for (let i = 0; i < cards + tiles; i++) steps.push([i, key, cards, tiles, cols, grid.step(i, key, cards, tiles, cols)]);
  // Goals reached at different moments, two at the same one, written down in another order.
  const at = (n) => `2026-${String(1 + (n % 12)).padStart(2, "0")}-${String(1 + ((n * 7) % 28)).padStart(2, "0")}T${String(n % 24).padStart(2, "0")}:00:00.000Z`;
  const reached = Array.from({ length: 14 }, (_, n) => ({
    id: `00000000-0000-4000-9000-${String((n * 5) % 14).padStart(12, "0")}`,
    title: `Goal ${n}`,
    description: "",
    due: null,
    dueKind: null,
    ai: false,
    plannedWeek: null,
    reachedAt: n % 5 === 0 ? at(3) : at(n * 11),
    createdAt: n % 4 === 0 ? "2026-01-05T10:00:00.000Z" : at(n * 3 + 1),
    updatedAt: "2026-01-05T10:00:00.000Z",
  }));
  const order = [...reached].sort(goalsLib.latestReached).map((g) => g.id);
  const GOALS = new URL("ios/HyperanchorTests/Fixtures/web-goals.json", root);
  await writeFile(GOALS, JSON.stringify({ grids, rails, steps, reached, order }));
  console.log(`Wrote ${GOALS.pathname}: ${grids.length} grids, ${steps.length} steps, ${order.length} goals reached`);
}

// ── Suggested for a day (src/lib/suggest.ts): the habits found in a person's tasks, a usual day, the room, what is offered
// and what the offers became; and what was waved away (`Passed` in src/components/prefs.ts) ──
{
  const suggest = await import("../src/lib/suggest.ts");
  const prefs = await import("../src/components/prefs.ts");
  const { habitsFor, habitKey, usualDay, roomFor, offersFor, dealtOn } = suggest;
  const TODAY = "2026-12-20"; // a Sunday
  const day = (n) => ymd(addDays(parseYmd(TODAY), n));
  const t = (title, n, done = true, goalId = null) => ({ title, date: day(n), done, goalId });
  const run = (title, days, done = true, goalId = null) => days.map((n) => t(title, n, done, goalId));

  const keys = ["Отжимания: 3 подхода", "отжимания — 4 подхода", "Run 5 km", "  12  ", "", "Café (à la carte)", "Cafe\u0301", "ŻÓŁĆ i mleko", "A/B", "Don’t stop", "日本語の勉強 2", "🏃 Run!", "ß Straße"].map((s) => [s, habitKey(s)]);

  // Histories that each say one thing (as scripts/suggest.test.mjs), then a long mixed one, drawn (mulberry32).
  const pasts = [
    [t("Пробежка 5 км", -14), t("Пробежка 7 км", -7)],
    run("Run", [-14, -7, 0]),
    run("Run", [-14, -7, 2]),
    [...run("Run", [-14]), t("Run", -7, false)],
    [...run("Read", [-28, -21, -14], false), t("Read", -7)],
    run("Зарядка", [-6, -5, -3, -2, -1]),
    [...run("Зарядка", [-6, -5, -3, -2, -1]), t("Зарядка", 1, false)],
    [t("Push-ups: 3 sets", -15), t("Push-ups: 3 sets", -10), t("Push-ups:  4 \n sets ", -5)],
    run("Call home", [-28, -21, -14, -7]),
    [...run("Weekly review", [-28, -21, -14, -7], true, "g1"), ...run("Water the plants", [-14, -7]), ...run("Stretch", [-6, -5, -4, -3, -2, -1])],
    [..."abcdefghi"].flatMap((c) => run(`Thing ${c}`, [-14, -7])),
    [-1, -2, -3, -4, -5].flatMap((n, i) => Array.from({ length: i + 2 }, (_, k) => t(`x${k}`, n))),
    [-1, -2, -3, -4, -5, -6].flatMap((n, i) => Array.from({ length: i + 1 }, (_, k) => t(`x${k}`, n))),
    [],
  ];
  let seed = 20261220;
  const rand = () => {
    seed |= 0;
    seed = (seed + 0x6d2b79f5) | 0;
    let x = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    x = (x + Math.imul(x ^ (x >>> 7), 61 | x)) ^ x;
    return ((x ^ (x >>> 14)) >>> 0) / 4294967296;
  };
  const RHYTHMS = [["Gym", 2], ["Run 5 km", 3], ["Laundry", 7], ["Water the plants", 5], ["Read 20 pages", 1], ["Call Mom", 7], ["Plan the week", 7], ["Uczyć się polskiego", 2], ["Budget", 30], ["Стирка", 6]];
  for (let k = 0; k < 6; k++) {
    const past = [];
    for (let n = -80; n <= 40; n++)
      RHYTHMS.forEach(([title, every], i) => {
        const falls = (((n + i) % every) + every) % every === 0;
        if (rand() < (falls ? 0.85 : 0.04) && (n < 0 || rand() < 0.15)) past.push(t(title, n, n < 0 && rand() < 0.8, i % 3 === 0 ? `g${i}` : null));
      });
    pasts.push(past);
  }
  const histories = pasts.map((past) => ({
    past: past.map((p) => [p.title, p.date, p.done ? 1 : 0, p.goalId]),
    usual: usualDay(TODAY, past),
    days: Array.from({ length: 16 }, (_, i) => i - 1).map((n) => [day(n), habitsFor(day(n), TODAY, past)]),
  }));

  const rooms = [];
  for (let have = 0; have <= 5; have++) for (let usual = 0; usual <= 9; usual++) rooms.push([have, usual, roomFor(have, usual)]);

  // The page of a day: its tasks, the steps on offer, the habits read for it, and what was done with them. The page on
  // today and on a day ahead (where no goal rests), drawn at random; `offersFor` is given what DayView gives it.
  const habit = (title, goalId = null) => ({ key: habitKey(title), title, goalId });
  const step = (i, title = `Step ${i}`) => ({ id: `s${i}`, title, goalId: `g${i}` });
  const HABITS = [habit("Run 5 km", "g1"), habit("Read"), habit("Stretch", "g7"), habit("Call home"), habit("Shop", "g2"), habit("Cook")];
  const pick = (list, p) => list.filter(() => rand() < p);
  const pages = [];
  for (let k = 0; k < 240; k++) {
    const today = k % 2 === 0;
    const steps = pick([step(1), step(2, "Read 10 pages"), step(3)], 0.4);
    const own = Array.from({ length: Math.floor(rand() * 4) }, (_, i) => ({ id: `own${i}`, title: rand() < 0.2 ? "run 7 km" : `Own ${i}`, goalId: rand() < 0.2 ? "g2" : null }));
    const dealt = [
      ...pick([{ day: "2026-12-20", task: "t1", step: step(4) }, { day: "2026-12-20", task: "t2", habit: "read" }, { day: "2026-12-20", task: "gone", habit: "cook" }], 0.5),
      ...pick([{ day: "2026-12-21", task: "t3", habit: "shop" }, { day: "2026-12-20", step: step(5) }, { day: "2026-12-20", step: step(1) }, { day: "2026-12-20", step: step(4) }], 0.3),
    ];
    const became = dealt.filter((x) => x.task && x.task !== "gone").map((x) => ({ id: x.task, title: x.step?.title ?? "Read", goalId: x.step?.goalId ?? null }));
    const onDay = [...own, ...became];
    const usual = Math.floor(rand() * 7);
    const open = pick(["g1", "g2", "g3", "g4", "g5"], 0.7);
    const resting = today ? pick(["g1", "g4", "g7"], 0.3) : [];
    const gone = pick(HABITS.map((h) => h.key), 0.15);
    const muted = pick(HABITS.map((h) => h.key), 0.15);
    const did = dealtOn("2026-12-20", dealt, onDay, steps);
    const got = offersFor({
      steps,
      held: did.held,
      habits: HABITS,
      onDay: onDay.filter((x) => !did.took.has(x.id)),
      usual,
      open: new Set(open),
      resting: new Set(resting),
      gone: (key) => gone.includes(key) || did.habits.has(key),
      muted: (key) => muted.includes(key),
    });
    pages.push({
      steps, dealt, onDay, usual, open, resting, gone, muted,
      did: { took: [...did.took].sort(), held: did.held.map((s) => s.id), habits: [...did.habits].sort() },
      habits: got.habits,
    });
  }

  // What was waved away, change by change, and what is still remembered of it on later days.
  const kept = new Map();
  globalThis.localStorage = { getItem: (k) => kept.get(k) ?? null, setItem: (k, v) => void kept.set(k, v) };
  const moves = [["run", -20, true], ["run", -6, true], ["read", -6, true], ["run", -6, true], ["run", 1, true], ["read", -6, false], ["shop", 0, true], ["run", -6, false], ["constructor", 0, true], ["shop", null, false]];
  let passed = {};
  const passes = moves.map(([key, n, on]) => {
    passed = n === null ? prefs.withoutPasses(passed, key) : prefs.withPass(passed, key, day(n), on);
    return { key, day: n === null ? null : day(n), on, passed, muted: Object.keys(passed).filter((k) => prefs.isMuted(passed, k)), here: prefs.isPassed(passed, key, day(n ?? 0)) };
  });
  prefs.savePassed("a", { run: [day(-29), day(-28), day(-1)], read: [day(-30)], shop: [day(0)] });
  const reads = [0, 1, 27, 28, 29].map((n) => [day(n), prefs.readPassed("a", day(n))]);

  const SUGGEST = new URL("ios/HyperanchorTests/Fixtures/web-suggest.json", root);
  await writeFile(SUGGEST, JSON.stringify({ today: TODAY, light: suggest.LIGHT_DAY, reach: suggest.HABIT_REACH, days: suggest.HABIT_DAYS, ahead: suggest.HABIT_AHEAD, keys, histories, rooms, pageHabits: HABITS, pages, passes, reads }));
  console.log(`Wrote ${SUGGEST.pathname}: ${histories.length} histories, ${pages.length} pages`);
}

// ── The Roadmap: what it knows about every goal, what it says, where everything stands and how the roads are drawn

{
  const { roadmapFixture } = await import("./ios-fixtures-roadmap.mjs");
  const ROADMAP = new URL("ios/HyperanchorTests/Fixtures/web-roadmap.json", root);
  const roadmap = roadmapFixture();
  await writeFile(ROADMAP, JSON.stringify(roadmap));
  console.log(`Wrote ${ROADMAP.pathname}: ${roadmap.known.length} worlds, ${roadmap.roads.length} roads`);
}
