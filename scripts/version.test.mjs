// A page left open and a newer version of the site (src/lib/newVersion.ts): when it looks, and when it comes again.
// Run with `npm test`.
import { afterEach, beforeEach, mock, test } from "node:test";
import assert from "node:assert/strict";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
const { filesIn, watchVersion, LATELY, LEFT, MOST, UNTOUCHED } = await import("../src/lib/newVersion.ts");

const NOW = Date.parse("2026-12-22T09:00:00Z");
beforeEach(() => mock.timers.enable({ apis: ["setTimeout", "Date"], now: NOW }));
afterEach(() => mock.timers.reset());

/** Whatever was asked has been answered. */
const heard = () => new Promise((done) => setImmediate(done));
/** Time goes by, a minute at a time, with the answers that come meanwhile. */
async function pass(ms) {
  for (let left = ms; left > 0; left -= 60_000) {
    mock.timers.tick(Math.min(60_000, left));
    await heard();
  }
}
/** A page of version "a", on a site of version `live`. `page` is what the test changes; it counts what the page did. */
function open({ live = "b", kept = new Map(), ...o } = {}) {
  const page = { live, asked: 0, came: 0, busy: false, untouched: null, kept, answer: () => Promise.resolve(page.live), ready: async () => true, ...o };
  page.watch = watchVersion({
    mine: "a",
    ask: () => (page.asked++, page.answer()),
    ready: () => page.ready(),
    atRest: (untouched) => ((page.untouched = untouched), !page.busy),
    kept: { getItem: (k) => kept.get(k) ?? null, setItem: (k, v) => kept.set(k, v) },
    // (Loaded again, this page is gone.)
    come: () => (page.came++, page.watch.stop()),
  });
  return page;
}

test("back on the page, the person gets the newer version", async () => {
  const page = open({ live: "a" });
  page.watch.touched();
  page.watch.left();
  await pass(20 * 60_000);
  page.live = "b";
  page.watch.back();
  await heard();
  assert.equal(page.came, 1);
  assert.equal(page.untouched, 20 * 60_000);
});

test("nothing new, or no telling: the page stays", async () => {
  for (const live of ["a", null]) {
    const page = open({ live });
    page.watch.back();
    await heard();
    assert.deepEqual([page.asked, page.came], [1, 0]);
  }
  const offline = open({ answer: () => Promise.reject(new TypeError("Failed to fetch")) });
  offline.watch.back();
  await heard();
  assert.equal(offline.came, 0);
});

test("the tab and its window both say so: it asks once", async () => {
  const page = open({ live: "a" });
  page.watch.back();
  page.watch.back();
  await heard();
  assert.equal(page.asked, 1);
});

test("touched before the answer came: not now", async () => {
  let answer;
  const page = open({ answer: () => new Promise((done) => (answer = done)) });
  page.watch.back();
  mock.timers.tick(150);
  page.watch.touched();
  answer("b");
  await heard();
  assert.equal(page.came, 0);
});

test("back with a click on the page itself, whichever is heard first: not now", async () => {
  for (const heardFirst of ["touched", "back"]) {
    const page = open();
    page.watch[heardFirst]();
    page.watch[heardFirst === "back" ? "touched" : "back"]();
    await heard();
    assert.deepEqual([page.asked, page.came], [1, 0]);
    page.watch.stop();
  }
});

test("a newer version that fails doesn't take the place of a page that works", async () => {
  const page = open({ ready: async () => false });
  page.watch.back();
  await heard();
  assert.deepEqual([page.came, page.kept.size], [0, 0]);
  // Mended, it is taken.
  page.ready = async () => true;
  page.watch.left();
  await pass(LEFT);
  assert.equal(page.came, 1);
});

test("touched while the newer version was starting up: not now", async () => {
  let started;
  const page = open({ ready: () => new Promise((done) => (started = done)) });
  page.watch.back();
  await heard();
  mock.timers.tick(900);
  page.watch.touched();
  started(true);
  await heard();
  assert.equal(page.came, 0);
});

test("in the middle of something it waits, and comes the next time", async () => {
  const page = open({ busy: true });
  page.watch.back();
  await heard();
  assert.equal(page.came, 0);
  page.busy = false;
  page.watch.left();
  await pass(LEFT);
  assert.equal(page.came, 1);
});

test("while the person is away it looks more and more seldom", async () => {
  const page = open({ live: "a" });
  page.watch.left();
  await pass(LEFT - 1000);
  assert.equal(page.asked, 0);
  await pass(1000);
  assert.equal(page.asked, 1);
  await pass(62 * 60_000); // after 1, 3, 7, 15, 31 and 63 minutes
  assert.equal(page.asked, 6);
  await pass(5 * MOST); // …and every hour from then on
  assert.equal(page.asked, 11);
  page.live = "b";
  await pass(MOST);
  assert.equal(page.came, 1);
});

test("in front of the person it waits until nobody has touched it for a while", async () => {
  const page = open();
  page.watch.touched();
  for (let i = 0; i < 5; i++) {
    await pass(UNTOUCHED - 60_000);
    page.watch.touched();
  }
  assert.equal(page.asked, 0);
  await pass(UNTOUCHED);
  assert.deepEqual([page.asked, page.came], [1, 1]);
  assert.ok(page.untouched >= UNTOUCHED && LATELY < UNTOUCHED);
});

test("it never comes over and over for the same version", async () => {
  // (Each `open` is the page after a reload: still the old version, with what the last one kept.)
  const kept = new Map();
  const first = open({ kept });
  first.watch.back();
  await heard();
  assert.equal(first.came, 1);
  const again = open({ kept });
  again.watch.back();
  await heard();
  await pass(MOST - 60_000);
  again.watch.back();
  await heard();
  assert.equal(again.came, 0);
  again.watch.stop();
  // One newer still is another matter…
  const newer = open({ kept, live: "c" });
  newer.watch.back();
  await heard();
  assert.equal(newer.came, 1);
  // …and so is the same one, an hour later.
  await pass(MOST);
  const later = open({ kept, live: "c" });
  later.watch.back();
  await heard();
  assert.equal(later.came, 1);
});

test("nowhere to keep that it came: it stays", async () => {
  const page = open();
  const full = watchVersion({
    mine: "a",
    ask: async () => "b",
    ready: async () => true,
    atRest: () => true,
    kept: {
      getItem: () => null,
      setItem: () => {
        throw new DOMException("full", "QuotaExceededError");
      },
    },
    come: () => page.came++,
  });
  full.back();
  await heard();
  assert.equal(page.came, 0);
});

test("stopped, it looks no more", async () => {
  const page = open();
  page.watch.left();
  page.watch.stop();
  await pass(2 * MOST);
  assert.equal(page.asked, 0);
});

test("the files of a newer version are found in the page, and in each other", () => {
  // As the site is built here, and with a deployment's mark on the address…
  assert.deepEqual(filesIn('<link rel="stylesheet" href="/_next/static/chunks/0jj3gt8i4g9dk.css"/><script src="/_next/static/chunks/turbopack-0h64i-ez.js?dpl=dpl_9x" async="">'), [
    "static/chunks/0jj3gt8i4g9dk.css",
    "static/chunks/turbopack-0h64i-ez.js?dpl=dpl_9x",
  ]);
  // …and as Vercel lays it out. (What the page says about them is written inside quotes of its own.)
  assert.deepEqual(filesIn('t.v(c=>Promise.all(["static/immutable/chunks/0r5c~v4z.js","static/immutable/chunks/1cqi_v8klk-rw.js"].map(c=>t.l(c))'), [
    "static/immutable/chunks/0r5c~v4z.js",
    "static/immutable/chunks/1cqi_v8klk-rw.js",
  ]);
  assert.deepEqual(filesIn('[\\"/_next/static/immutable/chunks/2kejj6tfo7u_y.js\\",\\"/_next/static/immutable/media/449ca871b3feda0d-s.p.woff2\\"]'), ["static/immutable/chunks/2kejj6tfo7u_y.js"]);
  assert.deepEqual(filesIn("no files here"), []);
});
