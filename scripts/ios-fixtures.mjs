// Runs the web's date, sorting and analytics code (src/lib/*.ts) on a fixed set of tasks, and its goals, sizes and
// parts code on fixed cases, and writes the results to ios/HyperanchorTests/Fixtures/web-fixtures.json. The iOS unit
// tests check that the Swift ports produce exactly the same numbers and labels. Re-run after changing
// src/lib/dates.ts, tasks.ts, stats.ts, sizes.ts, parts.ts, goals.ts or summaries.ts, or Analytics' own numbers
// (src/components/analytics/numbers.ts):
//   node scripts/ios-fixtures.mjs

import { mkdtemp, readFile, rm, writeFile, mkdir } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import ts from "typescript";

const root = new URL("../", import.meta.url);
const OUT = new URL("ios/HyperanchorTests/Fixtures/web-fixtures.json", root);

// Transpile the TypeScript modules to plain ES modules in a temp folder.
const dir = await mkdtemp(join(tmpdir(), "hyperanchor-fixtures-"));
for (const name of ["dates", "stats", "tasks", "sizes", "parts", "goals", "summaries"]) {
  const src = await readFile(new URL(`src/lib/${name}.ts`, root), "utf8");
  const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 } }).outputText;
  await writeFile(join(dir, `${name}.mjs`), js.replace(/from "\.\/(\w+)"/g, 'from "./$1.mjs"'));
}
{
  // Analytics' numbers live beside the page; they read the same modules.
  const src = await readFile(new URL("src/components/analytics/numbers.ts", root), "utf8");
  const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 } }).outputText;
  await writeFile(join(dir, "numbers.mjs"), js.replace(/from "@\/lib\/(\w+)"/g, 'from "./$1.mjs"'));
}
const dates = await import(join(dir, "dates.mjs"));
const stats = await import(join(dir, "stats.mjs"));
const tasksLib = await import(join(dir, "tasks.mjs"));
const sizesLib = await import(join(dir, "sizes.mjs"));
const partsLib = await import(join(dir, "parts.mjs"));
const goalsLib = await import(join(dir, "goals.mjs"));
const summariesLib = await import(join(dir, "summaries.mjs"));
const numbersLib = await import(join(dir, "numbers.mjs"));
await rm(dir, { recursive: true });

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

// ── Sizes (src/lib/sizes.ts) ──

const sizes = {
  minutes: [-5, 0, 1, 5, 5.5, 6, 29.9, 30, 30.5, 31, 60, 90, 90.01, 91, 120, 240, 241, 480, 481, 600, 10000].map((m) => [m, sizesLib.minutesToSize(m)]),
  names: [0, 1, 2, 3, 4, 5].map((v) => [v, sizesLib.sizeName(v)]),
  sameTitle: [
    "Call Mom", "  call   MOM!! ", "Call—Mom", "Café crème", "Cafe\u0301 cre\u0300me", "ＣＡＬＬ ｍｏｍ", "ﬁle the taxes", "Read 20 pages",
    "read 20 pages.", "Plan Q4 (draft)", "Straße", "日本語のタスク", "Buy milk 🥛 and bread", "", "   ", "!!!", "x_y-z", "Ünïcödé 123", "Ⅻ chapters, ½ done",
  ].map((t) => [t, sizesLib.sameTitle(t)]),
};

// ── Parts (src/lib/parts.ts): the cases of scripts/parts.test.mjs and a few more ──

/** A part, open unless said otherwise. */
const part = (id, done = false, extra = {}) => ({ id, title: id.toUpperCase(), size: null, done, ...extra });
const P = {
  open3: [part("a"), part("b"), part("c")],
  oneDone: [part("a", true), part("b"), part("c")],
  allDone: [part("a", true), part("b", true)],
  along: [part("a", true), part("b", true, { withTask: true }), part("c", true, { withTask: true })],
  sized: [part("a", false, { size: 1 }), part("b", true, { size: 3 }), part("c", false, { size: 0 })],
};
const settleCases = [
  [{ done: false, parts: P.open3 }, { done: true }],
  [{ done: false, parts: P.oneDone }, { done: true }],
  [{ done: true, parts: P.along }, { done: false }],
  [{ done: true, parts: P.allDone }, { done: false }],
  [{ done: false, parts: P.oneDone }, { done: false }],
  [{ done: true, parts: P.allDone }, { done: true }],
  [{ done: false, parts: null }, { done: true }],
  [{ done: true, parts: null }, { done: false }],
  [{ done: false, parts: P.open3 }, {}],
  [{ done: false, parts: P.open3 }, { parts: P.allDone }],
  [{ done: true, parts: P.allDone }, { parts: P.oneDone }],
  [{ done: true, parts: P.allDone }, { parts: null }],
  [{ done: false, parts: P.open3 }, { parts: [] }],
  [{ done: false, parts: P.open3 }, { parts: null, done: true }],
  [{ done: true, parts: null }, { parts: P.sized, done: true }],
  [{ done: false, parts: P.sized }, { done: true }],
].map(([was, change]) => ({ was, change, out: partsLib.settleParts(was, change) }));

const mergeCases = [];
const merge = (now, base, next) => mergeCases.push({ now, base, next, out: partsLib.mergeParts(now, base, next) });
{
  const base = [part("a"), part("b"), part("c")];
  const now = partsLib.settleParts({ done: false, parts: base }, { done: true }).parts;
  merge(now, base, [part("a"), part("b", true), part("c")]);
  merge([part("a"), part("x"), part("b")], [part("a"), part("b")], [part("a", true), part("b")]);
  const afterFirst = partsLib.mergeParts(base, base, [part("a", true), part("b"), part("c")]);
  merge(afterFirst, base, [part("a"), part("b"), part("c", true)]);
  merge([part("a"), part("c")], base, [part("b", true), part("c"), part("n")]);
  merge([part("a"), part("b"), part("x")], [part("a"), part("b")], [part("n"), part("a"), part("m"), part("b")]);
  merge([part("a"), part("x"), part("b"), part("c")], base, [part("c"), part("a"), part("b")]);
  merge([part("c"), part("b"), part("a")], base, [part("a"), part("b", true), part("c")]);
  const twice = partsLib.mergeParts([part("a"), part("b"), part("x")], [part("a"), part("b")], [part("a", true), part("n"), part("b")]);
  merge(twice, [part("a"), part("b")], [part("a", true), part("n"), part("b")]);
  const fromNow = [part("a", true, { withTask: true }), part("b", true)];
  merge(fromNow, fromNow, [part("b", false), part("c"), part("a", true, { withTask: true, title: "Renamed" })]);
  merge([part("a", false, { title: "One (phone)", size: 1 })], [part("a", false, { title: "One", size: 1 })], [part("a", false, { title: "One", size: 3 })]);
  const ticked = [part("a", true, { withTask: true }), part("b", true, { withTask: true })];
  merge(ticked, ticked, [part("a", false, { withTask: true }), part("b", true, { withTask: true })]);
  merge([part("a"), part("x")], [part("a")], null);
  merge([part("a")], [part("a")], null);
  merge(null, null, null);
  merge(null, null, [part("n"), part("m")]);
  merge([part("a"), part("b")], null, [part("n")]);
  merge([part("a"), part("b"), part("c"), part("d")], [part("a"), part("b"), part("c"), part("d")], [part("d"), part("c"), part("b"), part("a")]);
  merge([part("y"), part("a"), part("b"), part("z")], [part("a"), part("b")], [part("b"), part("n"), part("a")]);
}

// What a change to done and parts comes to on the server (src/lib/taskUpdate.ts): parts sent with their base are merged
// into the parts the task has now (without a base, from now itself), then done and parts are settled together.
const applyCases = [];
const apply = (task, patch) => {
  const parts = patch.parts === undefined ? undefined : partsLib.mergeParts(task.parts ?? null, patch.partsBase === undefined ? (task.parts ?? null) : patch.partsBase, patch.parts);
  const settled = patch.parts !== undefined || patch.done !== undefined ? partsLib.settleParts(task, { done: patch.done, parts }) : {};
  applyCases.push({ task, patch, out: { done: settled.done ?? task.done, parts: settled.parts === undefined ? (task.parts ?? null) : settled.parts } });
};
{
  const base = [part("a"), part("b"), part("c")];
  apply({ done: false, parts: base }, { parts: [part("a", true), part("b"), part("c")], partsBase: base });
  apply({ done: false, parts: [part("a"), part("b", true), part("c")] }, { parts: [part("a", true), part("b"), part("c")], partsBase: base });
  apply({ done: false, parts: [part("a", true), part("b"), part("c", true)] }, { parts: [part("a"), part("b", true), part("c")], partsBase: base });
  apply({ done: false, parts: [part("a", true), part("b", true), part("c")] }, { parts: [part("a"), part("b"), part("c", true)], partsBase: base });
  apply({ done: false, parts: base }, { parts: [part("c"), part("a")] });
  apply({ done: false, parts: [part("a", true, { withTask: true }), part("b")] }, { parts: [part("a", true), part("b", true)] });
  apply({ done: false, parts: base }, { parts: null, partsBase: base });
  apply({ done: true, parts: null }, { parts: [part("n"), part("m")], partsBase: null });
  apply({ done: false, parts: [part("a"), part("x")] }, { parts: null, partsBase: [part("a")] });
  apply({ done: false, parts: base }, { done: true });
  apply({ done: true, parts: P.along }, { done: false });
  apply({ done: false, parts: null }, { done: true });
  apply({ done: false, parts: base }, { done: true, parts: [part("a"), part("b")], partsBase: base });
}

const offerTask = (done, parts, split, size) => ({ done, parts, split, size });
const split4 = [{ title: "One", size: 1 }, { title: "Two", size: 2 }, { title: "Three", size: 3 }, { title: "Four", size: 1 }];
const offers = [
  offerTask(false, null, split4, 4),
  offerTask(false, null, split4, 5),
  offerTask(false, null, split4, 3),
  offerTask(false, null, split4, null),
  offerTask(true, null, split4, 4),
  offerTask(false, [part("a")], split4, 4),
  offerTask(false, [], split4, 4),
  offerTask(false, null, [], 5),
  offerTask(false, null, null, 5),
].map((t) => ({ task: t, offer: partsLib.offerOf(t) }));
const progress = [null, [], P.open3, P.oneDone, P.allDone, P.along, [part("a", true), part("b"), part("c"), part("d")]].map((list) => ({
  parts: list,
  progress: partsLib.progressOf({ parts: list }) ?? null,
}));

// ── Goals (src/lib/goals.ts) ──

const rel = (todayKey, n) => ymd(addDays(parseYmd(todayKey), n));
const goal = (id, todayKey, made, extra = {}) => ({
  id,
  title: `Goal ${id}`,
  description: "",
  due: null,
  dueKind: null,
  ai: false,
  plannedWeek: null,
  reachedAt: null,
  createdAt: `${rel(todayKey, made)}T12:00:00.000Z`,
  updatedAt: `${rel(todayKey, made)}T12:00:00.000Z`,
  doneBefore: 0,
  ...extra,
});
const step = (id, goalId, date, done, hour = 9, extra = {}) => ({
  id,
  date,
  title: `Step ${id}`,
  description: "",
  done,
  createdAt: `${date}T0${Math.min(hour, 9)}:00:00.000Z`,
  updatedAt: `${date}T1${Math.min(hour, 9)}:00:00.000Z`,
  goalId,
  ...extra,
});
const suggestion = (id, goalId, day, extra = {}) => ({ id, goalId, title: `Suggested ${id}`, day, minutes: 30, state: "new", ...extra });

const progressCases = [];
const markCases = [];
const offerCases = [];
const fromCases = [];
for (const weekStart of [1, 0]) {
  dates.setWeekStart(weekStart);
  for (const today of ["2026-10-22", "2026-01-01", "2026-03-29", "2027-01-04", "2026-11-15"]) {
    fromCases.push({ weekStart, today, from: goalsLib.goalsFrom(today) });
    // A goal going for months: steps from before the twelve weeks to the days ahead, some on the same day (the newest
    // first, then as they came), one ticked ahead of its day, some left open.
    const old = [
      step("s01", "g1", rel(today, -120), true),
      step("s02", "g1", rel(today, -84), true),
      step("s03", "g1", rel(today, -78), true),
      step("s04", "g1", rel(today, -77), true),
      step("s05", "g1", rel(today, -50), true, 3),
      step("s06", "g1", rel(today, -50), true, 7),
      step("s07", "g1", rel(today, -50), true, 7),
      step("s08", "g1", rel(today, -29), true),
      step("s09", "g1", rel(today, -14), true),
      step("s10", "g1", rel(today, -7), true),
      step("s11", "g1", rel(today, -1), true),
      step("s12", "g1", rel(today, 0), true),
      step("s13", "g1", rel(today, 3), true),
      step("s14", "g1", rel(today, 0), false),
      step("s15", "g1", rel(today, -3), false, 5),
      step("s16", "g1", rel(today, -3), false, 2),
      step("s17", "g1", rel(today, 9), false),
      step("s18", "g1", rel(today, 1), false),
    ];
    const goals = [
      [goal("g1", today, -200, { doneBefore: 7 }), old],
      [goal("g2", today, 0), []],
      [goal("g3", today, -20), [step("t1", "g3", rel(today, -36), true), step("t2", "g3", rel(today, -2), true), step("t3", "g3", rel(today, 5), false)]],
      [goal("g4", today, 10), [step("u1", "g4", rel(today, 2), false)]],
      [goal("g5", today, -6, { reachedAt: `${rel(today, -1)}T18:00:00.000Z`, doneBefore: 2 }), [step("v1", "g5", rel(today, -6), true), step("v2", "g5", rel(today, -1), true)]],
    ];
    for (const [g, steps] of goals) {
      const pr = goalsLib.goalProgress(g, steps, today);
      progressCases.push({
        weekStart,
        today,
        goal: g,
        steps,
        weeks: pr.weeks,
        inWeeks: pr.inWeeks,
        total: pr.total,
        done: pr.done.map((t) => t.id),
        open: pr.open.map((t) => t.id),
      });
    }
    // This week, day by day: done beats planned beats suggested.
    const start = ymd(dates.startOfWeek(parseYmd(today)));
    const weekSteps = [
      step("w1", "g1", rel(start, 0), true),
      step("w2", "g1", rel(start, 0), false),
      step("w3", "g1", rel(start, 2), false),
      step("w4", "g1", rel(start, 4), true),
      step("w5", "g1", rel(start, 9), true),
    ];
    const suggested = [suggestion("x1", "g1", rel(start, 2)), suggestion("x2", "g1", rel(start, 3)), suggestion("x3", "g1", rel(start, 6)), suggestion("x4", "g1", rel(start, -1))];
    markCases.push({ weekStart, today, steps: weekSteps, suggested, marks: goalsLib.weekMarks(weekSteps, suggested, today) });
    markCases.push({ weekStart, today, steps: [], suggested: [], marks: goalsLib.weekMarks([], [], today) });
  }
}
dates.setWeekStart(1);

// What a day offers from the goals: one step a goal, from the steps of the week.
{
  const today = "2026-10-22";
  const steps = [
    suggestion("a3", "ga", rel(today, 2)),
    suggestion("a1", "ga", rel(today, -2)),
    suggestion("a2", "ga", rel(today, -1)),
    suggestion("b1", "gb", rel(today, 0)),
    suggestion("b0", "gb", rel(today, -3)),
    suggestion("b2", "gb", rel(today, 1)),
    suggestion("c1", "gc", rel(today, 1)),
    suggestion("c2", "gc", rel(today, 3)),
    suggestion("d1", "gd", rel(today, -1)),
    suggestion("e1", "ge", rel(today, 3)),
    suggestion("e2", "ge", rel(today, 3)),
  ];
  for (const selected of [rel(today, -1), today, rel(today, 1), rel(today, 2), rel(today, 3), rel(today, 6)]) {
    for (const rested of [[], ["gb"], ["ga", "gc", "gd"]]) {
      offerCases.push({ today, selected, rested, steps, ids: goalsLib.stepsToOffer(steps, selected, today, new Set(rested)).map((s) => s.id) });
    }
  }
}

const weekOfCases = [];
for (const day of ["2026-10-22", "2026-10-25", "2026-10-26", "2026-10-19", "2026-10-18", "2026-01-01", "2027-01-03", "2024-02-29"]) {
  for (const weekStart of [1, 0]) weekOfCases.push({ day, weekStart, week: goalsLib.weekOf(day, weekStart) });
}
const needsPlanCases = [
  [null, "2026-10-19"], ["2026-10-19", "2026-10-19"], ["2026-10-13", "2026-10-19"], ["2026-10-14", "2026-10-19"], ["2026-10-12", "2026-10-19"],
  ["2026-10-18", "2026-10-19"], ["2026-10-20", "2026-10-19"], ["2026-10-11", "2026-10-18"], ["2025-12-29", "2026-01-04"],
].map(([plannedWeek, week]) => ({ plannedWeek, week, needs: goalsLib.needsPlan(plannedWeek, week) }));

const stopCases = [];
const dueStopCases = [];
for (const today of ["2026-10-22", "2026-01-31", "2026-12-15", "2027-02-28", "2024-02-29"]) {
  const stops = goalsLib.dueStops(today);
  dueStopCases.push({ today, stops });
  const asked = [
    ...stops,
    { due: rel(today, 3), dueKind: "day" },
    { due: stops[1].due, dueKind: "day" },
    { due: rel(stops[1].due, 1), dueKind: "day" },
    { due: rel(stops[3].due, -10), dueKind: "day" },
    { due: rel(stops[5].due, 20), dueKind: "day" },
    { due: rel(stops[6].due, 5), dueKind: "day" },
    { due: rel(today, -40), dueKind: "month" },
    { due: rel(stops[4].due, 45), dueKind: "month" },
    { due: `${parseYmd(today).getFullYear()}-12-31`, dueKind: "year" },
    { due: `${parseYmd(today).getFullYear() + 3}-12-31`, dueKind: "year" },
  ];
  for (const d of asked) stopCases.push({ today, due: d, stop: goalsLib.stopOf(d, today) });
}

const reachedGoals = [
  goal("r1", "2026-10-22", -90, { reachedAt: "2026-10-01T10:00:00.000Z" }),
  goal("r2", "2026-10-22", -80, { reachedAt: "2026-10-20T10:00:00.000Z" }),
  goal("r3", "2026-10-22", -95, { reachedAt: "2026-10-01T10:00:00.000Z" }),
  goal("r4", "2026-10-22", -95, { reachedAt: "2026-10-01T10:00:00.000Z" }),
  goal("r0", "2026-10-22", -95, { reachedAt: "2026-10-01T10:00:00.000Z" }),
  goal("r5", "2026-10-22", -10, { reachedAt: "2026-10-21T08:00:00.000Z" }),
];
const latest = [...reachedGoals].sort(goalsLib.latestReached).map((g) => g.id);

const goals = {
  weekOf: weekOfCases,
  needsPlan: needsPlanCases,
  from: fromCases,
  dueStops: dueStopCases,
  stopOf: stopCases,
  reached: { goals: reachedGoals, ids: latest },
  progress: progressCases,
  marks: markCases,
  offers: offerCases,
};

// ── Dates added since: a day and month, a year after a date, a range in brief ──

const moreDates = {
  dayMonth: ["2026-10-22", "2026-01-01", "2024-02-29", "2026-12-31"].map((k) => [k, dates.formatDayMonth(parseYmd(k))]),
  yearAfter: [2025, 2027].map((y) => [y, dates.yearAfter(y)]),
  shortRange: [
    ["2026-11-09", "2026-11-15", 2026],
    ["2026-10-26", "2026-11-01", 2026],
    ["2026-12-28", "2027-01-03", 2026],
    ["2026-12-28", "2027-01-03", 2027],
    ["2027-03-01", "2027-03-07", 2026],
    ["2025-12-01", "2026-12-01", 2026],
    ["2026-10-22", "2026-10-22", 2026],
  ].map(([a, b, y]) => ({ start: a, end: b, thisYear: y, label: dates.shortRange(parseYmd(a), parseYmd(b), y) })),
};

// ── Summaries (src/lib/summaries.ts, stats.ts): when a period's summary can be written, and a day's bounds ──

const summaries = {
  toUnlock: [
    ["day", 0, null], ["day", 1, null], ["day", 2, null], ["day", 5, 4], ["week", 7, null], ["week", 8, null], ["week", 12, 8], ["week", 20, 8],
    ["month", 31, null], ["month", 40, 30], ["year", 100, null], ["year", 300, 128],
  ].map(([period, done, since]) => ({ period, done, since, left: summariesLib.toUnlock(period, done, since) })),
  bounds: [],
};
for (const today of ["2026-10-22", "2026-01-01", "2024-03-01"]) {
  for (const period of ["day", "week", "month", "year"]) {
    for (const offset of [0, -1, -2, -400]) {
      const b = stats.periodBounds(period, offset, today);
      summaries.bounds.push({ today, period, offset, start: ymd(b.start), end: ymd(b.end), days: b.days });
    }
  }
}

// ── Analytics (src/components/analytics/numbers.ts): the page's result, comparison, four numbers, bars and rhythm ──

// The same tasks with sizes on most of the done ones (some guessed by Claude), by id; the tasks above stay as they are.
const analyticsSizes = {};
tasks.forEach((t, i) => {
  if (i % 7 !== 6) analyticsSizes[t.id] = [i % 6, i % 3 === 0 ? "ai" : "me"];
});
const sizedByDate = (key) => byDate(key).map((t) => (analyticsSizes[t.id] ? { ...t, size: analyticsSizes[t.id][0], sizeBy: analyticsSizes[t.id][1] } : t));
const tally = (t) => [t.done, t.open, t.planned, t.effort, t.sized, t.byAi, ...t.levels, t.days, t.active];
const analyticsPages = [];
for (const weekStart of [1, 0]) {
  dates.setWeekStart(weekStart);
  for (const today of ["2026-10-22", quietToday, "2026-01-01"]) {
    for (const view of ["week", "month", "year"]) {
      for (const offset of [0, -1, -3]) {
        for (const firstDay of [null, "2025-12-31", "2026-09-30"]) {
          const p = numbersLib.analytics(view, offset, today, firstDay, sizedByDate);
          analyticsPages.push({
            weekStart,
            today,
            view,
            offset,
            firstDay,
            range: numbersLib.analyticsRange(view, offset, today),
            start: ymd(p.start),
            end: ymd(p.end),
            current: p.current,
            total: tally(p.total),
            versus: p.versus.kind === "early" || p.versus.kind === "first" ? [p.versus.kind, 0] : [p.versus.kind, p.versus.diff],
            pace: p.pace,
            leftOpen: p.leftOpen,
            units: p.units.map((u) => [u.key, ymd(u.end), u.now, u.past, u.future, u.before, ...tally(u.tally)]),
            scale: [p.scale.top, p.scale.step],
            avg: p.avg,
            rhythm: p.rhythm.weeks.map((w) => ({ month: w.month, cells: w.cells.map((c) => [c.key, c.done, c.level, c.ahead, c.today]) })),
          });
        }
      }
    }
  }
}
dates.setWeekStart(1);
const analytics = {
  sizes: analyticsSizes,
  pages: analyticsPages,
  niceScale: [0, 1, 3, 4, 5, 7, 9, 13, 21, 40, 41, 99, 101, 450, 999, 4001, 21000, 123456].map((v) => [v, numbersLib.niceScale(v).top, numbersLib.niceScale(v).step]),
};

await mkdir(new URL("ios/HyperanchorTests/Fixtures/", root), { recursive: true });
await writeFile(
  OUT,
  JSON.stringify({
    tasks,
    scenarios,
    dates: dateCases,
    grids,
    ranges,
    sortSample,
    sorting,
    matching,
    numbers,
    sizes,
    parts: { settle: settleCases, merge: mergeCases, apply: applyCases, offers, progress },
    goals,
    moreDates,
    summaries,
    analytics,
  }),
);
console.log(`Wrote ${OUT.pathname}: ${tasks.length} tasks, ${scenarios.length} scenarios, ${analyticsPages.length} analytics pages, ${progressCases.length} goal progress cases, ${mergeCases.length} part merges`);
