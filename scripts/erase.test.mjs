// Erasing all data and deleting the account, on the browser's side (src/components/erase.ts): what is forgotten, what
// stays, and that nothing is sent meanwhile. Run with `npm test`.
import { afterEach, beforeEach, test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { register } from "node:module";

register("./web-modules.mjs", import.meta.url);
const { eraseData, forgetAccount } = await import("../src/components/erase.ts");
const { outbox } = await import("../src/components/outbox.ts");

const ME = "google:1";
const OTHER = "google:12";
const QUEUES = [`hyperanchor:outbox:${ME}`, `hyperanchor:goals-outbox:${ME}`];
/** What goes with the data. */
const DATA = {
  // (Changes waiting each under a key of its own, and the one list an earlier version kept.)
  [`${QUEUES[0]}:0mjh1q2w3.abc123`]: '{"kind":"create"}',
  [`${QUEUES[0]}:0mjh1q2w4.abc123`]: '{"kind":"patch"}',
  [`${QUEUES[1]}:0mjh1q2w5.abc123`]: '{"kind":"create"}',
  [QUEUES[0]]: '[{"kind":"create"}]',
  [`hyperanchor:goals-plan:${ME}`]: '{"until":1}',
  [`hyperanchor:habits-passed:${ME}`]: '[{"key":"run"}]',
  "hyperanchor:goals-rested": '{"day":"2026-12-21","goals":["g1"]}',
  [`hyperanchor:agent:${ME}`]: '{"day":"2026-12-21","runs":[{"words":"Plan tomorrow"}]}',
};
/** What is the account's own, but not data. */
const ACCOUNT = { [`hyperanchor:ai-consent:${ME}`]: "yes", [`hyperanchor:live-words:${ME}`]: "no" };
/** What belongs to the browser, or to someone else who signs in here. */
const BROWSER = { "hyperanchor:theme": "dark", "hyperanchor:lang": "pl", [`hyperanchor:outbox:${OTHER}:0mjh1q2w3.abc123`]: '{"kind":"create"}', [`hyperanchor:ai-consent:${OTHER}`]: "yes" };

const real = Object.getOwnPropertyDescriptors(globalThis);
const stub = (name, value) => Object.defineProperty(globalThis, name, { value, configurable: true, writable: true });
const NAMES = ["localStorage", "fetch", "navigator"];
/** The browser's storage: its keys are the object's own, as in a browser. */
const kept = () => ({ ...localStorage });
/** The locks held right now. */
let locks;
let requests;
/** What the server answers, or an error it never got to answer. */
let answer;

beforeEach(() => {
  locks = [];
  requests = [];
  answer = async () => new Response('{"tasks":1,"goals":1}');
  const store = Object.create({
    getItem(k) { return Object.hasOwn(this, k) ? this[k] : null; },
    setItem(k, v) { this[k] = String(v); },
    removeItem(k) { delete this[k]; },
  });
  stub("localStorage", Object.assign(store, DATA, ACCOUNT, BROWSER));
  stub("navigator", {
    locks: {
      async request(name, work) {
        locks.push(name);
        try {
          return await work();
        } finally {
          locks.splice(locks.indexOf(name), 1);
        }
      },
    },
  });
  stub("fetch", async (url, init) => {
    requests.push({ url, method: init.method, locks: [...locks], storage: kept() });
    return answer();
  });
});
afterEach(() => {
  for (const name of NAMES) {
    if (real[name]) Object.defineProperty(globalThis, name, real[name]);
    else delete globalThis[name];
  }
});

test("erased: the data goes, the settings, the theme and the consent stay", async () => {
  assert.equal(await eraseData(ME), true);
  assert.deepEqual(kept(), { ...ACCOUNT, ...BROWSER });
});

test("the server couldn't, or wasn't reached: false, and nothing here has changed", async () => {
  const before = kept();
  for (const no of [async () => new Response("", { status: 500 }), async () => new Response("", { status: 401 }), async () => Promise.reject(new TypeError("offline"))]) {
    answer = no;
    assert.equal(await eraseData(ME), false);
    assert.deepEqual(kept(), before);
    assert.deepEqual(locks, []);
  }
});

test("asked once, while both queues are held, and they are let go afterwards", async () => {
  const before = kept();
  await eraseData(ME);
  assert.deepEqual(requests, [{ url: "/api/account/data", method: "DELETE", locks: QUEUES, storage: before }]);
  assert.deepEqual(locks, []);
});

test("a browser without locks erases all the same", async () => {
  stub("navigator", {});
  assert.equal(await eraseData(ME), true);
  assert.deepEqual(kept(), { ...ACCOUNT, ...BROWSER });
});

test("what the app itself put in line goes, and nobody else's", async () => {
  for (const line of QUEUES) outbox(line).add({ kind: "create", title: "Pack" });
  outbox(`hyperanchor:outbox:${OTHER}`).add({ kind: "create", title: "Theirs" });
  await eraseData(ME);
  for (const line of QUEUES) assert.deepEqual(outbox(line).read(), []);
  assert.deepEqual(outbox(`hyperanchor:outbox:${OTHER}`).read().map(({ title }) => title), [undefined, "Theirs"]);
});

test("the keys are the ones the app keeps its changes under", async () => {
  const read = (path) => readFile(new URL(`../src/components/${path}`, import.meta.url), "utf8");
  for (const [path, ...names] of [
    ["useTasks.ts", "outbox"],
    ["goals/useGoals.ts", "goals-outbox", "goals-plan"],
    ["agent/useAgent.ts", "agent"],
    ["prefs.ts", "habits-passed"],
  ]) {
    const source = await read(path);
    for (const name of names) assert.ok(source.includes(`\`hyperanchor:${name}:\${account}\``), `${path} keeps hyperanchor:${name}`);
  }
  assert.ok((await read("prefs.ts")).includes('"hyperanchor:goals-rested"'));
});

test("the account deleted: nothing of it stays, the consent included", () => {
  forgetAccount(ME);
  assert.deepEqual(kept(), BROWSER);
});
