// NOT RUN NOW, and it can't be: the map it ran (geometry.ts, panelWords.ts and the draw.ts of that time) was replaced by a
// new Roadmap on 21 December 2026. What it wrote last stays in web-roadmap.json for the app's port of that map, which is
// switched off. Kept for its data (the three roads below): the port of the new Roadmap can start from the same.
//
// The Roadmap's part of ios-fixtures.mjs. Runs the web's own Roadmap code (src/components/roadmap/world.ts, geometry.ts,
// words.ts, panelWords.ts and draw.ts) in node on the data below, the way the page runs it, and gives back the data together
// with what the web makes of it. ios-fixtures.mjs writes that to ios/HyperanchorTests/Fixtures/web-roadmap.json, which the
// iOS Roadmap tests (RoadmapWorldTests, RoadmapGeometryTests, RoadmapWordsTests, RoadmapPanelTests, RoadmapSceneTests)
// read: the Swift port must build, place, say and draw the same. Imported once ios-fixtures.mjs has registered
// web-modules.mjs (node can't load the .ts files without it) and set the time zone.

import { draw, hit } from "../src/components/roadmap/draw.ts";
import { fitFor, frameOf, geoFor, hold, layout, put } from "../src/components/roadmap/geometry.ts";
import { goalOrder, panelOf } from "../src/components/roadmap/panelWords.ts";
import { cardOf, foreOf, relDay, spanLabel, weekSpan } from "../src/components/roadmap/words.ts";
import { buildWorld, weekOf } from "../src/components/roadmap/world.ts";
import { setWeekStart } from "../src/lib/dates.ts";

// ── The data: ten weeks of done tasks and two hundred days of planned ones around Monday, December 7, 2026, with six
//    goals (one reached, one overdue, one with no date), obstacles Claude saw on the way and steps Claude offers where
//    a plan runs out (A); a road crowded with eight goals (MANY); and A's tasks with no goals at all (NONE). Tasks,
//    goals and obstacles as the API gives them; the iOS tests decode the same.

const DAY = 864e5;
/** A date → its day number (days since January 1, 1970), as world.ts counts days. */
const dayNum = (y, m, d) => Math.round(Date.UTC(y, m - 1, d) / DAY);
const keyOf = (n) => new Date(n * DAY).toISOString().slice(0, 10);
const TODAY = dayNum(2026, 12, 7);
/** The day the person joined, Monday, October 5. */
const JOINED = dayNum(2026, 10, 5);
/** 08:i:sec on day n, in milliseconds since 1970. */
const at = (n, i, sec = 0) => n * DAY + ((8 * 60 + i) * 60 + sec) * 1000;

/** The tasks, each written down at 08:00, 08:01, … on its day, in the order given; a size is the person's own. */
function make(list) {
  const seen = new Map();
  return list.map(({ id, n, done, goal = null, size = null, position, title }) => {
    const i = seen.get(n) ?? 0;
    seen.set(n, i + 1);
    const created = `${keyOf(n)}T08:${String(i).padStart(2, "0")}:00.000Z`;
    return {
      id,
      date: keyOf(n),
      title: title ?? id,
      description: "",
      done,
      createdAt: created,
      updatedAt: created,
      ...(position !== undefined ? { position } : {}),
      ...(goal ? { goalId: goal } : {}),
      ...(size !== null ? { size, sizeBy: "me" } : {}),
    };
  });
}

function tasksA() {
  const list = [];
  for (let n = JOINED; n < TODAY; n++) {
    const c = (n * 7 + 3) % 5;
    for (let i = 0; i < c; i++) {
      const s = (n + 3 * i) % 7;
      list.push({ id: `T${n}-${i}`, n, done: true, goal: (n + i) % 6 === 0 ? "g1" : (n + i) % 9 === 0 ? "g2" : null, size: s === 6 ? null : s });
    }
    // left open; on a day with others it was moved to the top
    if (n % 5 === 0) list.push({ id: `L${n}`, n, done: false, size: n % 3 === 0 ? null : n % 6, ...(c > 0 ? { position: at(n, 0) - 1000 } : {}) });
  }
  list.push({ id: "D1", n: TODAY, done: true, goal: "g2", size: 2 });
  list.push({ id: "D2", n: TODAY, done: true });
  list.push({ id: "O1", n: TODAY, done: false, size: 1 });
  list.push({ id: "O2", n: TODAY, done: false, goal: "g1", size: 4 });
  list.push({ id: "O3", n: TODAY, done: false });
  // moved up, right after D1
  list.push({ id: "O4", n: TODAY, done: false, goal: "g2", size: 3, position: at(TODAY, 0, 30) });
  // done ahead of its day: it counts as done today
  list.push({ id: "E1", n: TODAY + 2, done: true, goal: "g1", size: 1 });
  for (let n = TODAY + 1; n <= TODAY + 200; n++)
    if (n % 4 === 0) list.push({ id: `P${n}`, n, done: false, goal: n % 8 === 0 ? "g1" : n % 12 === 0 ? "g3" : null, size: n % 6 });
  // the way round one of g1's obstacles, already planned (its title matches the obstacle's step, in other letters)
  list.push({ id: "F1", n: TODAY + 30, done: false, goal: "g1", size: 2, title: "Buy  trail SHOES!" });
  // a task of a goal that is gone counts for no goal
  list.push({ id: "X1", n: TODAY + 3, done: false, goal: "gone", size: 0 });
  return make(list);
}

const goal = (id, title, made, more = {}) => ({
  id,
  title,
  description: "",
  due: null,
  dueKind: null,
  ai: false,
  plannedWeek: null,
  reachedAt: null,
  createdAt: made,
  updatedAt: made,
  ...more,
});

const goalsA = () => [
  goal("g1", "Half-marathon in April", "2026-10-05T10:00:00.000Z", { description: "Run 21 km.\n", due: "2027-04-30", dueKind: "day" }),
  goal("g2", "Portfolio site", "2026-10-05T10:01:00.000Z", { due: "2027-02-28", dueKind: "day" }),
  goal("g4", "Read 12 books this year", "2026-10-05T10:02:00.000Z", {
    description: "One a month.",
    due: "2026-12-31",
    dueKind: "year",
    reachedAt: "2026-11-28T12:00:00.000Z",
  }),
  goal("g3", "Speak Polish at the market", "2026-10-06T10:00:00.000Z", { due: "2027-05-31", dueKind: "month" }),
  goal("g5", "Sleep by 11", "2026-10-07T10:00:00.000Z"),
  goal("g6", "Tax return", "2026-10-08T10:00:00.000Z", { due: "2026-12-01", dueKind: "day" }),
];

const obstacle = (id, g, n, title, why, step) => ({ id, goalId: g, day: keyOf(n), title, why, step });
const obstaclesA = () => [
  obstacle("o1", "g1", TODAY + 40, "Shin splints from a jump in distance", "The long runs grow fast in January.", "Buy trail shoes"),
  obstacle("o2", "g1", TODAY + 100, "Race-week nerves", "Your first half: the last week feels long.", "Run the course once in March"),
  obstacle("o3", "g2", TODAY + 50, "Choosing what to show", "Picking the projects is where these stall.", "List five projects to show"),
  obstacle("o4", "g3", TODAY + 9, "The holidays", "Lessons stop over Christmas.", ""),
  obstacle("o5", "g5", TODAY + 20, "Late screens", "Evenings stretch with a phone in hand.", "Charge the phone in the kitchen"),
  // behind you, or past the goal: not on the way
  obstacle("o6", "g2", TODAY - 3, "Old worry", "It passed.", "Nothing"),
  obstacle("o7", "g2", TODAY + 120, "After the date", "Comes too late to matter.", "Nothing"),
  // a goal reached has none
  obstacle("o8", "g4", TODAY + 5, "Done already", "It's reached.", "Nothing"),
];

/** What Claude offers for where g2's and g5's plans run out ("Plan next steps"), as the server sends it. */
const ideasA = () =>
  new Map([
    ["g2", [{ title: "Sketch the home page", day: keyOf(TODAY + 30), minutes: 60 }, { title: "Write the about page", day: keyOf(TODAY + 44), minutes: 25 }, { title: "Pick a domain", day: keyOf(TODAY + 58), minutes: 4 }]],
    ["g5", [{ title: "Lights off at 10:45", day: keyOf(TODAY + 9), minutes: 500 }]],
  ]);

/** Eight goals ahead, some close together in time, for a crowded road. */
function goalsMany() {
  const dues = ["2026-12-20", "2026-12-24", "2027-01-10", "2027-01-12", "2027-02-01", "2027-03-15", null, null];
  const names = ["Finish the quarterly report for the board", "Call grandma", "Ship the app", "Book the flights to Lisbon",
    "Learn the first ten chords", "Paint the kitchen", "Read more", "Stretch every morning"];
  return dues.map((due, i) => goal(`m${i + 1}`, names[i], `2026-11-0${i + 1}T10:00:00.000Z`, due ? { due, dueKind: "day" } : {}));
}

function tasksMany() {
  const list = [];
  for (let n = TODAY - 30; n < TODAY; n++)
    for (let i = 0; i < (n % 3) + 1; i++) list.push({ id: `H${n}-${i}`, n, done: true, goal: `m${((n + i) % 8) + 1}`, size: (n + i) % 6 });
  list.push({ id: "Q1", n: TODAY, done: false, size: 2 });
  list.push({ id: "Q2", n: TODAY + 2, done: false, goal: "m3", size: 3 });
  list.push({ id: "Q3", n: TODAY + 1, done: false, goal: "m1", size: 1 });
  return make(list);
}

const WORLDS = {
  A: { tasks: tasksA(), goals: goalsA(), obstacles: obstaclesA(), ideas: Object.fromEntries(ideasA()) },
  MANY: { tasks: tasksMany(), goals: goalsMany(), obstacles: [], ideas: {} },
  NONE: { tasks: tasksA(), goals: [], obstacles: [], ideas: {} },
};
/** A world as the page builds it. */
const world = (name) => {
  const { tasks, goals, obstacles, ideas } = WORLDS[name];
  return buildWorld({ tasks: Object.fromEntries(tasks.map((t) => [t.id, t])), goals, obstacles, ideas: new Map(Object.entries(ideas)), todayKey: keyOf(TODAY) });
};

/** A 2D context that measures words at 7.5 points a character, whatever the font (the iOS tests' measure is the same),
 *  and draws nothing: the tests compare where the drawing put things (`seen`) and what a point lands on (`hit`). */
const ctx = new Proxy(
  { measureText: (s) => ({ width: s.length * 7.5 }) },
  { get: (o, k) => (k in o ? o[k] : () => {}), set: () => true },
);

/** The inks: nothing is painted, so any will do. */
const PAL = Object.fromEntries(["bg", "ink", "ink2", "ink3", "faint", "rail", "railDots", "past", "dot", "ring", "tick", "band", "bandOn"].map((k) => [k, k]));

// ── In the form the tests read

/** A number the tests compare to within a margin, to 4 decimals (they never compare closer). */
function r4(x) {
  if (x === null || x === undefined) return null;
  if (!Number.isFinite(x)) throw new Error(`The fixture has no room for ${x}`);
  const v = Math.round(x * 1e4) / 1e4;
  return Object.is(v, -0) ? 0 : v;
}
const stepKey = (s) => s.key;
/** What a point lands on, as a Swift `RoadmapMark` says it. */
const markOf = (m) => {
  if (!m) return null;
  if (m.kind === "week") return { kind: "week", a: m.a, u: r4(m.u) };
  if (m.kind === "step") return { kind: "step", g: m.g, s: m.s.key, u: r4(m.u), w: r4(m.w) };
  if (m.kind === "obstacle") return { kind: "obstacle", g: m.g, h: m.h.id, u: r4(m.u), w: r4(m.w) };
  return { kind: m.kind, g: m.g, at: m.at, u: r4(m.u), w: r4(m.w) };
};
const viewOf = (v) => ({ z: r4(v.z), t0: r4(v.t0) });

// ── What the web makes of the data

export function roadmapFixture() {
  setWeekStart(1);
  const todayKey = keyOf(TODAY);
  const W = { A: world("A"), MANY: world("MANY"), NONE: world("NONE") };

  // ── RoadmapWorldTests: the goals' lines, their steps, obstacles and Claude's ideas; the lanes; the next steps; what
  //    got done, day by day and week by week
  const roads = Object.entries(W).map(([name, w]) => {
    const step = (s) => ({ key: s.key, title: s.title, n: s.n, size: s.size, done: s.done, task: s.task?.id ?? null });
    const days = [w.T0, TODAY - 4, TODAY - 1, TODAY, TODAY + 2, JOINED + 3];
    const weeks = [weekOf(TODAY), weekOf(TODAY) - 7, weekOf(TODAY) - 21, weekOf(JOINED)];
    return {
      world: name,
      NOW: w.NOW,
      nowT: w.nowT,
      T0: w.T0,
      END: r4(w.END),
      goals: w.goals.map((g) => ({
        id: g.id,
        made: g.made,
        due: g.due,
        tip: r4(g.tip),
        late: r4(g.late),
        end: r4(g.end),
        eta: g.eta,
        done: g.done.map(stepKey),
        ahead: g.ahead.map(step),
        gapFrom: g.gapFrom,
        hurdles: g.hurdles.map((h) => ({ id: h.id, n: h.n, fix: h.fix?.id ?? null })),
        ideas: g.ideas.map(step),
      })),
      reached: w.reached.map((r) => ({ id: r.id, made: r.made, n: r.n, done: r.done.map(stepKey) })),
      lanes: w.lanes.map((l) => ({ id: l.id, a: r4(l.a), b: r4(l.b), reached: l.reached, slot: l.slot })),
      slots: w.slots,
      queue: w.queue.map((q) => `${q.step.key}:${q.goal.id}`),
      doneOn: days.map((n) => ({ n, ids: w.doneOn(n).map((t) => t.id), effort: w.dayEffort(n) })),
      weeks: weeks.map((a) => ({ a, effort: w.weekEffort(a) })),
      ref: w.ref,
      weekly: [...w.goals, ...w.reached].map((l) => ({ id: l.id, weeks: w.weekly(l.id).map((q) => [q.a, q.c]) })),
    };
  });

  // ── RoadmapGeometryTests: the sizes the map is drawn with, where its lines stand, and the views it moves between
  const geos = [
    [393, 700, 393, true],
    [375, 600, 375, true],
    [820, 1100, 820, false],
    [820, 1100, 468, false],
    [1180, 820, 828, false],
  ].map(([w, h, free, phone]) => ({ w, h, free, phone, geo: geoFor(w, h, free, phone) }));
  const layouts = [
    ["A", 0, { z: 1.4, t0: TODAY - 120 }],
    ["A", 2, { z: 22, t0: TODAY - 14 }],
    ["MANY", 0, { z: 6, t0: TODAY - 40 }],
    ["MANY", 4, { z: 96, t0: TODAY - 3 }],
    ["NONE", 0, { z: 13, t0: TODAY - 20 }],
  ].map(([name, g, view]) => {
    const Lo = layout(W[name], geos[g].geo, view);
    const us = [-50, 0, 100, Lo.uYou, 400, 700, 1500];
    return {
      world: name,
      geo: g,
      view,
      uYou: Lo.uYou,
      uStart: r4(Lo.uStart),
      span: Lo.span,
      wCol: Lo.wCol,
      T: [0, 300].map((u) => r4(Lo.T(u))),
      lanes: Lo.lanes.map((l) => ({ id: l.id, reached: l.reached, w: l.w, ua: r4(l.ua), ub: l.ub, wOf: us.map((u) => r4(Lo.wOf(l, u))) })),
      us: us.map(r4),
    };
  });
  const FRAMES = [
    { lo: 0, span: 1100, phone: false },
    { lo: 0, span: 760, phone: false },
    { lo: 122, span: 690, phone: true },
    { lo: 0, span: 590, phone: true },
    { lo: 404, span: 690, phone: true },
  ];
  const sels = [{ kind: "goal", id: "g1" }, { kind: "goal", id: "g2" }, { kind: "goal", id: "g5" }, { kind: "goal", id: "g4" }, { kind: "week", a: weekOf(TODAY) - 14 },
    { kind: "week", a: weekOf(TODAY) }];
  const views = Object.entries({ A: W.A, MANY: W.MANY, NONE: W.NONE }).flatMap(([name, w]) =>
    FRAMES.map((f) => {
      const frames = Object.fromEntries(["week", "month", "year"].map((s) => [s, viewOf(frameOf(w, f, s))]));
      const year = frameOf(w, f, "year");
      const week = frameOf(w, f, "week");
      return {
        world: name,
        frame: f,
        frames,
        holds: [{ z: 0.0001, t0: TODAY }, { z: 1000, t0: TODAY }, { z: 5, t0: TODAY - 5000 }, { z: 5, t0: TODAY + 5000 }, { z: 20, t0: TODAY - 10 }].map((v) => ({
          view: v,
          want: viewOf(hold(w, f, v)),
        })),
        puts: [[TODAY + 0.5, 300, 50], [TODAY + 40, 100, 3], [TODAY - 30, 500, 0.01]].map(([t, u, z]) => ({ t, u, z, want: viewOf(put(w, f, t, u, z)) })),
        fits: name === "A" ? [year, week].flatMap((v) => sels.map((sel) => {
          const fit = fitFor(w, f, v, sel);
          return { view: viewOf(v), sel, want: fit ? viewOf(fit) : null };
        })) : [],
      };
    }),
  );

  // ── RoadmapWordsTests: what the Roadmap says
  const A = W.A;
  const g1 = A.by.get("g1");
  const g2 = A.by.get("g2");
  const cardMarks = [
    { kind: "week", a: weekOf(TODAY), u: 0 },
    { kind: "week", a: weekOf(TODAY) - 7, u: 0 },
    { kind: "week", a: weekOf(JOINED) - 7, u: 0 },
    { kind: "step", g: "g1", s: g1.ahead[0], u: 0, w: 0 },
    { kind: "step", g: "g1", s: g1.done[g1.done.length - 1], u: 0, w: 0 },
    { kind: "step", g: "g2", s: g2.ideas[0], u: 0, w: 0 },
    { kind: "obstacle", g: "g1", h: g1.hurdles[0], u: 0, w: 0 },
    { kind: "obstacle", g: "g1", h: g1.hurdles[1], u: 0, w: 0 },
    { kind: "obstacle", g: "g3", h: A.by.get("g3").hurdles[0], u: 0, w: 0 },
    ...["g1", "g2", "g3", "g5", "g6"].map((g) => ({ kind: "goal", g, at: "ring", u: 0, w: 0 })),
    { kind: "reached", g: "g4", at: "ring", u: 0, w: 0 },
  ];
  const words = {
    relDays: [0, 1, -1, 4, 6, 7, -12, 400].map((d) => ({ days: d, said: relDay(TODAY + d, TODAY) })),
    spans: [[TODAY - 3.2, TODAY + 9.7], [20750.5, TODAY - 4], [TODAY - 100, TODAY + 40], [TODAY - 20, TODAY + 300], [TODAY + 10, TODAY + 40],
      [TODAY + 20, TODAY + 20], [20800.4, 20830.6], [TODAY + 18, TODAY + 86], [TODAY + 30, TODAY + 60]].map(([a, b]) => ({ a, b, said: spanLabel(a, b, TODAY) })),
    weeks: [weekOf(TODAY), weekOf(TODAY) + 21, weekOf(TODAY) - 70].map((a) => ({ a, said: weekSpan(a, TODAY) })),
    fores: A.goals.map((g) => ({ goal: g.id, ...foreOf(g, TODAY, todayKey) })),
    cards: cardMarks.map((m) => ({ mark: markOf(m), card: cardOf(A, m, todayKey) })),
  };

  // ── RoadmapPanelTests: the panel for a goal, a goal reached or a week, and the order the arrows go in
  const PLANS = {
    none: undefined,
    think: { phase: "think" },
    offer: { phase: "offer", ideas: [...ideasA().get("g2")] },
    error: { phase: "error", problem: "Claude is busy right now. Try again in a moment." },
  };
  const panelRow = (r) => {
    if (r.kind === "head") return `#${r.key}|${r.t}|${r.n}`;
    if (r.kind === "task") return `${r.key}|${r.t}|${r.meta}|${r.done ? "d" : "-"}|${r.size ?? "-"}`;
    if (r.kind === "obstacle") return `${r.key}|${r.h.o.title}|${r.when}|${r.fix}`;
    return `${r.key}|${r.t}`;
  };
  const panelCases = [
    ["A goal late, with obstacles", { kind: "goal", id: "g1" }, "none"],
    ["A goal whose plan runs out", { kind: "goal", id: "g2" }, "none"],
    ["The same, Claude thinking", { kind: "goal", id: "g2" }, "think"],
    ["The same, Claude's steps on offer", { kind: "goal", id: "g2" }, "offer"],
    ["The same, Claude couldn't", { kind: "goal", id: "g2" }, "error"],
    ["A goal by a month", { kind: "goal", id: "g3" }, "none"],
    ["A goal reached", { kind: "goal", id: "g4" }, "none"],
    ["A goal with no date", { kind: "goal", id: "g5" }, "none"],
    ["An overdue goal", { kind: "goal", id: "g6" }, "none"],
    ["A goal that is gone", { kind: "goal", id: "nope" }, "none"],
    ["This week", { kind: "week", a: weekOf(TODAY) }, "none"],
    ["Last week", { kind: "week", a: weekOf(TODAY) - 7 }, "none"],
    ["A week before the first", { kind: "week", a: weekOf(JOINED) - 14 }, "none"],
  ];
  // A has Claude's steps on offer for g2 and g5 (as the page has them while an offer is open): the plan says what the panel does with them
  const panels = panelCases.map(([name, sel, plan]) => {
    const p = panelOf(A, sel, todayKey, PLANS[plan]);
    return {
      name,
      sel,
      plan,
      words: !p
        ? null
        : {
            head: [p.over, p.title, p.sum, p.why, p.empty, p.prev, p.next],
            fore: p.fore,
            strip: p.strip && { from: p.strip.from, mid: p.strip.mid, to: p.strip.to, bars: p.strip.bars.map((b) => `${b.a}:${b.d}:${b.p}:${b.now ? "n" : ""}${b.gap ? "g" : ""}${b.ob ? "o" : ""}`) },
            gap: p.gap && { t: p.gap.t, sub: p.gap.sub, ideas: p.gap.ideas.map(panelRow) },
            rows: p.rows.map(panelRow),
          },
    };
  });
  const orders = Object.entries(W).map(([name, w]) => ({ world: name, order: goalOrder(w) }));

  // ── RoadmapSceneTests: where the drawing put things, and what a point of it lands on
  const scene = (name, worldName, g, view, o = {}) => {
    const w = W[worldName];
    const G = geos[g].geo;
    const paint = { hover: o.hover ?? null, sel: o.sel ?? null, week: o.week ?? null, blocks: o.blocks ?? [], font: "x" };
    const seen = draw(ctx, w, G, view, PAL, paint);
    const pts = [];
    for (const r of seen.rings) pts.push([G.cross + r.w + 3, G.VH - r.u + 2]);
    for (const b of seen.beads) pts.push([G.cross + b.w + 2, G.VH - b.u - 1]);
    for (const b of seen.dots.slice(0, 12)) pts.push([G.cross + b.w + 1, G.VH - b.u]);
    for (const b of seen.obst) pts.push([G.cross + b.w - 2, G.VH - b.u + 3]);
    for (const b of seen.boxes) pts.push([b.x + b.w / 2, b.y + b.h / 2]);
    for (let y = 30; y < G.VH; y += 47) for (const x of [seen.x0 + 2, G.cross - 1, G.cross + 7, G.cross + 40, G.FW - 20]) pts.push([x, y]);
    return {
      name,
      world: worldName,
      geo: g,
      view,
      hover: markOf(paint.hover),
      sel: paint.sel,
      week: paint.week,
      blocks: paint.blocks.map((b) => [b.x, b.y, b.w, b.h]),
      seen: {
        x0: r4(seen.x0),
        you: [r4(seen.you.x), r4(seen.you.y)],
        rings: seen.rings.map((r) => `${r.g}:${r4(r.u)}:${r4(r.w)}:${r.reached ? "r" : "-"}`),
        beads: seen.beads.map((b) => `${b.g}:${b.s.key}:${r4(b.u)}:${r4(b.w)}`),
        dots: seen.dots.map((b) => `${b.g}:${b.s.key}:${r4(b.u)}:${r4(b.w)}`),
        obst: seen.obst.map((b) => `${b.g}:${b.h.id}:${r4(b.u)}:${r4(b.w)}`),
        boxes: seen.boxes.map((b) => `${b.g}:${b.kind}:${r4(b.x)}:${r4(b.y)}:${r4(b.w)}:${r4(b.h)}`),
      },
      hits: pts.map(([x, y]) => ({ x: r4(x), y: r4(y), mark: markOf(hit(seen, G, r4(x), r4(y))) })),
    };
  };
  const phoneYear = frameOf(A, FRAMES[2], "year");
  const phoneWeek = frameOf(A, FRAMES[2], "week");
  const padYear = frameOf(A, FRAMES[0], "year");
  const padMonth = frameOf(A, FRAMES[0], "month");
  const chip = [{ x: 10, y: 572, w: 373, h: 92 }];
  const scenes = [
    scene("A phone's year, the next step's chip at the foot", "A", 0, phoneYear, { blocks: chip }),
    scene("A phone's week: the steps close up say their names", "A", 0, phoneWeek, { blocks: chip }),
    scene("A phone with a goal open in a sheet", "A", 0, fitFor(A, FRAMES[4], phoneYear, { kind: "goal", id: "g1" }) ?? phoneYear,
      { sel: "g1", blocks: [{ x: 0, y: 290, w: 393, h: 700 }] }),
    scene("An iPad's year, a goal under the pointer", "A", 2, padYear, {
      hover: { kind: "goal", g: "g3", at: "ring", u: 0, w: 0 },
      blocks: [{ x: 14, y: 14, w: 392, h: 80 }, { x: 14, y: 1050, w: 200, h: 44 }],
    }),
    scene("An iPad's month with the panel open on g2", "A", 3, padMonth, { sel: "g2", blocks: [{ x: 462, y: 0, w: 358, h: 1100 }] }),
    scene("An iPad with a week open and another pointed at", "A", 2, padMonth, { week: weekOf(TODAY) - 7, hover: { kind: "week", a: weekOf(TODAY) - 14, u: 0 } }),
    scene("An iPad with a step pointed at", "A", 2, padMonth, { hover: { kind: "step", g: "g1", s: g1.ahead[1], u: 0, w: 0 } }),
    scene("An iPad close up, an obstacle pointed at", "A", 2, frameOf(A, FRAMES[0], "week"), { sel: "g1", hover: { kind: "obstacle", g: "g1", h: g1.hurdles[0], u: 0, w: 0 } }),
    scene("Far out, past the year", "A", 2, { z: 0.6, t0: A.T0 - 20 }),
    scene("The way ahead out of sight above", "A", 0, { z: 60, t0: TODAY - 5 }, { blocks: chip }),
    scene("Eight goals on a phone", "MANY", 1, frameOf(W.MANY, FRAMES[3], "year")),
    scene("Eight goals on an iPad, a month", "MANY", 4, frameOf(W.MANY, FRAMES[1], "month")),
    scene("No goals", "NONE", 0, frameOf(W.NONE, FRAMES[2], "year"), { blocks: chip }),
  ];

  return { today: todayKey, weekStart: 1, worlds: WORLDS, roads, geos, layouts, views, words, panels, orders, scenes };
}

/** JSON a person can read and a diff can show: what fits in 120 columns stays on one line, and so does a record of
 *  plain values and lists of them (a task, a row); the rest opens up, a line for each part. */
export function pretty(value, indent = "", lead = 0) {
  const one = JSON.stringify(value);
  const flat = (v) => typeof v !== "object" || v === null;
  const record = (v) => !Array.isArray(v) && Object.values(v).every((x) => flat(x) || (Array.isArray(x) && x.every(flat)));
  if (flat(value) || indent.length + lead + one.length <= 120 || record(value)) return one;
  const inner = indent + "  ";
  const parts = Array.isArray(value)
    ? value.map((v) => inner + pretty(v, inner))
    : Object.entries(value).map(([k, v]) => `${inner}${JSON.stringify(k)}: ${pretty(v, inner, JSON.stringify(k).length + 2)}`);
  return Array.isArray(value) ? `[\n${parts.join(",\n")}\n${indent}]` : `{\n${parts.join(",\n")}\n${indent}}`;
}
