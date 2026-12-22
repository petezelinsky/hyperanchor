// The agent (src/lib/agent*.ts): what it reads out of a person's history, what it lets through of Claude's answer, and
// how it reads that answer while it is being written. Run with `npm test`.
import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
process.env.ANTHROPIC_API_KEY = "test";
const { parseWish, roomOn, MORE_MAX, OPS_MAX } = await import("../src/lib/agent.ts");
const { asksOnly, busyDay, keepsDoing, knownFor, likeWish, topicsOf, usualWeek, dayKey } = await import("../src/lib/agentHistory.ts");
const { checker, plan, planEstimate, reader } = await import("../src/lib/agentPlan.ts");
const { readWish } = await import("../src/lib/agentWords.ts");
const { dayNumber } = await import("../src/lib/suggest.ts");

const TODAY = "2026-12-21"; // a Monday
/** The day `n` days from today. */
const day = (n) => dayKey(dayNumber(TODAY) + n);
let serial = 0;
const uuid = () => `00000000-0000-4000-8000-${String(++serial).padStart(12, "0")}`;
/** A task `n` days from today, done unless said otherwise. */
const t = (title, n, o = {}) => ({ id: uuid(), title, date: day(n), done: n <= 0, size: null, by: null, goalId: null, ...o });
/** The same thing on each of these days. */
const each = (title, days, o) => days.map((n) => t(title, n, o));
const weeks = (n, of = 6) => Array.from({ length: of }, (_, i) => n - 7 * i);
const wish = (words, o = {}) => ({ words, today: TODAY, time: "09:00", weekStart: 1, before: [], ...o });
const byDate = (list) => [...list].sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
const history = (past, o = {}) => ({
  notes: "",
  past: byDate(past),
  goals: [],
  steps: [],
  count: { total: past.length, done: past.filter((x) => x.done).length, since: past.length ? byDate(past)[0].date : null },
  ...o,
});
const AHEAD = Array.from({ length: 14 }, (_, i) => day(i));
const dueOf = (past) => Object.fromEntries([...keepsDoing(TODAY, AHEAD, byDate(past)).due].filter(([, titles]) => titles.length));
const section = (text, name) => text.match(new RegExp(`<${name}>\\n([\\s\\S]*?)\\n</${name}>`))?.[1].split("\n") ?? null;
/** The days ahead on the page, one line each, without the names of the weeks they are under. */
const aheadOf = (text) => section(text, "days_ahead").filter((l) => /^\w{3} \d{4}/.test(l));

// ── What it is asked ──

test("a wish is taken as sent, and turned away when it isn't one", () => {
  const now = new Date(`${TODAY}T08:00:00Z`);
  const ok = parseWish({ words: "  Plan\r\ntomorrow ", today: TODAY, time: "09:05", weekStart: 0 }, now);
  assert.deepEqual(ok, { wish: { words: "Plan\ntomorrow", today: TODAY, time: "09:05", weekStart: 0, before: [] } });
  assert.equal(parseWish({ words: "x", today: day(1) }, now).wish.time, null);
  const id = uuid();
  const earlier = { words: "Plan it", said: "", added: [id], moved: [{ id, from: day(-1) }] };
  assert.deepEqual(parseWish({ words: "x", today: TODAY, before: [earlier] }, now).wish.before, [earlier]);
  // with a day set by hand: from today on, and a number that makes sense
  for (const fill of [{ day: TODAY, more: 1 }, { day: day(30), more: MORE_MAX }]) assert.deepEqual(parseWish({ words: "x", today: TODAY, fill }, now).wish.fill, fill);
  assert.ok(!("fill" in ok.wish));
  for (const bad of [
    null,
    { words: "", today: TODAY },
    { words: "x".repeat(2001), today: TODAY },
    { words: "x", today: day(3) },
    { words: "x", today: "tomorrow" },
    { words: "x", today: TODAY, time: "9:05" },
    { words: "x", today: TODAY, before: [earlier, earlier, earlier, earlier] },
    { words: "x", today: TODAY, before: [{ ...earlier, added: ["1"] }] },
    { words: "x", today: TODAY, before: [{ ...earlier, moved: [{ id, from: "Monday" }] }] },
    { words: "x", today: TODAY, fill: null },
    { words: "x", today: TODAY, fill: { day: day(-1), more: 3 } },
    { words: "x", today: TODAY, fill: { day: day(400), more: 3 } },
    ...[0, MORE_MAX + 1, 1.5, "3", undefined].map((more) => ({ words: "x", today: TODAY, fill: { day: day(1), more } })),
  ])
    assert.ok("error" in parseWish(bad, now), JSON.stringify(bad)?.slice(0, 60));
});

// ── What it knows ──

test("a day usually holds the middle of that weekday's last ones; any day's, when there are too few", () => {
  const past = [...weeks(-7, 5).flatMap((n) => [t("a", n), t("b", n), t("c", n)]), ...weeks(-6, 5).map((n) => t("d", n))];
  const usual = usualWeek(TODAY, past);
  assert.equal(usual[1], 3); // Mondays
  assert.equal(usual[2], 1); // Tuesdays
  assert.equal(usual[3], 2); // Wednesdays: none yet, so what any day holds
  assert.equal(usualWeek(TODAY, [t("a", -1)])[1], null);
  // on some Mondays a whole project was written down: no middle to go by, so what any day holds
  const uneven = [3, 9, 1, 14, 2, 20].flatMap((n, i) => Array.from({ length: n }, (_, k) => t(`x${k}`, -7 - 7 * i)));
  assert.equal(usualWeek(TODAY, [...uneven, ...weeks(-5).flatMap((n) => [t("a", n), t("b", n)])])[1], 2);
});

test("a weekday they leave empty is told from one there is too little of", () => {
  const working = weeks(-7, 10).flatMap((mon) => [0, 1, 2, 3, 4].flatMap((k) => [t("a", mon + k), t("b", mon + k), t("c", mon + k)]));
  assert.deepEqual(usualWeek(TODAY, working), [0, 3, 3, 3, 3, 3, 0]);
  const ahead = aheadOf(knownFor(wish("Plan the week"), history(working)).text);
  // (named by itself, it gets a few all the same)
  assert.equal(ahead[5], `Sat ${day(5)} (usually nothing, plan 3, more 4, light 1): nothing yet`);
  // for someone newer, a few weeks of working days tell the weekend, too
  assert.deepEqual(usualWeek(TODAY, working.filter((x) => x.date >= day(-21))), [0, 3, 3, 3, 3, 3, 0]);
  // someone with a gym on Tuesdays and whatever else on any day has no days off to keep free
  assert.deepEqual(usualWeek(TODAY, [...each("Gym", weeks(-6, 9)), t("x", -3), t("y", -12), t("z", -24), t("w", -9)]), [1, 1, 1, 1, 1, 1, 1]);
});

test("what they do on some weekdays is due on those, and not on the days between", () => {
  const gym = [...weeks(-7), ...weeks(-5), ...weeks(-3)]; // Mondays, Wednesdays, Fridays
  const { keeps, due } = keepsDoing(TODAY, AHEAD, byDate(each("Gym", gym)));
  assert.deepEqual(AHEAD.filter((d) => due.get(d).length), [day(0), day(2), day(4), day(7), day(9), day(11)]);
  assert.deepEqual(keeps, [{ title: "Gym", times: 18, rhythm: "on Mondays, Wednesdays, Fridays", last: day(-3) }]);
});

test("an everyday thing is due every day, a monthly one on its day, one of every few days in its own step", () => {
  assert.equal(Object.keys(dueOf(each("Push-ups", Array.from({ length: 30 }, (_, i) => -1 - i)))).length, 14);
  // the 1st of each month
  const rent = ["2026-10-01", "2026-11-01", "2026-12-01"].map((date) => ({ ...t("Pay the rent", 0), date }));
  assert.deepEqual(dueOf(rent), { "2027-01-01": ["Pay the rent"] });
  assert.deepEqual(Object.keys(dueOf(each("Water the plants", [-31, -21, -11, -1]))), [day(9)]);
});

test("something new, on most days since it began, is an everyday thing, or one of the working days", () => {
  const { keeps, due } = keepsDoing(TODAY, AHEAD, byDate([...each("Stretch", [-1, -2, -3, -5]), ...each("Standup", [-3, -4, -5, -6, -7, -10, -11])]));
  assert.deepEqual(Object.fromEntries(keeps.map((k) => [k.title, k.rhythm])), { Standup: "on working days", Stretch: "every day" });
  assert.deepEqual(due.get(day(5)), ["Stretch"]); // a Saturday
});

test("every other week isn't every week", () => {
  const cleaning = each("Clean the flat", [-2, -16, -30, -44]);
  assert.deepEqual(Object.keys(dueOf(cleaning)), [day(12)]);
  assert.equal(keepsDoing(TODAY, AHEAD, byDate(cleaning)).keeps[0].rhythm, "every 14 days or so");
});

test("every other day and every third week go by their own step, not by the days of the week", () => {
  const { keeps, due } = keepsDoing(TODAY, AHEAD, byDate(each("Push-ups", Array.from({ length: 20 }, (_, i) => -1 - 2 * i))));
  assert.equal(keeps[0].rhythm, "every 2 days or so");
  assert.deepEqual(AHEAD.filter((d) => due.get(d).length), [1, 3, 5, 7, 9, 11, 13].map(day));
  // (with a life going on around it)
  const shop = dueOf([...each("Big shop", [-9, -30, -51, -72]), ...each("Call Ann", weeks(-4, 11))]);
  assert.deepEqual(Object.keys(shop).filter((d) => shop[d].includes("Big shop")), [day(12)]);
});

test("a month between two things says something only when it was the same date", () => {
  const twice = (...dates) => dueOf(dates.map((date) => ({ ...t("Change the filter", 0), date })));
  assert.deepEqual(twice("2026-10-28", "2026-11-28"), { "2026-12-28": ["Change the filter"] });
  assert.deepEqual(twice("2026-10-28", "2026-11-27"), {});
  // a few days late, it is due at once
  assert.deepEqual(twice("2026-10-18", "2026-11-18"), { [TODAY]: ["Change the filter"] });
});

test("a weekly thing done a day early isn't due again on its day", () => {
  assert.deepEqual(Object.keys(dueOf([...each("Yoga", weeks(-6)), t("Yoga", 0)])), [day(8)]);
});

test("a day has all of a thing that comes several times, each weekday in its own words", () => {
  const lately = Array.from({ length: 10 }, (_, i) => -1 - i);
  assert.deepEqual(dueOf([...each("Pills 9:00", lately), ...each("Pills 21:00", lately)])[day(3)], ["Pills 9:00", "Pills 21:00"]);
  const yoga = dueOf([...each("Yoga 18:00", weeks(-6)), ...each("Yoga 10:00", weeks(-2))]);
  assert.deepEqual([yoga[day(1)], yoga[day(5)]], [["Yoga 18:00"], ["Yoga 10:00"]]);
  const twice = [-4, -3, -2, -1].flatMap((n) => [t(`${41 + 2 * n} push-ups`, n), t(`${42 + 2 * n} push-ups`, n)]);
  assert.deepEqual(Object.values(dueOf(twice)).slice(0, 2), [["41 push-ups", "42 push-ups"], ["43 push-ups", "44 push-ups"]]);
});

test("a title with the date of its day comes with the date of the next", () => {
  const journal = dueOf([t("Journal 18.12", -3), t("Journal 19.12", -2), t("Journal 20.12", -1), t("Journal 17.12", -4)]);
  assert.deepEqual([journal[TODAY], journal[day(11)]], [["Journal 21.12"], ["Journal 01.01"]]);
  assert.deepEqual(dueOf([t("Report for December 4", -17), t("Report for December 11", -10), t("Report for December 18", -3)]), {
    [day(4)]: ["Report for December 25"],
    [day(11)]: ["Report for January 1"],
  });
});

test("after some weeks away the usual week is still theirs; what was let go of while life went on is not", () => {
  const was = [...each("Gym", weeks(-6, 20)), ...each("Weekly report", weeks(-3, 20)), ...each("Read", Array.from({ length: 140 }, (_, i) => -1 - i))];
  for (const away of [17, 60]) {
    const back = dueOf([...was.filter((x) => x.date < day(-away)), t("Flight home", -2)]);
    assert.deepEqual(back[day(1)], ["Read", "Gym"], `${away} days away`);
    assert.deepEqual(back[day(4)], ["Read", "Weekly report"]);
    assert.deepEqual(back[day(2)], ["Read"]);
  }
  // half a year on, they start anew
  assert.deepEqual(dueOf(was.filter((x) => x.date < day(-120)).map((x) => ({ ...x, date: dayKey(dayNumber(x.date) - 60) }))), {});
  assert.deepEqual(dueOf([...each("Swim", weeks(-21)), t("Dentist", -3), t("Buy a lamp", -10), t("Fix the door", -17)]), {});
  // fewer things for months are a quieter life, not time away
  const busy = Array.from({ length: 20 }, (_, w) => Array.from({ length: 10 }, (_, i) => t(`Errand ${"abcdefghij"[i]}${"klmnopqrstuvwxyzabcd"[w]}`, -77 - 7 * w - (i % 7)))).flat();
  assert.deepEqual(dueOf([...busy, ...each("Swim", weeks(-78, 20)), ...Array.from({ length: 11 }, (_, w) => t(`Call ${"abcdefghijk"[w]}nn`, -3 - 7 * w))]), {});
});

test("what is counted is one thing however it was put, and its number goes on", () => {
  const { keeps } = keepsDoing(TODAY, AHEAD, byDate([t("Push-ups: 37", -4), t("Push-ups: 38", -3), t("39 push-ups in a row", -2), t("Push-ups: 40", -1)]));
  assert.deepEqual(keeps, [{ title: "Push-ups: 40", times: 4, rhythm: "every day", last: day(-1), grows: ["37", "38", "39", "40"] }]);
  // up and down isn't going on
  assert.equal(keepsDoing(TODAY, AHEAD, byDate([t("Run 5 km", -15), t("Run 7 km", -8), t("Run 6 km", -1)])).keeps[0].grows, undefined);
  const { text } = knownFor(wish("Plan tomorrow"), history([t("Read chapter 1", -21), t("Read chapter 2", -14), t("Read chapter 3", -7)]));
  assert.match(text, /- Read chapter 3: 3 times, on Mondays, last Mon \S+; its number, one time after another: 1, 2, 3/);
});

test("what grows comes with the number of the day; not by a step that changes, nor past one not done", () => {
  const due = (past, o) => aheadOf(knownFor(wish("Plan the week", o), history(past)).text).slice(1, 4).map((l) => l.match(/not there yet: (.*)$/)?.[1]);
  const upTo = (n, o) => [n - 3, n - 2, n - 1, n].map((k, i) => t(`${k} push-ups`, i - 4, o));
  assert.deepEqual(due([...upTo(40), t("Tea", 0)]), ["42 push-ups", "43 push-ups", "44 push-ups"]);
  // in the evening, with none today, today's is tomorrow's
  assert.equal(due(upTo(40), { time: "21:00" })[0], "41 push-ups");
  assert.equal(due([...upTo(40), t("41 push-ups", 0)], { time: "21:00" })[0], "42 push-ups");
  // one is planned already: on from there
  assert.deepEqual(due([...upTo(40), t("Tea", 0), t("45 push-ups", 1)]), [undefined, "46 push-ups", "47 push-ups"]);
  // yesterday's wasn't done: the same number again
  assert.equal(due([...upTo(40).map((x) => ({ ...x, date: dayKey(dayNumber(x.date) - 1) })), t("41 push-ups", -1, { done: false }), t("41 push-ups", 0, { done: false })])[0], "42 push-ups");
  assert.equal(due([t("30 push-ups", -4), t("35 push-ups", -3), t("37 push-ups", -2), t("40 push-ups", -1)])[0], "40 push-ups");
});

test("two kinds of a thing are two things, though their words overlap", () => {
  const { keeps } = keepsDoing(TODAY, AHEAD, byDate([5, 6, 7, 8].flatMap((n, i) => [t(`Run ${n} km`, -27 + 7 * i), t(`Long run ${n + 7} km`, -23 + 7 * i)])));
  assert.deepEqual(keeps.map((k) => [k.title, k.times]).sort(), [["Long run 15 km", 4], ["Run 8 km", 4]]);
});

test("a count that has its end stops there; any number in a title may be the one that grows", () => {
  const next = (...titles) => [...keepsDoing(TODAY, AHEAD, byDate(titles.map((title, i) => t(title, i - titles.length)))).due].map(([, on]) => on[0]);
  assert.deepEqual(next("Day 26 of 30", "Day 27 of 30", "Day 28 of 30", "Day 29 of 30").slice(0, 3), ["Day 30 of 30", undefined, undefined]);
  assert.deepEqual(next("Smoke 5 a day", "Smoke 4 a day", "Smoke 3 a day", "Smoke 2 a day").slice(0, 3), ["Smoke 1 a day", undefined, undefined]);
  assert.deepEqual(next("Read pages 1–20", "Read pages 21–40", "Read pages 41–60", "Read pages 61–80").slice(0, 2), ["Read pages 81–100", "Read pages 101–120"]);
  assert.equal(next("3 sets of 10 squats", "3 sets of 11 squats", "3 sets of 12 squats", "3 sets of 13 squats")[0], "3 sets of 14 squats");
});

test("the next number goes into the title the way it is written there", () => {
  const next = (...titles) => [...keepsDoing(TODAY, AHEAD, byDate(titles.map((title, i) => t(title, i - titles.length)))).due].map(([, on]) => on[0]);
  // (the Russian "times" goes by the number)
  assert.deepEqual(next("Присесть 37 раз", "Присесть 38 раз", "Присесть 39 раз", "Присесть 40 раз").slice(0, 6).map((x) => x.slice(9)), ["41 раз", "42 раза", "43 раза", "44 раза", "45 раз", "46 раз"]);
  assert.equal(next("Подтянуться 8 раз", "Подтянуться 9 раз", "Подтянуться 10 раз", "Подтянуться 11 раз")[0], "Подтянуться 12 раз");
  assert.deepEqual(next("Bieg 6 km", "Bieg 6,5 km", "Bieg 7 km", "Bieg 7,5 km").slice(0, 2), ["Bieg 8 km", "Bieg 8,5 km"]);
  assert.equal(next("Walk 7,000 steps", "Walk 8,000 steps", "Walk 9,000 steps", "Walk 10,000 steps")[0], "Walk 11,000 steps");
});

test("a rhythm that is over isn't due; nor is what they put down and seldom do, or have on the day", () => {
  assert.deepEqual(dueOf(each("Read", weeks(-7), { done: false })), {});
  // on its day already, or moved a day on from it
  assert.deepEqual(Object.keys(dueOf([...each("Yoga", weeks(-6)), t("Yoga", 1)])), [day(8)]);
  assert.deepEqual(Object.keys(dueOf([...each("Yoga", weeks(-6)), t("yoga", 2)])), [day(8)]);
});

test("the latest words are the ones it goes by", () => {
  assert.deepEqual(dueOf([...each("Run 5 km", weeks(-9)), t("Run 7 km", -2)]), { [day(5)]: ["Run 7 km"], [day(12)]: ["Run 7 km"] });
});

test("the words of asking aren't what a day is about", () => {
  assert.deepEqual(topicsOf("Слушай, сгенерируй мне задачи на пятницу"), []);
  assert.deepEqual(topicsOf("Plan tomorrow, a light day please"), []);
  assert.deepEqual(topicsOf("Zaplanuj mi czwartek"), []);
  const past = [t("Купить билеты в Лиссабон", -200), t("Тренировка ног", -100), t("Лиссабон: выбрать отель", -90)];
  assert.deepEqual(likeWish("спланируй поездку в Лиссабоне", past).map((x) => x.title), ["Лиссабон: выбрать отель", "Купить билеты в Лиссабон"]);
});

test("the page: each day with what it holds and what is due, the open tasks numbered", () => {
  const goal = { id: uuid(), title: "Run a half marathon", note: "", due: "2027-04-18", dueKind: "day" };
  const known = knownFor(
    wish("Plan tomorrow"),
    history(
      [
        ...each("Gym", weeks(-6)),
        ...each("Long run", weeks(-2), { goalId: goal.id }),
        t("Slides for the demo", 1, { size: 3 }),
        t("Coffee with Ann", 0),
        t("Call the bank", -5, { done: false }),
        t("Gym", -9, { done: false }),
      ],
      { goals: [goal], notes: "No calls before ten" },
    ),
  );
  const ahead = aheadOf(known.text);
  assert.equal(ahead[0], `Mon ${TODAY} (today, usually 1, has as many, plan 2, more 4, light 1): done already: Coffee with Ann`);
  // (the wish only asks for a plan: what stands there has no number to touch it by)
  assert.equal(ahead[1], `Tue ${day(1)} (tomorrow, usually 1, has as many, plan 2, more 4, light 1): Slides for the demo (L) | due, not there yet: Gym`);
  assert.equal(ahead[2], `Wed ${day(2)} (usually 1, plan 2, more 4, light 1): nothing yet`);
  // left open: once each, and not what was done since
  assert.deepEqual(section(known.text, "open_from_earlier_days"), [`[1] Call the bank, since Wed ${day(-5)}`]);
  assert.deepEqual(section(known.text, "goals"), [
    `1. Run a half marathon (by 2027-04-18); 6 steps done, the latest: Long run (${day(-2)}), Long run (${day(-9)}), Long run (${day(-16)})`,
  ]);
  assert.deepEqual(section(known.text, "told_you_to_remember"), ["No calls before ten"]);
  assert.deepEqual(section(known.text, "request"), ["Plan tomorrow"]);
  assert.deepEqual(known.tasks.map((x) => x.title), ["Call the bank"]);
  assert.equal(section(known.text, "just_before"), null);
});

test("no day is ever full: asked for more, there is more", () => {
  for (const have of [0, 1, 5, 12, 40])
    for (const often of [null, 0, 1, 6, 15])
      for (const busy of [0, 3, 12, 60]) {
        const { plan, more, light } = roomOn(have, often, busy);
        assert.ok(more >= 4 && more <= MORE_MAX && plan >= (often === 1 ? 2 : 3) && plan <= MORE_MAX && light >= 1 && light <= plan && plan <= more, JSON.stringify({ have, often, busy, plan, more, light }));
      }
  // a plan makes it a usual day of theirs; "more", as busy a one as they have had
  assert.deepEqual([roomOn(0, 6, 12), roomOn(4, 6, 12), roomOn(6, 6, 12), roomOn(12, 6, 12)], [
    { plan: 6, more: 12, light: 3 },
    { plan: 3, more: 8, light: 1 },
    { plan: 3, more: 6, light: 1 },
    { plan: 3, more: 4, light: 1 },
  ]);
  assert.deepEqual([roomOn(0, null, 0), roomOn(0, 0, 0)], [{ plan: 4, more: 7, light: 2 }, { plan: 3, more: 4, light: 1 }]);
  // (what is left of an evening is short)
  assert.deepEqual([roomOn(0, 6, 12, true), roomOn(9, 6, 12, true)], Array(2).fill({ plan: 2, more: 4, light: 1 }));
});

test("a busy day of theirs is the one but the busiest of late", () => {
  const list = (per) => per.flatMap(([n, many]) => Array.from({ length: many }, (_, i) => t(`x${i}`, n)));
  assert.equal(busyDay(TODAY, list([[-1, 3], [-2, 5], [-3, 4], [-4, 11], [-5, 9], [-6, 2]])), 9);
  // what they had long ago, or have ahead, isn't it; nor is there one with only a few days to go by
  assert.equal(busyDay(TODAY, list([[-1, 3], [-2, 5], [-3, 4], [-4, 6], [-5, 2], [-200, 30], [-201, 30], [0, 20], [3, 20]])), 5);
  assert.equal(busyDay(TODAY, list([[-1, 3], [-2, 5], [-3, 4]])), 0);
});

test("how many more a day takes, for a plan, for a full or a light one; and how many such days one plan holds", () => {
  /** Someone with `many` tasks a day for the last eight weeks, and these on the days ahead. */
  const page = (many, ...ahead) => {
    const past = Array.from({ length: 56 }, (_, d) => Array.from({ length: many }, (_, i) => t(`Thing ${"abcdefgh"[i]}`, d - 56))).flat();
    const { text } = knownFor(wish("Plan next week"), history([...past, ...ahead]));
    return { of: aheadOf(text).map((l) => l.match(/\((.*?)\)/)[1]), holds: Number(text.match(/One plan holds up to (\d+) days/)[1]) };
  };
  const six = page(6, t("Slides", 1), t("Dentist", 1), t("Lunch", 2), ...Array.from({ length: 6 }, (_, i) => t(`Errand ${i}`, 3)), ...["One", "Two", "Three", "Four"].map((x) => t(x, 4)));
  assert.deepEqual(six.of.slice(0, 5), ["today, usually 6, plan 6, more 9, light 3", "tomorrow, usually 6, plan 4, more 7, light 1", "usually 6, plan 5, more 8, light 2", "usually 6, has as many, plan 3, more 4, light 1", "usually 6, plan 3, more 5, light 1"]);
  assert.equal(six.holds, 15);
  assert.equal(page(2).holds, 45);
  assert.equal(page(1).of[2], "usually 1, plan 2, more 4, light 1");
  assert.equal(page(1).holds, 62);
});

test("in the evening today is nearly over, unless it is asked for", () => {
  const past = Array.from({ length: 56 }, (_, d) => ["a", "b", "c", "d"].map((x) => t(`Thing ${x}`, d - 56))).flat();
  const today = (words, time) => aheadOf(knownFor(wish(words, { time }), history([...past, t("Tea", 0)])).text)[0];
  assert.equal(today("Plan the rest of the week", "17:59"), `Mon ${TODAY} (today, usually 4, plan 3, more 6, light 1): done already: Tea | due, not there yet: Thing a; Thing b; Thing c; Thing d`);
  assert.equal(today("Plan the rest of the week", "18:00"), `Mon ${TODAY} (today, usually 4, nearly over): done already: Tea`);
  for (const words of ["What can I still do today?", "Plan the evening", "Спланируй вечер"]) assert.match(today(words, "20:30"), /\(today, usually 4, plan 2, more 4, light 1\).* \| due, not there yet: /);
  // (the evening of another day is that day's)
  assert.match(today("Plan tomorrow evening", "20:30"), /nearly over/);
});

test("the days stand under their weeks, as the person calls them", () => {
  /** What is on the page, day by day, for someone who opens it on this day. */
  const weeksOf = (today, weekStart) =>
    section(knownFor(wish("Plan next week", { today, weekStart }), history([t("Tea", -1)])).text, "days_ahead").map((l) => (/^\w{3} \d{4}/.test(l) ? l.slice(0, 14) : l));
  const monday = weeksOf(TODAY, 1);
  assert.deepEqual([monday[0], monday[1], monday[7], monday[8], monday[9], monday[15]], ["This week:", `Mon ${TODAY}`, `Sun ${day(6)}`, "Next week:", `Mon ${day(7)}`, `Sun ${day(13)}`]);
  assert.equal(monday.length, 18);
  assert.match(monday[16], new RegExp(`^The weeks after next week: Mon ${day(14)} to Sun ${day(20)}, `));
  // from a Friday: three days are left of this week, and four of the shown ones come after the next
  const friday = weeksOf(day(4), 1);
  assert.deepEqual([friday[1], friday[3], friday[4], friday[5], friday[11], friday[12], friday[13], friday[16]], [`Fri ${day(4)}`, `Sun ${day(6)}`, "Next week:", `Mon ${day(7)}`, `Sun ${day(13)}`, "The week after next:", `Mon ${day(14)}`, `Thu ${day(17)}`]);
  // on a Sunday the next week begins tomorrow; unless theirs begins today
  assert.deepEqual(weeksOf(day(6), 1).slice(0, 4), ["This week:", `Sun ${day(6)}`, "Next week:", `Mon ${day(7)}`]);
  assert.deepEqual(weeksOf(day(6), 0).slice(7, 10), [`Sat ${day(12)}`, "Next week:", `Sun ${day(13)}`]);
});

test("what stands ahead can be touched only when the wish may be about it", async () => {
  const slides = t("Slides", 1);
  const walk = t("Walk", 1);
  const goal = { id: uuid(), title: "Give the talk", note: "", due: null, dueKind: null };
  const past = [t("Tea", 0), slides, walk, t("Rehearse", 30, { goalId: goal.id })];
  const page = (words, before = []) => knownFor(wish(words, { before }), history(past, { goals: [goal] }));
  assert.deepEqual(page("Plan the rest of the week").tasks, []);
  assert.deepEqual(section(page("Plan next week").text, "goals"), [`1. Give the talk (no deadline); no steps done yet; open steps: Rehearse (${day(30)})`]);
  assert.deepEqual(page("Make tomorrow lighter").tasks.map((x) => x.title), ["Slides", "Walk", "Rehearse"]);
  assert.deepEqual(page("Move the slides to Friday").tasks.length, 3);
  // what it put there itself is still its own to change
  assert.deepEqual(page("Plan tomorrow", [{ words: "Plan it", said: "", added: [walk.id], moved: [] }]).tasks.map((x) => x.title), ["Walk"]);

  // the day alone answers what it asked of a wish that was about them
  assert.deepEqual(page("Friday").tasks, []);
  const answers = (words, said) => page("Friday", [{ words, said, added: [], moved: [] }]).tasks.length;
  assert.deepEqual([answers("Move the slides", "To which day?"), answers("Move the slides", "Moved."), answers("Plan a day", "Which one?")], [3, 0, 0]);

  // the words the page puts for a day set by hand, in every language
  const [{ ru }, { pl }, { be }] = await Promise.all(["ru", "pl", "be"].map((of) => import(`../src/lib/locales/${of}.ts`)));
  const names = { en: ["today", "tomorrow", "Friday", "Friday, January 1"], ru: ["сегодня", "среду", "пятницу, 1 января"], pl: ["jutro", "środę", "piątek, 1 stycznia"], be: ["заўтра", "сераду", "пятніцу, 1 студзеня"] };
  for (const [lang, words] of Object.entries({ en: null, ru, pl, be }))
    for (const key of ["{n} task for {day}", "{n} more task for {day}"])
      for (const form of words ? words[key] : [key, key.replace("task", "tasks")])
        for (const name of names[lang]) assert.ok(asksOnly(form.replace("{n}", "3").replace("{day}", name)), form.replace("{day}", name));
});

test("a day set by hand stands with the words, and is the one that gets the tasks, that many", () => {
  const fill = { day: day(2), more: 3 };
  const page = known([t("Slides", 1), t("Lunch", 2)], {}, { words: "for the talk", fill });
  assert.deepEqual(section(page.text, "request"), ["for the talk", `[Set by hand: 3 new tasks, on Wed ${day(2)}]`]);
  assert.match(known([], {}, { fill: { day: day(1), more: 1 } }).text, /\[Set by hand: 1 new task, on Tue /);
  assert.ok(!known([t("Slides", 1)]).text.includes("Set by hand"));
  // whatever day and number the answer names
  const check = checker(page, "");
  check("day", day(5));
  assert.deepEqual(check("count", 9), { type: "day", day: day(2), count: 3 });
  const got = ["One", "Two", "lunch!", "Three", "Four"].map((title) => check("put", { goal: 0, title, size: "S" })?.task.date ?? null);
  assert.deepEqual(got, [day(2), day(2), null, day(2), null]);
  // (asked for this evening by hand, today isn't over)
  const tonight = knownFor(wish("x", { time: "21:00", fill: { day: TODAY, more: 2 } }), history([t("Tea", 0)]));
  assert.ok(!tonight.text.includes("nearly over"));
});

test("a wish that only names days is told from one about what stands on them", () => {
  const only = [
    ...["Plan Friday", "Plan January", "Plan the rest of today", "Plan Monday to Friday", "Plan from Monday to Friday", "Plan today, tomorrow and Friday", "Tasks for Friday", "Give me tasks for tomorrow", "Plan this week and next week", "Plan the day after tomorrow"],
    ...["Слушай, сгенерируй мне задачи на завтра", "распланируй мне следующую неделю", "Остаток недели", "Задачи на завтра и пятницу", "Распланируй с понедельника по пятницу", "Спланируй сегодня вечер", "Спланируй выходные", "Распиши мне день", "Составь план на неделю", "распланируй мне январь"],
    ...["Zaplanuj mi czwartek i piątek", "Zaplanuj mi od poniedziałku do piątku", "Zaplanuj resztę tygodnia", "Zadania na piątek i sobotę", "Zaplanuj mi styczeń", "Zaplanuj wrzesień", "Складзі план на заўтра", "Сплануй рэшту тыдня", "Сплануй снежань"],
  ];
  const about = [
    ...["Friday instead", "Clear tomorrow", "Today's tasks tomorrow", "The rest tomorrow", "Rest of today to tomorrow", "Friday's tasks on Saturday", "No tasks tomorrow", "Tomorrow 3 tasks at most", "Swap tomorrow and Friday", "Tomorrow to Friday"],
    ...["Полегче", "всё на завтра", "без зала", "Лучше в пятницу", "Сегодняшнее на завтра", "Сегодняшние задачи на завтра", "Остальное на завтра", "Что осталось сегодня на завтра", "Задачи с пятницы на субботу", "Дела понедельника на вторник", "Завтра без задач", "Завтра не больше 3 задач", "Перенеси созвон на пятницу", "созвон с Мартой завтра"],
    ...["Lżej", "Resztę na jutro", "Dzisiejsze zadania na jutro", "Nic na jutro", "Zadania na jutro zrób w piątek", "Рэшта на заўтра", "Сённяшнія задачы на заўтра"],
  ];
  assert.deepEqual(only.filter((words) => !asksOnly(words)), []);
  assert.deepEqual(about.filter(asksOnly), []);
});

test("open tasks that differ by a number are different ones; a thing done since isn't open", () => {
  const { text } = knownFor(
    wish("Bring everything I left open"),
    history([t("Pay invoice 1041", -9, { done: false }), t("Pay invoice 1042", -8, { done: false }), t("Pay invoice 1043", -7), t("Water", -6, { done: false }), t("water!", -5)]),
  );
  assert.deepEqual(section(text, "open_from_earlier_days"), [`[1] Pay invoice 1042, since Sun ${day(-8)}`, `[2] Pay invoice 1041, since Sat ${day(-9)}`]);
  // nor is one that stands on a day ahead
  assert.equal(section(knownFor(wish("Plan tomorrow"), history([t("Water", -6, { done: false }), t("water!", 3)])).text, "open_from_earlier_days"), null);
});

test("far ahead, day by day, each with its number; and how many more there are", () => {
  const far = [t("Dentist", 20), t("Pack", 20, { size: 1 }), t("Flight", 21)];
  assert.deepEqual(section(knownFor(wish("lighter in January"), history(far)).text, "further_ahead"), [
    `Sun ${day(20)}: [1] Dentist; [2] Pack (S)`,
    `Mon ${day(21)}: [3] Flight`,
  ]);
  const many = Array.from({ length: 100 }, (_, i) => t(`Thing ${i}`, 20 + i));
  assert.equal(section(knownFor(wish("lighter in January"), history(many)).text, "further_ahead").at(-1), `and 20 more, up to ${["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][new Date(`${day(119)}T00:00Z`).getUTCDay()]} ${day(119)}`);
});

test("every goal is named, the first eight in full, and all can take a step", () => {
  const goals = Array.from({ length: 11 }, (_, i) => ({ id: uuid(), title: `Goal ${String.fromCharCode(65 + i)}`, note: "why", due: null, dueKind: null }));
  const k = knownFor(wish("A step for goal K on Friday"), history([t("Coffee", -1)], { goals }));
  const lines = section(k.text, "goals");
  assert.equal(lines.length, 11);
  assert.equal(lines[7], "8. Goal H (no deadline); their note: why; no steps done yet");
  assert.equal(lines[10], "11. Goal K (no deadline)");
  assert.equal(put(checker(k, ""), day(4), { title: "Scales", size: "S", goal: 11 }).task.goalId, goals[10].id);
});

test("someone new: an honest page, with no empty parts", () => {
  const { text } = knownFor(wish("Plan my day"), history([]));
  assert.match(text, /They have written no tasks here yet\./);
  assert.equal(aheadOf(text).length, 14);
  for (const name of ["keeps_doing", "goals", "last_days", "open_from_earlier_days"]) assert.equal(section(text, name), null);
});

test("a wish after another: what was added and moved, by number, and where from", () => {
  const added = t("Gym", 1);
  const moved = t("Call the bank", 1);
  const gone = uuid();
  const before = [{ words: "Plan tomorrow", said: "The gym, as usual.", added: [added.id, gone], moved: [{ id: moved.id, from: day(-5) }] }];
  const known = knownFor(wish("lighter", { before }), history([added, moved]));
  assert.deepEqual(section(known.text, "just_before"), [
    "They asked: “Plan tomorrow”",
    "You said: “The gym, as usual.”",
    "You added [1]",
    `You moved [2] from Wed ${day(-5)}`,
  ]);
  assert.equal(known.from.get(moved.id), day(-5));
});

// ── What the page reads out of a wish by itself, while it is written ──

/** Days from today (a Monday), and how many: "7..13" is a stretch of them. */
const readAs = (words, o = {}) => {
  const { days, ask } = readWish(words, { today: TODAY, weekStart: 1, late: false, last: [], ...o });
  const n = days.map((d) => dayNumber(d) - dayNumber(TODAY));
  const row = n.length > 2 && n.at(-1) - n[0] === n.length - 1 ? `${n[0]}..${n.at(-1)}` : n.join(" ");
  return `${row} ${ask}`.trim();
};
const reads = (table, o) => assert.deepEqual(Object.fromEntries(Object.keys(table).map((words) => [words, readAs(words, o)])), table);

test("the days a wish names, in every language", () => {
  reads({
    "Tomorrow": "1 plan", "Tasks for Friday": "4 plan", "the day after tomorrow": "2 plan", "Plan the rest of the week": "0..6 plan", "next week": "7..13 plan", "Friday next week": "11 plan",
    "Next Friday": "11 plan", "Thursday to Saturday": "3..5 plan", "Mon–Wed": "0..2 plan", "until Friday": "0..4 plan", "weekend tasks": "5 6 plan", "the next 3 days": "0..2 plan",
    "накидай задач на завтра": "1 plan", "Слушай, сгенерируй мне, например, задачи на пятницу": "4 plan", "послезавтра": "2 plan", "план на неделю": "0..6 plan", "на следующую неделю": "7..13 plan",
    "до пятницы распиши": "0..4 plan", "с пятницы по понедельник": "4..7 plan", "задачи на выходные": "5 6 plan", "спланируй вечер": "0 plan", "задачи на рабочие дни": "0..4 plan",
    "zaplanuj jutro": "1 plan", "zadania na piątek": "4 plan", "przyszły tydzień": "7..13 plan", "od środy do piątku": "2..4 plan",
    "накідай задач на заўтра": "1 plan", "задачы на наступны тыдзень": "7..13 plan", "план на сераду": "2 plan",
  });
  // by their dates, and the dates of a stretch
  reads({
    "25 декабря": "4 plan", "на 25-е": "4 plan", "December 25th": "4 plan", "25.12": "4 plan", "25.12.2026": "4 plan", "12/25": "4 plan", "the 1st": "11 plan", "Friday, January 1": "11 plan", "5 stycznia": "15 plan",
    "25-27 декабря": "4..6 plan", "с 25 по 27 декабря": "4..6 plan", "December 25-27": "4..6 plan", "25.12–28.12": "4..7 plan", "план на январь": "11..41 plan",
  });
  // a day named again and again is that day this week and the next; a time far off is no stretch until then
  reads({ "every Monday": "0 7 plan", "по понедельникам зал": "0 7 null", "w piątki": "4 11 plan", "через 2 дня": "null", "in a week": "null" });
});

test("how many tasks a wish asks for", () => {
  reads({
    "добавь ещё 5 задач на завтра": "1 5", "ещё 3 на четверг": "3 3", "5 на завтра": "1 5", "seven tasks for Friday": "4 7", "a couple of tasks for Sunday": "6 2", "dodaj 4 zadania na piątek": "4 4", "яшчэ 3 на пятніцу": "4 3",
    "5-6 задач на завтра": "1 6", "на завтра 1 задачу": "1 1", "add a task for tomorrow: buy bread, milk": "1 1", "задачи на завтра: купить хлеб, позвонить маме": "1 2", "Завтра\n- купить хлеб\n- позвонить маме\n- почта": "1 3",
  });
  // as many as a full day takes, or a light one
  reads({
    "добавь побольше задач на сегодня": "0 more", "Заполни четверг": "3 more", "Можешь добавить побольше задач на завтра?": "1 more", "Hey, can you add more tasks for tomorrow?": "1 more", "więcej zadań na jutro": "1 more",
    "что-нибудь лёгкое на завтра": "1 light", "сделай завтра полегче": "1 light", "next week, a light one": "7..13 light", "zadania na weekend, coś lekkiego": "5 6 light",
  });
  // one number for several days is each day's only when it says so
  reads({ "с четверга по субботу по 4 задачи": "3..5 4", "every day next week, 3 tasks": "7..13 3", "3 tasks a day next week": "7..13 3", "20 задач на неделю": "0..6 null", "3 задачи на завтра и 2 на пятницу": "1 4 null" });
  // the day it goes light is one of them, not all
  reads({ "на следующую неделю, в пятницу полегче": "7..13 null" });
});

test("it says nothing of what it can't tell", () => {
  // about the tasks that are there, or something of its own on a day
  reads({
    "перенеси всё с пятницы на субботу": "4 5 null", "move Friday's tasks to Monday": "0 4 null", "что у меня в пятницу?": "4 null", "What do I have on Friday?": "4 null", "воскресенье без задач": "6 null", "не больше 3 задач на завтра": "1 null",
    "в пятницу позвонить Марте в 10:00": "4 null", "Call Marta on Friday at 10": "4 null", "Write 2 pages tomorrow": "1 null", "в 5 завтра созвон": "1 null",
  });
  // a time it doesn't know is not today
  reads({ "распиши мне всё до нового года": "null", "план на праздники": "null", "задачи на 1.5 часа": "null", "созвон в 10.30": "null", "": "null", "a": "null", "на": "null" });
  // words that begin like a month or a day
  reads({ "list 5 tasks for Friday": "4 5", "You may add 5 tasks for Friday": "4 5", "5 задач про Марту на завтра": "1 5" });
});

test("no day named: today, or tomorrow in the evening, or more of what was just planned", () => {
  reads({ "добавь больше задач": "0 more", "I want more tasks": "0 more", "5 задач по релизу": "0 5", "полегче": "0 light" });
  reads({ "добавь задач": "1 plan", "сегодня": "0 plan", "Plan the evening": "0 plan", "план на неделю": "1..6 plan" }, { late: true });
  reads({ "ещё": "4 more", "ещё 3": "4 3", "a few more": "4 3", "Полегче": "null", "5 задач": "0 5", "накидай на завтра": "1 plan" }, { last: [day(4)] });
  reads({ "ещё": "2..4 2", "ещё 3": "2..4 null" }, { last: [2, 3, 4].map(day) });
  // (on a Saturday "the week" is the one to come, unless they say this one)
  reads({ "план на неделю": "7..13 plan", "до конца недели": "5 6 plan" }, { today: day(5) });
});

test("while a day is being typed it is already that day, and nothing else for a moment", () => {
  for (const [words, from, as] of [["Monday", 3, "0"], ["friday", 3, "4"], ["среда", 2, "2"], ["понедельник", 3, "0"], ["czwartek", 3, "3"], ["25 декабря", 6, "4"]])
    for (let i = from; i <= words.length; i++) assert.equal(readAs(words.slice(0, i)).split(" ")[0], as, words.slice(0, i));
  for (let i = 1; i < "на завтра".length; i++) assert.equal(readAs(`5 задач ${"на завтра".slice(0, i)}`), i < 4 ? "0 5" : "null", String(i));
});

// ── What it lets through ──

// (a wish that says something of what stands there: all of it can be touched)
const known = (past, o = {}, w = {}) => knownFor(wish("Move it around", w), history(past, o));
/** Puts one thing on a day, the way the answer does: the day first. */
const put = (check, day, thing) => (check("day", day), check("put", thing));

test("a new task: its day, its words, a size, the step it takes", () => {
  const goal = { id: uuid(), title: "New site", note: "", due: null, dueKind: null };
  const step = { id: uuid(), goalId: goal.id, title: "Pick three projects", day: day(2) };
  const check = checker(known([t("Coffee", 1), t("Weekly report", -3, { size: 2, by: "me" })], { goals: [goal], steps: [step] }), "");
  assert.deepEqual(put(check, day(1), { title: " Call  the bank. ", size: "S" }), {
    type: "add",
    task: { title: "Call the bank", description: "", date: day(1), size: 1, goalId: null },
  });
  // the person's own size for the same thing comes before the model's
  assert.equal(put(check, day(1), { title: "Weekly report", size: "XS" }).task.size, 2);
  const taken = put(check, day(2), { title: "pick three projects", size: "M", goal: 1 });
  assert.equal(taken.stepId, step.id);
  assert.equal(taken.task.goalId, goal.id);
  // …once
  assert.equal(put(check, day(3), { title: "Pick three projects", size: "M" }).stepId, undefined);
  // not twice on a day, not in the past, not on no day at all
  assert.equal(put(check, day(1), { title: "coffee!", size: "S" }), null);
  assert.equal(put(check, day(1), { title: "Call the bank", size: "S" }), null);
  for (const bad of [day(-1), "2026-02-30", undefined, day(500)]) assert.equal(put(check, bad, { title: "Walk", size: "S" }), null);
  assert.equal(put(check, day(1), { title: "  ", size: "S" }), null);
});

test("what is still open on an earlier day is brought along, not written again", () => {
  const bank = t("Call the bank", -4, { done: false });
  const check = checker(known([bank]), "");
  assert.deepEqual(put(check, day(1), { title: "Call the bank", size: "S" }), { type: "move", id: bank.id, date: day(1) });
  assert.equal(put(check, day(2), { title: "Call the bank", size: "S" }).type, "add");
  // …also when the page had no room for it
  const many = Array.from({ length: 40 }, (_, i) => t(`Thing ${i}`, -5, { done: false }));
  const old = t("Renew the passport", -9, { done: false });
  const later = checker(known([old, ...many]), "");
  assert.deepEqual(put(later, day(1), { title: "Renew the passport", size: "S" }), { type: "move", id: old.id, date: day(1) });
});

test("a week moves on by a day, though the next day has the same things", () => {
  const week = [0, 1, 2, 3, 4].flatMap((n) => [t("Push-ups", n, { done: false }), t("Standup", n, { done: false })]);
  const check = checker(known(week), "");
  assert.deepEqual(
    week.map((x, i) => put(check, dayKey(dayNumber(x.date) + 1), { task: i + 1 })?.id),
    week.map((x) => x.id),
  );
  // (one left open is not put beside the same thing on the day)
  const beside = checker(known([t("Walk", -1, { done: false }), t("Walk", 1)]), "");
  assert.equal(put(beside, day(1), { task: 2 }), null);
});

test("done today, a thing comes again only when they ask for it", () => {
  const dog = [t("Walk the dog", 0)];
  const walk = { title: "Walk the dog", size: "S" };
  assert.equal(put(checker(known(dog), ""), TODAY, walk), null);
  assert.equal(put(checker(known(dog, {}, { words: "One more walk with the dog tonight" }), ""), TODAY, walk).type, "add");
});

test("what they count keeps its size and its goal, whatever the number", () => {
  const goal = { id: uuid(), title: "50 push-ups", note: "", due: null, dueKind: null };
  const check = checker(known([t("40 push-ups", -1, { size: 0, by: "me", goalId: goal.id }), t("Chapter 7", -1, { size: 3, by: "ai" })], { goals: [goal] }), "");
  assert.deepEqual(put(check, day(1), { title: "41 push-ups", size: "M" }).task, { title: "41 push-ups", description: "", date: day(1), size: 0, goalId: goal.id });
  assert.equal(put(check, day(1), { title: "Chapter 8", size: "S" }).task.size, 3);
  // (0: a step towards none of the goals)
  assert.equal(put(check, day(1), { goal: 0, title: "Walk", size: "S" }).task.goalId, null);
  assert.equal(put(check, day(1), { goal: 0, title: "Присесть 44 раз за подход", size: "S" }).task.title, "Присесть 44 раза за подход");
});

test("the days one after another, each taking what is written under it", () => {
  const bank = t("Call the bank", -4, { done: false });
  const check = checker(known([bank, t("Slides", 1)]), "");
  const got = [["day", day(1)], ["count", 2], ["put", { task: 2 }], ["put", { title: "Walk", size: "S" }], ["day", day(2)], ["put", { title: "Walk", size: "S" }], ["day", "someday"], ["put", { title: "Read", size: "S" }]];
  assert.deepEqual(
    got.map(([key, value]) => check(key, value)).map((op) => op && [op.type, op.task?.date ?? op.date ?? op.day]),
    [null, ["day", day(1)], ["move", day(1)], ["add", day(1)], null, ["add", day(2)], null, null],
  );
  // how many are to come is told with the day; no number, or one for no day at all, is told to nobody
  check("day", day(3));
  assert.deepEqual([6, 0, 500, -2].map((n) => check("count", n)?.count), [6, 0, MORE_MAX * 2, 0]);
  assert.deepEqual([1.5, "3", null].map((n) => check("count", n)), [null, null, null]);
  check("day", "someday");
  assert.equal(check("count", 3), null);
  // nothing is written before the first day is named; a day gone by is none of its business
  assert.equal(checker(known([]), "")("put", { title: "Walk", size: "S" }), null);
  assert.equal(check("day", day(-1)), null);
});

test("around a new year a day written with the wrong year is still the one that is meant", () => {
  const check = checker(known([], {}, { today: "2026-12-21" }), "");
  const days = ["2026-12-30", "2025-12-31", "2026-01-02", "2028-01-03", "2027-01-04"].map((d) => (check("day", d), check("count", 1)?.day ?? null));
  assert.deepEqual(days, ["2026-12-30", "2026-12-31", "2027-01-02", "2027-01-03", "2027-01-04"]);
  // a day just gone by is no such slip, and what lands on it is dropped, not put a year on
  for (const gone of ["2026-12-20", "2026-11-02", "2025-06-01"]) assert.equal((check("day", gone), check("count", 1)), null);
  assert.equal(check("put", { goal: 0, title: "Walk", size: "S" }), null);
});

test("a long title given back cut short is written whole, and still takes its step", () => {
  const goal = { id: uuid(), title: "Move", note: "", due: null, dueKind: null };
  const report = `Prepare the weekly report for the whole sales team: ${"numbers by region, ".repeat(4)}plans`;
  const step = { id: uuid(), goalId: goal.id, title: `Compare the flats seen so far by price, light and noise: ${"one more thing, ".repeat(3)}and choose`, day: day(1) };
  const k = known(each(report, weeks(-6)), { goals: [goal], steps: [step] });
  const due = aheadOf(k.text)[1].match(/not there yet: (.*…)/)[1];
  const offered = section(k.text, "goals")[0].match(/steps on offer: (.*…)/)[1];
  const check = checker(k, "");
  assert.equal(put(check, day(1), { title: due, size: "M" }).task.title, report);
  assert.equal(put(check, day(1), { title: offered, size: "M" }).stepId, step.id);
});

test("what is there is moved, changed and removed by its number, each once", () => {
  const a = t("Slides", 1, { size: 3 });
  const b = t("Walk", 2);
  const check = checker(known([a, b]), "");
  assert.deepEqual(put(check, day(3), { task: 1 }), { type: "move", id: a.id, date: day(3) });
  assert.equal(put(check, day(4), { task: 1 }), null);
  assert.deepEqual(check("change", { task: 1, title: "Slides for Ann", size: "L" }), { type: "change", id: a.id, title: "Slides for Ann" });
  assert.equal(check("change", { task: 2, title: "Walk" }), null);
  assert.deepEqual(check("remove", 2), { type: "remove", id: b.id });
  for (const bad of [2, 3, 0, -1, "1", 1.5, null]) assert.equal(check("remove", bad), null);
  assert.equal(put(check, day(5), { task: 2 }), null);
  // the day it left is free for it again
  assert.equal(put(check, day(1), { title: "Slides", size: "S" }).type, "add");
});

test("a task it gave another title is that from then on", () => {
  const check = checker(known([t("Slides", 1), t("Walk", 1)]), "");
  assert.equal(check("change", { task: 1, title: "Slides for Ann" }).title, "Slides for Ann");
  assert.equal(put(check, day(1), { title: "Slides for Ann", size: "M" }), null);
  assert.equal(put(check, day(1), { title: "Slides", size: "M" }).type, "add");
});

test("only what it moved itself may go back to a day gone by", () => {
  const a = t("Bank", 1);
  const b = t("Walk", 1);
  const before = [{ words: "x", said: "", added: [], moved: [{ id: a.id, from: day(-4) }] }];
  const check = checker(known([a, b], {}, { before }), "");
  assert.deepEqual(put(check, day(-4), { task: 1 }), { type: "move", id: a.id, date: day(-4) });
  assert.equal(put(check, day(-4), { task: 2 }), null);
});

test("a long title given back cut short is no new title", () => {
  const long = t("a word ".repeat(30).trim(), 1);
  const k = known([long]);
  const shown = aheadOf(k.text)[1].match(/\[1\] (.*…)/)[1];
  assert.equal(checker(k, "")("change", { task: 1, title: shown }), null);
});

test("what to remember: the whole of it, nothing by accident, and a way to forget", () => {
  const check = checker(known([]), "No calls before ten");
  assert.deepEqual(check("remember", "No calls before ten. Gym on weekdays."), { type: "notes", notes: "No calls before ten. Gym on weekdays." });
  // a dash or "none" is no "forget it all"
  for (const nothing of ["", "-", "—", "none", "None.", "нет"]) assert.equal(check("remember", nothing), null);
  assert.equal(check("remember", "No calls before ten"), null);
  assert.deepEqual(check("remember", "Forget all"), { type: "notes", notes: "" });
});

test("no answer runs away: there is a most it can do", () => {
  const check = checker(known([]), "");
  const done = Array.from({ length: OPS_MAX + 20 }, (_, i) => put(check, day(i % 14), { title: `Task number ${i}`, size: "S" })).filter(Boolean);
  assert.equal(done.length, OPS_MAX);
  assert.equal(check("say", "Done.").type, "say");
});

// ── How it reads the answer ──

const ANSWER = {
  remove: [3, 12],
  change: [{ task: 4, title: "Tea, [not] coffee" }],
  days: [
    { day: day(1), count: 2, put: [{ title: 'Read "Dune", [part 2]', size: "S" }, { task: 5 }] },
    { day: day(2), count: 0, put: [] },
    { day: day(3), count: 1, put: [{ goal: 1, title: "Позвонить маме \\ папе: {a, b}", size: "XS" }] },
  ],
  say: "All, as “usual”.",
};

test("an answer read in pieces of any length gives the same things, in order", () => {
  const all = [
    ["remove", 3],
    ["remove", 12],
    ["change", ANSWER.change[0]],
    ...ANSWER.days.flatMap((d) => [["day", d.day], ["count", d.count], ...d.put.map((x) => ["put", x])]),
    ["say", ANSWER.say],
  ].map(([key, value]) => ({ key, value }));
  for (const text of [JSON.stringify(ANSWER), JSON.stringify(ANSWER, null, 2)])
    for (const size of [1, 2, 3, 7, 50, 10_000]) {
      const take = reader();
      const got = [];
      for (let i = 0; i < text.length; i += size) got.push(...take(text.slice(i, i + size)));
      assert.deepEqual(got, all);
    }
});

test("each thing is handed on the moment it is whole", () => {
  const text = JSON.stringify(ANSWER);
  const take = reader();
  const at = {};
  for (let i = 0; i < text.length; i++) for (const { key, value } of take(text[i])) at[`${key} ${JSON.stringify(value)}`] = i;
  // a day at its closing quote, a task at its closing bracket, not with the day or the list they are in
  assert.equal(at[`day "${day(1)}"`], text.indexOf(day(1)) + 10);
  assert.equal(at['put {"task":5}'], text.indexOf('{"task":5}') + 9);
});

// A stand-in for Claude: streams what the test says, the way the API does.
let answer = () => [];
let server;
let asked = null;
before(async () => {
  server = createServer(async (req, res) => {
    let body = "";
    for await (const c of req) body += c;
    asked = JSON.parse(body);
    const events = answer();
    if (typeof events === "number") {
      res.writeHead(events, { "content-type": "application/json", "x-should-retry": "false" });
      return res.end(JSON.stringify({ type: "error", error: { type: "overloaded_error", message: "Overloaded" } }));
    }
    res.writeHead(200, { "content-type": "text/event-stream" });
    for (const e of events) {
      if (typeof e === "number") await new Promise((r) => setTimeout(r, e));
      else if (!res.destroyed) res.write(`event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`);
    }
    res.end();
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  process.env.ANTHROPIC_BASE_URL = `http://127.0.0.1:${server.address().port}`;
});
after(() => {
  server.closeAllConnections();
  server.close();
});

const START = { type: "message_start", message: { id: "m", type: "message", role: "assistant", model: "x", content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 100, output_tokens: 1, cache_read_input_tokens: 900, cache_creation_input_tokens: 0 } } };
const text = (...pieces) => [
  { type: "content_block_start", index: 0, content_block: { type: "thinking", thinking: "", signature: "" } },
  { type: "content_block_delta", index: 0, delta: { type: "signature_delta", signature: "s" } },
  { type: "content_block_stop", index: 0 },
  { type: "content_block_start", index: 1, content_block: { type: "text", text: "", citations: null } },
  ...pieces.map((p) => (typeof p === "number" ? p : { type: "content_block_delta", index: 1, delta: { type: "text_delta", text: p } })),
];
const end = (stop_reason, output_tokens = 50) => [
  { type: "content_block_stop", index: 1 },
  { type: "message_delta", delta: { stop_reason, stop_sequence: null }, usage: { output_tokens, input_tokens: 100, cache_read_input_tokens: 900, cache_creation_input_tokens: 0 } },
  { type: "message_stop" },
];
const split = (s, n = 11) => s.match(new RegExp(`[\\s\\S]{1,${n}}`, "g"));
/** Runs a plan to its end: what it decided, what it cost, and the kind of its error. */
async function run({ until = Date.now() + 5000, stop = new AbortController(), on } = {}) {
  const ops = [];
  let spend = null;
  let error = null;
  try {
    for await (const op of plan(known([t("Slides", 1)]), "", until, stop.signal, (s) => (spend = s))) {
      ops.push(op);
      on?.(op);
    }
  } catch (e) {
    error = e.kind ?? String(e);
  }
  return { ops: ops.map((o) => o.type), spend, error };
}
/** An answer, and the same broken off right after its last task. */
const ONE = JSON.stringify({ remove: [], change: [], days: [{ day: day(1), count: 1, put: [{ goal: 0, title: "Walk", size: "S" }] }], say: "A walk." });
const CUT = ONE.indexOf(']}],"say"');

test("a plan: each thing handed on as it is written, straight away, the cost counted with the cache", async () => {
  answer = () => [START, ...text(...split(ONE)), ...end("end_turn", 80)];
  assert.deepEqual(await run(), { ops: ["day", "add", "say"], spend: { input: 1000, output: 80 }, error: null });
  assert.equal(asked.stream, true);
  // a Haiku doesn't think first: the person would wait for it
  assert.deepEqual([asked.model.includes("haiku"), asked.thinking], [true, { type: "disabled" }]);
  assert.ok(planEstimate(known([])) > asked.max_tokens);
});

test("what went wrong is told by its name, and what came before it stands", async () => {
  answer = () => [START, ...text(), ...end("refusal", 5)];
  assert.deepEqual(await run(), { ops: [], spend: { input: 1000, output: 5 }, error: "refused" });
  answer = () => [START, ...text(...split(ONE.slice(0, CUT))), ...end("max_tokens", 6000)];
  assert.deepEqual(await run(), { ops: ["day", "add"], spend: { input: 1000, output: 6000 }, error: "failed" });
  answer = () => [START, ...text(ONE.slice(0, CUT)), { type: "error", error: { type: "overloaded_error", message: "Overloaded" } }];
  const broke = await run();
  assert.deepEqual([broke.ops, broke.error, broke.spend.input], [["day", "add"], "busy", 1000]);
  // (never counted short: at least as many tokens as it had written)
  assert.ok(broke.spend.output >= CUT / 3 && broke.spend.output <= CUT);
  answer = () => 529;
  assert.deepEqual(await run(), { ops: [], spend: null, error: "busy" });
  // an answer with nothing in it
  answer = () => [START, ...text(`{"remove":[],"change":[],"days":[{"day":"${day(1)}","count":0,"put":[]}],"say":""}`), ...end("end_turn")];
  assert.equal((await run()).error, "failed");
});

test("stopped by the person, it ends quietly; out of time, it says so", async () => {
  const slow = () => [START, ...text(ONE.slice(0, CUT), 3000, ONE.slice(CUT)), ...end("end_turn")];
  answer = slow;
  const stop = new AbortController();
  const stopped = await run({ stop, on: (op) => op.type === "add" && stop.abort() });
  assert.deepEqual([stopped.ops, stopped.error, stopped.spend.input], [["day", "add"], null, 1000]);
  const late = await run({ until: Date.now() + 300 });
  assert.deepEqual([late.ops, late.error], [["day", "add"], "busy"]);
});
