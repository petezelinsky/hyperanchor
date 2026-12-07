// The Roadmap's part of ios-fixtures.mjs. Runs the web's own Roadmap (src/components/roadmap/world.ts, words.ts, draw.ts
// and engine.ts) in node on the data below, the way the page runs it, and gives back the data together with what the web
// makes of it. ios-fixtures.mjs writes that to ios/HyperanchorTests/Fixtures/web-roadmap.json, which the iOS Roadmap tests
// (RoadmapWorldTests, RoadmapWordsTests, RoadmapPanelTests, RoadmapCameraTests, RoadmapSceneTests) read: the Swift port
// must say, place and draw the same. Imported once ios-fixtures.mjs has registered web-modules.mjs (node can't load the
// .ts files without it) and set the time zone.

import { draw } from "../src/components/roadmap/draw.ts";
import { MapEngine, scaleOf } from "../src/components/roadmap/engine.ts";
import { buildWorld, warp } from "../src/components/roadmap/world.ts";
import { cardOf, dueLine, panelOf, relDay, shifted, spanLabel } from "../src/components/roadmap/words.ts";
import { setWeekStart } from "../src/lib/dates.ts";

// ── The data: ten weeks of done tasks and two hundred days of planned ones around Monday, December 7, 2026, with six
//    goals, one reached, one overdue and one with no date (A); a road crowded with eight goals (MANY); a road whose next
//    step is one Claude suggested (STEPS); and A's tasks with no goals at all (NONE). Tasks, goals and steps as the API
//    gives them; the iOS tests decode the same.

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
  return list.map(({ id, n, done, goal = null, size = null, position }) => {
    const i = seen.get(n) ?? 0;
    seen.set(n, i + 1);
    const created = `${keyOf(n)}T08:${String(i).padStart(2, "0")}:00.000Z`;
    return {
      id,
      date: keyOf(n),
      title: id,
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
  for (let n = TODAY + 1; n <= TODAY + 200; n++)
    if (n % 4 === 0) list.push({ id: `P${n}`, n, done: false, goal: n % 8 === 0 ? "g1" : n % 12 === 0 ? "g3" : null, size: n % 6 });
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
  return make(list);
}

/** No task leads to a goal: the next step is a step Claude suggested. */
function stepsOnly() {
  const step = (id, title, days, minutes, state) => ({ id, goalId: "s1", title, day: keyOf(TODAY + days), minutes, state });
  return {
    tasks: make([{ id: "A1", n: TODAY, done: true, size: 1 }]),
    goals: [
      goal("s1", "Run a 10k", "2026-11-01T10:00:00.000Z", { due: "2027-03-01", dueKind: "day", ai: true }),
      goal("s2", "Old goal", "2026-01-01T10:00:00.000Z", { reachedAt: "2025-06-15T12:00:00.000Z" }),
    ],
    steps: [step("st1", "Run 3 km easy", 2, 25, "new"), step("st2", "Buy shoes", 1, 40, "new"), step("st3", "Stretch", -1, 10, "new"), step("st4", "Rest", 0, 5, "dismissed")],
  };
}

const WORLDS = {
  A: { tasks: tasksA(), goals: goalsA(), steps: [] },
  MANY: { tasks: tasksMany(), goals: goalsMany(), steps: [] },
  STEPS: stepsOnly(),
  NONE: { tasks: tasksA(), goals: [], steps: [] },
};
/** A world as the page builds it (a new one each time: it keeps a cache of what it drew). */
const world = (name) => {
  const { tasks, goals, steps } = WORLDS[name];
  return buildWorld({ tasks: Object.fromEntries(tasks.map((t) => [t.id, t])), goals, steps, todayKey: keyOf(TODAY) });
};

// ── A page for the engine: a canvas that writes down what is drawn, the next step's box over the map, and reduced
//    motion, so every move lands at once (except while a flight is watched, frame by frame on a clock of our own).

/** The map's colors as the page's tokens give them: a made-up one each, to tell them apart. */
const PAL = { land: "#000001", ink: "#000002", ink2: "#000003", ink3: "#000004", past: "#000005", pastHov: "#000006", pastOn: "#000007",
  dim: "#000008", dimHov: "#000009", tick: "#00000a", halo: "#00000b", sel: "#00000c" };
const INK = Object.fromEntries(Object.entries(PAL).map(([k, v]) => [v, k]));
const TOKENS = { "--surface": PAL.land, "--ink": PAL.ink, "--ink-2": PAL.ink2, "--ink-3": PAL.ink3, "--map-past": PAL.past,
  "--map-past-hover": PAL.pastHov, "--map-past-on": PAL.pastOn, "--map-dim": PAL.dim, "--map-dim-hover": PAL.dimHov, "--map-tick": PAL.tick,
  "--map-halo": PAL.halo, "--map-select": PAL.sel };

/** A 2D context that writes down what is drawn. Words are 7.5 points a character, whatever the font (the iOS tests'
 *  measure is the same). */
class Ctx {
  log = [];
  path = [];
  fillStyle = "#ffffff";
  strokeStyle = "#ffffff";
  lineWidth = 1;
  lineCap = "butt";
  lineJoin = "miter";
  globalAlpha = 1;
  font = "400 10px x";
  textAlign = "left";
  textBaseline = "alphabetic";
  clipY = null;
  stack = [];
  setTransform() {}
  clearRect() {}
  fillRect(x, y, w, h) {
    this.log.push({ op: "fillRect", x, y, w, h, style: this.fillStyle, alpha: this.globalAlpha, clip: this.clipY });
  }
  beginPath() {
    this.path = [];
  }
  moveTo(x, y) {
    this.path.push(["M", x, y]);
  }
  lineTo(x, y) {
    this.path.push(["L", x, y]);
  }
  bezierCurveTo(...a) {
    this.path.push(["C", ...a]);
  }
  arc(x, y, r) {
    this.path.push(["A", x, y, r]);
  }
  arcTo(...a) {
    this.path.push(["T", ...a]);
  }
  rect(x, y, w, h) {
    this.path.push(["R", x, y, w, h]);
  }
  closePath() {
    this.path.push(["Z"]);
  }
  fill() {
    this.log.push({ op: "fill", path: this.path.slice(), style: this.fillStyle, alpha: this.globalAlpha, clip: this.clipY });
  }
  stroke() {
    this.log.push({ op: "stroke", path: this.path.slice(), style: this.strokeStyle, width: this.lineWidth, alpha: this.globalAlpha, clip: this.clipY });
  }
  save() {
    this.stack.push(this.clipY);
  }
  restore() {
    this.clipY = this.stack.pop() ?? null;
  }
  clip() {
    const r = this.path.find((p) => p[0] === "R");
    this.clipY = r ? r[2] : null;
  }
  measureText(s) {
    return { width: s.length * 7.5 };
  }
  fillText(s, x, y) {
    this.log.push({ op: "fillText", s, x, y, align: this.textAlign, font: this.font, style: this.fillStyle, alpha: this.globalAlpha });
  }
  strokeText(s, x, y) {
    this.log.push({ op: "strokeText", s, x, y });
  }
  createLinearGradient(_x0, y0, _x1, y1) {
    const g = { grad: true, y0, y1, stops: [] };
    g.addColorStop = (o, c) => g.stops.push([o, c]);
    return g;
  }
}

let motion = false; // a flight is being watched: the page lets things move
let waiting = []; // what asked for the next frame, while a flight is watched

/** The page around the engine, `vw` × `vh`, with the next step over the map (its box: `top`). */
function page(vw, vh, top) {
  const ctx = new Ctx();
  const g = globalThis;
  g.window = {
    matchMedia: (q) => ({ matches: q.includes("reduced-motion") ? !motion : false, addEventListener() {}, removeEventListener() {} }),
    setInterval: () => 1,
    clearInterval() {},
    devicePixelRatio: 2,
  };
  g.document = { addEventListener() {}, removeEventListener() {}, documentElement: {}, hidden: false, activeElement: null };
  g.getComputedStyle = () => ({ getPropertyValue: (n) => TOKENS[n] ?? "", fontFamily: "" });
  g.ResizeObserver = class {
    observe() {}
    disconnect() {}
  };
  g.MutationObserver = g.ResizeObserver;
  g.requestAnimationFrame = (f) => (motion && waiting.push(f), 0);
  g.cancelAnimationFrame = () => {};
  const canvas = { clientWidth: vw, clientHeight: vh, width: 0, height: 0, dataset: {}, style: {}, addEventListener() {}, removeEventListener() {},
    getContext: () => ctx, getBoundingClientRect: () => ({ left: 0, top: 0, width: vw, height: vh }), focus() {}, setPointerCapture() {},
    releasePointerCapture() {} };
  // The engine places the next step by its style; the browser then reports where it is.
  const box = { offsetTop: top.top, offsetHeight: top.height, offsetWidth: top.width, style: {}, dataset: {},
    get offsetLeft() { return parseFloat(this.style.left) || 0; } };
  return { canvas, host: {}, top: box, you: { style: {} } };
}

/** A phone 393 × 700 with the next step over the top 120 points tall, and an iPad 820 × 1100. */
const PHONE = { vw: 393, vh: 700, top: { top: 12, height: 120, width: 360 } };
const PAD = { vw: 820, vh: 1100, top: { top: 20, height: 136, width: 440 } };

/** The map's engine on a page of that size, on the year's view it opens with. */
const engine = (W, size) =>
  new MapEngine(page(size.vw, size.vh, size.top), W, "year", { card() {}, open() {}, span() {}, scale() {}, kb() {}, escape() {} });

// ── In the form the tests read

/** A number the tests compare to within a margin, to 4 decimals (they never compare closer). */
function r4(x) {
  if (!Number.isFinite(x)) throw new Error(`The fixture has no room for ${x}`);
  const v = Math.round(x * 1e4) / 1e4;
  return Object.is(v, -0) ? 0 : v;
}
/** A view the tests compare to within a margin; `exact`: one both sides start from. */
const viewOf = (v) => ({ z: r4(v.z), cy: r4(v.cy) });
const exact = (v) => ({ z: v.z, cy: v.cy });
/** A goal or a stretch, as a Swift `RoadmapPick` says it (a ruler's word is the stretch it names). */
const pick = (m) => (!m ? null : m.kind === "goal" ? { kind: "goal", goal: m.goal } : { kind: m.kind, a: m.a, b: m.b });

/** The drawing, item by item, as the Swift scene's items say it: what it is, its numbers, its ink, how see-through, its
 *  words and flags (R: set to the right, H: on a halo). */
function canon(log, VW, VH) {
  const out = [];
  const C = (kind, nums, ink = "", alpha = 1, text = "", flags = "") => out.push({ kind, nums, ink, alpha, text, flags });
  let lastBand = null;
  for (let i = 0; i < log.length; i++) {
    const e = log[i];
    const prevBand = lastBand;
    lastBand = null;
    if (e.op === "fillRect") {
      if (e.x === 0 && e.y === 0 && e.w === VW && e.h === VH) continue; // the ground
      if (e.style?.grad) C("fade", [e.x, e.y, e.w, e.h, e.style.y0, e.style.y1, e.clip ?? -1]);
      else throw new Error("fillRect " + JSON.stringify(e));
      continue;
    }
    if (e.op === "strokeText") continue;
    if (e.op === "fillText") {
      const halo = log[i - 1]?.op === "strokeText" && log[i - 1].s === e.s;
      const [, weight, px] = /^(\d+) ([\d.]+)px/.exec(e.font);
      C("label", [e.x, e.y, Number(px), Number(weight)], INK[e.style] ?? e.style, e.alpha, e.s, (e.align === "right" ? "R" : "") + (halo ? "H" : ""));
      continue;
    }
    const p = e.path;
    const kinds = p.map((q) => q[0]).join("");
    if (e.op === "fill") {
      if (kinds === "A") {
        const nx = log[i + 1];
        if (nx?.op === "stroke" && nx.path.length === 1 && nx.path[0][0] === "A" && nx.path[0][1] === p[0][1] && nx.path[0][2] === p[0][2] && e.style === PAL.land) {
          C("ring", [p[0][1], p[0][2], p[0][3], nx.width], INK[nx.style], nx.alpha);
          i++;
        } else if (prevBand && e.style === prevBand.style) prevBand.item.nums.push(p[0][1], p[0][2], p[0][3]); // the band's round end
        else C("disc", [p[0][1], p[0][2], p[0][3]], INK[e.style], e.alpha);
      } else if (kinds.includes("T")) {
        const t = p.filter((q) => q[0] === "T");
        const x = t[2][1], y = t[0][2];
        C("pill", [x, y, t[0][1] - x, t[1][2] - y], INK[e.style], e.alpha);
      } else if (/^ML+Z$/.test(kinds)) {
        const pts = p.filter((q) => q[0] !== "Z");
        const n = pts.length;
        const pt = (k) => [pts[k][1], pts[k][2]];
        C("band", [n, ...pt(0), ...pt(n >> 2), ...pt(n >> 1), ...pt((3 * n) >> 2), ...pt(n - 1)], INK[e.style], e.alpha);
        lastBand = { item: out[out.length - 1], style: e.style };
      } else throw new Error("fill " + kinds);
      continue;
    }
    if (e.op === "stroke") {
      if (e.style?.grad) C("glint", [p[0][1], p[0][2], p[1][2], e.width, Number(/,([\d.]+)\)$/.exec(e.style.stops[1][1])?.[1] ?? 1), e.clip ?? -1]);
      else if (kinds === "A") C("circle", [p[0][1], p[0][2], p[0][3], e.width], INK[e.style], e.alpha);
      else if (kinds === "ML" && p[0][1] === 0 && p[1][1] === 10) C("tick", [p[0][2]], "", e.alpha);
      else if (kinds === "ML") C("line", [p[0][1], p[0][2], p[1][1], p[1][2], e.width, e.clip ?? -1], INK[e.style], e.alpha);
      else if (kinds === "MLC") C("branch", [p[0][1], p[0][2], p[1][1], p[1][2], ...p[2].slice(1), e.width, e.clip ?? -1], INK[e.style], e.alpha);
      else throw new Error("stroke " + kinds);
    }
  }
  // what is not said is the usual: no ink, solid, no words, no flags
  return out.map(({ kind, nums, ink, alpha, text, flags }) => ({
    kind,
    nums: nums.map(r4),
    ...(ink ? { ink } : {}),
    ...(alpha !== 1 ? { alpha: r4(alpha) } : {}),
    ...(text ? { text } : {}),
    ...(flags ? { flags } : {}),
  }));
}

// ── What the web makes of the data

export function roadmapFixture() {
  setWeekStart(1);
  const todayKey = keyOf(TODAY);
  const A = world("A");
  const MANY = world("MANY");
  const STEPS = world("STEPS");
  const NONE = world("NONE");

  // ── RoadmapWorldTests: the road's ends, where you stand, the goals ahead and behind, the next step, and how much room
  //    today takes; the days; stretches in numbers; a goal's steps; the effort spread along the road
  const ZOOMS = [1, 26, 70, 80, 90, 144, 230];
  const roads = Object.entries({ A, MANY, STEPS, NONE }).map(([name, W]) => ({
    world: name,
    ends: [W.T0, W.NOW, W.last, W.END],
    nowT: r4(W.nowT),
    goals: W.strands.map((s) => s.g),
    tips: W.strands.map((s) => r4(s.tip)),
    due: W.strands.map((s) => s.due),
    subs: W.strands.map((s) => s.sub),
    late: W.strands.map((s) => s.late),
    reached: W.reached.map((s) => ({ goal: s.g, tip: r4(s.tip), sub: s.sub })),
    next: !W.next ? null : W.next.kind === "task" ? { task: W.next.item.task.id, n: W.next.item.n, goal: W.next.item.g } : { step: W.next.step.id, n: W.next.n },
    dest: W.dest?.g ?? null,
    zooms: ZOOMS,
    warp: ZOOMS.map((z) => r4(warp(W, z))),
  }));
  const days = [A.T0, A.T0 + 1, TODAY - 4, TODAY - 1, TODAY, TODAY + 3, TODAY + 4].map((n) => {
    const d = A.day(n);
    return { n, counts: [d.done, d.open, d.left, d.plan, d.E], list: d.list.map((t) => `${t.task.id}:${t.k}:${t.g ?? "-"}:${t.size ?? "-"}:${t.e}`) };
  });
  const december = dayNum(2026, 12, 1), january = dayNum(2027, 1, 1);
  const stretches = [[A.T0, TODAY + 1], [TODAY, TODAY + 7], [december, january], [TODAY + 1, TODAY + 31], [TODAY - 3, TODAY - 2], [A.T0 - 50, A.T0 - 10]]
    .map(([a, b]) => {
      const s = A.stats(a, b);
      return { a, b, want: [s.done, s.open, s.left, s.plan, s.eff] };
    });
  const goals = [...["g1", "g2", "g3", "g4", "g5", "g6"].map((g) => [g, 60, 40]), ["g1", 2, 3]].map(([g, todo, steps]) => {
    const c = A.count(g);
    return {
      goal: g,
      count: [c.done, c.todo],
      todo: { cap: todo, ids: A.todo(g, todo).map((t) => t.task.id) },
      steps: { cap: steps, ids: A.steps(g, steps).map((t) => t.task.id) },
    };
  });
  // the spreads drawing the road at these zooms asks for, on a world of its own (each world keeps what it spread)
  const fresh = world("A");
  for (const z of [0.5, 2, 26, 144])
    draw(new Ctx(), fresh, 400, 800, { z, cy: -(TODAY - fresh.T0) }, PAL, { font: "x", hover: null, sel: null, blocks: [], inset: 0 });
  const AT = [0, 1, 2, 30, 31, 61, 62];
  const spreads = [...fresh.cache.entries()]
    .sort((p, q) => p[0] - q[0])
    .map(([key, s]) => ({ key, ref: r4(s.ref), count: s.e.length, at: AT, e: AT.map((i) => r4(s.e[i])) }));

  // ── RoadmapWordsTests: what the Roadmap says
  const words = {
    relDays: [0, 1, -1, 4, -12, 400].map((d) => ({ days: d, said: relDay(TODAY + d, TODAY) })),
    spans: [[TODAY - 3.2, TODAY + 9.7], [20750.5, TODAY - 4], [TODAY - 100, TODAY + 40], [TODAY - 20, TODAY + 300], [TODAY + 10, TODAY + 40],
      [TODAY + 20, TODAY + 20], [20800.4, 20830.6], [TODAY + 18, TODAY + 86]].map(([a, b]) => ({ a, b, said: spanLabel(a, b, TODAY) })),
    dues: ["g1", "g2", "g3", "g4", "g5", "g6", "nope"].map((g) => ({ goal: g, said: dueLine(A, g, todayKey) })),
    cards: [
      ["day", TODAY, TODAY + 1], ["day", TODAY - 1, TODAY], ["day", TODAY + 4, TODAY + 5], ["day", TODAY + 5, TODAY + 6], ["day", A.T0 + 1, A.T0 + 2],
      ["week", TODAY, TODAY + 7], ["week", TODAY - 7, TODAY], ["week", TODAY + 21, TODAY + 28], ["week", A.T0 - 7, A.T0],
      ["month", december, january], ["month", january, january + 31], ["month", dayNum(2026, 10, 1), dayNum(2026, 11, 1)],
      ["month", dayNum(2027, 7, 1), dayNum(2027, 8, 1)],
    ].map(([kind, a, b]) => {
      const c = cardOf(A, { kind, a, b });
      return { kind, a, b, over: c.over, title: c.title, sum: c.sum };
    }),
  };

  // ── RoadmapPanelTests: the panel for a goal or a stretch of days, and the goal or stretch before and after it
  const panels = [
    ["A goal with steps both ways", { kind: "goal", goal: "g1" }],
    ["A goal nearly there", { kind: "goal", goal: "g2" }],
    ["A goal not started", { kind: "goal", goal: "g3" }],
    ["A goal reached", { kind: "goal", goal: "g4" }],
    ["A goal with no date is the last", { kind: "goal", goal: "g5" }],
    ["An overdue goal", { kind: "goal", goal: "g6" }],
    ["Today", { kind: "day", a: TODAY, b: TODAY + 1 }],
    ["A day with a task left open", { kind: "day", a: TODAY - 4, b: TODAY - 3 }],
    ["A free day ahead", { kind: "day", a: TODAY + 4, b: TODAY + 5 }],
    ["The first day", { kind: "day", a: A.T0, b: A.T0 + 1 }],
    ["The last day", { kind: "day", a: A.END - 1, b: A.END }],
    ["This week", { kind: "week", a: TODAY, b: TODAY + 7 }],
    ["A quiet week before the road", { kind: "week", a: A.T0 - 7, b: A.T0 }],
    ["This month", { kind: "month", a: december, b: january }],
    ["A month ahead", { kind: "month", a: january, b: january + 31 }],
  ].map(([name, m]) => {
    const p = panelOf(A, m, todayKey);
    return {
      name,
      pick: m,
      head: [p.over, p.title, p.sum, p.why, p.empty],
      link: !p.link ? null : "goal" in p.link ? { goal: p.link.goal } : { day: p.link.day },
      meter: p.meter ? { pct: p.meter.pct === null ? null : r4(p.meter.pct), m0: p.meter.m0, m1: p.meter.m1 } : null,
      // a day's or a group's head: "#title|count|now"; a task: "title:state:goal:note:size"
      rows: p.rows.map((r) => (r.kind === "head" ? `#${r.t}|${r.n}|${r.now}` : `${r.t}:${r.st}:${r.tag}:${r.note}:${r.item.size ?? "-"}`)),
      // "label/open/done/flags": t done on top, e an empty day, n today
      bars: p.bars.map((b) => `${b.label}/${b.hO}/${b.hD}/${b.dTop ? "t" : ""}${b.empty ? "e" : ""}${b.now ? "n" : ""}`),
      tips: p.bars.map((b) => b.tip),
      earlier: pick(shifted(A, m, -1)),
      later: pick(shifted(A, m, 1)),
    };
  });

  // ── RoadmapCameraTests: where moments stand and where the map moves to, step by step as the engine moves it
  function camera(name, size) {
    const eng = engine(A, size);
    const ops = [];
    const went = (op, more = {}) => ops.push({ op, ...more, view: viewOf(eng.view) });
    went("start", { scale: "year" });
    ops.push({ op: "zMin", want: r4(eng.zMin()) });
    for (const frame of ["week", "month", "all"]) ops.push({ op: "frame", frame, view: viewOf(eng.frame(frame)) });
    ops.push({ op: "y", t: A.nowT, want: r4(eng.ys(A.nowT)) });
    ops.push({ op: "t", y: 300, want: r4(eng.ty(300)) });
    ops.push({ op: "seesNow", want: eng.seesNow() === null ? null : r4(eng.seesNow()) });
    // the week: today taller than the other days
    eng.preset("week");
    went("preset", { scale: "week" });
    for (const t of [A.nowT, TODAY + 1, TODAY + 2, TODAY - 1]) ops.push({ op: "y", t, want: r4(eng.ys(t)) });
    for (const y of [100, size.vh * 0.66 + 40]) ops.push({ op: "t", y, want: r4(eng.ty(y)) });
    // a week later and back, then today again
    for (const by of [1, -1]) {
      eng.step(by);
      went("step", { by });
    }
    eng.today();
    went("today");
    // weeks back, you out of sight: a scale picked now is about the middle of the map
    for (let i = 0; i < 4; i++) {
      eng.step(-1);
      went("step", { by: -1 });
    }
    ops.push({ op: "seesNow", want: eng.seesNow() === null ? null : r4(eng.seesNow()) });
    eng.preset("month");
    went("preset", { scale: "month" });
    // out, step by step, to the whole road; in again; as close as it goes
    for (const by of [0.5, 0.5, 0.5, 0.5, 2]) {
      eng.zoomBy(by);
      went("zoomBy", { by });
    }
    eng.view = eng.zoomAt(400, 300);
    went("zoomAt", { z: 400, y: 300 });
    // what opens shows: the map moves only as far as it takes
    eng.preset("year");
    went("preset", { scale: "year" });
    const top = eng.topClear() - 20, bottom = size.vh - 70;
    const reveal = (m) => {
      const { z, cy } = eng.view;
      eng.reveal(m);
      ops.push({ op: "reveal", pick: pick(m), top, bottom, view: eng.view.z === z && eng.view.cy === cy ? null : viewOf(eng.view) });
    };
    reveal({ kind: "goal", goal: "g1" });
    eng.preset("week");
    went("preset", { scale: "week" });
    reveal({ kind: "goal", goal: "g1" });
    reveal({ kind: "day", a: TODAY - 20, b: TODAY - 19 });
    reveal({ kind: "day", a: TODAY - 19, b: TODAY - 18 });
    reveal({ kind: "month", a: december, b: january });
    reveal({ kind: "goal", goal: "g4" });
    return { name, world: "A", height: size.vh, top: eng.topClear(), ops };
  }
  const cameras = [camera("A phone", PHONE), camera("An iPad", PAD)];
  // the first look takes in every goal ahead; with no goals, two months ahead at the closest a year's view goes
  const frames = Object.entries({ MANY, NONE }).flatMap(([name, W]) =>
    [PHONE, PAD].map((size) => {
      const eng = engine(W, size);
      return { world: name, height: size.vh, top: eng.topClear(), view: viewOf(eng.view) };
    }),
  );
  const scales = [0.3, 4.4, 8.99, 9, 26, 59.9, 60, 144, 230].map((z) => ({ z, scale: scaleOf(z) }));
  // on the way from one view to another, k of the time in: the engine's own flight, watched frame by frame
  const flights = [];
  {
    const eng = engine(A, PHONE);
    const now = performance.now;
    let clock = 0;
    performance.now = () => clock;
    try {
      for (const [from, to] of [[{ z: 2, cy: -60 }, { z: 144, cy: -62.5 }], [{ z: 2, cy: -60 }, { z: 2, cy: -70 }]])
        for (const k of [0, 0.5, 1]) {
          eng.view = { ...from };
          motion = true;
          waiting = [];
          clock = 0;
          eng.fly(to, 560);
          clock = k * 560;
          waiting[0]();
          motion = false;
          flights.push({ from, to, k, view: exact(eng.view) });
        }
    } finally {
      performance.now = now;
      motion = false;
    }
  }

  // ── RoadmapSceneTests: frames as `draw` paints them, and what a pointer lands on
  const phone = engine(A, PHONE);
  const year = { ...phone.view };
  phone.preset("week");
  const week = { ...phone.view };
  phone.preset("month");
  const month = { ...phone.view };
  const padYear = { ...engine(A, PAD).view };
  /** What lies over the map on a page of that size: the next step, and the panel when it takes `inset` at the side. */
  const blocksOf = (size, inset) => {
    const eng = engine(A, size);
    eng.inset = inset;
    return eng.blocks();
  };
  const rect = (b) => [b.x, b.y, b.w, b.h];
  function scene(name, worldName, size, view, o = {}) {
    const W = { A, MANY, NONE }[worldName];
    const inset = o.inset ?? 0;
    const blocks = blocksOf(size, inset);
    const ctx = new Ctx();
    const seen = draw(ctx, W, size.vw, size.vh, view, PAL, { font: "x", hover: o.hover ?? null, sel: o.sel ?? null, blocks, inset,
      now: o.now ?? null, grow: o.grow ?? null, lit: o.lit ?? null });
    return {
      name,
      world: worldName,
      width: size.vw,
      height: size.vh,
      view: exact(view),
      hover: pick(o.hover),
      hoverFromRule: !!o.hover?.rule,
      selected: pick(o.sel),
      blocks: blocks.map(rect),
      inset,
      now: o.now ?? null,
      grow: o.grow ?? null,
      lit: o.lit ? { goal: o.lit.g, k: o.lit.k, strong: !!o.lit.strong } : null,
      seen: { a: r4(seen.a), b: r4(seen.b), you: [r4(seen.you.x), r4(seen.you.y)], x0: r4(seen.x0), sw: r4(seen.sw) },
      // the goals: where each stands, where its words are when they show, and its branch (how many points, its ends)
      marks: seen.hits.map((h) => ({
        goal: h.g,
        x: r4(h.tx),
        y: r4(h.ty),
        box: h.box ? rect(h.box).map(r4) : null,
        hidden: h.hid,
        done: h.done,
        points: h.pts.length / 2,
        ends: h.pts.length ? [h.pts[0], h.pts[1], h.pts[h.pts.length - 2], h.pts[h.pts.length - 1]].map(r4) : [],
      })),
      // the ruler's words that can be touched
      rules: seen.rules.map((r) => ({ kind: r.kind, a: r.a, b: r.b, rect: rect(r).map(r4) })),
      drawn: canon(ctx.log, size.vw, size.vh),
    };
  }
  const scenes = [
    scene("A phone's first look: the year, every goal ahead, the road behind you as wide as it was hard", "A", PHONE, year),
    scene("An iPad with a goal open in the panel and another under the pointer: the open one's way stays dark, the rest step back", "A", PAD,
      padYear, { sel: { kind: "goal", goal: "g1" }, hover: { kind: "goal", goal: "g2" }, inset: 352 }),
    scene("A phone's week: a day open, another pointed at on the ruler", "A", PHONE, week,
      { hover: { kind: "day", a: TODAY - 2, b: TODAY - 1, rule: true }, sel: { kind: "day", a: TODAY - 1, b: TODAY } }),
    scene("A phone's month with a day pointed at on the road", "A", PHONE, month, { hover: { kind: "day", a: TODAY - 5, b: TODAY - 4 } }),
    scene("Arriving, the road half grown, while a step just got done: you a little back, the light running strong to its goal", "A", PHONE,
      year, { grow: 0.5, now: A.nowT - 0.15, lit: { g: "g2", k: 0.7, strong: true } }),
    scene("An iPad with a month open from the ruler, its panel at the side", "A", PAD, padYear, { sel: { kind: "month", a: december, b: january },
      inset: 352 }),
    scene("Eight goals on a phone: strands as narrow as they get, words that wait for room", "MANY", PHONE, { ...engine(MANY, PHONE).view }),
    scene("No goals: only the road behind you and what is planned", "NONE", PHONE, { ...engine(NONE, PHONE).view }),
  ];
  // what a pointer lands on, on a phone: points on the road, beside it, on the goals' rings, words and branches, and on
  // the ruler's words
  const touch = (() => {
    const eng = engine(A, PHONE);
    const views = [["year", year], ["week", week]].map(([name, v]) => {
      eng.view = { ...v };
      eng.drawNow();
      const G = eng.seen;
      const pts = [[G.x0, eng.ys(A.nowT - 0.3)], [G.x0 + 10, eng.ys(TODAY - 20.5)], [G.x0 - 12, eng.ys(TODAY - 2.5)], [G.x0 + 40, eng.ys(TODAY - 5)],
        [PHONE.vw - 15, PHONE.vh * 0.75]];
      for (const h of G.hits) {
        pts.push([h.tx + 12, h.ty]);
        if (h.box && !h.hid) pts.push([h.box.x + h.box.w / 2, h.box.y + h.box.h / 2]);
        if (h.pts.length > 8) pts.push([h.pts[8] + 3, h.pts[9]]);
      }
      for (const r of G.rules.slice(0, 3)) pts.push([r.x + r.w / 2, r.y + r.h / 2]);
      const picks = pts.filter(([, y]) => y >= 0 && y <= PHONE.vh).map(([x, y]) => ({ x, y, pick: pick(eng.pick({ x, y })) }));
      return { name, view: exact(v), picks };
    });
    return { world: "A", width: PHONE.vw, height: PHONE.vh, top: eng.topClear(), blocks: eng.blocks().map(rect), views };
  })();

  return {
    today: todayKey,
    weekStart: 1,
    worlds: WORLDS,
    roads,
    days,
    stretches,
    goals,
    spreads,
    words,
    panels,
    cameras,
    frames,
    scales,
    flights,
    scenes,
    touch,
  };
}

/** JSON a person can read and a diff can show: what fits in 120 columns stays on one line, and so does a record of
 *  plain values and lists of them (a task, an item of the drawing); the rest opens up, a line for each part. */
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
