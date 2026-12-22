// Runs the web's date, sorting and parts code (src/lib/*.ts) on fixed days and tasks and writes the results to
// ios/HyperanchorTests/Fixtures/web-fixtures.json, with the Usage page's sums and its chart's scale
// (src/components/usage.ts); and the Goals page's grid (src/components/goals/grid.ts) and the order of goals reached to
// web-goals.json. The iOS unit tests check that the Swift ports produce exactly the same numbers and labels. Re-run after
// changing any of them:
//   node scripts/ios-fixtures.mjs
//
// Two pages of the app are ports of what the web had before, and what those pages said stays as it was written then: the
// Analytics of before 22 December 2026 (web-analytics.json, and `tasks`, `scenarios` and `numbers` in web-fixtures.json),
// and the map of before 21 December 2026 (web-roadmap.json; the Roadmap is switched off in the app). The new pages' parts
// come with their ports; the Roadmap's data can be the same (ios-fixtures-roadmap.mjs).

import { register } from "node:module";
import { readFile, writeFile } from "node:fs/promises";

const root = new URL("../", import.meta.url);
const OUT = new URL("ios/HyperanchorTests/Fixtures/web-fixtures.json", root);

// The web reads dates in the local time zone (a goal reached late in the evening counts for that day where you are):
// one zone for every run keeps the files the same on any machine.
process.env.TZ = "Europe/Warsaw";
// Node can't load the web's TypeScript as it is: web-modules.mjs turns each module into plain JS as it is imported.
register("./web-modules.mjs", import.meta.url);
const dates = await import("../src/lib/dates.ts");
const tasksLib = await import("../src/lib/tasks.ts");
const partsLib = await import("../src/lib/parts.ts");
const usageLib = await import("../src/components/usage.ts");

const { addDays, parseYmd, ymd } = dates;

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

const { tasks, scenarios, numbers } = JSON.parse(await readFile(OUT, "utf8"));
await writeFile(OUT, JSON.stringify({ tasks, scenarios, dates: dateCases, grids, ranges, sortSample, sorting, matching, numbers, parts, usage }));
console.log(`Wrote ${OUT.pathname}: ${dateCases.length} dates, ${sortSample.length} tasks to sort`);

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
