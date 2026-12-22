// Speak puts tasks in the list phrase by phrase, while the person is still talking. The rules that keep that right: a
// phrase is sorted against the list the ones before it have made, in the order they were said, and nothing said is lost
// when a request fails (src/components/voice/talk.ts); and what Claude writes is made safe before it reaches the list
// (src/lib/speakWork.ts, speak.ts, claude.ts). Run with `npm test`.
import { register } from "node:module";
import { test } from "node:test";
import assert from "node:assert/strict";

register("./web-modules.mjs", import.meta.url);
const { Talk } = await import("../src/components/voice/talk.ts");
const { entries } = await import("../src/lib/claude.ts");
const { madeUp, sameWords, withoutEnd } = await import("../src/lib/speak.ts");
const { changeOf, readAsk, talkPrompt } = await import("../src/lib/speakWork.ts");
const { shiftDay } = await import("../src/lib/drafts.ts");

const TODAY = new Date().toISOString().slice(0, 10);
const TOMORROW = shiftDay(TODAY, 1);
const task = (title, date = TODAY, description = "") => ({ title, description, date });
const tick = (ms = 0) => new Promise((r) => setTimeout(r, ms));
/** Waits until something is so (or gives up after two seconds). */
const until = async (is) => {
  for (let i = 0; i < 400 && !is(); i++) await tick(5);
  assert.ok(is(), "waited in vain");
};

/**
 * The server, played by the test: each request waits in `calls` until the test answers it (`text`, `add`, …, `done`,
 * line by line; `last`: the end, with the answer still open), fails it (`refuse`: a status and a code) or cuts it off
 * (`cut`).
 */
function server() {
  const calls = [];
  const send = async (_url, { body, signal }) => {
    const { readable, writable } = new TransformStream();
    const out = writable.getWriter();
    const encoder = new TextEncoder();
    let answer;
    const response = new Promise((r) => (answer = r));
    let streamed = false;
    const stream = () => {
      if (!streamed) answer(new Response(readable, { status: 200 }));
      streamed = true;
    };
    const line = (event) => {
      stream();
      void out.write(encoder.encode(`${JSON.stringify(event)}\n`)).catch(() => {});
    };
    const given = new Promise((_, fail) => signal.addEventListener("abort", () => fail(signal.reason)));
    const audio = body.get("audio");
    calls.push({
      talk: JSON.parse(body.get("talk")),
      audio: audio ? await audio.text() : null,
      signal,
      text: (text) => line({ type: "text", text }),
      add: (...args) => line({ type: "add", task: task(...args) }),
      change: (n, ...args) => line({ type: "change", n, task: task(...args) }),
      remove: (n) => line({ type: "remove", n }),
      error: (error) => line({ type: "error", error }),
      done: (open = "") => {
        line({ type: "done", left: 9000, open });
        void out.close().catch(() => {});
      },
      last: () => line({ type: "done", left: 9000, open: "" }),
      cut: () => {
        stream();
        void out.close().catch(() => {});
      },
      refuse: (status, error) => answer(new Response(error ? JSON.stringify({ error }) : "Too many requests", { status })),
    });
    return Promise.race([response, given]);
  };
  return { calls, send };
}

/** A list the talk writes into, and everything it was told. */
function setUp(t) {
  const { calls, send } = server();
  const list = [];
  const told = { left: [], fail: [], waiting: [], ends: 0, heard: [], sorted: [], out: 0 };
  let ids = 0;
  const talk = new Talk(
    {
      about: () => ({ today: TODAY, weekStart: 1, day: TODAY, context: "" }),
      list: () => [...list],
      add: (t) => list.push({ ...t, id: `t${++ids}` }),
      change: (id, t) => Object.assign(list.find((x) => x.id === id), t),
      remove: (id) => list.splice(list.findIndex((x) => x.id === id), 1),
      left: (n) => told.left.push(n),
      waiting: (yes) => told.waiting.push(yes),
      fail: (why) => told.fail.push(why),
      end: () => told.ends++,
      signedOut: () => told.out++,
    },
    send,
  );
  t.after(() => talk.drop());
  talk.tell({ heard: (n, text) => told.heard.push([n, text]), sorted: (n, open) => told.sorted.push([n, open]) });
  return { talk, calls, list, told, titles: () => list.map((t) => t.title).join(", ") };
}
const piece = (name) => ({ blob: new Blob([name], { type: "audio/webm" }), seconds: 2, voice: 1.5 });

test("a phrase is heard and sorted in one request, and its task is in the list before the answer is over", async (t) => {
  const { talk, calls, titles, told } = setUp(t);
  talk.hear(piece("one"), "call mom");
  await until(() => calls.length === 1);
  assert.equal(calls[0].audio, "one");
  assert.equal(calls[0].talk.guess, "call mom");
  assert.equal(calls[0].talk.last, false);
  assert.deepEqual(calls[0].talk.list, []);
  calls[0].text("call mom");
  calls[0].add("Call mom");
  await until(() => titles() === "Call mom");
  assert.equal(talk.pending, true);
  calls[0].done();
  await until(() => !talk.pending);
  assert.deepEqual(told.heard, [[0, "call mom"]]);
  assert.deepEqual(told.sorted, [[0, false]]);
  assert.deepEqual(told.waiting, [true, false], "a task was on its way, then nothing more was");
  assert.equal(told.ends, 0, "the person may say more");
  talk.finish();
  assert.equal(told.ends, 1);
  assert.equal(talk.closed, true);
});

test("phrases said while one is being sorted are written down meanwhile, then sorted together against the new list", async (t) => {
  const { talk, calls, titles } = setUp(t);
  talk.hear(piece("one"));
  talk.hear(piece("two"));
  talk.hear(piece("three"));
  await until(() => calls.length === 3);
  assert.deepEqual(calls.map((c) => [c.audio, c.talk.sort !== false]), [["one", true], ["two", false], ["three", false]]);
  calls[1].text("buy bread");
  calls[1].done();
  calls[2].text("and milk");
  calls[2].done();
  await tick(20);
  assert.equal(calls.length, 3, "one at a time sorts");
  calls[0].text("call mom");
  calls[0].add("Call mom");
  calls[0].done();
  await until(() => calls.length === 4);
  const { talk: ask, audio } = calls[3];
  assert.equal(audio, null);
  assert.deepEqual([ask.earlier, ask.words], ["call mom", "buy bread and milk"]);
  assert.deepEqual(ask.list.map((t) => t.title), ["Call mom"]);
  calls[3].add("Buy bread and milk");
  calls[3].done();
  await until(() => titles() === "Call mom, Buy bread and milk");
});

test("a phrase still being written down holds back the ones after it: the order stays", async (t) => {
  const { talk, calls } = setUp(t);
  talk.hear(piece("one"));
  talk.hear(piece("two"));
  talk.hear(piece("three"));
  await until(() => calls.length === 3);
  calls[2].text("third");
  calls[2].done();
  calls[0].text("first");
  calls[0].done();
  await tick(30);
  assert.equal(calls.length, 3, "the third waits for the second");
  calls[1].text("second");
  calls[1].done();
  await until(() => calls.length === 4);
  assert.equal(calls[3].talk.words, "second third");
});

test("a correction changes the task it means, and a task taken back leaves", async (t) => {
  const { talk, calls, list, titles } = setUp(t);
  talk.say("call mom and book the dentist on friday");
  await until(() => calls.length === 1);
  calls[0].add("Call mom");
  calls[0].add("Book the dentist", TOMORROW);
  calls[0].done();
  await until(() => !talk.pending);
  const [, dentist] = list.map((x) => x.id);
  talk.say("no today and forget mom");
  await until(() => calls.length === 2);
  calls[1].change(2, "Book the dentist", TODAY);
  calls[1].remove(1);
  calls[1].done();
  await until(() => titles() === "Book the dentist");
  assert.deepEqual([list[0].id, list[0].date], [dentist, TODAY]);
});

test("a thought left in the middle is sorted once more when no more is coming", async (t) => {
  const { talk, calls, titles, told } = setUp(t);
  talk.say("in the evening I have to");
  await until(() => calls.length === 1);
  calls[0].done("in the evening I have to");
  await until(() => !talk.pending);
  assert.deepEqual(told.sorted, [[0, true]]);
  talk.finish();
  assert.equal(talk.pending, true, "something may still come of it");
  await until(() => calls.length === 2);
  assert.deepEqual([calls[1].audio, calls[1].talk.words, calls[1].talk.open, calls[1].talk.last], [null, "", "in the evening I have to", true]);
  assert.equal(told.ends, 0);
  calls[1].add("Do something in the evening");
  calls[1].done();
  await until(() => told.ends === 1);
  assert.equal(titles(), "Do something in the evening");
  assert.deepEqual(told.sorted, [[0, true], [0, false]]);
  assert.deepEqual(told.waiting, [true, false, true, false]);
});

test("a thought left in the middle goes with the next phrase, and stays with it when that has to be asked again", async (t) => {
  const { talk, calls, told } = setUp(t);
  const open = "and in the evening I have to";
  talk.say(`buy bread ${open}`);
  await until(() => calls.length === 1);
  calls[0].add("Buy bread");
  calls[0].done(open);
  await until(() => !talk.pending);
  talk.hear(piece("two"), "water the plants");
  await until(() => calls.length === 2);
  assert.deepEqual([calls[1].audio, calls[1].talk.open, calls[1].talk.words, calls[1].talk.earlier], ["two", open, "", `buy bread ${open}`]);
  calls[1].text("water the plants");
  calls[1].cut();
  await until(() => calls.length === 3);
  assert.deepEqual([calls[2].audio, calls[2].talk.open, calls[2].talk.words], [null, open, "water the plants"]);
  calls[2].add("Water the plants");
  calls[2].done();
  await until(() => !talk.pending);
  talk.say("call mom", true);
  talk.finish();
  await until(() => calls.length === 4);
  assert.deepEqual([calls[3].talk.open, calls[3].talk.last], ["", true]);
  calls[3].done("call mom");
  await until(() => told.ends === 1);
  assert.equal(calls.length, 4, "the end is the end");
});

test("the next phrase doesn't wait for the answer before it to close", async (t) => {
  const { talk, calls } = setUp(t);
  talk.say("call mom");
  await until(() => calls.length === 1);
  talk.say("buy bread");
  calls[0].last();
  await until(() => calls.length === 2);
  assert.equal(calls[1].talk.words, "buy bread");
});

test("an answer cut off in the middle keeps what came, and asks again with the words it has and the list as it is", async (t) => {
  const { talk, calls, titles } = setUp(t);
  talk.hear(piece("one"));
  await until(() => calls.length === 1);
  calls[0].text("call mom and buy bread");
  calls[0].add("Call mom");
  await until(() => titles() === "Call mom");
  calls[0].cut();
  await until(() => calls.length === 2);
  assert.equal(calls[1].audio, null, "heard already: only the words go");
  assert.equal(calls[1].talk.words, "call mom and buy bread");
  assert.deepEqual(calls[1].talk.list.map((t) => t.title), ["Call mom"]);
  calls[1].add("Buy bread");
  calls[1].done();
  await until(() => titles() === "Call mom, Buy bread");
});

test("the site's firewall (429 without a code) is waited out; today's tokens used up is not", async (t) => {
  const { talk, calls, told } = setUp(t);
  talk.say("call mom");
  await until(() => calls.length === 1);
  calls[0].refuse(429);
  await until(() => calls.length === 2);
  assert.deepEqual(told.fail, []);
  calls[1].refuse(429, "limit");
  await until(() => told.fail.length === 1);
  assert.deepEqual(told.fail, ["limit"]);
  assert.equal(talk.pending, true, "what was said is kept");
  talk.finish();
  await tick(20);
  assert.deepEqual([calls.length, told.ends], [2, 0]);
  talk.again();
  assert.deepEqual(told.fail, ["limit", null], "it goes on");
  await until(() => calls.length === 3);
  assert.equal(calls[2].talk.words, "call mom");
});

test("a phrase that couldn't be written down is asked again once the one before it gets through", async (t) => {
  Object.defineProperty(navigator, "onLine", { value: false, configurable: true });
  t.after(() => delete navigator.onLine);
  const { talk, calls, titles, told } = setUp(t);
  talk.hear(piece("one"));
  talk.hear(piece("two"), "", true);
  talk.finish();
  await until(() => calls.length === 2);
  calls[1].cut();
  await until(() => talk.stuck === "offline");
  calls[0].text("call mom");
  calls[0].add("Call mom");
  calls[0].done();
  await until(() => calls.length === 3);
  assert.equal(talk.stuck, null);
  assert.deepEqual([calls[2].audio, calls[2].talk.last], ["two", true]);
  calls[2].text("buy bread");
  calls[2].add("Buy bread");
  calls[2].done();
  await until(() => told.ends === 1);
  assert.equal(titles(), "Call mom, Buy bread");
  assert.deepEqual(told.fail, ["offline", null]);
});

test("today's tokens used up: what the server has taken already still comes, then it is said", async (t) => {
  const { talk, calls, titles, told } = setUp(t);
  talk.hear(piece("one"));
  talk.hear(piece("two"));
  await until(() => calls.length === 2);
  calls[1].refuse(429, "limit");
  await tick(30);
  assert.deepEqual(told.fail, []);
  calls[0].text("call mom");
  calls[0].add("Call mom");
  calls[0].done();
  await until(() => calls.length === 3);
  calls[2].refuse(429, "limit");
  await until(() => told.fail.length === 1);
  assert.deepEqual([titles(), told.fail], ["Call mom", ["limit"]]);
});

test("a recording the server can make nothing of is asked for three times, then no longer holds up the rest", async (t) => {
  const { talk, calls, titles, told } = setUp(t);
  talk.hear(piece("one"));
  talk.hear(piece("two"), "", true);
  talk.finish();
  await until(() => calls.length === 2);
  calls[1].text("buy bread");
  calls[1].done();
  for (const n of [0, 2, 3]) {
    await until(() => calls.length > n);
    assert.equal(calls[n].audio, "one");
    calls[n].error("failed");
  }
  await until(() => calls.length === 5);
  assert.deepEqual([calls[4].audio, calls[4].talk.words, calls[4].talk.last], [null, "buy bread", true]);
  calls[4].add("Buy bread");
  calls[4].done();
  await until(() => told.ends === 1);
  assert.deepEqual([titles(), talk.refused, told.fail], ["Buy bread", true, []]);
});

test("a recording the server can't make out: the words the browser heard meanwhile are sorted", async (t) => {
  const { talk, calls, titles, told } = setUp(t);
  talk.hear(piece("one"), "call mom", true);
  talk.finish();
  await until(() => calls.length === 1);
  calls[0].error("failed");
  await until(() => calls.length === 2);
  assert.deepEqual([calls[1].audio, calls[1].talk.words, told.heard], [null, "call mom", [[0, "call mom"]]]);
  calls[1].add("Call mom");
  calls[1].done();
  await until(() => told.ends === 1);
  assert.deepEqual([titles(), talk.refused], ["Call mom", false]);
});

test("a thought left in the middle waits on past a recording nobody could hear, and doesn't hold up the end", async (t) => {
  const { talk, calls, titles, told } = setUp(t);
  talk.say("call mom and tomorrow");
  await until(() => calls.length === 1);
  calls[0].add("Call mom");
  calls[0].done("and tomorrow");
  await until(() => told.sorted.length === 1);
  talk.hear(piece("two"), "", true);
  talk.finish();
  for (const n of [1, 2, 3]) {
    await until(() => calls.length > n);
    assert.deepEqual([calls[n].audio, calls[n].talk.open], ["two", "and tomorrow"]);
    calls[n].error("failed");
  }
  for (const n of [4, 5, 6]) {
    await until(() => calls.length > n);
    assert.deepEqual([calls[n].audio, calls[n].talk.words, calls[n].talk.open], [null, "", "and tomorrow"]);
    calls[n].error("failed");
  }
  await until(() => told.ends === 1);
  assert.deepEqual([titles(), talk.refused], ["Call mom", true]);
});

test("what an answer cut off had added isn't added again, though the person has deleted it since", async (t) => {
  const { talk, calls, list, titles } = setUp(t);
  talk.say("call mom and buy bread");
  await until(() => calls.length === 1);
  calls[0].add("Call mom");
  calls[0].cut();
  await until(() => titles() === "Call mom");
  list.length = 0;
  await until(() => calls.length === 2);
  calls[1].add("Call mom");
  calls[1].add("Buy bread");
  calls[1].done();
  await until(() => !talk.pending);
  assert.equal(titles(), "Buy bread");
  talk.say("call mom after all");
  await until(() => calls.length === 3);
  calls[2].add("Call mom");
  await until(() => titles() === "Buy bread, Call mom");
});

test("words that wait together go in as many requests as they need", async (t) => {
  const { talk, calls } = setUp(t);
  const long = (letter, n) => letter.repeat(n);
  talk.say("call mom");
  await until(() => calls.length === 1);
  talk.say(long("a", 4000));
  talk.say(long("b", 3000));
  calls[0].done();
  await until(() => calls.length === 2);
  assert.equal(calls[1].talk.words, long("a", 4000));
  calls[1].done();
  await until(() => calls.length === 3);
  assert.equal(calls[2].talk.words, long("b", 3000));
});

test("what Claude won't sort is passed over, and the talk goes on", async (t) => {
  const { talk, calls, titles, told } = setUp(t);
  talk.say("something");
  await until(() => calls.length === 1);
  calls[0].error("refused");
  await until(() => !talk.pending);
  assert.equal(talk.refused, true);
  talk.say("call mom");
  talk.finish();
  await until(() => calls.length === 2);
  calls[1].add("Call mom");
  calls[1].done();
  await until(() => told.ends === 1);
  assert.equal(titles(), "Call mom");
});

test("speaking again before the last tasks have come goes on with the same talk", async (t) => {
  const { talk, calls, told } = setUp(t);
  talk.say("call mom");
  talk.finish();
  await until(() => calls.length === 1);
  talk.goOn();
  calls[0].add("Call mom");
  calls[0].done();
  await until(() => !talk.pending);
  assert.equal(told.ends, 0);
  talk.say("tomorrow", true);
  talk.finish();
  await until(() => calls.length === 2);
  assert.equal(calls[1].talk.earlier, "call mom");
  calls[1].change(1, "Call mom", TOMORROW);
  calls[1].done();
  await until(() => told.ends === 1);
});

test("nothing in a phrase: nothing to sort", async (t) => {
  const { talk, calls, told } = setUp(t);
  talk.hear(piece("one"));
  await until(() => calls.length === 1);
  calls[0].text("");
  calls[0].done();
  await until(() => !talk.pending);
  talk.finish();
  assert.deepEqual([calls.length, told.ends], [1, 1]);
});

test("a talk that is dropped changes nothing more", async (t) => {
  const { talk, calls, list, told } = setUp(t);
  talk.say("call mom");
  await until(() => calls.length === 1);
  talk.drop();
  assert.equal(calls[0].signal.aborted, true);
  calls[0].add("Call mom");
  calls[0].done();
  await tick(20);
  assert.deepEqual([list.length, told.ends, talk.pending], [0, 0, false]);
});

test("signed out: back to signing in", async (t) => {
  const { talk, calls, told } = setUp(t);
  talk.say("call mom");
  await until(() => calls.length === 1);
  calls[0].refuse(401);
  await until(() => told.out === 1);
  assert.deepEqual(told.fail, []);
});

test("entries are handed over the moment each is whole", () => {
  const take = entries();
  assert.deepEqual(take('{"tasks":[{"title":"a } [ \\" b","n":0'), []);
  assert.deepEqual(take('},{"title"'), [{ title: 'a } [ " b', n: 0 }]);
  assert.deepEqual(take(':"c","more":{"deep":[1]}}],"unfinished":"and {"}'), [{ title: "c", more: { deep: [1] } }]);
});

test("a change is made safe against the list it was written for", () => {
  const talk = { today: TODAY, day: TOMORROW, list: [task("Call mom"), task("Buy bread", TOMORROW)] };
  const run = (...raw) => {
    const seen = new Set();
    const gone = new Set();
    return raw.map((r) => changeOf(r, talk, seen, gone));
  };
  const raw = (what, n, title, date = TODAY, note = "") => ({ do: what, n, title, note, date });
  // Already there, in whatever case; twice in one answer; for a day that has gone.
  assert.deepEqual(run(raw("add", 0, "call Mom")), [null]);
  assert.deepEqual(run(raw("add", 0, "Run"), raw("add", 0, "run")), [{ type: "add", task: task("Run") }, null]);
  assert.deepEqual(run(raw("add", 0, "Run", "2020-01-01")), [{ type: "add", task: task("Run", TOMORROW) }]);
  // A number that isn't in the list: a change is a task all the same, a removal is nothing.
  assert.deepEqual(run(raw("change", 7, "Run"), raw("remove", 7, "Run")), [{ type: "add", task: task("Run") }, null]);
  assert.deepEqual(run(raw("change", 1, "Call mom")), [null]);
  assert.deepEqual(run(raw("change", 1, "Call mom", TOMORROW)), [{ type: "change", n: 1, task: task("Call mom", TOMORROW) }]);
  // Taken back and said again in one breath.
  assert.deepEqual(run(raw("remove", 1, "Call mom"), raw("add", 0, "Call mom")), [{ type: "remove", n: 1 }, { type: "add", task: task("Call mom") }]);
});

test("a request is read and made safe", () => {
  assert.equal(readAsk(null), "Invalid talk");
  assert.equal(readAsk({ today: "2020-01-01" }), "Invalid date");
  assert.equal(readAsk({ today: TODAY, list: [{ title: "", date: TODAY }] }), "Invalid list");
  const ask = readAsk({ today: TODAY, day: "2020-01-01", words: " a  b ", list: [task(" Call  mom ")], seconds: -1, voice: 1e9, last: "yes" });
  assert.deepEqual([ask.day, ask.words, ask.list[0].title, ask.seconds, ask.last, ask.sort], [TODAY, "a  b", "Call mom", 0, false, true]);
  assert.ok(ask.voice < 1000);
});

test("a thought left in the middle is read once, in front of the new words", () => {
  assert.equal(withoutEnd("Buy bread. And in the evening, I have to", "and in the evening i have to"), "Buy bread.");
  assert.equal(withoutEnd("buy bread", "and milk"), "buy bread");
  assert.equal(withoutEnd("buy bread", ""), "buy bread");
  const ask = readAsk({ today: TODAY, earlier: "Buy bread. And in the evening I have to", open: "and in the evening I have to", words: "water the plants" });
  const prompt = talkPrompt(ask);
  assert.match(prompt, /<earlier>\nBuy bread\.\n<\/earlier>/);
  assert.match(prompt, /<new>\nand in the evening I have to water the plants\n<\/new>/);
});

test("words a voice had no time to say were made up; the same words compare whatever their dots and capitals", () => {
  assert.equal(madeUp("Thank you for watching, see you in the next video", 0.3, 2, ""), true);
  assert.equal(madeUp("Call the bank", 1, 2, ""), false);
  assert.equal(madeUp("Buy milk", 0.3, 2, "Water the plants. Buy milk."), true);
  // Hardly any voice: a silence gives back what it was shown; a faint microphone gives what was said.
  assert.equal(madeUp("Buy milk", 0.01, 5, "Water the plants. Buy milk."), true);
  assert.equal(madeUp("Call mom tomorrow and buy some bread after work", 0.01, 4, "Water the plants. Buy milk."), false);
  // No telling how much of a voice there was.
  assert.equal(madeUp("Buy milk", 0, 2, "Water the plants. Buy milk."), false);
  assert.equal(sameWords("Позвони маме, ещё раз!", "позвони маме еще раз"), true);
  assert.equal(sameWords("", ""), false);
});
