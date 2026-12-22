// Runs the web's date, sorting, parts and analytics code (src/lib/*.ts) on a fixed set of tasks and writes the
// results to ios/HyperanchorTests/Fixtures/web-fixtures.json; the Analytics page's numbers
// (src/components/analytics/numbers.ts) on a set of sized tasks to web-analytics.json; the Usage page's sums and its
// chart's scale (src/components/usage.ts) are in web-fixtures.json too; and the Goals page's grid
// (src/components/goals/grid.ts) and the order of goals reached to web-goals.json; and what a day is offered
// (src/lib/suggest.ts, and `Passed` in src/components/prefs.ts) to web-suggest.json. The iOS unit tests check that the
// Swift ports produce exactly the same numbers and labels. Re-run after changing src/lib/dates.ts, tasks.ts, parts.ts,
// stats.ts, sizes.ts, goals.ts or suggest.ts, the page's numbers.ts, usage.ts or the Goals grid:
//   node scripts/ios-fixtures.mjs
//
// web-roadmap.json is left as it is: the Roadmap in the app (switched off there) is a port of the map the web had until
// 21 December 2026, and the file holds what that map said, placed and drew. The new Roadmap's part comes with its port;
// its data can be the same (ios-fixtures-roadmap.mjs).

import { register } from "node:module";
import { writeFile, mkdir } from "node:fs/promises";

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
const pageNumbers = await import("../src/components/analytics/numbers.ts");
const usageLib = await import("../src/components/usage.ts");

const { addDays, parseYmd, ymd } = dates;

// Deterministic pseudo-random tasks from Dec 2024 through Jan 2027 (mulberry32).
let seed = 20261022;
const rand = () => {
  seed |= 0;
  seed = (seed + 0x6d2b79f5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const WORDS = ["Plan", "Call", "Write", "Review", "Send", "Book", "Pay", "Read", "Fix", "Draft", "Clean", "Buy"];
const tasks = [];
let n = 0;
for (let d = parseYmd("2024-12-01"); ymd(d) <= "2027-01-31"; d = addDays(d, 1)) {
  const key = ymd(d);
  const count = Math.floor(rand() * 5) - (d.getDay() === 0 ? 1 : 0); // quieter Sundays, some empty days
  for (let i = 0; i < count; i++) {
    n += 1;
    const id = `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
    const created = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate(), 8 + i, Math.floor(rand() * 60)));
    tasks.push({
      id,
      date: key,
      title: `${WORDS[Math.floor(rand() * WORDS.length)]} ${n}`,
      description: rand() < 0.3 ? "Some notes" : "",
      done: rand() < 0.62,
      createdAt: created.toISOString(),
      updatedAt: created.toISOString(),
    });
  }
}
const byDateMap = new Map();
for (const t of tasksLib.sortTasks(tasks, tasksLib.DEFAULT_SORT)) {
  if (!byDateMap.has(t.date)) byDateMap.set(t.date, []);
  byDateMap.get(t.date).push(t);
}
const byDate = (key) => byDateMap.get(key) ?? [];

// A day with nothing done yet, as on a quiet morning…
const quietToday = "2026-03-11";
for (const t of byDate(quietToday)) t.done = false;
// …after a long run of active days.
for (let d = parseYmd("2026-02-20"); ymd(d) < quietToday; d = addDays(d, 1)) {
  const list = byDate(ymd(d));
  if (list.length) list[0].done = true;
  else {
    n += 1;
    const t = { id: `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`, date: ymd(d), title: `Filler ${n}`, description: "", done: true, createdAt: `${ymd(d)}T07:00:00.000Z`, updatedAt: `${ymd(d)}T07:00:00.000Z` };
    tasks.push(t);
    byDateMap.set(ymd(d), [t]);
  }
}

const summaryJSON = (s) => ({
  completed: s.completed,
  planned: s.planned,
  rate: s.rate,
  elapsedDays: s.elapsedDays,
  activeDays: s.activeDays,
  avg: s.avg,
  best: s.best?.key ?? null,
  open: s.open.map((o) => o.task.id),
  upcoming: s.upcoming,
});

// Weeks starting on Monday (the default) and on Sunday (Settings → Week starts on).
const scenarios = [];
for (const weekStart of [1, 0]) {
  dates.setWeekStart(weekStart);
  for (const today of ["2026-10-22", "2026-01-01", quietToday, "2025-12-31", "2026-11-15"]) {
    for (const period of ["week", "month", "year"]) {
      for (const offset of [0, -1, -2, -13]) {
        const b = stats.periodBounds(period, offset, today);
        const days = stats.dayStats(b, today, byDate);
        const sum = stats.summarize(days);
        scenarios.push({
          weekStart,
          today,
          period,
          offset,
          bounds: { start: ymd(b.start), end: ymd(b.end), days: b.days },
          range: stats.statsRange(period, offset, today),
          summary: summaryJSON(sum),
          weekday: stats.weekdayStats(days).map(({ index, done, planned, days, avg, rate }) => ({ index, done, planned, days, avg, rate })),
          months: period === "year" ? stats.monthStats(days).map(({ month, done, planned, rate, activeDays, elapsedDays }) => ({ month, done, planned, rate, activeDays, elapsedDays })) : null,
          labels: { avg: stats.fmt1(sum.avg), rate: sum.rate == null ? null : stats.pct(sum.rate) },
        });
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
const SORTS = { manual: { key: "manual", dir: "asc" }, orderAdded: { key: "added", dir: "asc" }, newestFirst: { key: "added", dir: "desc" }, nameAscending: { key: "title", dir: "asc" }, nameDescending: { key: "title", dir: "desc" } };
const sorting = Object.fromEntries(Object.entries(SORTS).map(([name, sort]) => [name, tasksLib.sortTasks(sortSample, sort).map((t) => t.id)]));
const matching = ["", "zeb", "MOM", "  apple ", "x"].map((q) => ({ query: q, ids: sortSample.filter((t) => matchesQuery(t, q)).map((t) => t.id) }));

const numbers = {
  niceMax: [0, 3, 4, 4.5, 7, 10, 11, 33, 50, 51, 99, 100, 101, 260].map((v) => [v, stats.niceMax(v)]),
  fmt1: [0, 1, 1.25, 1.05, 0.15, 2.5, 2.25, 3.333, 2.75, 10.05].map((v) => [v, stats.fmt1(v)]),
  pct: [0, 0.285, 0.5, 0.125, 2 / 3, 0.995, 1].map((v) => [v, stats.pct(v)]),
  toFixed0: [0.5, 1.5, 2.5, -0.5, 12.4999, -3.5].map((v) => [v, v.toFixed(0)]),
};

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
await writeFile(OUT, JSON.stringify({ tasks, scenarios, dates: dateCases, grids, ranges, sortSample, sorting, matching, numbers, parts, usage }));
console.log(`Wrote ${OUT.pathname}: ${tasks.length} tasks, ${scenarios.length} scenarios`);

// ── The Analytics page (numbers.ts): its numbers for weeks, months and years, on tasks with sizes ──
{
  // Deterministic pseudo-random tasks (mulberry32), a seed of their own.
  let seed = 20261207;
  const rand = () => {
    seed |= 0;
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  // [date, done, size (-1: none), by (0: nobody, 1: the person, 2: Claude)], Jan 2025 through Jan 2027.
  const rows = [];
  for (let d = parseYmd("2025-01-06"); ymd(d) <= "2027-01-31"; d = addDays(d, 1)) {
    const key = ymd(d);
    const count = Math.max(0, Math.floor(rand() * 7) - (d.getDay() === 0 ? 2 : 0));
    for (let i = 0; i < count; i++) {
      const done = rand() < 0.6;
      const sized = rand() < 0.8;
      const size = sized ? Math.floor(rand() * 6) : -1;
      rows.push([key, done ? 1 : 0, size, sized ? (rand() < 0.55 ? 2 : 1) : 0]);
    }
  }
  // Weeks that say something particular about their sizes (Monday to Sunday).
  const week = (from, f) => {
    const days = new Set(Array.from({ length: 7 }, (_, i) => ymd(addDays(parseYmd(from), i))));
    for (const r of rows) if (days.has(r[0])) f(r);
  };
  // Every size Claude's; every size the person's; no sizes at all; nothing done.
  week("2026-11-16", (r) => {
    if (r[2] < 0) r[2] = 3;
    r[3] = 2;
  });
  week("2026-11-09", (r) => {
    if (r[2] < 0) r[2] = 1;
    r[3] = 1;
  });
  week("2026-11-02", (r) => {
    r[2] = -1;
    r[3] = 0;
  });
  week("2026-10-26", (r) => {
    r[1] = 0;
  });
  // A busy day, for the rhythm's darkest gray and a taller scale.
  for (let i = 0; i < 14; i++) rows.push(["2026-11-25", 1, i % 6, 2]);

  const byKey = new Map();
  for (const [date, done, size, by] of rows) {
    if (!byKey.has(date)) byKey.set(date, []);
    byKey.get(date).push({ date, done: !!done, size: size < 0 ? null : size, sizeBy: by === 2 ? "ai" : by === 1 ? "me" : null });
  }
  const byDate = (key) => byKey.get(key) ?? [];

  const tally = (t) => [t.done, t.open, t.planned, t.effort, t.sized, t.byAi, t.days, t.active, ...t.levels];
  const pages = [];
  const run = (weekStart, todays, offsets, firsts) => {
    dates.setWeekStart(weekStart);
    for (const today of todays)
      for (const view of ["week", "month", "year"])
        for (const offset of offsets)
          for (const first of firsts) {
            const p = pageNumbers.analytics(view, offset, today, first, byDate);
            const cells = p.rhythm.weeks.flatMap((w) => w.cells);
            pages.push({
              weekStart,
              today,
              view,
              offset,
              first,
              range: pageNumbers.analyticsRange(view, offset, today),
              start: ymd(p.start),
              end: ymd(p.end),
              current: p.current,
              total: tally(p.total),
              versus: p.versus.kind === "early" || p.versus.kind === "first" ? [p.versus.kind, 0] : [p.versus.kind, p.versus.diff],
              pace: p.pace,
              leftOpen: p.leftOpen,
              scale: [p.scale.top, p.scale.step],
              avg: p.avg,
              units: p.units.map((u) => [ymd(u.start), ymd(u.end), [u.now, u.past, u.future, u.before].map((b) => (b ? "1" : "0")).join(""), ...tally(u.tally)]),
              rhythm: {
                from: cells[0].key,
                months: p.rhythm.weeks.map((w) => w.month),
                levels: cells.map((c) => (c.level === null ? "x" : String(c.level))).join(""),
                done: cells.map((c) => c.done),
              },
            });
          }
  };
  // Weeks from Monday (the default) and from Sunday (Settings → Week starts on).
  run(1, ["2026-12-07", "2026-10-22", "2026-03-11", "2026-01-01", "2025-12-31", "2026-11-15", "2025-01-08"], [0, -1, -3], ["2025-01-06"]);
  // A first day later on, or none yet (today is the first): periods before it, and the first one.
  run(1, ["2026-12-07", "2025-01-08"], [0, -1, -13], ["2026-10-14", null]);
  run(0, ["2026-12-07", "2026-11-15"], [0, -1], ["2025-01-06"]);
  dates.setWeekStart(1);

  const scale = [];
  for (const most of [...Array.from({ length: 121 }, (_, i) => i), 150, 199, 201, 250, 333, 999, 1000, 1001, 4999, 9999, 20001, 123456]) {
    const { top, step } = pageNumbers.niceScale(most);
    scale.push([most, top, step]);
  }

  const ANALYTICS = new URL("ios/HyperanchorTests/Fixtures/web-analytics.json", root);
  await writeFile(ANALYTICS, JSON.stringify({ tasks: rows, pages, scale }));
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
