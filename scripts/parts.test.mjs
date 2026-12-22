// The rules a task's parts follow, the same on the server and in the page (src/lib/parts.ts): how a change made from a
// copy that is behind goes into the parts as they are now, and how ticking a whole task ticks its parts and opening it
// opens them again. Run with `npm test`.
import { after, test } from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import ts from "typescript";

const dir = await mkdtemp(join(tmpdir(), "hyperanchor-parts-"));
after(() => rm(dir, { recursive: true, force: true }));
const source = await readFile(new URL("../src/lib/parts.ts", import.meta.url), "utf8");
const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 } }).outputText;
await writeFile(join(dir, "parts.mjs"), js);
const { mergeParts, sameParts, settleParts } = await import(join(dir, "parts.mjs"));

/** A part, open unless said otherwise. */
const p = (id, done = false, extra = {}) => ({ id, title: id.toUpperCase(), size: null, done, ...extra });
/** Parts in one line: id, box (✓ or ☐), and * for a part ticked along with its task. */
const ids = (l) => (l ?? []).map((x) => x.id + (x.done ? "✓" : "☐") + (x.withTask ? "*" : "")).join(" ");

test("stale tab ticks one part: the iPhone's completion stays", () => {
  const base = [p("a"), p("b"), p("c")];
  const now = settleParts({ done: false, parts: base }, { done: true }).parts; // iPhone ticked the task
  const next = [p("a"), p("b", true), p("c")];
  const merged = mergeParts(now, base, next);
  assert.equal(ids(merged), "a✓* b✓ c✓*");
  assert.equal(settleParts({ done: true, parts: now }, { parts: merged }).done, true);
});

test("a part added elsewhere survives a stale edit, in its place", () => {
  const base = [p("a"), p("b")];
  const now = [p("a"), p("x"), p("b")];
  assert.equal(ids(mergeParts(now, base, [p("a", true), p("b")])), "a✓ x☐ b☐");
});

test("two tabs tick different parts: both stay ticked", () => {
  const base = [p("a"), p("b"), p("c")];
  const afterFirst = mergeParts(base, base, [p("a", true), p("b"), p("c")]);
  assert.equal(ids(mergeParts(afterFirst, base, [p("a"), p("b"), p("c", true)])), "a✓ b☐ c✓");
});

test("removal and addition by this change; removed elsewhere stays removed", () => {
  const base = [p("a"), p("b"), p("c")];
  const now = [p("a"), p("c")]; // b removed elsewhere
  assert.equal(ids(mergeParts(now, base, [p("b", true), p("c"), p("n")])), "c☐ n☐");
});

test("a new part goes after the one before it in this change", () => {
  const base = [p("a"), p("b")];
  const now = [p("a"), p("b"), p("x")];
  assert.equal(ids(mergeParts(now, base, [p("n"), p("a"), p("m"), p("b")])), "n☐ a☐ m☐ b☐ x☐");
});

test("a move takes this change's order; parts added elsewhere keep their neighbour", () => {
  const base = [p("a"), p("b"), p("c")];
  const now = [p("a"), p("x"), p("b"), p("c")];
  assert.equal(ids(mergeParts(now, base, [p("c"), p("a"), p("b")])), "c☐ a☐ x☐ b☐");
});

test("no move keeps the order now, even when moved elsewhere", () => {
  const base = [p("a"), p("b"), p("c")];
  const now = [p("c"), p("b"), p("a")];
  assert.equal(ids(mergeParts(now, base, [p("a"), p("b", true), p("c")])), "c☐ b✓ a☐");
});

test("the same change twice gives the same parts", () => {
  const base = [p("a"), p("b")];
  const next = [p("a", true), p("n"), p("b")];
  const once = mergeParts([p("a"), p("b"), p("x")], base, next);
  assert.ok(sameParts(once, mergeParts(once, base, next)));
});

test("a change made from now is the list it sends (replace)", () => {
  const now = [p("a", true, { withTask: true }), p("b", true)];
  const next = [p("b", false), p("c"), p("a", true, { withTask: true, title: "Renamed" })];
  const merged = mergeParts(now, now, next);
  assert.equal(ids(merged), "b☐ c☐ a✓*");
  assert.equal(merged[2].title, "Renamed");
});

test("titles and sizes change only where this change changed them", () => {
  const base = [p("a", false, { title: "One", size: 1 })];
  const now = [p("a", false, { title: "One (phone)", size: 1 })];
  const merged = mergeParts(now, base, [p("a", false, { title: "One", size: 3 })]);
  assert.equal(merged[0].title, "One (phone)");
  assert.equal(merged[0].size, 3);
});

test("a part's box changed by hand is its own again", () => {
  const now = [p("a", true, { withTask: true }), p("b", true, { withTask: true })];
  const opened = mergeParts(now, now, [p("a", false, { withTask: true }), p("b", true, { withTask: true })]);
  assert.equal(ids(opened), "a☐ b✓*");
  // Undo ticks it again as it was, so opening the task then opens both.
  const undone = mergeParts(opened, opened, now);
  assert.equal(ids(undone), "a✓* b✓*");
  assert.equal(ids(settleParts({ done: true, parts: undone }, { done: false }).parts), "a☐ b☐");
  assert.equal(ids(mergeParts(opened, opened, [p("a", true), p("b", true, { withTask: true })])), "a✓ b✓*");
});

test("removing every part leaves none", () => {
  assert.equal(mergeParts([p("a"), p("x")], [p("a")], null)?.length, 1); // x was added elsewhere
  assert.equal(mergeParts([p("a")], [p("a")], null), null);
  assert.equal(mergeParts(null, null, null), null);
});

test("tick then open again leaves the parts as they were (older clients' Undo)", () => {
  const parts = [p("a", true), p("b"), p("c")];
  const ticked = settleParts({ done: false, parts }, { done: true });
  assert.equal(ids(ticked.parts), "a✓ b✓* c✓*");
  const opened = settleParts({ done: true, parts: ticked.parts }, { done: false });
  assert.equal(opened.done, false);
  assert.equal(ids(opened.parts), "a✓ b☐ c☐");
});

test("a task finished part by part opens all its parts", () => {
  const parts = [p("a", true), p("b", true)];
  assert.equal(ids(settleParts({ done: true, parts }, { done: false }).parts), "a☐ b☐");
});

test("ticking a done task or opening an open one changes nothing", () => {
  const parts = [p("a", true), p("b")];
  assert.deepEqual(settleParts({ done: false, parts }, { done: false }), { done: false });
  const all = [p("a", true), p("b", true)];
  assert.equal(ids(settleParts({ done: true, parts: all }, { done: true }).parts), "a✓ b✓");
});
