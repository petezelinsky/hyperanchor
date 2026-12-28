// The Roadmap's part of ios-fixtures.mjs. Runs the web's own Roadmap code (src/components/roadmap: world.ts, snags.ts,
// words.ts, cast.ts, type.ts, layout.ts, draw.ts and road.ts) in node on the data below, the way the page runs it, and
// gives back the data together with what the web makes of it. ios-fixtures.mjs writes that to
// ios/HyperanchorTests/Fixtures/web-roadmap.json, which the iOS tests (RoadmapParityTests) read: the Swift port must
// know, say, place and draw the same. Imported once ios-fixtures.mjs has registered web-modules.mjs (node can't load the
// .ts files without it) and set the time zone.

import { castOf, weekAt, weeksOf } from "../src/components/roadmap/cast.ts";
import { roadCame, roadsAhead, roadsBehind, roadTo, weekY } from "../src/components/roadmap/draw.ts";
import { blendPlan, frameOf, framing, heightOf, planOf, seenAt, spotAt, viewAt } from "../src/components/roadmap/layout.ts";
import { wrap } from "../src/components/roadmap/type.ts";
import * as words from "../src/components/roadmap/words.ts";
import { buildWorld, daysToPlan, stretches, weekOf } from "../src/components/roadmap/world.ts";
import { setWeekStart } from "../src/lib/dates.ts";

// ── The data: ten weeks of done tasks and two hundred days of planned ones around Monday, December 7, 2026, with six
//    goals (one reached, one overdue, one with no date), obstacles Claude saw on the way and steps Claude offers where
//    a plan runs out (A); a road crowded with eight goals (MANY); plans that say themselves what is in their way (OWN);
//    A's tasks with no goals at all (NONE), and nothing at all (NEW). Tasks, goals and obstacles as the API gives them;
//    the iOS tests decode the same.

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

/** Plans that say themselves what is in their way: a day with far too much on it (w4 can move its step), steps after the
 *  date (w1), more steps than time (w2), a goal nothing was done for in weeks (w3; w5's was waved away), an obstacle that
 *  went along with the step it is about (w1's), and goals reached before their dates and after them. */
function tasksOwn() {
  const list = [];
  for (let n = TODAY - 27; n < TODAY; n += 3) for (let i = 0; i < 2; i++) list.push({ id: `U${n}-${i}`, n, done: true, size: i });
  for (const n of [TODAY + 3, TODAY + 12, TODAY + 34, TODAY + 41]) list.push({ id: `W1-${n}`, n, done: false, goal: "w1", size: 2, title: n === TODAY + 12 ? "Ask Anna about the hall" : undefined });
  for (const n of [TODAY - 9, TODAY - 4]) list.push({ id: `W2d-${n}`, n, done: true, goal: "w2" });
  for (let k = 0; k < 9; k++) list.push({ id: `W2-${k}`, n: TODAY - 3 + k * 2, done: false, goal: "w2", size: k % 6 });
  list.push({ id: "W3d", n: TODAY - 23, done: true, goal: "w3" });
  list.push({ id: "W3", n: TODAY + 6, done: false, goal: "w3", title: "" });
  list.push({ id: "W5d", n: TODAY - 30, done: true, goal: "w5" });
  list.push({ id: "W5", n: TODAY + 8, done: false, goal: "w5" });
  for (let i = 0; i < 6; i++) list.push({ id: `F${i}`, n: TODAY + 5, done: false, goal: i === 5 ? "w4" : null });
  return make(list);
}
const goalsOwn = () => [
  goal("w1", "Put on the school concert", "2026-09-20T10:00:00.000Z", { due: "2027-01-06", dueKind: "day" }),
  goal("w2", "Move to the new flat", "2026-10-05T10:01:00.000Z", { due: "2026-12-26", dueKind: "day" }),
  goal("w3", "Get back to drawing", "2026-10-06T10:00:00.000Z", { due: "2028-06-30", dueKind: "month" }),
  goal("w4", "Learn to swim", "2026-10-07T10:00:00.000Z", { due: "2029-12-31", dueKind: "year", doneBefore: 1204 }),
  goal("w5", "Write to old friends", "2026-10-08T10:00:00.000Z"),
  goal("w6", "Renew the passport", "2026-08-08T10:00:00.000Z", { due: "2026-12-04", dueKind: "day", reachedAt: "2026-11-20T09:00:00.000Z" }),
  goal("w7", "Fix the bike", "2026-08-09T10:00:00.000Z", { due: "2026-08-20", dueKind: "day", reachedAt: "2026-12-07T09:00:00.000Z" }),
  goal("w8", "Plan the garden", "2026-08-10T10:00:00.000Z", { due: "2026-12-31", dueKind: "month", reachedAt: "2026-11-20T10:00:00.000Z" }),
];
const obstaclesOwn = () => [
  { ...obstacle("x1", "w1", TODAY + 5, "The hall may be taken", "December fills up early.", "Ask for two dates"), taskId: `W1-${TODAY + 12}` },
  obstacle("x2", "w1", TODAY + 20, "Costumes come late", "The shop is slow around New Year.", "Order the costumes"),
];

const none = { obstacles: [], ideas: {}, hidden: [] };
const WORLDS = {
  A: { ...none, tasks: tasksA(), goals: goalsA(), obstacles: obstaclesA(), ideas: Object.fromEntries(ideasA()) },
  MANY: { ...none, tasks: tasksMany(), goals: goalsMany() },
  OWN: { ...none, tasks: tasksOwn(), goals: goalsOwn(), obstacles: obstaclesOwn(), hidden: [`own:quiet:w5:${TODAY - 30}`] },
  NONE: { ...none, tasks: tasksA(), goals: [] },
  NEW: { ...none, tasks: [], goals: [] },
};
/** A world as the page builds it. */
const world = (name) => {
  const { tasks, goals, obstacles, ideas, hidden } = WORLDS[name];
  return buildWorld({
    tasks: Object.fromEntries(tasks.map((t) => [t.id, t])),
    goals,
    obstacles,
    ideas: new Map(Object.entries(ideas)),
    todayKey: keyOf(TODAY),
    own: true,
    hidden: new Set(hidden),
  });
};

/** Words are as wide as this says (the iOS tests' measure is the same). */
const m = { wide: (text, size, weight) => text.length * size * (weight >= 600 ? 0.56 : 0.5), bearing: () => 0, mid: () => 0 };

// ── In the form the tests read

/** A number the tests compare to within a margin, to 3 decimals (they never compare closer). */
function r3(x) {
  if (x === null || x === undefined) return null;
  if (!Number.isFinite(x)) throw new Error(`The fixture has no room for ${x}`);
  const v = Math.round(x * 1e3) / 1e3;
  return Object.is(v, -0) ? 0 : v;
}
const three = (v) => v.map(r3);
const keys = (list) => list.map((s) => s.key);
const pairs = (list) => list.map((q) => `${q.step.key}:${q.goal.id}`);
const remedy = (r) => (r ? { do: r.do, n: r.n, title: r.do === "add" ? r.title : r.do === "move" ? r.task.id : null } : null);
const cast = (c) => ({ key: c.key, kind: c.kind, goal: c.goal, days: c.days, real: c.real ?? null, title: c.title, date: c.date, more: c.more, week: c.week ?? null });
/** A road's shapes: their tone, how much of them shows, and every number of their outlines. */
const shapes = (list) => list.map((s) => ({ tone: s.tone, o: r3(s.o ?? 1), d: (s.d.match(/-?\d+(\.\d+)?/g) ?? []).map(Number) }));

// ── What the web makes of the data

export function roadmapFixture() {
  setWeekStart(1);
  const W = Object.fromEntries(Object.keys(WORLDS).map((name) => [name, world(name)]));

  // ── What is known about every goal, and what the Roadmap says about it
  const known = Object.entries(W).map(([name, w]) => ({
    world: name,
    goals: w.goals.map((g) => {
      const far = words.farOf(g, TODAY);
      const plan = words.stretchToPlan(g, TODAY);
      return {
        id: g.id,
        due: g.due,
        eta: g.eta,
        late: g.late,
        count: g.count,
        done: keys(g.done),
        ahead: keys(g.ahead),
        missed: keys(g.missed),
        empty: g.empty,
        toPlan: plan,
        asks: daysToPlan(g),
        ideas: g.ideas.map((s) => `${s.key}@${s.n}/${s.minutes}`),
        hurdles: g.hurdles.map((h) => ({
          id: h.id,
          n: h.n,
          by: h.what.by,
          step: h.step?.key ?? null,
          fix: h.fix?.key ?? null,
          remedy: remedy(h.remedy),
          ...words.snagWords(h, TODAY),
          button: words.remedyWords(h, TODAY),
        })),
        date: words.dateOf(g, TODAY),
        far: far.text,
        warn: far.warn,
        forecast: words.forecast(g, TODAY),
        plan: words.planWords(g, TODAY),
        add: words.addWords(g),
      };
    }),
    reached: w.reached.map((r) => ({ id: r.id, n: r.n, late: r.late, count: r.count, done: keys(r.done), arrival: words.arrival(r) })),
    queue: pairs(w.queue),
    missed: pairs(w.missed),
    last: w.last ? pairs([w.last])[0] : null,
    first: w.first,
    weeks: weeksOf(w).map((q) => ({ first: q.first, tasks: q.tasks.map((t) => t.id), steps: q.steps, said: words.weekWords(q.first, TODAY) })),
  }));

  // ── Days and distances in words
  const said = {
    days: [0, 1, -1, 6, -12, 24, 25, 330, 331, -331, 1200].map((d) => ({
      d,
      line: words.lineDay(TODAY + d, TODAY),
      mid: words.midDay(TODAY + d, TODAY),
      full: words.fullDay(TODAY + d, TODAY),
    })),
    distances: [1, 59, 60, 364, 365, 700, 740, 1100].map((d) => ({ d, off: words.distance(d), over: words.overdue(d) })),
    stretches: [[[], null], [[], TODAY], [[], TODAY + 40], [[], TODAY - 4], [[TODAY, TODAY + 30], null], [[TODAY + 15, TODAY + 60], TODAY + 50], [[TODAY + 3], TODAY - 2]].map(([days, due]) => ({
      days,
      due,
      empty: stretches(days, TODAY, due),
    })),
    week: { first: weekOf(TODAY) - 7, tasks: weekAt(W.A, weekOf(TODAY) - 7).tasks.map((t) => t.id) },
  };

  // ── Words set in lines
  const texts = ["Run", "Speak Polish at the market", "Finish the quarterly report for the board", "Donaudampfschifffahrtsgesellschaft", "Nothing planned after\u00a0Mar\u00a03", "", "Ask the landlord about the heating, the window and the key to the cellar"];
  const lines = texts.flatMap((text) =>
    [70, 150, 260].flatMap((max) => [1, 2, 3].flatMap((most) => [true, false].map((even) => ({ text, max, most, even, lines: wrap(text, 15, 500, max, most, m, even) })))),
  );

  // ── What stands on the road, and where: on phones and on wide maps, from the three distances and between them
  const roads = [
    ["A", null, 375, 560],
    ["A", null, 393, 700],
    ["A", "g1", 440, 800],
    ["A", "g4", 393, 700],
    ["A", null, 1100, 760],
    ["A", "g2", 720, 1000],
    ["MANY", null, 393, 700],
    ["MANY", null, 820, 1000],
    ["OWN", null, 393, 700],
    ["OWN", "w2", 393, 700],
    ["OWN", null, 900, 700],
    ["NONE", null, 393, 700],
    ["NEW", null, 393, 700],
  ].map(([name, only, width, height], i) => {
    const w = W[name];
    const c = castOf(w, weeksOf(w).length, only);
    const F = frameOf(width, height);
    const p = planOf(F, m, c);
    const signs = p.ahead.flatMap((x, k) => (x.kind === "goal" ? [k] : []));
    const looks = [0, 0.35, 0.8, 1, 1.3, 2].map((z, k) => {
      const still = k % 2 === 0;
      const v = viewAt(p, z, still);
      const seen = seenAt(p, v, { lit: only, last: c.last, still });
      const says = (list) => list.map((s) => [r3(s.dot), r3(s.words), r3(s.small), s.some ? 1 : 0]);
      const ys = [40, v.next, v.you - 20, v.you + 60, v.height - 10];
      const look = {
        z,
        still,
        height: r3(v.height),
        you: r3(v.you),
        back: r3(v.back),
        ahead: three(v.ahead),
        behind: three(v.behind),
        road: three(ys.map((y) => v.road(y))),
        gone: three(ys.map((y) => v.gone(y))),
        turn: three(ys.map((y) => v.turn(y))),
        seen: [says(seen.ahead), says(seen.behind)],
        spots: ys.map((y) => r3(heightOf(p, 1.4, spotAt(p, z, y)))),
      };
      // (The outlines are many numbers: for two distances of the roads that differ.)
      if (![0, 1].includes(z) || ![0, 2, 3, 6, 8, 9, 10, 12].includes(i)) return look;
      const ends = signs.map((k) => ({ y: v.ahead[k], planned: w.by.get(p.ahead[k].key).ahead.length > 0 }));
      const g = (only && w.by.get(only)) || w.goals[0];
      const next = p.ahead[p.next];
      const route = g?.kind === "goal" ? {
        i: signs.findIndex((k) => p.ahead[k].key === g.id),
        own: p.ahead.flatMap((x, k) => (x.goal === g.id && (x.kind === "step" || (x.kind === "next" && g.ahead.length > 0)) ? [{ days: x.days, y: v.ahead[k] }] : [])),
        first: next.goal === g.id && g.ahead.length > 0,
        empty: g.empty.map((e) => ({ from: e.from - TODAY, to: e.to === null ? null : e.to - TODAY })),
        later: 0.5,
      } : null;
      const to = roadTo(v, ends, route);
      const wons = p.behind.flatMap((x, k) => (x.kind === "won" ? [k] : []));
      const came = g?.kind === "reached" ? roadCame(v, v.behind[p.behind.findIndex((x) => x.key === g.id)], p.behind.flatMap((x, k) => (x.kind === "done" && x.goal === g.id ? [v.behind[k]] : []))) : [];
      return {
        ...look,
        draw: {
          ends: ends.map((e) => [r3(e.y), e.planned ? 1 : 0]),
          route: route && { ...route, own: route.own.map((s) => ({ days: s.days, y: r3(s.y) })) },
          gray: shapes(roadsAhead(v, ends)),
          edge: shapes(to.edge),
          ink: shapes(to.ink),
          behind: shapes(roadsBehind(v, wons.map((k) => v.behind[k]))),
          came: shapes(came),
          weeks: [0, 2, 3].map((q) => r3(weekY(p, v, q))),
        },
      };
    });
    const placed = (list) => list.map((x) => ({ ...cast(x), lines: x.name.lines, small: x.small, at: three(x.at), up: r3(x.up), down: three(x.down) }));
    return {
      world: name,
      only,
      frame: Object.fromEntries(Object.entries(F).map(([k, x]) => [k, typeof x === "number" ? r3(x) : x])),
      lines: c.lines,
      last: c.last,
      ahead: placed(p.ahead),
      behind: placed(p.behind),
      next: p.next,
      you: p.you,
      over: three(p.over),
      under: three(p.under),
      back: three(p.back),
      past: p.past,
      framings: signs.map((k) => {
        const f = framing(p, p.ahead[k].key, 300);
        return { key: p.ahead[k].key, i: f.i, z: r3(f.z), down: r3(f.down) };
      }),
      looks,
    };
  });

  // ── On the way from one plan to the next: a goal opened, from afar and half way there
  const plan = (name, only) => planOf(frameOf(393, 700), m, castOf(W[name], weeksOf(W[name]).length, only));
  const blends = [["A", null, "g1"], ["A", "g1", null], ["OWN", null, "w2"], ["OWN", "w1", "w6"]].flatMap(([name, from, to]) =>
    [0.1, 0.45, 0.9].map((t) => {
      const b = blendPlan(plan(name, from), plan(name, to), t);
      const moved = (list) => list.map((x) => [x.key, x.kind, ...three(x.at)]);
      return {
        world: name,
        from,
        to,
        t,
        ahead: moved(b.ahead),
        behind: moved(b.behind),
        over: three(b.over),
        past: r3(b.past),
        gone: b.shift.gone.map((g) => [g.x.key, g.x.kind, ...three(g.up), r3(g.o)]),
        fresh: Object.fromEntries([...b.shift.fresh].map(([k, o]) => [k, r3(o)])),
      };
    }),
  );

  return { today: keyOf(TODAY), weekStart: 1, worlds: WORLDS, known, said, lines, roads, blends };
}
