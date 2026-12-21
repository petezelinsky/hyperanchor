// The Roadmap without its page: the days Claude's steps land on (src/lib/goalSteps.ts), what is known about each goal
// (roadmap/world.ts), how words are wrapped (type.ts), where everything stands (layout.ts) and the roads' shapes
// (draw.ts, road.ts). Words are as wide as a made-up font says, so nothing here needs a browser. Run with `npm test`.
process.env.TZ = "Europe/Warsaw"; // before anything reads a date
import { test } from "node:test";
import assert from "node:assert/strict";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
const { spread, stretchPrompt, stretchSteps } = await import("../src/lib/goalSteps.ts");
const { buildWorld, dayKey, dayNum, daysToPlan, justBehind, stretches } = await import("../src/components/roadmap/world.ts");
const { addWords, forecast, planWords } = await import("../src/components/roadmap/words.ts");
const { fit, LEAD, loudest, wrap } = await import("../src/components/roadmap/type.ts");
const { atRest, frameOf, opened, pillHeight, pillsIn, SMALL_LEAD } = await import("../src/components/roadmap/layout.ts");
const { apart, cameRoad, openRoads, pastRoads, restRoads } = await import("../src/components/roadmap/draw.ts");
const { ribbon } = await import("../src/components/roadmap/road.ts");

/** The same "random" numbers on every run. */
const dice = (seed) => () => (seed = (seed * 48271) % 2147483647) / 2147483647;

// ── The days Claude's steps land on ──

/** The day `n` of a stretch that begins on December 21, 2026 (1: its first day). */
const nth = (n) => new Date(Date.UTC(2026, 11, 20 + n)).toISOString().slice(0, 10);
/** What the plan route asks for a stretch so many days long: a step a week, three at most, on the days of those weeks. */
const asked = (length) => {
  const want = Math.max(1, Math.min(3, Math.round(length / 7)));
  return { want, days: Array.from({ length: Math.min(length, want * 7) }, (_, i) => nth(i + 1)) };
};
const planGoal = (want, planned = []) => ({ id: "g", title: "Learn Polish", note: "", due: null, dueKind: null, want, done: [], planned, left: [] });
/** Claude's answer for a stretch, made into steps: "A1 B8" is step A on its first day, B on its eighth. */
const landed = (length, answer, planned = []) => {
  const { want, days } = asked(length);
  const raw = { steps: answer.map(([title, n]) => ({ goal: 1, title, date: typeof n === "number" ? nth(n) : n, minutes: 30 })) };
  return stretchSteps(raw, planGoal(want, planned), days).map((s) => s.title + (days.indexOf(s.day) + 1)).join(" ");
};

test("steps already one a week stay on the days Claude chose", () => {
  assert.equal(landed(21, [["A", 1], ["B", 8], ["C", 15]]), "A1 B8 C15");
  assert.equal(landed(21, [["A", 3], ["B", 12], ["C", 18]]), "A3 B12 C18");
});

test("steps chosen for the far end of the stretch are brought back: one in each of its first weeks", () => {
  assert.equal(landed(21, [["A", 19], ["B", 20], ["C", 21]]), "A1 B8 C21");
  assert.equal(landed(21, [["A", 15], ["B", 15], ["C", 15]]), "A1 B8 C15");
  assert.equal(landed(365, [["A", 19], ["B", 20], ["C", 21]]), "A1 B8 C21");
});

test("steps all in the first days are drawn apart: the next week's step waits for its week", () => {
  assert.equal(landed(21, [["A", 1], ["B", 2], ["C", 3]]), "A1 B8 C15");
  assert.equal(landed(21, [["A", 1], ["B", 1], ["C", 1]]), "A1 B8 C15");
});

test("a short stretch: one step, on one of its days", () => {
  assert.equal(landed(1, [["A", 1]]), "A1");
  assert.equal(landed(3, [["A", 2]]), "A2");
  assert.equal(landed(3, [["A", "2027-06-01"]]), "A1");
  assert.equal(landed(8, [["A", 4]]), "A4");
  // The eighth day is not among the days asked about.
  assert.equal(landed(8, [["A", 8]]), "A1");
});

test("a stretch of some days over a week or two: its days in equal parts, one step in each", () => {
  assert.equal(landed(11, [["A", 1], ["B", 2]]), "A1 B7");
  assert.equal(landed(14, [["A", 1], ["B", 1]]), "A1 B8");
  assert.equal(landed(18, [["A", 1], ["B", 2], ["C", 3]]), "A1 B7 C13");
});

test("a day that isn't among those asked about: the step stays in its turn, on its week's first day", () => {
  const no = "2027-06-01";
  assert.equal(landed(21, [["A", no], ["B", no], ["C", no]]), "A1 B8 C15");
  assert.equal(landed(21, [["A", 1], ["B", no], ["C", 15]]), "A1 B8 C15");
  // The last one doesn't come before the others for it.
  assert.equal(landed(21, [["A", 1], ["B", 8], ["C", no]]), "A1 B8 C15");
  assert.equal(landed(21, [["A", 3], ["B", 10], ["C", 22]]), "A3 B10 C15");
});

test("whatever days Claude picks: the first step in the first week, never two on a day, never outside the stretch, in order", () => {
  for (const length of [1, 2, 3, 7, 8, 10, 11, 13, 14, 17, 18, 20, 21, 90, 365]) {
    const { want, days } = asked(length);
    const picks = days.length ** want;
    for (let n = 0; n < picks; n++) {
      const chosen = Array.from({ length: want }, (_, i) => Math.floor(n / days.length ** i) % days.length);
      const steps = spread(chosen.map((d, i) => ({ goalId: "g", title: String(i), day: days[d], minutes: 30 })), days, want);
      const at = steps.map((s) => days.indexOf(s.day));
      // In the order of the days chosen; those on one day in the order they were written.
      const order = chosen.map((d, i) => [d, i]).sort((p, q) => p[0] - q[0] || p[1] - q[1]).map(([, i]) => String(i));
      const apart = at.every((d, i) => !i || (d > at[i - 1] && d - at[i - 1] <= 13));
      const kept = steps.length === want && steps.every((s, i) => s.title === order[i]);
      if (at[0] >= 0 && at[0] <= 6 && apart && kept) continue;
      assert.fail(`${length} days, chosen ${chosen.map((d) => d + 1)}: landed on ${at.map((d) => d + 1)}, steps ${steps.map((s) => s.title)}`);
    }
  }
});

test("no more steps than asked for, and none that is done, planned or said twice", () => {
  assert.equal(landed(14, [["A", 1], ["B", 8], ["C", 9]]), "A1 B8");
  assert.equal(landed(14, [["Buy a book!", 1], ["B", 2], ["b", 9]], [{ title: "Buy a book", day: "2026-12-10" }]), "B2");
  assert.equal(landed(14, []), "");
});

test("Claude reads the stretch week by week, its first day first, and knows what day it is", () => {
  const { want, days } = asked(21);
  const said = stretchPrompt(planGoal(want), days, "2026-12-20");
  assert.match(said, /^Today: 2026-12-20 Sunday\n/);
  const weeks = said.split(/Week \d:\n/).slice(1).map((w) => w.match(/\d{4}-\d\d-\d\d/g));
  assert.deepEqual(weeks, [days.slice(0, 7), days.slice(7, 14), days.slice(14)]);
  assert.match(said, /Week 1:\n2026-12-21 Monday\n/);
  assert.match(said, /Steps wanted: 3/);
});

test("Claude is told which steps are ahead, and which were left on their day and are still to do", () => {
  const { want, days } = asked(21);
  const planned = [{ title: "Buy a book", day: "2026-12-10" }, { title: "Read it", day: "2026-12-20" }, { title: "Write", day: "2026-12-25" }];
  const said = stretchPrompt(planGoal(want, planned), days, "2026-12-20");
  assert.match(said, /\nNot done on their day, still to do: Buy a book\nAlready planned: Read it \(2026-12-20\); Write \(2026-12-25\)\n/);
  assert.doesNotMatch(stretchPrompt(planGoal(want, planned.slice(1)), days, "2026-12-20"), /Not done/);
});

// ── What is known about each goal ──

const TODAY = "2026-12-20"; // a Sunday
const NOW = dayNum(TODAY);
/** The day `n` days from today. */
const day = (n) => dayKey(NOW + n);
const goal = (id, due, more = {}) => ({
  id,
  title: `Goal ${id}`,
  description: "",
  due: due === null ? null : day(due),
  dueKind: due === null ? null : "day",
  ai: false,
  plannedWeek: null,
  reachedAt: null,
  createdAt: `${day(-30)}T10:00:00.000Z`,
  updatedAt: "",
  ...more,
});
/** A step of the goal `goalId`, `n` days from today, still open unless said otherwise. */
const task = (id, goalId, n, more = {}) => ({
  id,
  goalId,
  title: `Step ${id}`,
  description: "",
  date: day(n),
  done: false,
  position: null,
  createdAt: `${day(-20)}T10:00:00.000Z`,
  updatedAt: "",
  ...more,
});
const hurdle = (id, goalId, n, step = "") => ({ id, goalId, day: day(n), title: `Snag ${id}`, why: "", step });
const world = ({ goals = [], tasks = [], obstacles = [], ideas = {} }) =>
  buildWorld({ goals, obstacles, tasks: Object.fromEntries(tasks.map((t) => [t.id, t])), ideas: new Map(Object.entries(ideas)), todayKey: TODAY });
/** Steps in one line: each one's name and how many days from today it is. */
const line = (steps) => steps.map((s) => `${s.key}${s.n - NOW}`).join(" ");
const ids = (list) => list.map((x) => x.id).join(" ");
/** Stretches by days from today. */
const empty = (steps, due) =>
  stretches(steps.map((n) => NOW + n), NOW, due === null ? null : NOW + due).map((s) => [s.from - NOW, s.to === null ? null : s.to - NOW]);

test("a day and its number go both ways, over the clock's changes and a leap day", () => {
  for (let n = dayNum("2027-01-01"); n < dayNum("2029-01-01"); n++) assert.equal(dayNum(dayKey(n)), n);
  assert.equal(dayNum("2028-03-01") - dayNum("2028-02-28"), 2);
  assert.equal(dayNum("2027-03-29") - dayNum("2027-03-28"), 1);
});

test("no step planned: all of the way is empty, from tomorrow to its date", () => {
  assert.deepEqual(empty([], 30), [[1, 30]]);
  assert.deepEqual(empty([], 1), [[1, 1]]);
  assert.deepEqual(empty([], null), [[1, null]]);
  // Due today: today is all there is. Its date has passed: a week from tomorrow.
  assert.deepEqual(empty([], 0), [[0, 0]]);
  assert.deepEqual(empty([], -10), [[1, 7]]);
});

test("between two steps thirteen free days are no hole, fourteen are", () => {
  assert.deepEqual(empty([5, 19], 20), []);
  assert.deepEqual(empty([5, 20], 20), [[6, 19]]);
  // The same from today to the first step.
  assert.deepEqual(empty([14], 14), []);
  assert.deepEqual(empty([15], 15), [[1, 14]]);
});

test("steps close together leave nothing empty; two on one day count once", () => {
  assert.deepEqual(empty([0, 3, 3, 7, 14], 20), []);
  assert.deepEqual(empty([0, 0, 15, 15], 20), [[1, 14]]);
});

test("after the last step: empty when over a week is left to the date", () => {
  assert.deepEqual(empty([6], 13), []);
  assert.deepEqual(empty([6], 14), [[7, 14]]);
  assert.deepEqual(empty([3, 25], 60), [[4, 24], [26, 60]]);
});

test("no date: after the last step the way is always open", () => {
  assert.deepEqual(empty([6], null), [[7, null]]);
  assert.deepEqual(empty([20], null), [[1, 19], [21, null]]);
});

test("its date has come or passed, or the last step is after it: nothing is empty past the last step", () => {
  assert.deepEqual(empty([0], 0), []);
  assert.deepEqual(empty([3], -5), []);
  assert.deepEqual(empty([4, 12], 6), []);
});

test("the goals ahead: overdue first, then by date, those with no date last, by when they were set", () => {
  const older = { createdAt: `${day(-90)}T10:00:00.000Z` };
  const W = world({ goals: [goal("someday", null), goal("may", 150), goal("late", -4), goal("before", null, older), goal("today", 0), goal("soon", 9), goal("later", -1)] });
  assert.equal(ids(W.goals), "late later today soon may before someday");
  // Two due on one day: the one set first.
  assert.equal(ids(world({ goals: [goal("b", 5), goal("c", 5, older), goal("a", 5)] }).goals), "c a b");
});

test("the queue: every step ahead of every goal, soonest first, a day's own steps as they stand in Tasks", () => {
  const W = world({
    goals: [goal("g", 40), goal("h", 10)],
    tasks: [
      ...[task("a", "g", 6), task("b", "h", 2), task("c", "g", 0, { position: 2 }), task("d", "h", 0, { position: 1 })],
      // Of no goal, done already, of a goal that is gone: none of these is ahead.
      ...[task("e", null, 0), task("f", "g", 0, { done: true }), task("i", "gone", 1)],
    ],
  });
  assert.equal(line(W.queue.map((x) => x.step)), "d0 c0 b2 a6");
  assert.equal(W.queue.map((x) => x.goal.id).join(" "), "h g h g");
});

test("a step left on a day gone by is behind you, the latest first, and not ahead", () => {
  const W = world({ goals: [goal("g", 40), goal("h", 50)], tasks: [task("a", "g", -9), task("b", "g", -1), task("c", "g", 4), task("d", "h", -3)] });
  assert.equal(line(W.by.get("g").missed), "b-1 a-9");
  assert.equal(line(W.by.get("g").ahead), "c4");
  assert.equal(line(W.missed.map((x) => x.step)), "b-1 d-3 a-9");
  assert.equal(line(W.queue.map((x) => x.step)), "c4");
  // With nothing else planned its way is empty.
  assert.deepEqual(W.by.get("h").empty, [{ from: NOW + 1, to: NOW + 50 }]);
});

/** Ticked `n` days from today. */
const ticked = (n, hour = "10") => ({ done: true, updatedAt: `${day(n)}T${hour}:00:00.000Z` });

test("a step done ahead of its day was done on the day it was ticked", () => {
  const W = world({ goals: [goal("g", 40)], tasks: [task("a", "g", 12, ticked(0)), task("b", "g", -3, ticked(-3)), task("c", "g", 9, ticked(-1))] });
  const g = W.by.get("g");
  assert.equal(line(g.done), "b-3 c-1 a0");
  assert.equal(line(g.ahead), "");
  assert.equal(W.doneOn(NOW).map((t) => t.id).join(), "a");
  assert.equal(W.doneOn(NOW - 1).map((t) => t.id).join(), "c");
  assert.equal(W.doneOn(NOW + 12).length, 0);
  assert.equal(W.first, NOW - 3);
  // Ticked by a clock ahead of this one: today, not later.
  assert.equal(line(world({ goals: [goal("g", 40)], tasks: [task("a", "g", 12, ticked(2))] }).goals[0].done), "a0");
  // It stays there once its own day has gone by, too; and one ticked after its day stays on the day it was for.
  assert.equal(line(world({ goals: [goal("g", 40)], tasks: [task("a", "g", -2, ticked(-9)), task("b", "g", -5, ticked(-1))] }).goals[0].done), "a-9 b-5");
});

test("any day Claude may be asked for shows on offer, whatever is planned and whenever the goal is due", () => {
  const roll = dice(7);
  for (let i = 0; i < 3000; i++) {
    const due = [null, -30, -1, 0, 1, 6, 13, 40, 200][Math.floor(roll() * 9)];
    const steps = Array.from({ length: Math.floor(roll() * 6) }, () => Math.floor(roll() * 70));
    const [goals, tasks] = [[goal("g", due)], steps.map((n, at) => task(`s${at}`, "g", n))];
    const said = `due ${due}, steps on ${steps.sort((p, q) => p - q).join(" ")}`;
    const days = daysToPlan(world({ goals, tasks }).goals[0]);
    if (!days) continue;
    assert.ok(days.from <= days.to && days.to - days.from <= 20, said);
    const ideas = { g: Array.from({ length: days.to - days.from + 1 }, (_, at) => ({ title: `Idea ${at}`, day: dayKey(days.from + at), minutes: 30 })) };
    assert.equal(world({ goals, tasks, ideas }).goals[0].ideas.length, days.to - days.from + 1, said);
  }
});

test("what stands right behind you: the latest first; a goal reached later than the last step, or than one left behind, over it", () => {
  const at = (n, hour = "10") => ({ reachedAt: `${day(n)}T${hour}:00:00.000Z` });
  const of = (tasks, ...goals) => justBehind(world({ goals: [goal("g", 40), ...goals], tasks })).join(" ");
  const [last, left] = [task("a", "g", -3, ticked(-3)), task("b", "g", -6)];
  assert.equal(of([]), "");
  // With nothing else there, a goal reached stands by its week.
  assert.equal(of([], goal("won", 0, at(0))), "");
  assert.equal(of([last, left]), "last left");
  assert.equal(of([last, task("b", "g", -1)]), "left last");
  assert.equal(of([last, left], goal("won", 0, at(0)), goal("old", 0, at(-20))), "won last left");
  assert.equal(of([last, left], goal("won", 0, at(0)), goal("mid", 0, at(-4))), "won last won left");
  // On one day: by the hour.
  assert.equal(of([last], goal("won", 0, at(-3, "11"))), "won last");
  assert.equal(of([last], goal("won", 0, at(-3, "09"))), "last");
});

test("the forecast: on time for sure only with every week planned and nothing left behind", () => {
  const of = (due, ...steps) => {
    const g = world({ goals: [goal("g", due)], tasks: steps.map((n, i) => task(`s${i}`, "g", n)) }).goals[0];
    return [forecast(g, NOW), planWords(g, NOW)];
  };
  assert.deepEqual(of(10, 3, 9), ["On time", "Planned all the way"]);
  assert.deepEqual(of(10, 3, 9, -2), ["On time so far", "1 step left behind"]);
  assert.deepEqual(of(40, 3), ["On time so far", "Nothing planned after Dec\u00a023"]);
  assert.deepEqual(of(40, 3, 30), ["On time so far", "Nothing planned Dec\u00a024\u00a0– Jan\u00a018"]);
  assert.deepEqual(of(5, 3, 9), ["Likely Dec 29", null]);
  assert.deepEqual(of(40), [null, "Nothing planned yet"]);
  assert.deepEqual(of(null, 3), [null, "Nothing planned after Dec\u00a023"]);
});

test("a goal with nothing ahead: its first step, or, with some done or left behind, the next one", () => {
  const of = (...tasks) => addWords(world({ goals: [goal("g", 40)], tasks }).goals[0]);
  assert.equal(of(), "Add the first step");
  assert.equal(of(task("a", "g", -4, ticked(-4))), "Add the next step");
  assert.equal(of(task("a", "g", -4)), "Add the next step");
});

test("the step done last, of any goal ahead: on one day, the one ticked last", () => {
  const goals = [goal("g", 40), goal("h", null), goal("won", 3, { reachedAt: `${day(-1)}T10:00:00.000Z` })];
  const tasks = [task("a", "g", -2, ticked(-2)), task("b", "h", 0, ticked(0, "08")), task("c", "g", 0, ticked(0, "09")), task("d", "won", 0, ticked(0, "11")), task("e", null, 0, ticked(0, "12"))];
  const { last } = world({ goals, tasks });
  assert.deepEqual([last.step.key, last.goal.id], ["c", "g"]);
  assert.equal(world({ goals }).last, null);
});

test("how many steps are done in all: the ones loaded, and those from before them", () => {
  const tasks = [task("a", "g", -2, ticked(-2)), task("b", "g", 3), task("c", "g", 5, ticked(0))];
  assert.equal(world({ goals: [goal("g", 40)], tasks }).goals[0].count, 2);
  assert.equal(world({ goals: [goal("g", 40, { doneBefore: 7 })], tasks }).goals[0].count, 9);
});

test("a plan that runs past the date makes the goal late, by as many days", () => {
  const of = (due, ...steps) => {
    const g = world({ goals: [goal("g", due)], tasks: steps.map((n, i) => task(`s${i}`, "g", n)) }).goals[0];
    return [g.eta === null ? null : g.eta - NOW, g.late];
  };
  assert.deepEqual(of(10, 3), [10, 0]);
  assert.deepEqual(of(10, 3, 10), [10, 0]);
  assert.deepEqual(of(10, 3, 17), [17, 7]);
  // Its date has passed: today at the soonest, or with its last step.
  assert.deepEqual(of(-6), [0, 6]);
  assert.deepEqual(of(-6, 4), [4, 10]);
  assert.deepEqual(of(0), [0, 0]);
  assert.deepEqual(of(null, 300), [null, 0]);
});

test("the goals reached: the latest first, on the day each was, and no longer ahead", () => {
  const at = (n, hour = "10") => ({ reachedAt: `${day(n)}T${hour}:00:00.000Z` });
  const W = world({
    goals: [goal("old", -50, at(-40)), goal("morning", 3, at(-2, "08")), goal("evening", 3, at(-2, "18")), goal("open", 3)],
    // (What was left undone for one of them isn't asked for any more.)
    tasks: [task("a", "old", -45, { done: true }), task("c", "old", -44)],
  });
  assert.equal(ids(W.reached), "evening morning old");
  assert.equal(ids(W.goals), "open");
  assert.equal(W.by.get("old").n, NOW - 40);
  assert.equal(W.missed.length, 0);
});

test("a goal reached knows how it went: the steps done for it, and how many days after its date it was", () => {
  const at = (n) => `${day(n)}T10:00:00.000Z`;
  const of = (due, more = {}) =>
    world({
      goals: [goal("g", due, { reachedAt: at(-10), ...more })],
      tasks: [task("b", "g", -12, ticked(-12)), task("a", "g", -20, ticked(-20)), task("left", "g", -11), task("other", null, -12, ticked(-12))],
    }).reached[0];
  assert.deepEqual([line(of(-3).done), of(-3).count, of(-3).late], ["a-20 b-12", 2, -7]);
  assert.equal(of(-3, { doneBefore: 5 }).count, 7);
  assert.deepEqual([of(-10).late, of(-14).late, of(null).late], [0, 4, null]);
});

test("what is in the way: only from tomorrow to the day the goal is likely reached, the nearest first", () => {
  const days = { far: 13, last: 12, near: 1, now: 0, gone: -3 };
  const obstacles = [...Object.entries(days).map(([id, n]) => hurdle(id, "g", n)), hurdle("other", "h", 5)];
  // Due in 10 days, but its plan runs to the twelfth.
  const W = world({ goals: [goal("g", 10), goal("n", null)], tasks: [task("a", "g", 12)], obstacles: [...obstacles, hurdle("free", "n", 900)] });
  assert.equal(ids(W.by.get("g").hurdles), "near last");
  assert.equal(ids(W.by.get("n").hurdles), "free");
});

test("an obstacle whose step is among the goal's tasks has its answer, however the step is written", () => {
  const tasks = [task("a", "g", 2, { title: "Book the hall, early!" }), task("b", "h", 2, { title: "Ask Ann" })];
  const obstacles = [hurdle("x", "g", 5, "book the hall — early"), hurdle("y", "g", 6, "Ask Ann"), hurdle("z", "g", 7, "")];
  const W = world({ goals: [goal("g", 20), goal("h", 20)], tasks, obstacles });
  assert.deepEqual(W.by.get("g").hurdles.map((h) => h.fix?.id ?? null), ["a", null, null]);
});

test("Claude's steps on offer stand where nothing is planned: a day gone by, filled since or after the goal's date has none", () => {
  const ideas = { g: [["Gone", -2], ["Now", 0], ["Soon", 5], ["Late", 45]].map(([title, n]) => ({ title, day: day(n), minutes: 20 })) };
  const offered = (due, ...steps) => world({ goals: [goal("g", due)], tasks: steps.map((n, i) => task(`s${i}`, "g", n)), ideas }).goals[0].ideas.map((s) => `${s.title}${s.n - NOW}`).join(" ");
  assert.equal(offered(40), "Now0 Soon5");
  assert.equal(offered(null), "Now0 Soon5 Late45");
  assert.equal(offered(3), "Now0");
  // A step of one's own takes the day it is on, and nothing else of the offer.
  assert.equal(offered(40, 0), "Soon5");
  assert.equal(offered(40, 7), "Now0 Soon5");
  assert.equal(offered(40, 0, 30), "Soon5");
  assert.equal(offered(40, 0, 5, 45), "");
  // The date has passed: whatever is offered comes after it.
  assert.equal(offered(-3), "Now0 Soon5 Late45");
  const g = world({ goals: [goal("g", 40)], ideas }).goals[0];
  assert.deepEqual(g.ideas.map((s) => [s.done, s.task, s.minutes]), [[false, null, 20], [false, null, 20]]);
  assert.equal(line(g.ahead), "");
});

test("nothing at all: an empty world that begins today", () => {
  const W = world({});
  assert.deepEqual([W.goals, W.reached, W.queue, W.missed, W.last, W.first], [[], [], [], [], null, NOW]);
});

// ── Words, wrapped ──

/** Every letter 0.55 of its size wide: at 20 px, 11 px. */
const m = { wide: (text, size) => (text.length * size * 55) / 100, bearing: () => 0 };
const letters = (n) => n * 11;

test("words fill as few lines as they need, and lines come out about as long as each other", () => {
  assert.deepEqual(wrap("Learn Polish", 20, 400, letters(12), 3, m), ["Learn Polish"]);
  assert.deepEqual(wrap("Learn Polish to B2 level", 20, 400, letters(12), 3, m), ["Learn Polish", "to B2 level"]);
  assert.deepEqual(wrap("one two six a", 20, 400, letters(11), 3, m), ["one two", "six a"]);
  // Filled to the end, but for a word that would be left alone: the one before it comes along.
  assert.deepEqual(wrap("one two six a", 20, 400, letters(11), 3, m, false), ["one two", "six a"]);
  assert.deepEqual(wrap("one two six and ten", 20, 400, letters(11), 3, m, false), ["one two six", "and ten"]);
});

test("what doesn't fit in the lines allowed ends in “…”; what just fits doesn't", () => {
  assert.deepEqual(wrap("Learn Polish to B2 level", 20, 400, letters(12), 1, m), ["Learn Polis…"]);
  assert.deepEqual(wrap("Learn Polish to B2 level", 20, 400, letters(12), 2, m), ["Learn Polish", "to B2 level"]);
  assert.deepEqual(wrap("Learn Polish to B2 level well", 20, 400, letters(12), 2, m), ["Learn Polish", "to B2 level…"]);
});

test("a word wider than a whole line is broken, and none of it is lost", () => {
  assert.deepEqual(wrap("abcdefghij kl", 20, 400, letters(4), 9, m, false), ["abcd", "efgh", "ij", "kl"]);
  assert.equal(wrap("abcdefghij kl", 20, 400, letters(4), 9, m).join(""), "abcdefghijkl");
  assert.deepEqual(wrap("", 20, 400, letters(4), 2, m), [""]);
});

test("any words at any width: no line too wide, no word broken, lost or said twice, “…” only when it was too long", () => {
  const roll = dice(7);
  const word = () => "abcdefghijklmnopqrstuvwxyz".slice(0, 1 + Math.floor(roll() * (roll() < 0.1 ? 26 : 10)));
  for (let n = 0; n < 4000; n++) {
    const text = Array.from({ length: 1 + Math.floor(roll() * 14) }, word).join(" ");
    const size = 14 + Math.floor(roll() * 40);
    const longest = Math.max(...text.split(" ").map((w) => m.wide(w, size)));
    const max = longest + roll() * 400;
    const most = 1 + Math.floor(roll() * 4);
    // How many lines it takes when each is filled to its end: there is no way to take fewer.
    let need = 1;
    let row = "";
    for (const w of text.split(" ")) {
      const next = row ? `${row} ${w}` : w;
      if (m.wide(next, size) <= max) row = next;
      else [need, row] = [need + 1, w];
    }
    const lines = wrap(text, size, 400, max, most, m, roll() < 0.7);
    const said = JSON.stringify({ text, size, max, most, lines });
    assert.equal(lines.length, Math.min(need, most), said);
    assert.ok(lines.every((l) => m.wide(l, size) <= max), said);
    if (need <= most) assert.equal(lines.join(" "), text, said);
    else assert.ok(lines.at(-1).endsWith("…") && text.startsWith(lines.join(" ").slice(0, -1)), said);
  }
});

test("fit: as big as asked when there is room, else just small enough, and never under the least", () => {
  assert.equal(fit("ten letter", 20, 400, 110, m), 20);
  assert.equal(fit("ten letter", 30, 400, 110, m), 20);
  assert.equal(fit("ten letter", 30, 400, 109, m), 19.5);
  assert.equal(fit("ten letter", 30, 400, 10, m), 13);
  assert.equal(fit("ten letter", 30, 400, 10, m, 24), 24);
  // Already under the least: it stays as it is.
  assert.equal(fit("ten letter", 10, 400, 10, m), 10);
});

test("loudest: the first choice with room for the words, as big as it goes", () => {
  const choices = [{ from: 40, to: 30, lines: 1 }, { from: 38, to: 24, lines: 2 }, { from: 26, to: 20, lines: 3 }];
  const set = (text) => {
    const s = loudest(text, 600, 200, choices, m);
    return [s.size, s.lines];
  };
  assert.deepEqual(set("Run"), [40, ["Run"]]);
  assert.deepEqual(set("ten letter"), [36, ["ten letter"]]);
  assert.deepEqual(set("ten letter ten letter"), [36, ["ten letter", "ten letter"]]);
  assert.deepEqual(set("ten letter ten letter ten letter"), [26, ["ten letter", "ten letter", "ten letter"]]);
  // Too much for all of them: the last choice at its smallest, cut short.
  const [size, lines] = set("ten letter ".repeat(9).trim());
  assert.deepEqual([size, lines.length, lines[2].endsWith("…")], [20, 3, true]);
});

// ── Where everything stands ──

const WIDTHS = [320, 390, 699, 700, 800, 1024, 1192, 1672, 2312];
const HEIGHTS = [500, 640, 800, 1000, 1400];
const LONG = "Finish the whole translation of the second book about mountains and send it to the publisher before the summer";
const NAMES = {
  short: ["Run", "Read", "X"],
  long: [LONG, `${LONG} ${LONG}`],
  mixed: ["Run", LONG, "Learn Polish to B2 level", "Donaudampfschifffahrtsgesellschaftskapitänswitwenversicherung"],
};
const nameAt = (kind, i) => NAMES[kind][i % NAMES[kind].length];

/** Half a line of type over its middle and half under it. */
const HALF = LEAD / 2;
/** From a text's first line to its last. */
const under = (s) => (s.lines.length - 1) * s.size * LEAD;
const nextHead = (p) => p.yNext - p.big.size * HALF;
/** The arrow that is you is whole in the window, under the next step's words, and the page reaches to its foot. */
const checkYou = (p, H, said) => {
  const y = p.yYou - p.above;
  assert.ok(p.above >= 0 && y - p.F.ring > 0 && y + p.F.ring < H, `you are out of the window: ${y}, ${said}`);
  assert.ok(p.yNext + under(p.big) + p.big.size * HALF < p.yYou, `the next step's words reach you, ${said}`);
  assert.ok(p.height >= p.above + H, `the page is too short to bring you to your place, ${said}`);
};

const COUNTS = [0, 1, 5, 12, 40];
/** Goals so many days apart, the last fifth of them with no date. */
const signsOf = (n, kind, apart) =>
  Array.from({ length: n }, (_, i) => ({ name: nameAt(kind, i), days: n > 2 && i >= n * 0.8 ? null : i * apart, date: "Tomorrow", far: "Nothing planned" }));
const PASTS = [
  { behind: [], left: 0, weeks: 0, won: [] },
  { behind: ["last", "left"], left: 1, weeks: 3, won: [0, 0, 2] },
  { behind: ["left"], left: 1, weeks: 0, won: [] },
  // Several steps left behind, unfolded.
  { behind: ["left", "last"], left: 14, weeks: 9, won: [1] },
  { behind: ["last"], left: 0, weeks: 120, won: [0, 1, 1, 1, 60, 119] },
  // Goals reached later than what stands behind you.
  { behind: ["won", "won", "last", "won", "left"], left: 1, weeks: 2, won: [0, 0, 0, 1] },
  { behind: ["won", "last"], left: 0, weeks: 1, won: [0] },
];
/** Every page at rest worth looking at: its plan, what it was made of, and words that say which one it is. */
const RESTS = [];
function everyRest(heights, see) {
  if (!RESTS.length) layRests((plan, of, said) => RESTS.push([plan, of, said]));
  for (const [plan, of, said] of RESTS) if (heights.includes(of.H)) see(plan, of, said);
}
function layRests(see) {
  let turn = 0;
  for (const W of WIDTHS)
    for (const H of HEIGHTS)
      for (const n of COUNTS)
        for (const kind of Object.keys(NAMES))
          for (const apart of [0, 9, 200]) {
            const signs = signsOf(n, kind, apart);
            const past = PASTS[turn % PASTS.length];
            const words = ["Run", LONG, "Write to Anna about the flat"][turn++ % 3];
            const plan = atRest(frameOf(W, H), m, { signs, words, ...past });
            see(plan, { W, H, kind, signs, past }, `${W}×${H}, ${n} ${kind} goals ${apart} days apart, "${words.slice(0, 12)}", past ${PASTS.indexOf(past)}`);
          }
}

test("the columns stand in order: the dates, the road, the names, how far; and a road ends before the names begin", () => {
  for (const W of WIDTHS) {
    const F = frameOf(W, 800);
    const said = JSON.stringify(F);
    assert.equal(F.phone, W < 700);
    if (F.phone) assert.ok(F.M < F.X && F.c3 === F.c2, said);
    else assert.ok(F.M < F.c1 && F.c1 < F.X && F.c2 < F.c3 && F.c3 < F.right && F.c2 + F.room < F.c3, said);
    assert.ok(F.X + F.ring < F.c2 && F.X < F.end && F.c2 - F.end >= 10 && F.end < F.c2 && F.c2 < F.right && F.right < W, said);
    assert.ok(F.room >= 200, said);
  }
});

test("at rest: no goal's name runs into the next one, into the next step or off the page", () => {
  everyRest(HEIGHTS, (p, { signs }, said) => {
    assert.equal(p.signs.length, signs.length);
    let floor = nextHead(p);
    p.signs.forEach((s, i) => {
      const { size, lines } = s.name;
      // On a phone its date is one more line under its name.
      const foot = s.y + under(s.name) + size * HALF + (p.F.phone ? 20 : 0);
      assert.ok(foot <= floor, `goal ${i} runs ${foot - floor} px into what is under it, ${said}`);
      floor = s.y - size * HALF;
      assert.ok(floor > 0, `goal ${i} is off the page, ${said}`);
      assert.ok(lines.length <= 2 && lines.every((l) => m.wide(l, size) <= p.F.room), `goal ${i} is too wide, ${said}`);
    });
  });
});

test("at rest: every point between the goals belongs to one of them, and each one's name to itself", () => {
  everyRest([500, 800], (p, _, said) => {
    p.signs.forEach((s, i) => {
      assert.ok(s.top <= s.y - s.name.size * 0.55 && s.low >= s.y + under(s.name) + s.name.size * 0.55, `goal ${i}, ${said}`);
      if (i) assert.ok(Math.abs(p.signs[i - 1].top - s.low) < 0.01, `goal ${i} and the one before it, ${said}`);
    });
  });
});

test("at rest: no goal is set bigger than the next step", () => {
  everyRest(HEIGHTS, (p, _, said) => p.signs.forEach((s, i) => assert.ok(s.name.size < Math.max(16, p.big.size * 0.8) + 0.5, `goal ${i}, ${said}`)));
});

test("at rest: a goal further off stands higher, and in smaller type", () => {
  everyRest([500, 800], (p, { kind }, said) => {
    // (A name too long for its line is set a little smaller, wherever it stands: only short ones are compared.)
    p.signs.forEach((s, i) => i && assert.ok(s.y < p.signs[i - 1].y && (kind !== "short" || s.name.size <= p.signs[i - 1].name.size), `goal ${i}, ${said}`));
  });
});

test("at rest: you stand in the window, whole, however many goals there are", () => {
  everyRest(HEIGHTS, (p, { H }, said) => checkYou(p, H, said));
});

test("at rest: what lies behind you stands apart, and the page reaches over all of it", () => {
  everyRest(HEIGHTS, (p, { past }, said) => {
    const pill = pillHeight(p.F) / 2;
    assert.deepEqual([p.yLast === null, p.left.length, p.won.length], [!past.behind.includes("last"), past.left, past.won.length], said);
    // Line under line, in the order they were given. (A goal reached is set at 17 px, its check 18 px high.)
    let lately = 0;
    const lines = past.behind.flatMap((x) => (x === "last" ? [[p.yLast, 17 * HALF]] : x === "left" ? p.left.map((y) => [y, pill]) : [[p.won[lately++], 10]]));
    let floor = p.yYou + p.F.ring;
    for (const [y, half] of lines) {
      assert.ok(y - half >= floor - 0.01, `a line behind you runs ${floor - y + half} px into the one over it, ${said}`);
      floor = y + half;
    }
    assert.ok(p.yPast > floor, said);
    // The others stand by their weeks.
    p.won.slice(lately).forEach((y, i) => assert.ok(y >= (i ? p.won[lately + i - 1] + 20 : p.yPast), `goal reached ${lately + i}, ${said}`));
    assert.equal(p.yBack === null, !lines.length && !past.weeks && !past.won.length);
    assert.ok(p.height >= Math.max(p.yBack ?? 0, p.won.at(-1) ?? 0) + 10, `the page ends too soon, ${said}`);
  });
});

const WAYS = {
  steps: () => [],
  gap: (last) => [{ kind: "gap", days: last + 0.1, title: "Nothing planned after December 24", pills: [160] }],
  ideas: (last) => [2, 9, 16].map((d, i) => ({ kind: "idea", days: last + d, title: nameAt("mixed", i), date: "Feb 24", pills: i ? [] : [150, 90] })),
  snags: (last) => [
    { kind: "gap", days: last + 0.1, title: "Nothing planned after December 24", pills: [160] },
    { kind: "snag", days: last + 3, title: LONG, date: "Mar 3", why: LONG, idea: `Claude suggests: ${LONG}`, pills: [90, 44] },
    { kind: "snag", days: last + 5, title: "Holidays", date: "Mar 5", why: "", idea: "", pills: [44] },
  ],
};
const far = (x) => x.days ?? Infinity;
/** Every way worth looking at: 0 to 60 steps, with a gap, Claude's steps or obstacles on it, and other goals beside it. */
const OPENS = [];
function everyWay(heights, see) {
  if (!OPENS.length) layWays((plan, of, said) => OPENS.push([plan, of, said]));
  for (const [plan, of, said] of OPENS) if (heights.includes(of.H)) see(plan, of, said);
}
function layWays(see) {
  let turn = 0;
  for (const W of WIDTHS)
    for (const H of HEIGHTS)
      for (const n of [0, 1, 10, 60])
        for (const [way, more] of Object.entries(WAYS))
          for (const others of W < 700 ? [false] : [false, true]) {
            const kind = Object.keys(NAMES)[turn % 3];
            const words = ["Run", LONG][turn % 2];
            const F = frameOf(W, H);
            const end = n * 7 + 30;
            const marks = Array.from({ length: n }, (_, i) => ({ kind: "step", days: 1 + i * 7, title: nameAt(kind, i), date: "Tomorrow" }));
            marks.push(...more(n * 7), {
              kind: "goal",
              days: turn % 5 ? end : null,
              title: nameAt(kind, turn),
              date: "Jan 20",
              facts: ["Jan 20", "30 days", "On time so far", "3 steps done"],
              note: turn % 2 ? "" : LONG,
              // (In Russian the two don't fit side by side on a phone.)
              pills: [[], [140], [230, 134]][turn % 3],
            });
            if (others) for (const days of [0, end - 1, end + 100, null]) marks.push({ kind: "other", days, title: nameAt(kind, 1), date: "No date" });
            marks.sort((p, q) => (far(p) === far(q) ? 0 : far(p) - far(q)));
            // The next step may be some way off: what comes before it stands between you and it.
            const next = turn % 2 ? 8 : 0;
            const first = marks.filter((x) => far(x) < next).length;
            // Behind you every third step was left on its day, among those done.
            const all = [0, 3, 12][turn % 3];
            const behind = Array.from({ length: all }, (_, i) => ({ title: nameAt(kind, i), date: "Dec 3", missed: i % 3 === turn % 2 }));
            const most = turn % 5 === 4 ? Infinity : 5;
            // You were standing where the page at rest had you.
            const rest = atRest(F, m, { signs: signsOf(4, kind, 20), words, behind: all ? ["last", "left"] : [], left: Math.min(1, all), weeks: 2, won: [] });
            const plan = opened(F, m, { marks, first, next, words, behind, most, you: rest.yYou - rest.above, lead: !n && way === "ideas" ? [150, 90] : [], foot: F.phone && turn % 4 === 1 ? 52 : 0 });
            turn++;
            see(plan, { W, H, marks, first, behind, most, end }, `${W}×${H}, ${n} ${kind} steps, ${way}${others ? ", other goals" : ""}, ${first} before the next step, ${behind.length} behind`);
          }
}
/** From the top of what a line shows to its foot: its words, the small lines under them, and its pills. */
function extent(x, at, F) {
  const pill = pillHeight(F);
  if (x.kind === "other") return [at.y - 13, at.y + 13];
  let head = at.y - at.title.size * HALF;
  let foot = at.y + under(at.title) + at.title.size * HALF + (at.why.length + at.idea.length + at.facts.length + at.note.length) * SMALL_LEAD;
  const pills = "pills" in x && x.pills.length ? pillsIn(x.pills, F.right - F.c2, pill).height : 0;
  if (x.kind === "goal") foot += pills ? pills + 10 : 0;
  // On a phone the pills stand under the words (Claude's have a line of their own over them), else in the last column.
  else if (pills && F.phone) foot += pills + 8 + (x.kind === "idea" ? SMALL_LEAD : 0);
  else if (pills) [head, foot] = [Math.min(head, at.y - (x.kind === "idea" ? 41 : pill / 2)), Math.max(foot, at.y + pill / 2)];
  return [head, foot];
}

test("opened: no line runs into another, into the next step or off the page, whatever is on the way", () => {
  everyWay(HEIGHTS, (p, { marks, first }, said) => {
    assert.equal(p.marks.length, marks.length);
    // (Beside you stands a line of small type.)
    let floor = p.yYou - 10;
    const next = () => {
      assert.ok(p.yNext + under(p.big) + p.big.size * HALF <= floor, `the next step runs into what is under it, ${said}`);
      floor = nextHead(p);
    };
    p.marks.forEach((at, i) => {
      if (i === first) next();
      const [head, foot] = extent(marks[i], at, p.F);
      assert.ok(foot <= floor + 0.01, `${marks[i].kind} ${i} runs ${foot - floor} px into what is under it, ${said}`);
      assert.ok(head > 0, `${marks[i].kind} ${i} is off the page, ${said}`);
      const max = marks[i].kind === "goal" ? p.F.right - p.F.c2 : p.F.room;
      assert.ok(at.title.lines.every((l) => m.wide(l, at.title.size) <= max), `${marks[i].kind} ${i} is too wide, ${said}`);
      floor = head;
    });
  });
});

test("pills stand side by side, and under one another where the room is too narrow", () => {
  assert.deepEqual(pillsIn([], 200, 44), { at: [], height: 0 });
  assert.deepEqual(pillsIn([120, 72], 200, 44), { at: [{ x: 0, y: 0 }, { x: 128, y: 0 }], height: 44 });
  assert.deepEqual(pillsIn([120, 73], 200, 44), { at: [{ x: 0, y: 0 }, { x: 0, y: 52 }], height: 96 });
  // One wider than the room has it to itself.
  assert.deepEqual(pillsIn([240], 200, 44), { at: [{ x: 0, y: 0 }], height: 44 });
});

test("every line stands on a whole px, at rest and opened", () => {
  const whole = (ys, said) => assert.ok(ys.every((y) => y === null || Number.isInteger(y)), `${ys.join(" ")}, ${said}`);
  everyWay(HEIGHTS, (p, _, said) => whole([p.yYou, p.yNext, p.yMore, ...p.marks.map((x) => x.y), ...p.behind.map((x) => x.y)], said));
  everyRest(HEIGHTS, (p, _, said) => whole([p.yYou, p.yNext, p.yLast, p.yPast, ...p.signs.map((x) => x.y), ...p.left, ...p.won], said));
});

test("a window too low for the whole page opens between two lines, not in the middle of one", () => {
  let cut = 0;
  everyRest(HEIGHTS, (p, _, said) => {
    if (p.above) cut++;
    p.signs.forEach((s, i) => assert.ok(!(p.above && s.y - s.name.size * HALF < p.above && s.y + under(s.name) + s.name.size * HALF > p.above), `goal ${i} is cut by the window's top, ${said}`));
  });
  everyWay(HEIGHTS, (p, { marks }, said) => {
    if (p.above) cut++;
    marks.forEach((x, i) => {
      const [head, foot] = extent(x, p.marks[i], p.F);
      // (Lines that touch may share the px the window begins on.)
      assert.ok(!(p.above && head < p.above - 1.01 && foot > p.above + 0.01), `${x.kind} ${i} is cut by the window's top, ${said}`);
    });
  });
  assert.ok(cut > 100);
});

test("opened: a way that fits the window shows all of it, from the goal's name down to you", () => {
  let whole = 0;
  everyWay(HEIGHTS, (p, { marks }, said) => {
    if (!p.fits) return;
    whole++;
    const [head] = extent(marks.at(-1), p.marks.at(-1), p.F);
    assert.ok(head - p.above > 0, `the top is out of the window, ${said}`);
  });
  assert.ok(whole > 100);
});

test("opened: the goal stands above everything that comes before it, in the biggest type of the way ahead", () => {
  everyWay([500, 800], (p, { marks }, said) => {
    const g = marks.findIndex((x) => x.kind === "goal");
    p.marks.forEach((at, i) => {
      if (i < g) assert.ok(p.marks[g].y < at.y, `line ${i}, ${said}`);
      if (i !== g) assert.ok(at.title.size < p.marks[g].title.size, `line ${i}, ${said}`);
    });
  });
});

test("opened: you stand in the window, whole, however long the way is; and where you stood at rest when it fits", () => {
  everyWay(HEIGHTS, (p, { H }, said) => checkYou(p, H, said));
  const F = frameOf(1192, 900);
  const marks = [{ kind: "goal", days: 30, title: "Run", date: "Jan 20", facts: [], note: "", pills: [] }];
  const p = opened(F, m, { marks, words: "Run", behind: [], most: 5, you: 640 });
  assert.deepEqual([p.yYou, p.above], [640, 0]);
});

test("opened: the lines behind you stand apart, in their order: every step left there, two of those done at least", () => {
  everyWay(HEIGHTS, (p, { behind, most }, said) => {
    const { phone, ring } = p.F;
    const missed = (i) => behind[i].missed;
    const done = behind.filter((b) => !b.missed).length;
    const shown = p.behind.filter((b) => !missed(b.i)).length;
    assert.equal(p.behind.length - shown, behind.length - done, `a step left behind doesn't show, ${said}`);
    assert.ok(shown >= Math.min(2, done) && shown <= most && (most !== Infinity || shown === done), `${shown} of ${done} done, ${said}`);
    // The ones not shown are the oldest, and the page says how many there are.
    assert.deepEqual(p.behind.filter((b) => !missed(b.i)).map((b) => b.i), behind.flatMap((_, i) => (missed(i) ? [] : [i])).slice(0, shown), said);
    assert.equal(p.yMore === null, shown === done, said);
    let floor = p.yYou + ring;
    p.behind.forEach(({ i, y, title }, at) => {
      assert.ok(!at || i > p.behind[at - 1].i, said);
      const pill = missed(i) ? pillHeight(p.F) : 0;
      const half = Math.max(title.size * HALF, phone ? 0 : pill / 2);
      assert.ok(y - half >= floor, `line ${at} behind you, ${said}`);
      floor = phone && pill ? y + under(title) + 16 + pill : y + half;
    });
    if (p.yMore !== null) {
      assert.ok(p.yMore - 17 * HALF >= floor, `the line that says how many more, ${said}`);
      floor = p.yMore + 17 * HALF;
    }
    assert.ok(floor < p.height, `the page ends too soon, ${said}`);
  });
});

// ── The roads ──

/** Path data a browser can draw: letters and plain numbers, nothing else. */
const sound = (d) => /^[MLAZal\d .-]*$/.test(d);
const checkRoads = (paths, said) => {
  for (const d of paths) assert.ok(sound(d), `${/NaN|Infinity|undefined|e/.exec(d)?.[0] ?? "a stray mark"} in a road, ${said}`);
};

test("a ribbon: a line with a width is one closed shape; a point alone is none", () => {
  assert.equal(ribbon([[0, 0]], () => 10), "");
  assert.equal(ribbon([[0, 10], [0, 0]], () => 4), "M-2 10L-2 0A2 2 0 0 1 2 0L2 10A2 2 0 0 1 -2 10Z");
  // The same point twice, or no width at all, is still a shape.
  assert.ok(sound(ribbon([[5, 5], [5, 5]], () => 0)));
});

test("dots on a road keep apart, from each other and from what stands there; one there is no room for has no place", () => {
  const roll = dice(11);
  for (let i = 0; i < 2000; i++) {
    const end = 60 + roll() * 600;
    const some = (n, r) => Array.from({ length: Math.floor(roll() * n) }, () => ({ at: roll() * end, r })).sort((p, q) => p.at - q.at);
    const [dots, fixed] = [some(14, 1.2 + roll() * 2), some(3, 6)];
    // (Two signs in one place are drawn over each other: only dots move.)
    const at = apart(dots, fixed, end);
    const said = JSON.stringify({ dots, fixed, end, at });
    const stood = at.flatMap((l, j) => (l === null ? [] : [{ l, r: dots[j].r }]));
    stood.forEach(({ l, r }, j) => {
      assert.ok(l <= end + 0.01, said);
      if (j) assert.ok(l - stood[j - 1].l >= r + stood[j - 1].r + 1.99, said);
    });
    if (fixed.length < 2) for (const { l, r } of stood) for (const f of fixed) assert.ok(Math.abs(l - f.at) >= f.r + r + 1.99, said);
  }
  // With room to spare every one stays where it is.
  assert.deepEqual(apart([{ at: 10, r: 2 }, { at: 30, r: 2 }], [{ at: 60, r: 5 }], 100), [10, 30]);
});

test("at rest every road can be drawn: planned or not, lit or not, with no goals at all, and behind you", () => {
  let turn = 0;
  everyRest([800], (p, { signs, past }, said) => {
    const last = signs.length - 1;
    const lit = [
      { i: 0, days: 0, next: null, empty: [{ from: 0, to: 0 }], lit: false, stops: [0], snags: [] },
      { i: last, days: signs[last]?.days ?? null, next: null, empty: [{ from: 1, to: null }], lit: true, stops: [], snags: [3] },
      { i: last >> 1, days: 60, next: 21, empty: [{ from: 1, to: 20 }, { from: 22, to: 60 }], lit: true, stops: [0, 21, 70], snags: [5, 60] },
      { i: last, days: 30, next: 1, empty: [], lit: false, stops: [1, 30], snags: [30] },
    ];
    // A kind of route for each page in turn: every one of them meets every number of goals.
    const k = turn++ % 4;
    const { gray, ink, signs: marks } = restRoads(p, signs.map((_, i) => [false, true, i % 2 === 0, i % 2 === 1][k]), signs.length ? lit[k] : null);
    assert.ok(ink.length > 0 && (signs.length === 0) === (gray.length === 0), `a road is missing, ${said}`);
    checkRoads([...gray, ...ink].map((s) => s.d).concat(marks), `route ${k}, ${said}`);
    const back = pastRoads(p);
    assert.equal(back.length, p.yBack === null ? 0 : 1);
    checkRoads(back.map((s) => s.d), `behind you, ${said}`);
    // The way a goal reached came along: with nothing done for it, in the week it was reached, and long before it.
    p.won.forEach((_, i) => {
      const came = cameRoad(p, i, [[], [i], [i, i + 1, i + 6]][(turn + i) % 3], i);
      assert.ok(came[0].d && came[0].tone === "ink", `goal reached ${i}, ${said}`);
      checkRoads(came.map((s) => s.d), `goal reached ${i}, ${said}`);
    });
    assert.ok(past.won.every((_, i) => [p.road, p.turn, p.back].every((width) => width(p.won[i]) > 0)), said);
  });
});

test("opened every road can be drawn: the way itself, its empty stretches, the other goals, what is behind you", () => {
  let turn = 0;
  everyWay([800], (p, { marks, behind, end }, said) => {
    // (One of these for each way in turn.)
    const empties = [[], [{ from: 1, to: null }], [{ from: 1, to: end }], [{ from: 2, to: 7 }, { from: 16, to: 21 }], [{ from: 0, to: 0 }]];
    const k = turn++ % empties.length;
    const planned = new Map(marks.map((_, i) => [i, (i + k) % 2 === 0]));
    const { gray, ink, signs, ideas } = openRoads(p, marks, { empty: empties[k], next: [null, 0, 8][turn % 3], planned, beyond: turn % 2 === 0, before: p.behind.length < behind.length });
    assert.ok(ink.length > 0, `the way itself is missing, ${said}`);
    assert.equal(ideas.length, marks.filter((x) => x.kind === "idea").length);
    checkRoads([...gray, ...ink].map((s) => s.d).concat(signs), `stretches ${k}, ${said}`);
  });
});
