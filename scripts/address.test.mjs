// The page's address (src/components/address.ts): days going by under a held arrow don't write it more often than Safari
// takes, and what stands in the browser's history is what was last seen. Run with `npm test`.
import { afterEach, beforeEach, mock, test } from "node:test";
import assert from "node:assert/strict";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
const { keepAddress, pushAddress, replaceAddress } = await import("../src/components/address.ts");

/** The browser's history as Safari keeps it: after a hundred changes in ten seconds the next one throws. */
let pages, at, changes;
let clock = Date.parse("2026-12-22T09:00:00Z");
const change = (write) => (_state, _title, to) => {
  // (Each of ours is two: Next.js writes it again.)
  for (let i = 0; i < 2; i++) {
    changes = [...changes.filter((ms) => Date.now() - ms < 10_000), Date.now()];
    if (changes.length > 100) throw new Error("SecurityError");
  }
  write(to);
};
beforeEach(() => {
  // (An hour after the last test: the module remembers when it last wrote.)
  mock.timers.enable({ apis: ["setTimeout", "Date"], now: (clock += 3600_000) });
  [pages, at, changes] = [["/"], 0, []];
  globalThis.window = {
    history: {
      replaceState: change((to) => (pages[at] = to)),
      pushState: change((to) => (pages = [...pages.slice(0, ++at), to])),
    },
  };
});
afterEach(() => {
  mock.timers.tick(1000);
  mock.timers.reset();
  delete globalThis.window;
});

/** Steps through so many days, one every `ms`. */
const steps = (from, count, ms) => {
  for (let i = 0; i < count; i++) {
    replaceAddress(`/?day=${from + i}`, {});
    mock.timers.tick(ms);
  }
};

test("one step is written at once", () => {
  replaceAddress("/?day=1", {});
  assert.deepEqual(pages, ["/?day=1"]);
});

test("an arrow held down for a minute: a few changes, and the last day in the end", () => {
  steps(0, 1800, 33);
  assert.ok(changes.length <= 4, `${changes.length} changes`);
  mock.timers.tick(300);
  assert.deepEqual(pages, ["/?day=1799"]);
});

test("tapped steadily, however fast: never more than Safari takes", () => {
  for (const ms of [120, 250, 299, 300, 301, 400]) assert.doesNotThrow(() => steps(0, 200, ms), `a step every ${ms} ms`);
});

test("another page right after the steps: the one before it stays with its last day", () => {
  steps(1, 5, 50);
  pushAddress("/?view=week&day=5", {});
  mock.timers.tick(1000);
  assert.deepEqual(pages, ["/?day=5", "/?view=week&day=5"]);
});

test("gone back before the pause: nothing is written into the page gone back to", () => {
  pushAddress("/?view=week", {});
  steps(1, 5, 50);
  at = 0;
  keepAddress();
  mock.timers.tick(1000);
  assert.deepEqual(pages, ["/", "/?day=1"]);
});
