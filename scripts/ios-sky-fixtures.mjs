// Runs the web's starry sky helpers (src/components/sky/color.ts, noise.ts, murmur.ts) and the plan of the words said
// becoming the tasks (src/components/voice/landing.ts) on fixed inputs, and writes the answers to
// ios/HyperanchorTests/Fixtures/sky-fixtures.json. The iOS unit tests (SkyParityTests) check that the Swift ports in
// ios/Hyperanchor/Features/Voice/ give the same ones. Re-run after changing any of them:
//   node scripts/ios-sky-fixtures.mjs

import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import ts from "typescript";

const root = new URL("../", import.meta.url);
const OUT = new URL("ios/HyperanchorTests/Fixtures/sky-fixtures.json", root);

// Transpile the TypeScript modules to plain ES modules in a temp folder (`landings` isn't exported: it is, here).
const dir = await mkdtemp(join(tmpdir(), "hyperanchor-sky-"));
const modules = [
  ["src/components/sky/color.ts", "color", ""],
  ["src/components/sky/noise.ts", "noise", ""],
  ["src/components/sky/engine.ts", "engine", ""],
  ["src/components/sky/murmur.ts", "murmur", ""],
  ["src/components/voice/landing.ts", "landing", "\nexport { landings };\n"],
];
for (const [path, name, extra] of modules) {
  const src = (await readFile(new URL(path, root), "utf8")) + extra;
  const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 } }).outputText;
  await writeFile(join(dir, `${name}.mjs`), js.replace(/from "\.\/(\w+)"/g, 'from "./$1.mjs"'));
}
const color = await import(join(dir, "color.mjs"));
const noise = await import(join(dir, "noise.mjs"));
const { murmur } = await import(join(dir, "murmur.mjs"));
const { landings } = await import(join(dir, "landing.mjs"));
await rm(dir, { recursive: true });

// Deterministic pseudo-random numbers (mulberry32).
let seed = 20261216;
const rand = () => {
  seed |= 0;
  seed = (seed + 0x6d2b79f5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const pick = (list) => list[Math.floor(rand() * list.length)];

// --- The palettes, from the tokens -------------------------------------------------------------------------------------
const tokens = JSON.parse(await readFile(new URL("design/tokens.json", root), "utf8"));
const token = (name) => {
  const look = (node) => {
    if (!node || typeof node !== "object") return null;
    if (node[name]) return node[name];
    for (const child of Object.values(node)) {
      const found = look(child);
      if (found) return found;
    }
    return null;
  };
  const found = look(tokens);
  if (!found) throw new Error(`No token ${name}`);
  return found;
};
const theme = (side) => {
  const star = color.parseColor(token("sky-star")[side]);
  const cloud = color.parseColor(token("sky-cloud")[side]);
  const hot = color.parseColor(token("sky-hot")[side]);
  return {
    night: color.oklab(star)[0] > 0.6,
    colors: color.palette(star, cloud, hot).map((css) => css.match(/\d+/g).map(Number)),
  };
};

// --- The arithmetic --------------------------------------------------------------------------------------------------
const hash = [];
for (let n = 0; n < 200; n++) {
  const i = Math.floor(rand() * 400) - 200;
  const j = Math.floor(rand() * 400) - 200;
  const k = Math.floor(rand() * 64);
  hash.push({ ijk: [i, j, k], value: noise.hash3(i, j, k) });
}
const gnoise = [];
for (let n = 0; n < 300; n++) {
  const xyz = [(rand() - 0.5) * 40, (rand() - 0.5) * 40, rand() * 600];
  gnoise.push({ xyz, value: noise.gnoise(...xyz) });
}
const curves = [];
for (const points of [[0.62, 0, 0.18, 1], [0.65, 0, 0.15, 1], [0.2, 0.8, 0.2, 1], [0.4, 0, 1, 1], [0.25, 0.1, 0.25, 1]]) {
  const ease = noise.bezier(...points);
  for (const x of [-0.1, 0, 0.001, 0.1, 0.25, 0.33, 0.5, 0.62, 0.75, 0.9, 0.999, 1, 1.2]) curves.push({ points, x, value: ease(x) });
}
const smooth = [];
for (let n = 0; n < 40; n++) {
  const a = rand() * 4;
  const b = a + 0.1 + rand() * 6;
  const x = rand() * 12 - 2;
  smooth.push({ abx: [a, b, x], smooth: noise.smooth(a, b, x), smoother: noise.smoother(a, b, x) });
}
const murmurs = [];
for (let n = 0; n < 120; n++) {
  const t = n * 0.0537 + rand() * 0.01;
  murmurs.push({ t, bands: Array.from(murmur(t, new Float32Array(16))) });
}

// --- The landing plan --------------------------------------------------------------------------------------------------
const words = (text) => text.split(/\s+/).filter(Boolean);
const cases = [
  {
    said: "Tomorrow call the dentist about the crown and buy oat milk. On Friday book the flights for March, window seat.",
    tasks: [
      ["Call the dentist about the crown", "Tomorrow"],
      ["Buy oat milk", "Tomorrow"],
      ["Book the flights for March", "Fri, Oct 23"],
    ],
  },
  {
    said: "On Tuesday buy a gift for Mia and call the plumber today",
    tasks: [
      ["Buy a gift for Mia", "Tue, Oct 27"],
      ["Call the plumber", "Today"],
    ],
  },
  { said: "a gift for Mia on Saturday", tasks: [["A gift for Mia", "Sat, Oct 24"]] },
  { said: "Book the dentist's appointment next Monday", tasks: [["Book dentist appointment", "Mon, Oct 26"]] },
  { said: "Friday: pay the rent, then the rent again", tasks: [["Pay the rent", "Fri, Oct 23"], ["Pay the rent again", "Fri, Oct 23"]] },
  { said: "email Sam the quarterly report", tasks: [["Send Sam the quarterly report", "Today"]] },
  { said: "", tasks: [["Water the plants", "Today"]] },
  { said: "water the plants", tasks: [] },
  { said: "Завтра позвонить маме и купить хлеб", tasks: [["Позвонить маме", "Завтра"], ["Купить хлеб", "Завтра"]] },
  { said: "W piątek zadzwonić do banku 📞 i kupić mleko", tasks: [["Zadzwonić do banku", "Pt, 23 paź"], ["Kupić mleko", "Pt, 23 paź"]] },
  { said: "  spaces\tand odd   breaks\nhere ", tasks: [["Spaces and odd breaks", "Today"], ["Here", "Today"]] },
  { said: "I I I a a a b", tasks: [["I a b", "Today"], ["A", "Today"]] },
];
const BANK = [
  "call", "the", "dentist", "about", "crown", "and", "buy", "oat", "milk", "on", "friday", "book", "flights", "for", "march",
  "tomorrow", "today", "tuesday", "a", "gift", "Mia", "plumber", "pay", "rent", "report", "send", "Sam", "quarterly",
  "monday", "water", "plants", "walk", "30-minute", "bank's", "banking", "review", "reviews", "at", "9", "o'clock", "x",
];
const LABELS = ["Today", "Tomorrow", "Fri, Oct 23", "Mon, Oct 26", "Tue, Oct 27", "Wed, Nov 4", "Sat, Oct 24", ", Oct", "Th"];
for (let n = 0; n < 60; n++) {
  const spoken = Array.from({ length: Math.floor(rand() * 24) }, () => pick(BANK));
  const tasks = Array.from({ length: Math.floor(rand() * 5) }, () => {
    const title = Array.from({ length: 1 + Math.floor(rand() * 5) }, () => pick(BANK)).join(" ");
    return [title.charAt(0).toUpperCase() + title.slice(1), pick(LABELS)];
  });
  cases.push({ said: spoken.join(rand() < 0.2 ? "  " : " "), tasks });
}
const landing = cases.map(({ said, tasks }) => {
  const spoken = words(said);
  const list = tasks.map(([title, day]) => ({ title, day }));
  return { said, spoken, tasks: list, landings: landings(spoken, list) };
});

await writeFile(
  OUT,
  JSON.stringify({ light: theme("light"), dark: theme("dark"), hash, gnoise, curves, smooth, murmur: murmurs, landing }, null, 1) + "\n",
);
console.log(`Wrote ${OUT.pathname}: ${landing.length} landing cases, ${murmurs.length} murmurs, ${gnoise.length} noise samples.`);
