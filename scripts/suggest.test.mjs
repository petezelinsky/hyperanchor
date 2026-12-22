// What a day is offered from the person's own history (src/lib/suggest.ts): the rhythms it finds, and what it leaves
// alone. Run with `npm test`.
import { after, test } from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import ts from "typescript";

const dir = await mkdtemp(join(tmpdir(), "hyperanchor-suggest-"));
after(() => rm(dir, { recursive: true, force: true }));
const source = await readFile(new URL("../src/lib/suggest.ts", import.meta.url), "utf8");
const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 } }).outputText;
await writeFile(join(dir, "suggest.mjs"), js);
const { habitsFor, habitKey, usualDay, roomFor, offersFor, dealtOn } = await import(join(dir, "suggest.mjs"));

const TODAY = "2026-12-20"; // a Sunday
/** The day `n` days from today. */
const day = (n) => new Date(Date.UTC(2026, 11, 20 + n)).toISOString().slice(0, 10);
/** A task `n` days from today, done unless said otherwise. */
const t = (title, n, done = true, goalId = null) => ({ title, date: day(n), done, goalId });
const titles = (list) => list.map((h) => h.title);

test("a title is compared by its letters: numbers and marks don't make it another thing", () => {
  assert.equal(habitKey("Отжимания: 3 подхода"), habitKey("отжимания — 4 подхода"));
  assert.equal(habitKey("Run 5 km"), "run km");
  assert.equal(habitKey("  12  "), "");
});

test("done on this weekday two weeks running: offered, in the words it was last written in", () => {
  const past = [t("Пробежка 5 км", -14), t("Пробежка 7 км", -7)];
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, past)), ["Пробежка 7 км"]);
  // not on the day before or after
  assert.deepEqual(habitsFor(day(1), TODAY, past), []);
  assert.deepEqual(habitsFor(day(-1), TODAY, past), []);
  // and for the same weekday a week on
  assert.deepEqual(titles(habitsFor(day(7), TODAY, past)), ["Пробежка 7 км"]);
});

test("once is not a habit, and neither is something from long ago", () => {
  assert.deepEqual(habitsFor(TODAY, TODAY, [t("Call the bank", -7)]), []);
  assert.deepEqual(habitsFor(TODAY, TODAY, [t("Swim", -35), t("Swim", -28), t("Swim", -21)]), []);
});

test("already on the day, or planned for one of the next days: not offered", () => {
  const past = [t("Yoga", -14), t("Yoga", -7)];
  assert.deepEqual(habitsFor(TODAY, TODAY, [...past, t("yoga", 0, false)]), []);
  assert.deepEqual(habitsFor(TODAY, TODAY, [...past, t("Yoga", 0, true)]), []);
  assert.deepEqual(habitsFor(TODAY, TODAY, [...past, t("Yoga", 2, false)]), []);
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, [...past, t("Yoga", 7, false)])), ["Yoga"]);
});

test("done a day or two early, or put off: this week's is dealt with; twice a week is twice a week", () => {
  const past = [t("Run", -14), t("Run", -7)];
  assert.deepEqual(habitsFor(TODAY, TODAY, [...past, t("Run", -1)]), []);
  assert.deepEqual(habitsFor(day(7), TODAY, [...past, t("Run", 0), t("Run", 5, false)]), []);
  const gym = [-16, -14, -9, -7, -2].map((n) => t("Gym", n));
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, gym)), ["Gym"]);
  assert.deepEqual(titles(habitsFor(day(5), TODAY, [...gym, t("Gym", 0), t("Gym", 7, false)])), ["Gym"]);
});

test("left open the last time: it waits to be brought along instead", () => {
  assert.deepEqual(habitsFor(TODAY, TODAY, [t("Clean up", -14), t("Clean up", -7, false)]), []);
  // even with the next one planned already
  const daily = [-6, -5, -4, -3, -2].map((n) => t("Stretch", n));
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, [...daily, t("Stretch", -1), t("Stretch", 1, false)])), ["Stretch"]);
  assert.deepEqual(habitsFor(TODAY, TODAY, [...daily, t("Stretch", -1, false), t("Stretch", 1, false)]), []);
});

test("put down again and again and seldom done: experience says no", () => {
  const moved = [t("Read", -21, false), t("Read", -14, false), t("Read", -7, true)];
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, moved)), ["Read"]); // one in three: still offered
  const never = [t("Read", -28, false), t("Read", -21, false), t("Read", -14, false), t("Read", -7, true)];
  assert.deepEqual(habitsFor(TODAY, TODAY, never), []);
});

test("most days lately: offered on any day", () => {
  const past = [-6, -5, -3, -2, -1].map((n) => t("Зарядка", n));
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, past)), ["Зарядка"]);
  // planned for tomorrow as well: today's is still offered (an everyday thing)
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, [...past, t("Зарядка", 1, false)])), ["Зарядка"]);
  // let go for a week: no more
  assert.deepEqual(habitsFor(day(7), TODAY, past), []);
});

test("every few days, steadily: offered once its gap has passed, not before and not twice over", () => {
  const past = [t("Push-ups: 3 sets", -15), t("Push-ups: 3 sets", -10), t("Push-ups: 4 sets", -5)];
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, past)), ["Push-ups: 4 sets"]);
  assert.deepEqual(habitsFor(day(-1), TODAY, past), []);
  assert.deepEqual(habitsFor(day(7), TODAY, past), []);
});

test("a weekly thing belongs to its weekday: it isn't chased through the days after", () => {
  const past = [-28, -21, -14, -7].map((n) => t("Call home", n));
  assert.deepEqual(titles(habitsFor(TODAY, TODAY, past)), ["Call home"]);
  for (const n of [1, 2, 3, 6]) assert.deepEqual(habitsFor(day(n), TODAY, past), []);
});

test("the surest first; a goal's step keeps its goal; six at most", () => {
  const past = [
    ...[-28, -21, -14, -7].map((n) => t("Weekly review", n, true, "g1")),
    ...[-14, -7].map((n) => t("Water the plants", n)),
    ...[-6, -5, -4, -3, -2, -1].map((n) => t("Stretch", n)),
  ];
  const got = habitsFor(TODAY, TODAY, past);
  assert.deepEqual(titles(got), ["Weekly review", "Water the plants", "Stretch"]);
  assert.equal(got[0].goalId, "g1");
  const many = Array.from({ length: 9 }, (_, i) => [t(`Thing ${"abcdefghi"[i]}`, -14), t(`Thing ${"abcdefghi"[i]}`, -7)]).flat();
  assert.equal(habitsFor(TODAY, TODAY, many).length, 6);
});

test("a usual day: the middle of the last four weeks' days, once there are enough of them", () => {
  assert.equal(usualDay(TODAY, [t("a", -1), t("b", -1)]), 0);
  const past = [-1, -2, -3, -4, -5].flatMap((n, i) => Array.from({ length: i + 2 }, (_, k) => t(`x${k}`, n)));
  assert.equal(usualDay(TODAY, past), 4); // 2, 3, 4, 5, 6
  // today and the days ahead don't count
  assert.equal(usualDay(TODAY, [...past, ...Array.from({ length: 30 }, () => t("y", 0))]), 4);
});

test("room on a light day: up to a usual day (three to five tasks), one at least; none on a full one", () => {
  assert.equal(roomFor(0, 4), 4);
  assert.equal(roomFor(2, 4), 2);
  assert.equal(roomFor(0, 1), 3);
  assert.equal(roomFor(2, 2), 1);
  assert.equal(roomFor(0, 9), 5);
  assert.equal(roomFor(0, 0), 4);
  assert.equal(roomFor(3, 6), 0);
});

// ── What the day's page shows: the goals' steps, then the habits that fill the day ───────────────────────────────────
const habit = (title, goalId = null) => ({ key: habitKey(title), title, goalId });
const NONE = new Set();
const offers = (o) => offersFor({ steps: [], habits: [], onDay: [], usual: 0, open: NONE, resting: NONE, gone: () => false, muted: () => false, ...o });

test("an empty day: the goals' steps first, then habits up to a usual day", () => {
  const steps = [{ title: "Write the store page", goalId: "g1" }];
  const habits = ["Run", "Read", "Stretch", "Call home", "Shop"].map((x) => habit(x));
  const got = offers({ steps, habits });
  assert.deepEqual(got.steps, steps);
  assert.deepEqual(titles(got.habits), ["Run", "Read", "Stretch"]);
});

test("a day that is no longer light: the steps stay, the habits go", () => {
  const steps = [{ title: "Write the store page", goalId: "g1" }];
  const onDay = [{ title: "One" }, { title: "Two" }, { title: "Three" }];
  const got = offers({ steps, habits: [habit("Run")], onDay });
  assert.equal(got.steps.length, 1);
  assert.deepEqual(got.habits, []);
});

test("a habit is left out when it is on the day, was waved away, or says what a step says", () => {
  const got = offers({
    steps: [{ title: "Push-ups: 3 sets", goalId: "g1" }],
    habits: [habit("Run 5 km"), habit("Read"), habit("Push-ups: 4 sets"), habit("Stretch")],
    onDay: [{ title: "run 7 km" }],
    gone: (key) => key === "read",
  });
  assert.deepEqual(titles(got.habits), ["Stretch"]);
});

test("waved away for the day, a habit leaves its place empty; let alone for a while, it gives it to the next", () => {
  const habits = ["Run", "Read", "Stretch", "Call home", "Shop", "Cook"].map((x) => habit(x));
  const read = (key) => key === "read";
  // An empty day has room for four: the second was waved away, and the fifth doesn't come in its place.
  assert.deepEqual(titles(offers({ habits, gone: read }).habits), ["Run", "Stretch", "Call home"]);
  assert.deepEqual(titles(offers({ habits, muted: read }).habits), ["Run", "Stretch", "Call home", "Shop"]);
  // The day it is waved away for the third time, it is both: its place still stays empty that day.
  assert.deepEqual(titles(offers({ habits, gone: read, muted: read }).habits), ["Run", "Stretch", "Call home"]);
});

test("one thing a goal a day: a habit steps aside for its goal's step, task or rest", () => {
  const habits = [habit("Push-ups", "g1"), habit("Sketch", "g2"), habit("Swim", "g3"), habit("Read")];
  const got = offers({ steps: [{ title: "Warm up", goalId: "g1" }], habits, onDay: [{ title: "Draw a cat", goalId: "g2" }], resting: new Set(["g3"]), open: new Set(["g1", "g2", "g3"]) });
  assert.deepEqual(titles(got.habits), ["Read"]);
});

test("a habit keeps its goal only while the goal is open", () => {
  const got = offers({ habits: [habit("Run", "g1"), habit("Read", "g2")], open: new Set(["g1"]) });
  assert.deepEqual(got.habits.map((h) => h.goalId), ["g1", null]);
});

test("no step is dropped, and a light day is offered two habits even where the steps would fill it", () => {
  const steps = ["a", "b", "c", "d", "e"].map((x, i) => ({ title: `Step ${x}`, goalId: `g${i}` }));
  const habits = ["Run", "Read", "Stretch"].map((x) => habit(x));
  const got = offers({ steps, habits });
  assert.equal(got.steps.length, 5);
  assert.deepEqual(titles(got.habits), ["Run", "Read"]);
  // …and one, when one is all the room the day has (two tasks on it, a usual day of three).
  const tight = offers({ steps: steps.slice(0, 2), habits, onDay: [{ title: "One" }, { title: "Two" }], usual: 3 });
  assert.deepEqual(titles(tight.habits), ["Run"]);
});

// ── Going through the lines: what is taken or waved away goes, and the rest stay where they are ──────────────────────
/**
 * A day's page as the app keeps it: its tasks, the steps on offer, the habits read for it, and what the person has done
 * with the offers since they opened it. `show` is what the page offers then (the way DayView asks for it).
 */
function page({ tasks, steps, habits, usual = 0, today = true }) {
  const p = { tasks: [...tasks], steps: [...steps], dealt: [], passed: new Set(), resting: new Set(), n: 0 };
  const show = () => {
    const did = dealtOn("d", p.dealt, p.tasks, p.steps);
    const got = offersFor({
      steps: p.steps,
      held: did.held,
      habits,
      onDay: p.tasks.filter((t) => !did.took.has(t.id)),
      usual,
      open: NONE,
      resting: today ? p.resting : NONE,
      gone: (key) => p.passed.has(key) || did.habits.has(key),
      muted: () => false,
    });
    return [...got.steps.map((s) => s.title), ...got.habits.map((h) => h.title)];
  };
  const takeStep = (title) => {
    const step = p.steps.find((s) => s.title === title);
    const id = `t${++p.n}`;
    p.steps = p.steps.filter((s) => s !== step);
    p.tasks.push({ id, title, goalId: step.goalId });
    if (today) p.resting.add(step.goalId);
    p.dealt.push({ day: "d", task: id, step });
    return id;
  };
  const waveStep = (title) => {
    const step = p.steps.find((s) => s.title === title);
    p.steps = p.steps.filter((s) => s !== step);
    p.resting.add(step.goalId);
    p.dealt.push({ day: "d", step });
  };
  const takeHabit = (title) => {
    const h = habits.find((x) => x.title === title);
    const id = `t${++p.n}`;
    p.tasks.push({ id, title, goalId: h.goalId });
    p.dealt.push({ day: "d", task: id, habit: h.key });
    return id;
  };
  const waveHabit = (title) => p.passed.add(habitKey(title));
  const undo = (id) => (p.tasks = p.tasks.filter((t) => t.id !== id));
  return { p, show, takeStep, waveStep, takeHabit, waveHabit, undo };
}
const step = (title, goalId) => ({ id: `s-${goalId}`, title, goalId });
const task = (title, i) => ({ id: `own${i}`, title, goalId: null });
const SIX = ["Run", "Read", "Stretch", "Call home", "Shop", "Cook"].map((x) => habit(x));

test("taking a line takes that line only: the others neither leave nor change, and none comes in its place", () => {
  // Two tasks, two steps, and a usual day of four: the last day on which habits are offered at all.
  for (const today of [true, false]) {
    const make = () => page({ tasks: [task("One", 1), task("Two", 2)], steps: [step("Write the page", "g1"), step("Warm up", "g2")], habits: SIX, usual: 4, today });
    const first = make().show();
    assert.deepEqual(first, ["Write the page", "Warm up", "Run", "Read"]);
    // Each line, taken first: the rest are exactly what was there.
    for (const line of first) {
      const d = make();
      if (line === "Write the page" || line === "Warm up") d.takeStep(line);
      else d.takeHabit(line);
      assert.deepEqual(d.show(), first.filter((x) => x !== line), `after taking “${line}” (${today ? "today" : "a day ahead"})`);
    }
    // And all of them, one after another, in either order.
    for (const order of [first, [...first].reverse()]) {
      const d = make();
      let left = first;
      for (const line of order) {
        if (line === "Write the page" || line === "Warm up") d.takeStep(line);
        else d.takeHabit(line);
        left = left.filter((x) => x !== line);
        assert.deepEqual(d.show(), left);
      }
    }
  }
});

test("waving a line away takes that line only, too", () => {
  for (const today of [true, false]) {
    const d = page({ tasks: [], steps: [step("Write the page", "g1"), step("Warm up", "g2")], habits: SIX, usual: 5, today });
    assert.deepEqual(d.show(), ["Write the page", "Warm up", "Run", "Read", "Stretch"]);
    d.waveStep("Warm up");
    assert.deepEqual(d.show(), ["Write the page", "Run", "Read", "Stretch"]);
    d.waveHabit("Read");
    assert.deepEqual(d.show(), ["Write the page", "Run", "Stretch"]);
    d.takeStep("Write the page");
    assert.deepEqual(d.show(), ["Run", "Stretch"]);
    d.takeHabit("Run");
    assert.deepEqual(d.show(), ["Stretch"]);
  }
});

test("Undo puts a taken line back where it was", () => {
  const d = page({ tasks: [task("One", 1)], steps: [step("Warm up", "g1")], habits: SIX, usual: 4 });
  const first = d.show();
  assert.deepEqual(first, ["Warm up", "Run", "Read"]);
  const id = d.takeHabit("Run");
  assert.deepEqual(d.show(), ["Warm up", "Read"]);
  d.undo(id);
  assert.deepEqual(d.show(), first);
});

test("a task the person writes themselves still counts: the day fills up and the habits step back", () => {
  const d = page({ tasks: [task("One", 1), task("Two", 2)], steps: [], habits: SIX, usual: 4 });
  assert.deepEqual(d.show(), ["Run", "Read"]);
  d.takeHabit("Run");
  d.p.tasks.push(task("Three", 3));
  assert.deepEqual(d.show(), []);
});

test("what was done with the offers: only this day's, only while it stands", () => {
  const s1 = step("Warm up", "g1");
  const dealt = [
    { day: "d", task: "t1", step: s1 },
    { day: "d", task: "t2", habit: "run" },
    { day: "d", task: "gone", habit: "read" }, // its task was taken back
    { day: "other", task: "t3", habit: "shop" },
    { day: "d", step: step("Stretch out", "g2") }, // waved away
    { day: "d", step: step("Back again", "g3") }, // waved away, then on offer again
  ];
  const got = dealtOn("d", dealt, [{ id: "t1" }, { id: "t2" }, { id: "t3" }], [{ id: "s-g3" }]);
  assert.deepEqual([...got.took], ["t1", "t2"]);
  assert.deepEqual(got.held.map((s) => s.title), ["Warm up", "Stretch out"]);
  assert.deepEqual([...got.habits], ["run"]);
  // a step waved away and then taken is one step, not two
  const twice = dealtOn("d", [{ day: "d", step: s1 }, { day: "d", task: "t1", step: s1 }], [{ id: "t1" }], []);
  assert.equal(twice.held.length, 1);
});
