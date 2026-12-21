// The agent (src/lib/agent*.ts): what it reads out of a person's history, what it lets through of Claude's answer, and
// how it reads that answer while it is being written. Run with `npm test`.
import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
process.env.ANTHROPIC_API_KEY = "test";
const { parseWish, OPS_MAX } = await import("../src/lib/agent.ts");
const { keepsDoing, knownFor, likeWish, topicsOf, usualWeek, dayKey } = await import("../src/lib/agentHistory.ts");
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

// ── What it is asked ──

test("a wish is taken as sent, and turned away when it isn't one", () => {
  const now = new Date(`${TODAY}T08:00:00Z`);
  const ok = parseWish({ words: "  Plan\r\ntomorrow ", today: TODAY, time: "09:05", weekStart: 0 }, now);
  assert.deepEqual(ok, { wish: { words: "Plan\ntomorrow", today: TODAY, time: "09:05", weekStart: 0, before: [] } });
  assert.equal(parseWish({ words: "x", today: day(1) }, now).wish.time, null);
  const id = uuid();
  const earlier = { words: "Plan it", said: "", added: [id], moved: [{ id, from: day(-1) }] };
  assert.deepEqual(parseWish({ words: "x", today: TODAY, before: [earlier] }, now).wish.before, [earlier]);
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

test("a rhythm that is over isn't due; nor is what they put down and seldom do, or have on the day", () => {
  assert.deepEqual(dueOf(each("Swim", weeks(-21))), {});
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
  const ahead = section(known.text, "days_ahead");
  assert.equal(ahead[0], `Mon ${TODAY} (today, usually 1): done already: Coffee with Ann`);
  assert.equal(ahead[1], `Tue ${day(1)} (tomorrow, usually 1): [1] Slides for the demo (L) | due, not there yet: Gym`);
  // left open: once each, and not what was done since
  assert.deepEqual(section(known.text, "open_from_earlier_days"), [`[2] Call the bank, since Wed ${day(-5)}`]);
  assert.deepEqual(section(known.text, "goals"), [
    `1. Run a half marathon (by 2027-04-18); 6 steps done, the latest: Long run (${day(-2)}), Long run (${day(-9)}), Long run (${day(-16)})`,
  ]);
  assert.deepEqual(section(known.text, "told_you_to_remember"), ["No calls before ten"]);
  assert.deepEqual(section(known.text, "request"), ["Plan tomorrow"]);
  assert.deepEqual(known.tasks.map((x) => x.title), ["Slides for the demo", "Call the bank"]);
  assert.equal(section(known.text, "just_before"), null);
});

test("someone new: an honest page, with no empty parts", () => {
  const { text } = knownFor(wish("Plan my day"), history([]));
  assert.match(text, /They have written no tasks here yet\./);
  assert.equal(section(text, "days_ahead").length, 15);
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

// ── What it lets through ──

const { checker, plan, planEstimate, reader } = await import("../src/lib/agentPlan.ts");
const S = 1;
const known = (past, o = {}, w = {}) => knownFor(wish("Plan it", w), history(past, o));

test("a new task: its day, its words, a size, the step it takes", () => {
  const goal = { id: uuid(), title: "New site", note: "", due: null, dueKind: null };
  const step = { id: uuid(), goalId: goal.id, title: "Pick three projects", day: day(2) };
  const check = checker(known([t("Coffee", 1), t("Weekly report", -3, { size: 2, by: "me" })], { goals: [goal], steps: [step] }), "");
  assert.deepEqual(check("add", { day: day(1), title: " Call  the bank. ", size: "S", note: "before 6" }), {
    type: "add",
    task: { title: "Call the bank", description: "before 6", date: day(1), size: S, goalId: null },
  });
  // the person's own size for the same thing comes before the model's
  assert.equal(check("add", { day: day(1), title: "Weekly report", size: "XS" }).task.size, 2);
  const taken = check("add", { day: day(2), title: "pick three projects", size: "M", goal: 1 });
  assert.equal(taken.stepId, step.id);
  assert.equal(taken.task.goalId, goal.id);
  // …once
  assert.equal(check("add", { day: day(3), title: "Pick three projects", size: "M" }).stepId, undefined);
  // not twice on a day, not in the past, not on no day at all
  assert.equal(check("add", { day: day(1), title: "coffee!", size: "S" }), null);
  assert.equal(check("add", { day: day(1), title: "Call the bank", size: "S" }), null);
  for (const bad of [day(-1), "2026-02-30", undefined, day(500)]) assert.equal(check("add", { day: bad, title: "Walk", size: "S" }), null);
  assert.equal(check("add", { day: day(1), title: "  ", size: "S" }), null);
});

test("what is still open on an earlier day is brought along, not written again", () => {
  const bank = t("Call the bank", -4, { done: false });
  const check = checker(known([bank]), "");
  assert.deepEqual(check("add", { day: day(1), title: "Call the bank", size: "S" }), { type: "move", id: bank.id, date: day(1) });
  assert.equal(check("add", { day: day(2), title: "Call the bank", size: "S" }).type, "add");
});

test("what is there is moved, changed and removed by its number, each once", () => {
  const a = t("Slides", 1, { size: 3 });
  const b = t("Walk", 2);
  const check = checker(known([a, b]), "");
  assert.deepEqual(check("move", { task: 1, day: day(3) }), { type: "move", id: a.id, date: day(3) });
  assert.equal(check("move", { task: 1, day: day(4) }), null);
  assert.deepEqual(check("change", { task: 1, title: "Slides for Ann", size: "L" }), { type: "change", id: a.id, title: "Slides for Ann" });
  assert.equal(check("change", { task: 2, title: "Walk" }), null);
  assert.deepEqual(check("remove", 2), { type: "remove", id: b.id });
  for (const bad of [2, 3, 0, -1, "1", 1.5, null]) assert.equal(check("remove", bad), null);
  assert.equal(check("move", { task: 2, day: day(5) }), null);
  // the day it left is free for it again
  assert.equal(check("add", { day: day(1), title: "Slides", size: "S" }).type, "add");
});

test("only what it moved itself may go back to a day gone by", () => {
  const a = t("Bank", 1);
  const b = t("Walk", 1);
  const before = [{ words: "x", said: "", added: [], moved: [{ id: a.id, from: day(-4) }] }];
  const check = checker(known([a, b], {}, { before }), "");
  assert.deepEqual(check("move", { task: 1, day: day(-4) }), { type: "move", id: a.id, date: day(-4) });
  assert.equal(check("move", { task: 2, day: day(-4) }), null);
});

test("a long title given back cut short is no new title", () => {
  const long = t("a word ".repeat(30).trim(), 1);
  const k = known([long]);
  const shown = section(k.text, "days_ahead")[1].match(/\[1\] (.*…)/)[1];
  assert.equal(checker(k, "")("change", { task: 1, title: shown }), null);
});

test("what to remember: the whole of it, nothing by accident, and a way to forget", () => {
  const check = checker(known([]), "No calls before ten");
  assert.deepEqual(check("remember", "No calls before ten. Gym on weekdays."), { type: "notes", notes: "No calls before ten. Gym on weekdays." });
  assert.equal(check("remember", ""), null);
  assert.equal(check("remember", "No calls before ten"), null);
  assert.deepEqual(check("remember", "-"), { type: "notes", notes: "" });
});

test("no answer runs away: there is a most it can do", () => {
  const check = checker(known([]), "");
  const done = Array.from({ length: OPS_MAX + 20 }, (_, i) => check("add", { day: day(i % 14), title: `Task number ${i}`, size: "S" })).filter(Boolean);
  assert.equal(done.length, OPS_MAX);
  assert.equal(check("say", "Done.").type, "say");
});

// ── How it reads the answer ──

const ANSWER = {
  days: [{ day: day(1), holds: 2 }],
  move: [],
  change: [],
  remove: [3, 12],
  add: [
    { day: day(1), title: 'Read "Dune", [part 2]', size: "S" },
    { day: day(1), title: "Позвонить маме \\ папе", size: "XS", note: "a, b: {c}" },
  ],
  say: "All, as “usual”.",
};

test("an answer read in pieces of any length gives the same whole entries, in order", () => {
  for (const text of [JSON.stringify(ANSWER), JSON.stringify(ANSWER, null, 2)])
    for (const size of [1, 2, 3, 7, 50, 10_000]) {
      const take = reader();
      const got = [];
      for (let i = 0; i < text.length; i += size) got.push(...take(text.slice(i, i + size)));
      assert.deepEqual(got, [
        { key: "days", value: ANSWER.days[0] },
        { key: "remove", value: 3 },
        { key: "remove", value: 12 },
        { key: "add", value: ANSWER.add[0] },
        { key: "add", value: ANSWER.add[1] },
        { key: "say", value: ANSWER.say },
      ]);
    }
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
const ONE = JSON.stringify({ days: [{ day: day(1), holds: 1 }], move: [], change: [], remove: [], add: [{ day: day(1), title: "Walk", size: "S" }], say: "A walk." });
const CUT = ONE.indexOf(',"say"');

test("a plan: thinking passed over, each thing handed on as it is written, the cost counted with the cache", async () => {
  answer = () => [START, ...text(...split(ONE)), ...end("end_turn", 80)];
  assert.deepEqual(await run(), { ops: ["day", "add", "say"], spend: { input: 1000, output: 80 }, error: null });
  assert.equal(asked.stream, true);
  assert.equal(asked.output_config.effort, "low");
  assert.ok(planEstimate(known([])) > 6000);
});

test("what went wrong is told by its name, and what came before it stands", async () => {
  answer = () => [START, ...text(), ...end("refusal", 5)];
  assert.deepEqual(await run(), { ops: [], spend: { input: 1000, output: 5 }, error: "refused" });
  answer = () => [START, ...text(...split(ONE.slice(0, CUT))), ...end("max_tokens", 6000)];
  assert.deepEqual(await run(), { ops: ["day", "add"], spend: { input: 1000, output: 6000 }, error: "failed" });
  answer = () => [START, ...text(ONE.slice(0, CUT)), { type: "error", error: { type: "overloaded_error", message: "Overloaded" } }];
  const broke = await run();
  assert.deepEqual([broke.ops, broke.error, broke.spend.input], [["day", "add"], "busy", 1000]);
  assert.ok(broke.spend.output > 500);
  answer = () => 529;
  assert.deepEqual(await run(), { ops: [], spend: null, error: "busy" });
  // an answer with nothing in it
  answer = () => [START, ...text('{"days":[],"move":[],"change":[],"remove":[],"add":[],"say":""}'), ...end("end_turn")];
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
