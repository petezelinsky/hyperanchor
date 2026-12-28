// The app's sentences in Russian, Polish and Belarusian: ios/Shared/words-ru.json, words-pl.json and words-be.json, which
// `tr` and `trn` read (ios/Shared/Language.swift).
//   node scripts/ios-words.mjs             writes the lists; says what is missing, and fails if anything is
//   node scripts/ios-words.mjs --check     writes nothing
//   node scripts/ios-words.mjs --bare a b  shows the words in these files (or folders) of ios/ that aren't in tr() or trn()
// A sentence is the first text of tr("…"), rich("…"), mark("…") and of trn(n, "…", "…"). Its translation is the web's
// (src/lib/locales) wherever the web says the same; what only the app says is in ios/Locales/*.json:
//   { "Swipe up to close": { "ru": "…", "pl": "…", "be": "…" }, "{n} day left": { "ru": ["…", "…", "…"], … } }
import { readdir, readFile, mkdtemp, writeFile, rm, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import ts from "typescript";

const root = new URL("../", import.meta.url).pathname;
const LANGS = ["ru", "pl", "be"];
const args = process.argv.slice(2);

async function walk(path) {
  if ((await stat(path)).isFile()) return path.endsWith(".swift") ? [path] : [];
  const out = [];
  for (const e of await readdir(path, { withFileTypes: true })) out.push(...(await walk(join(path, e.name)).catch(() => [])));
  return out;
}

/** Swift, as far as it matters here: words, signs, and texts (`value`: null when something is put into it), each with its place. */
function tokens(src) {
  const out = [];
  let i = 0;
  const run = (end) => {
    let depth = 0;
    while (i < src.length) {
      const c = src[i];
      if (src.startsWith("//", i)) {
        while (i < src.length && src[i] !== "\n") i++;
      } else if (src.startsWith("/*", i)) {
        i = src.indexOf("*/", i + 2) + 2;
        if (i < 2) i = src.length;
      } else if (c === '"' || (c === "#" && /^#+"/.test(src.slice(i, i + 4)))) text();
      else if (/[\p{L}_]/u.test(c)) {
        const from = i;
        while (i < src.length && /[\p{L}\p{N}_]/u.test(src[i])) i++;
        out.push({ kind: "word", value: src.slice(from, i), at: from });
      } else {
        if (end === ")" && c === "(") depth++;
        if (end === ")" && c === ")" && depth-- === 0) {
          i++;
          return;
        }
        if (!/\s/.test(c)) out.push({ kind: "sign", value: c, at: i });
        i++;
      }
    }
  };
  const text = () => {
    const from = i;
    const raw = /^#*/.exec(src.slice(i))[0];
    i += raw.length;
    const many = src.startsWith('"""', i);
    const quote = (many ? '"""' : '"') + raw;
    i += many ? 3 : 1;
    const token = { kind: "text", value: "", at: from, filled: false };
    out.push(token);
    const esc = `\\${raw}`;
    while (i < src.length && !src.startsWith(quote, i)) {
      if (src.startsWith(esc, i)) {
        i += esc.length;
        const c = src[i++];
        if (c === "(") {
          token.filled = true;
          token.value += "\u0000";
          run(")");
        } else if (c === "u") {
          const close = src.indexOf("}", i);
          token.value += String.fromCodePoint(parseInt(src.slice(i + 1, close), 16));
          i = close + 1;
        } else token.value += { n: "\n", t: "\t", r: "\r", 0: "\0" }[c] ?? c;
      } else token.value += src[i++];
    }
    i += quote.length;
    token.end = i;
  };
  run(null);
  return out;
}

/** The texts of the calls of `names` in a file: what `tr` and the others are told. `inside`: the places of all of them. */
function calls(list) {
  const found = [];
  const inside = new Set();
  list.forEach((t, k) => {
    if (t.kind !== "word" || !["tr", "trn", "rich", "mark"].includes(t.value) || list[k + 1]?.value !== "(" || list[k + 1].kind !== "sign") return;
    if (list[k - 1]?.value === "func" || (list[k - 1]?.value === "." && list[k - 1].kind === "sign")) return;
    const parts = [[]];
    for (let j = k + 2, depth = 0; j < list.length; j++) {
      const { kind, value } = list[j];
      if (kind === "sign") {
        if ("([{".includes(value)) depth++;
        else if (")]}".includes(value) && depth-- === 0) break;
        else if (value === "," && depth === 0) {
          parts.push([]);
          continue;
        }
      }
      parts.at(-1).push(list[j]);
    }
    const texts = (part) => (part ?? []).filter((x) => x.kind === "text");
    if (t.value === "trn") {
      const [one, other] = [texts(parts[1])[0], texts(parts[2])[0]];
      found.push({ at: t.at, plural: true, key: one?.filled === false && other?.filled === false ? one.value : null });
      for (const x of [one, other]) if (x) inside.add(x.at);
    } else {
      // (either side of a ?: in it)
      for (const x of texts(parts[0])) {
        found.push({ at: x.at, plural: false, key: x.filled ? null : x.value });
        inside.add(x.at);
      }
    }
  });
  return { found, inside };
}

const line = (src, at) => src.slice(0, at).split("\n").length;

// ── The words that are still bare ──

if (args.includes("--bare")) {
  const NOT_SHOWN = /(accessibilityIdentifier|identifier|systemImage|systemName|symbol|forKey|forResource|withExtension|label|suiteName|named|key|id|name|contentsOf|URL|print|NSLog|Logger|fatalError|preconditionFailure|assertionFailure|precondition|assert|Regex|NSRegularExpression|dateFormat|identifier|setValue|forHTTPHeaderField|path|appending|hasPrefix|hasSuffix|contains|components|split|joined|separator|replacingOccurrences|firstIndex|lastIndex|range|of|with|register|Color|Image|UIImage|glyph|matching|starts)\s*[:(]\s*$/;
  let n = 0;
  for (const path of args.slice(args.indexOf("--bare") + 1)) {
    for (const file of await walk(join(root, "ios", path))) {
      const src = await readFile(file, "utf8");
      const list = tokens(src);
      const { inside } = calls(list);
      list.forEach((t, k) => {
        if (t.kind !== "text" || inside.has(t.at)) return;
        const words = t.value.replace(/\u0000/g, " ").trim();
        if (!/\p{L}{2}/u.test(words) || /^[a-z][\w.:/-]*$/i.test(words) && !/^[A-Z][a-z]+$/.test(words)) return;
        const before = src.slice(Math.max(0, t.at - 60), t.at);
        if (NOT_SHOWN.test(before) && !/accessibilityLabel|Label\($/.test(before)) return;
        if (/case \w+ = $/.test(before) || list[k - 1]?.value === "case") return;
        n++;
        console.log(`${file.replace(join(root, "ios/"), "")}:${line(src, t.at)}: ${JSON.stringify(t.value.replace(/\u0000/g, "\\(…)"))}`);
      });
    }
  }
  console.log(`${n} left.`);
  process.exit(0);
}

// ── The sentences the app says ──

const used = new Map();
const problems = [];
for (const dir of ["Hyperanchor", "HyperanchorWidget", "Shared"]) {
  for (const file of await walk(join(root, "ios", dir))) {
    if (file.endsWith("Shared/Language.swift")) continue;
    const src = await readFile(file, "utf8");
    for (const { at, plural, key } of calls(tokens(src)).found) {
      const where = `${file.replace(root, "")}:${line(src, at)}`;
      if (key === null) {
        problems.push(`${where}: a sentence with something put into it: put it in by name, tr("… {name}", ["name": name])`);
        continue;
      }
      const had = used.get(key);
      if (had && had.plural !== plural) problems.push(`${where}: "${key}" is used both as a count (trn) and as a plain sentence (tr), see ${had.where}`);
      if (!had) used.set(key, { plural, where });
    }
  }
}

// ── The lists: the web's, and the app's own ──

const dir = await mkdtemp(join(tmpdir(), "hyperanchor-words-"));
const web = {};
for (const lang of LANGS) {
  const src = await readFile(join(root, `src/lib/locales/${lang}.ts`), "utf8");
  const js = ts.transpileModule(src, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 } }).outputText;
  await writeFile(join(dir, `${lang}.mjs`), js);
  web[lang] = (await import(join(dir, `${lang}.mjs`)))[lang];
}
await rm(dir, { recursive: true });
const own = new Map();
for (const file of (await readdir(join(root, "ios/Locales"))).filter((f) => f.endsWith(".json")).sort()) {
  for (const [key, entry] of Object.entries(JSON.parse(await readFile(join(root, "ios/Locales", file), "utf8")))) {
    if (own.has(key) && JSON.stringify(own.get(key).entry) !== JSON.stringify(entry)) problems.push(`"${key}" is said in two ways, in ${own.get(key).file} and in ${file}`);
    own.set(key, { file, entry });
  }
}

/** As the web sets its lines (`typeset`): none ends on a word of one or two letters, nor begins with a dash. */
const typeset = (s) => s.replace(/(?<!\p{L})(\p{L}{1,2}) (?=\S)/gu, "$1\u00a0").replace(/ (?=—)/g, "\u00a0");
const holes = (s) => [...s.matchAll(/\{(\w+)\}/g)].map((m) => m[1]);

const lists = Object.fromEntries(LANGS.map((lang) => [lang, {}]));
const missing = [];
for (const [key, { plural, where }] of [...used].sort(([a], [b]) => (a < b ? -1 : 1))) {
  const absent = [];
  for (const lang of LANGS) {
    const e = own.get(key)?.entry[lang] ?? web[lang][key];
    if (e === undefined) {
      absent.push(lang);
      continue;
    }
    if (plural !== Array.isArray(e)) {
      problems.push(`${lang}: "${key}" should be ${plural ? "three forms [one, few, many]" : "one sentence"} (${where})`);
      continue;
    }
    const forms = plural ? e : [e];
    if (plural && forms.length !== 3) problems.push(`${lang}: "${key}" needs three forms (${where})`);
    // Russian and Belarusian say 21, 31, 101 the way they say 1: the first form has to name the number if the others do.
    if (plural && lang !== "pl" && holes(e[1] ?? "").includes("n") && !holes(e[0]).includes("n")) problems.push(`${lang}: "${key}" → "${e[0]}": it is said of 21 and 31 as well, so it needs {n}`);
    for (const form of forms) {
      const extra = holes(form).filter((h) => !holes(key).includes(h) && !(plural && h === "n"));
      if (extra.length) problems.push(`${lang}: "${key}" → "${form}": {${extra.join("}, {")}} is not in the English sentence`);
    }
    lists[lang][key] = plural ? e.map(typeset) : typeset(e);
  }
  if (absent.length) missing.push(`"${key}" has no ${absent.join(", ")} (${where})`);
}
for (const [key, { file }] of own) if (!used.has(key)) problems.push(`${file}: "${key}" is not said in the app any more`);

if (!args.includes("--check")) for (const lang of LANGS) await writeFile(join(root, `ios/Shared/words-${lang}.json`), `${JSON.stringify(lists[lang], null, 1)}\n`);
if (args.includes("--missing")) console.log(JSON.stringify([...used].filter(([key]) => LANGS.some((l) => (own.get(key)?.entry[l] ?? web[l][key]) === undefined)).map(([key, v]) => (v.plural ? [key] : key)), null, 1));
if (problems.length || missing.length) {
  console.error([...problems, ...(args.includes("--missing") ? [] : missing)].join("\n"));
  console.error(`\n${problems.length} problems, ${missing.length} not translated; ${used.size} sentences in the app.`);
  process.exit(1);
}
console.log(`${used.size} sentences in the app, each in Russian, Polish and Belarusian (${own.size} of them its own).`);
