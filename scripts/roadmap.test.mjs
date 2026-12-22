// The Roadmap without its page: the days Claude's steps land on (src/lib/goalSteps.ts), what is known about each goal
// (roadmap/world.ts), what stands on the way (cast.ts), how words are wrapped (type.ts), where everything stands from
// afar and close by (layout.ts) and the roads' shapes (draw.ts, road.ts). Words are as wide as a made-up font says, so nothing here needs a browser. Run with `npm test`.
process.env.TZ = "Europe/Warsaw"; // before anything reads a date
import { test } from "node:test";
import assert from "node:assert/strict";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
const { spread, stretchPrompt, stretchSteps } = await import("../src/lib/goalSteps.ts");
const { buildWorld, dayKey, dayNum, daysToPlan, justBehind, stretches } = await import("../src/components/roadmap/world.ts");
const { addWords, forecast, planWords } = await import("../src/components/roadmap/words.ts");
const { LEAD, wrap } = await import("../src/components/roadmap/type.ts");
const { castOf, weekAt, weeksOf } = await import("../src/components/roadmap/cast.ts");
const { at, blendPlan, fitting, frameOf, framing, heightAt, heightOf, NEAREST, planOf, sameWay, seenAt, SMALL_LEAD, spotAt, viewAt, youAt } = await import("../src/components/roadmap/layout.ts");
const { roadCame, roadsAhead, roadsBehind, roadTo, signsOn, weekY, wonAt } = await import("../src/components/roadmap/draw.ts");
const { ribbon } = await import("../src/components/roadmap/road.ts");
const { usualDay } = await import("../src/components/roadmap/snags.ts");
const { cleanObstacles, lookPrompt, wantFor } = await import("../src/lib/obstacles.ts");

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
const world = ({ goals = [], tasks = [], obstacles = [], ideas = {}, own = false, hidden = [] }) =>
  buildWorld({ goals, obstacles, tasks: Object.fromEntries(tasks.map((t) => [t.id, t])), ideas: new Map(Object.entries(ideas)), todayKey: TODAY, own, hidden: new Set(hidden) });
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
  assert.deepEqual(W.by.get("g").hurdles.map((h) => h.fix?.key ?? null), ["a", null, null]);
});

test("an obstacle goes where its step goes, and is behind you once the step, or the one that answers it, is done", () => {
  const see = (tasks) => world({ goals: [goal("a", 60)], tasks, obstacles: [{ ...hurdle("h", "a", 10, "Ask a friend"), taskId: "big" }] }).goals[0].hurdles.map((h) => `${h.id}@${h.n - NOW}`).join(" ");
  assert.equal(see([task("big", "a", 10)]), "h@10");
  assert.equal(see([task("big", "a", 24)]), "h@24", "the step was moved");
  assert.equal(see([task("big", "a", 0)]), "", "it is today's: nothing is ahead any more");
  assert.equal(see([task("big", "a", 10, { done: true })]), "", "it is done");
  assert.equal(see([]), "h@10", "it was deleted: the day it was named for");
  assert.equal(see([task("big", "a", 10), task("x", "a", 3, { title: "ask a friend!" })]), "h@10");
  assert.equal(see([task("big", "a", 10), task("x", "a", -1, { title: "Ask a friend", done: true })]), "", "what answers it is done");
});

// ── What the plan itself says is in the way ──

const said = (w, id = "a") => w.goals.find((g) => g.id === id).hurdles.map((h) => `${h.what.by}@${h.n - NOW}`).join(" ");
/** A step done on its day. */
const did = (id, goalId, n) => task(id, goalId, n, { done: true, updatedAt: `${day(n)}T18:00:00.000Z` });
/** `n` tasks done on each of the last ten days, of no goal. */
const busy = (n) => Array.from({ length: 10 * n }, (_, i) => did(`did${i}`, null, -1 - (i % 10)));

test("a usual day: the middle of the days with anything done, once there are five of them", () => {
  const done = (counts) => new Map(counts.map((c, i) => [NOW - 1 - i, Array.from({ length: c }, () => ({}))]));
  assert.equal(usualDay(done([3, 3, 3, 3]), NOW), null);
  assert.equal(usualDay(done([1, 9, 3, 2, 4]), NOW), 3);
  assert.equal(usualDay(done([1, 0, 9, 3, 0, 2, 4]), NOW), 3, "days with nothing done don't count");
});

test("a day with far more on it than usual is said once, by the goal whose step comes last that day; the step moves to a day with room", () => {
  const plan = [...Array.from({ length: 6 }, (_, i) => task(`t${i}`, null, 4)), task("p", "a", 4), task("q", "b", 4, { createdAt: `${day(-1)}T10:00:00.000Z` })];
  const w = world({ goals: [goal("a", 40), goal("b", 50)], tasks: [...busy(3), ...plan], own: true });
  assert.deepEqual([said(w, "a"), said(w, "b")].sort(), ["", "full@4"]);
  const full = w.goals.flatMap((g) => g.hurdles)[0];
  assert.deepEqual([full.what.count, full.what.usual, full.remedy.do, Math.abs(full.remedy.n - NOW - 4)], [8, 3, "move", 1]);
  assert.equal(said(world({ goals: [goal("a", 40)], tasks: [...busy(6), ...plan.slice(0, 7)], own: true })), "", "seven are not many for one who does six");
  assert.equal(said(world({ goals: [goal("a", 40)], tasks: [...busy(3), ...plan.slice(0, 7)] })), "", "turned off, nothing is said");
});

test("steps past the goal's date: the date can go to the last of them", () => {
  const w = world({ goals: [goal("a", 10)], tasks: [task("x", "a", 5), task("y", "a", 12), task("z", "a", 20)], own: true });
  assert.equal(said(w), "past@10");
  const [h] = w.goals[0].hurdles;
  assert.deepEqual([h.what.count, h.remedy.do, h.remedy.n - NOW], [2, "due", 20]);
});

test("more steps than time: only by a pace there is something to tell by, and only when the date is clearly out of reach", () => {
  const steps = (ahead, behind) => [...Array.from({ length: ahead }, (_, i) => task(`s${i}`, "a", 1 + i)), ...Array.from({ length: behind }, (_, i) => did(`d${i}`, "a", -2 - 6 * i))];
  assert.equal(said(world({ goals: [goal("a", 20)], tasks: steps(10, 4), own: true })), "pace@20");
  assert.equal(said(world({ goals: [goal("a", 90)], tasks: steps(10, 4), own: true })), "", "there is time");
  assert.equal(said(world({ goals: [goal("a", 20)], tasks: steps(10, 1), own: true })), "", "one step done says nothing about the pace");
  assert.equal(said(world({ goals: [goal("a", 20, { createdAt: `${day(-6)}T10:00:00.000Z` })], tasks: steps(10, 4), own: true })), "", "set a week ago");
  const g = world({ goals: [goal("a", 20)], tasks: steps(10, 4), own: true }).goals[0];
  assert.equal(forecast(g, NOW), "At this pace Feb 28", "ten steps at four in four weeks");
});

test("quiet for weeks: said now, when the next step isn't soon; the step can come to today", () => {
  const at = (last, next) => world({ goals: [goal("a", 80)], tasks: [did("d", "a", last), task("s", "a", next)], own: true });
  assert.equal(said(at(-16, 6)), "quiet@0");
  assert.equal(at(-16, 6).goals[0].hurdles[0].remedy.n, NOW);
  assert.equal(said(at(-16, 2)), "", "the next step is close");
  assert.equal(said(at(-9, 6)), "", "it was a week ago");
});

test("what was waved away stays away, until it is about something else; a goal has three at most, its own plan's first", () => {
  const input = { goals: [goal("a", 10)], tasks: [task("y", "a", 12), task("z", "a", 20)], own: true, obstacles: [hurdle("p", "a", 3), hurdle("q", "a", 5), hurdle("r", "a", 7), hurdle("s", "a", 9)] };
  const w = world(input);
  assert.equal(said(w), "claude@3 claude@5 past@10");
  const id = w.goals[0].hurdles.at(-1).id;
  assert.equal(said(world({ ...input, hidden: [id] })), "claude@3 claude@5 claude@7");
  assert.equal(said(world({ ...input, goals: [goal("a", 11)], hidden: [id] })), "claude@3 claude@5 past@11");
});

// ── Claude's look ahead ──

const looked = (more = {}) => ({ id: "g", title: "Portfolio site", note: "", due: day(40), dueKind: "day", since: day(-60), doneCount: 3, done: [{ title: "Pick a typeface", day: day(-4) }], pace: [0, 0, 1, 0, 1, 0, 0, 1], left: [{ title: "Send it to Ola", day: day(-1) }], planned: [{ id: "t1", title: "Write the About page", day: day(1), size: 3 }, { id: "t2", title: "Put it online", day: day(30), size: null }], now: [{ title: "Too many pictures", day: day(9), handled: false }, { title: "No one has read it", day: day(5), handled: true }], removed: ["Winter is dark"], ...more });
const named = (more = {}) => ({ goal: 1, evidence: "step 2 waits for others", about: 0, date: day(12), lang: "English", title: "Waiting for others", why: "", step: "Ask early.", ...more });

test("Claude is told the whole plan: what was done and when, what was left, the steps with their days and sizes, what was named before", () => {
  const text = lookPrompt([looked()], TODAY, [{ title: "Half-marathon", due: null, dueKind: null }], { ahead: [9, 4, 0, 0, 0, 0, 0, 0], usual: 11 });
  for (const part of [
    `Done so far: 3 steps; lately: Pick a typeface (${day(-4)})`,
    "Steps done in each of the last 8 weeks, this one last: 0, 0, 1, 0, 1, 0, 0, 1",
    `Planned but left undone: Send it to Ola (${day(-1)})`,
    `\n1. Write the About page, ${day(1)} `,
    ", a few hours\n2. Put it online, ",
    `On their timeline now: Too many pictures (${day(9)})\nTaken care of: No one has read it\nNot obstacles for them: Winter is dark`,
    "Half-marathon (none)",
    "tasks a week from this one on: 9, 4, 0, 0, 0, 0, 0, 0. In a usual week they get 11 done",
  ])
    assert.ok(text.includes(part), part);
});

test("an obstacle that starts with a step has the step's day; one with nothing to rest on, already answered or taken off is dropped", () => {
  const clean = (...list) => cleanObstacles({ obstacles: list }, [looked()], TODAY).map((o) => [o.title, dayNum(o.day) - NOW, o.taskId]);
  assert.deepEqual(clean(named({ about: 2 })), [["Waiting for others", 30, "t2"]]);
  assert.deepEqual(clean(named()), [["Waiting for others", 12, null]]);
  assert.deepEqual(clean(named({ about: 7, date: day(900) })), [["Waiting for others", 40, null]], "no such step, and too late a day");
  assert.deepEqual(clean(named({ evidence: " " }), named({ title: "No one has read it." }), named({ title: "winter is dark" })), []);
  assert.deepEqual(clean(named({ about: 2 }), named({ about: 2, title: "Another" })), [["Waiting for others", 30, "t2"]], "one a step");
  assert.deepEqual(clean(named(), named({ title: "Another" })), [["Waiting for others", 12, null], ["Another", 14, null]], "two days apart");
  assert.equal(clean(...Array.from({ length: 9 }, (_, i) => named({ title: `N${i}`, date: day(3 * i + 1) }))).length, wantFor(looked(), TODAY));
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

// ── What stands on the way ──

/** Everything on the way of a world, in order: what kind it is, whose, and its day as it says it. */
const cast = (W) => castOf(W, weeksOf(W).length);
const kinds = (list) => list.map((x) => `${x.kind}:${x.key}`).join(" ");

test("ahead of you in order: the steps and what is in the way by their days, every goal after all that leads to it", () => {
  const W = world({
    goals: [goal("a", 10), goal("b", 40), goal("c", null)],
    tasks: [task("1", "a", 0), task("2", "b", 3), task("3", "a", 4), task("4", "b", 20), task("5", "c", 5)],
    obstacles: [hurdle("h", "b", 30), hurdle("k", "a", 3)],
  });
  assert.equal(kinds(cast(W).ahead), "next:1 snag:k step:2 step:3 step:5 goal:a step:4 snag:h goal:b goal:c");
});

test("a step planned after its goal's date still stands before the goal, on its own day", () => {
  const c = cast(world({ goals: [goal("a", 5), goal("b", 9)], tasks: [task("1", "a", 1), task("2", "a", 30)] }));
  assert.equal(kinds(c.ahead), "next:1 step:2 goal:a goal:b");
  assert.deepEqual([c.ahead[1].days, c.ahead[1].real, c.ahead[1].date], [5, 30, "Jan 19"]);
});

test("a goal opened has the road to itself: only its own steps, signs and things done; of the others, their names", () => {
  const w = world({
    goals: [goal("a", 30), goal("b", 60), goal("won", -5, { reachedAt: `${day(-6)}T12:00:00.000Z` })],
    tasks: [task("a1", "a", 2), task("b1", "b", 1), task("b2", "b", 3), task("dA", "a", -3, { done: true }), task("dB", "b", -1, { done: true }), task("mB", "b", -2), task("dW", "won", -9, { done: true })],
    obstacles: [hurdle("hA", "a", 9), hurdle("hB", "b", 12)],
  });
  const keys = (only) => {
    const c = castOf(w, 4, only);
    return [...c.ahead, ...c.behind].map((l) => l.key).join(" ");
  };
  assert.match(keys(null), /b1/);
  const open = keys("a");
  for (const own of ["a1", "hA", "dA", "b"]) assert.ok(open.split(" ").some((k) => k === own || k.endsWith(`:${own}`)), `${own} in ${open}`);
  for (const other of ["b1", "b2", "hB", "dB", "mB", "dW"]) assert.ok(!open.split(" ").some((k) => k === other || k.endsWith(`:${other}`)), `${other} in ${open}`);
  const behind = keys("won");
  assert.ok(/dW/.test(behind) && !/dA|dB|mB|hA|hB|b2/.test(behind), behind);
});

test("a day is said once: by the first thing on it; today is said by the arrow that is you", () => {
  const c = cast(world({ goals: [goal("a", 60)], tasks: [task("1", "a", 0), task("2", "a", 0), task("3", "a", 1), task("4", "a", 1), task("5", "a", 9)] }));
  assert.deepEqual(c.ahead.slice(0, 5).map((x) => x.date), ["", "", "Tomorrow", "", "Dec 29"]);
});

test("the next step is the nearest thing there is, but for something in the way before it", () => {
  const goals = [goal("a", 60)];
  assert.equal(kinds(cast(world({ goals, tasks: [task("1", "a", 12)], obstacles: [hurdle("h", "a", 5), hurdle("k", "a", 20)] })).ahead), "snag:h next:1 snag:k goal:a");
  // No step yet, or no goal at all: a place for one, right by you.
  assert.equal(kinds(cast(world({ goals })).ahead), "next:next goal:a");
  assert.equal(kinds(cast(world({})).ahead), "next:next");
});

test("behind you, the latest first; several steps left behind are one line from afar, over the first of them", () => {
  const goals = [goal("a", 60), goal("z", -3, { reachedAt: `${day(-4)}T10:00:00.000Z` })];
  const done = (id, n) => task(id, "a", n, { done: true, updatedAt: `${day(n)}T12:00:00.000Z` });
  const c = cast(world({ goals, tasks: [done("1", -1), task("2", "a", -2), task("3", "a", -6), done("4", -9)] }));
  assert.equal(kinds(c.behind), "done:1 fold:left late:2 won:z late:3 done:4");
  assert.match(c.behind[1].title, /^2 /);
  assert.equal(c.last, "1");
  const one = cast(world({ goals, tasks: [task("2", "a", -2)] }));
  assert.equal(kinds(one.behind), "late:2 won:z");
});

test("the weeks behind you: this one first, back to the first with something done, each with its own", () => {
  const done = (id, n, goalId = "a") => task(id, goalId, n, { done: true, updatedAt: `${day(n)}T12:00:00.000Z` });
  const W = world({ goals: [goal("a", 60)], tasks: [done("1", 0), done("2", -1), done("3", -16), done("4", -16, null)] });
  const weeks = weeksOf(W);
  assert.deepEqual(weeks.map((w) => w.tasks.length), [2, 0, 2]);
  assert.deepEqual(weeks.map((w) => w.steps), [2, 0, 1]);
  assert.deepEqual(weekAt(W, weeks[2].first), weeks[2]);
  assert.deepEqual(weeksOf(world({ goals: [goal("a", 60)] })), []);
});

// ── Where everything stands ──

const LONG = "Finish the whole translation of the second book about mountains and send it to the publisher before the summer";
const NAMES = ["Run", LONG, "Learn Polish to B2 level", "Donaudampfschifffahrtsgesellschaftskapitänswitwenversicherung", "Read", "Write to Anna about the flat"];
const SIZES = [[300, 500], [320, 480], [390, 640], [375, 740], [520, 700], [640, 560], [800, 1000], [1024, 700], [1192, 843], [1672, 1023], [2312, 1300]];
/** From afar, coming nearer, close by. */
const LOOKS = [0, 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1, 1.2, 1.4, 1.6, 1.8, 2];

/** Worlds of all sorts: so many goals, near and far, with steps, things in the way and a past, or without any of it. */
const WORLDS = (() => {
  const roll = dice(11);
  const n = (most) => Math.floor(roll() * (most + 1));
  const name = () => NAMES[n(NAMES.length - 1)];
  return Array.from({ length: 26 }, (_, k) => {
    const [goals, tasks, obstacles] = [[], [], []];
    const count = [0, 1, 1, 2, 3, 5, 8, 14][k % 8];
    for (let g = 0; g < count; g++) {
      const due = roll() < 0.2 ? null : n([20, 90, 900][k % 3]) - (roll() < 0.15 ? 15 : 0);
      goals.push(goal(`g${g}`, due, { title: name() }));
      for (let i = n([0, 3, 9][n(2)]); i > 0; i--) tasks.push(task(`s${g}-${i}`, `g${g}`, n(roll() < 0.5 ? 12 : 120), { title: name() }));
      for (let i = n(2) && n(2); i > 0; i--) obstacles.push({ ...hurdle(`h${g}-${i}`, `g${g}`, 1 + n(100), roll() < 0.5 ? name() : ""), title: name(), why: roll() < 0.8 ? LONG : "" });
      for (let i = k % 4 ? n(6) : 0; i > 0; i--) {
        const at = -n(200);
        tasks.push(task(`d${g}-${i}`, `g${g}`, at, { title: name(), done: roll() < 0.7 || at === 0, updatedAt: `${day(at)}T12:00:00.000Z` }));
      }
    }
    for (let r = k % 5; r > 0; r--) goals.push(goal(`r${r}`, -n(100), { title: name(), reachedAt: `${day(-n(180))}T10:00:00.000Z` }));
    return world({ goals, tasks, obstacles, own: k % 2 === 1 });
  });
})();
/** Every way worth looking at: its plan, its world, and words that say which one it is. */
function everyWay(see) {
  WORLDS.forEach((W, k) => {
    const c = cast(W);
    for (const [w, h] of SIZES) see(planOf(frameOf(w, h), m, c), { W, H: h, last: c.last }, `world ${k}, ${w}×${h}`);
  });
}
/** What the words of a thing take up over and under its line. */
const boxOf = (x, y, seen, phone) => {
  const half = (x.name.size * LEAD) / 2;
  const foot = (x.name.lines.length - 1) * x.name.size * LEAD;
  const date = phone && (x.kind === "goal" || x.kind === "won") ? SMALL_LEAD : 0;
  return { x, top: y - half, foot: y + foot + half + date + (seen.small ? x.small.length * SMALL_LEAD : 0) };
};

test("the columns stand in order: the dates, the road, the names; and a road ends before the names begin", () => {
  for (const [W, H] of [...SIZES, [619, 800], [620, 800]]) {
    const F = frameOf(W, H);
    const said = JSON.stringify(F);
    assert.equal(F.phone, W < 620);
    if (F.phone) assert.ok(F.X - F.ring > 0, said);
    else assert.ok(F.M + 84 < F.c1 && F.c1 < F.X - F.ring, said);
    assert.ok(F.X + F.ring < F.step && F.X < F.end && F.end < F.c2 && F.c2 + 180 < F.right && F.right < F.W, said);
  }
});

test("coming nearer, everything stays in its order and only moves apart; nothing leaves the page", () => {
  everyWay((p, { H }, said) => {
    for (const list of [p.ahead, p.behind])
      for (let z = 0; z < 3; z++)
        for (let i = 1; i < list.length; i++) {
          const [a, b] = [list[i - 1], list[i]];
          // (Behind you, from afar, what is done stands by its week, and what has a line of its own right behind you.)
          if (list === p.behind && !z) continue;
          assert.ok(b.at[z] - a.at[z] >= (a.kind === "fold" ? 0 : z ? 8 : 0), `${a.key} and ${b.key} at ${z}, ${said}`);
        }
    for (const x of [...p.ahead, ...p.behind]) assert.ok(x.at[0] <= x.at[1] && x.at[1] <= x.at[2], `${x.kind} ${x.key} comes back towards you: ${x.at}, ${said}`);
    for (const z of LOOKS) {
      const v = viewAt(p, z);
      assert.ok(v.height >= H - 1, `a page lower than its window, ${said}`);
      for (const y of [...v.ahead, ...v.behind, v.you - p.F.ring]) assert.ok(y > 0 && y < v.height, `something off the page at ${z}, ${said}`);
    }
  });
});

test("from afar all that is ahead of you is in the window, and you in your place, as long as the goals' names have room", () => {
  everyWay((p, { H, W }, said) => {
    assert.ok(p.you - p.F.ring > 0 && p.you + p.F.ring < H, `you are out of the window, ${said}`);
    if (W.goals.length <= 5 && H >= 700) assert.ok(youAt(p, 0) - p.you < 1, `the way ahead doesn't fit, ${said}`);
  });
});

test("at rest, from anywhere: words are there or they aren't, and no words run into others", () => {
  everyWay((p, { last, W }, said) => {
    for (const z of LOOKS)
      for (const lit of [null, W.goals[0]?.id ?? null]) {
        const v = viewAt(p, z, true);
        const s = seenAt(p, v, { lit, last, still: true });
        const boxes = [
          ...p.ahead.map((x, i) => [x, v.ahead[i], s.ahead[i]]),
          ...p.behind.map((x, i) => [x, v.behind[i], s.behind[i]]),
        ];
        const shown = boxes.filter(([x, , seen]) => {
          assert.ok(x.kind === "fold" || [0, 1].includes(seen.words), `${x.key} half said at ${z}, ${said}`);
          assert.ok([0, 1].includes(seen.small) && seen.small <= seen.words, `${x.key}'s small lines at ${z}, ${said}`);
          assert.ok(seen.dot >= 0 && seen.dot <= 1, said);
          return seen.words > 0.05;
        });
        const lines = shown.map(([x, y, seen]) => boxOf(x, y, seen, p.F.phone)).sort((a, b) => a.top - b.top);
        for (let i = 1; i < lines.length; i++) {
          const [a, b] = [lines[i - 1], lines[i]];
          assert.ok(b.top - a.foot > -1.5, `"${a.x.name.lines[0]}" (${a.x.kind}) runs into "${b.x.name.lines[0]}" (${b.x.kind}) by ${(a.foot - b.top).toFixed(1)} at ${z}, ${said}`);
        }
      }
  });
});

test("from afar only the main things have words; nearer, every line has them; close by, all there is to know", () => {
  everyWay((p, { last }, said) => {
    const look = (z) => {
      const s = seenAt(p, viewAt(p, z, true), { last, still: true });
      return [...p.ahead.map((x, i) => [x, s.ahead[i]]), ...p.behind.map((x, i) => [x, s.behind[i]])];
    };
    const late = p.behind.filter((x) => x.kind === "late").length;
    for (const [x, s] of look(0)) {
      const main = ["next", "goal", "won", "fold"].includes(x.kind) || x.key === last || (x.kind === "late" && late === 1);
      assert.equal(s.words, main ? 1 : 0, `${x.kind} from afar, ${said}`);
      assert.equal(s.small, 0, said);
    }
    for (const [x, s] of look(1)) assert.ok(x.kind === "fold" ? s.words === 0 : s.words === 1 && s.dot > 0.95, `${x.kind} ${x.key} nearer: ${JSON.stringify(s)}, ${said}`);
    for (const [x, s] of look(NEAREST)) if (x.kind !== "fold" && x.small.length) assert.equal(s.small, 1, `${x.kind} ${x.key} close by, ${said}`);
  });
});

test("a place on the way stays that place from every distance: what is under the pointer stays under it", () => {
  everyWay((p, _, said) => {
    for (const z of [0, 0.3, 1, 1.7])
      for (let y = 0; y <= heightAt(p, z); y += heightAt(p, z) / 13) {
        const spot = spotAt(p, z, y);
        assert.ok(Math.abs(heightOf(p, z, spot) - y) < 0.01, `${y} at ${z}, ${said}`);
        // Seen from elsewhere it is still on the page, between the same two things (but for the bare road past the last one).
        if (spot.i === p.ahead.length) continue;
        const there = heightOf(p, 2 - z, spot);
        assert.ok(there > -1 && there < heightAt(p, 2 - z) + 1, `${there} at ${2 - z}, ${said}`);
      }
  });
});

test("near enough for the way to a goal to fit: as near as there is room, never nearer than a line for everything", () => {
  everyWay((p, _, said) => {
    p.ahead.forEach((x, i) => {
      for (const room of [100, 400, 900]) {
        const z = fitting(p, i, room);
        assert.ok(z >= 0 && z <= 1, said);
        if (x.at[0] === x.at[1]) continue;
        if (z > 0) assert.ok(at(x.at, z) <= room + 0.01, said);
        if (z > 0 && z < 1) assert.ok(at(x.at, z) >= room - 0.01, said);
      }
    });
  });
});

test("a goal opened: its way is in the window from you to its name, over whatever covers the window's foot", () => {
  everyWay((p, { W, H }, said) => {
    for (const g of W.goals)
      for (const foot of p.F.phone ? [0, Math.round(H * 0.56)] : [0]) {
        const { i, z, down } = framing(p, g.id, foot);
        assert.equal(p.ahead[i].key, g.id);
        assert.ok(down + p.F.ring <= H - foot && down <= p.you, `you are at ${down}, ${said}`);
        // (From afar is as far off as it goes: a way longer than the window begins over it. And one right by you stands where it stands.)
        const { at: three } = p.ahead[i];
        if (z > 0 && three[1] > three[0]) assert.ok(down - at(three, z) >= 29.9, `${g.id} ends over the window at ${z}, ${said}`);
      }
    assert.equal(framing(p, "none", 0), null);
  });
});

// ── The roads ──

/** Path data a browser can draw: letters and plain numbers, nothing else. */
const sound = (d) => /^[MLAZal\d .-]*$/.test(d);

test("a ribbon: a line with a width is one closed shape; a point alone is none", () => {
  assert.equal(ribbon([[0, 0]], () => 10), "");
  assert.equal(ribbon([[0, 10], [0, 0]], () => 4), "M-2 10L-2 0A2 2 0 0 1 2 0L2 10A2 2 0 0 1 -2 10Z");
  // The same point twice, or no width at all, is still a shape.
  assert.ok(sound(ribbon([[5, 5], [5, 5]], () => 0)));
});

test("every road can be drawn from any distance: planned or not, to any goal, with none at all, and behind you", () => {
  everyWay((p, { W }, said) => {
    const signs = p.ahead.flatMap((x, i) => (x.kind === "goal" ? [i] : []));
    for (const z of [0, 0.35, 1, 2]) {
      const v = viewAt(p, z);
      const on = W.goals.map((g, i) => ({
        i,
        own: p.ahead.flatMap((x, j) => (x.goal === g.id && (x.kind === "step" || (x.kind === "next" && g.ahead.length)) ? [{ days: x.days, y: v.ahead[j] }] : [])),
        first: p.ahead[p.next].goal === g.id && g.ahead.length > 0,
        empty: g.empty.map((e) => ({ from: e.from - NOW, to: e.to === null ? null : e.to - NOW })),
        later: 1,
      }));
      const wons = p.behind.flatMap((x, i) => (x.kind === "won" ? [v.behind[i]] : []));
      const all = [
        ...(on.length ? on : [null]).flatMap((route) => {
          const at = signs.map((i, k) => ({ y: v.ahead[i], planned: W.goals[k].ahead.length > 0 }));
          const { edge, ink } = roadTo(v, at, route);
          assert.ok(edge.length + ink.length > 0, `no way in ink, ${said}`);
          return [...roadsAhead(v, at), ...edge, ...ink, ...signsOn(v, route?.own.map((s) => s.y) ?? [], [v.next], [weekY(p, v, 0)])];
        }),
        ...roadsBehind(v, wons),
        ...wons.flatMap((y) => roadCame(v, y, v.behind.filter((b) => b > y))),
      ];
      for (const s of all) {
        assert.ok(sound(s.d), `${/NaN|Infinity|undefined|e/.exec(s.d)?.[0] ?? "a stray mark"} in a road at ${z}, ${said}`);
        assert.ok(s.o === undefined || (s.o > 0 && s.o <= 1), said);
      }
      assert.ok(wonAt(p.F) > p.F.X && wonAt(p.F) < p.F.c2, said);
      assert.ok(weekY(p, v, 0) > v.you, said);
    }
  });
});

test("one plan becomes another: what is in both glides, the new comes up, what has left goes; at the end it is the new one", () => {
  const goals = [goal("a", 30), goal("b", 60)];
  const tasks = [task("a1", "a", 2), task("a2", "a", 6), task("b1", "b", 9)];
  const f = frameOf(1100, 800);
  const plan = (list) => planOf(f, m, castOf(world({ goals, tasks: list }), 4));
  const [from, to] = [plan(tasks), plan([{ ...tasks[0], done: true }, tasks[1], tasks[2]])];
  assert.ok(sameWay(from, plan(tasks)) && !sameWay(from, to));
  assert.equal(blendPlan(from, to, 1), to);
  let last = null;
  for (let t = 0; t < 1; t += 0.05) {
    const p = blendPlan(from, to, t);
    for (const x of p.ahead) for (const v of x.at) assert.ok(Number.isFinite(v));
    const b = p.ahead.find((x) => x.key === "b");
    if (last) assert.ok(Math.abs(b.at[0] - last.at[0]) < 40, "no jumps");
    last = b;
    assert.ok(p.shift.gone.every((g) => g.o >= 0 && g.o <= 1));
    if (t > 0.6) assert.equal(p.shift.gone.length, 0, "what has left is gone by then");
  }
});
