// Runs the web's date, sorting, parts and analytics code (src/lib/*.ts) on a fixed set of tasks and writes the
// results to ios/HyperanchorTests/Fixtures/web-fixtures.json; the Analytics page's numbers
// (src/components/analytics/numbers.ts) on a set of sized tasks to web-analytics.json; the Usage page's sums and its
// chart's scale (src/components/usage.ts) are in web-fixtures.json too; and the Goals page's grid
// (src/components/goals/grid.ts) and the order of goals reached to web-goals.json. The iOS unit tests check that the
// Swift ports produce exactly the same numbers and labels. Re-run after changing src/lib/dates.ts, tasks.ts, parts.ts,
// stats.ts, sizes.ts or goals.ts, the page's numbers.ts, usage.ts or the Goals grid:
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
