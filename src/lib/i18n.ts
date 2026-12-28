import { createElement, Fragment, type ReactNode } from "react";
import { setDateLocale } from "./dates";
import { be } from "./locales/be";
import { pl } from "./locales/pl";
import { ru } from "./locales/ru";

/**
 * The interface in four languages. The words in the code are the English ones, and they are the key as well: `tr("Add
 * task")` gives "Add task" in English and looks the same sentence up in the Russian, the Polish or the Belarusian list
 * (locales/ru.ts, locales/pl.ts, locales/be.ts) otherwise; a sentence a list doesn't have stays English. So nothing has
 * to be named twice, and the code still reads as what it says. `node scripts/i18n-check.mjs` checks that every sentence
 * in the code is in every list, with the same {placeholders}.
 *
 * - `tr("Good morning, {name}", { name })`: a sentence, with values put in.
 * - `trn(n, "{n} task", "{n} tasks")`: a count. English has two forms; Russian, Polish and Belarusian have three
 *   (1 задача, 2 задачи, 5 задач), kept as a list of three under the singular sentence.
 * - `rich("Done {n} of {total}", { n: <b>3</b>, total })`: the same with pieces of the page put in.
 * - `m("Rising")`: only marks a sentence for the lists, where it is kept as data and translated when shown.
 * - `tr("Open|action")`: a note after a bar tells two meanings of one English word apart; it is never shown.
 *
 * Which language: chosen in Settings and kept on this device. Until a choice is made, a browser in Belarusian gets
 * Belarusian, and any other English. Dates follow it (dates.ts); so do numbers. The app itself is drawn in the browser
 * only, so the language is known before anything is on screen. The main page and sign-in are drawn by the server in the
 * language the browser asks for, or the one picked there (`trIn`, `langAsked`); whoever goes on from there into the app
 * keeps it. The legal pages stay in English.
 */
export type Lang = "en" | "ru" | "pl" | "be";
/** Each language by its own name, as Settings offers them. */
export const LANGS: { code: Lang; name: string }[] = [
  { code: "en", name: "English" },
  { code: "ru", name: "Русский" },
  { code: "pl", name: "Polski" },
  { code: "be", name: "Беларуская" },
];
export const isLang = (v: unknown): v is Lang => v === "en" || v === "ru" || v === "pl" || v === "be";

/** A sentence in another language; for a count, its three forms: one, a few, many (1 задача, 2 задачи, 5 задач). */
export type Entry = string | readonly [one: string, few: string, many: string];
export type Dict = Readonly<Record<string, Entry>>;
export type Vars = Record<string, string | number>;

const DICTS: Record<Lang, Dict | null> = { en: null, ru, pl, be };
/** How each language counts (1 задача, 2 задачы, 5 задач). */
const TAGS: Record<Lang, string> = { en: "en-US", ru: "ru-RU", pl: "pl-PL", be: "be-BY" };
/**
 * How each writes a number. Chrome carries Belarusian plurals but not its number formats (it would write 12,345.5), and
 * Belarusian writes numbers just as Russian does: 12 345,5.
 */
const NUMBER_TAGS: Record<Lang, string> = { ...TAGS, be: "ru-RU" };
const STORE_KEY = "hyperanchor:lang";

const numbers = new Map<Lang, Intl.NumberFormat>();
const rules = new Map<Lang, Intl.PluralRules>();
const format = (lang: Lang, n: number) => {
  let f = numbers.get(lang);
  if (!f) numbers.set(lang, (f = new Intl.NumberFormat(NUMBER_TAGS[lang])));
  return f.format(n);
};
const fill = (s: string, vars?: Vars) => (vars ? s.replace(/\{(\w+)\}/g, (whole, k: string) => (k in vars ? String(vars[k]) : whole)) : s);

/** A sentence without its note: "Open|action" → "Open" (the note tells two meanings of one English word apart). */
const bare = (text: string) => text.replace(/\|[\w-]+$/, "");

/**
 * How Russian, Polish and Belarusian are set: a line doesn't end on a word of one or two letters («и», «на», „w”), nor
 * begin with a dash. The spaces there are made to hold; the lists are written with plain ones.
 */
const set = new Map<string, string>();
function typeset(s: string) {
  let t = set.get(s);
  if (t === undefined) set.set(s, (t = s.replace(/(?<!\p{L})(\p{L}{1,2}) (?=\S)/gu, "$1\u00a0").replace(/ (?=—)/g, "\u00a0")));
  return t;
}

/** The sentence in `lang` (unfilled). */
function word(lang: Lang, text: string) {
  const e = DICTS[lang]?.[text];
  return typeof e === "string" ? typeset(e) : bare(text);
}
/** The form of a counted sentence that suits `n`. */
function counted(lang: Lang, n: number, one: string, other: string) {
  const e = DICTS[lang]?.[one];
  if (!e) return bare(n === 1 ? one : other);
  if (typeof e === "string") return typeset(e);
  let r = rules.get(lang);
  if (!r) {
    r = new Intl.PluralRules(TAGS[lang]);
    // A browser without a language's plurals would count in English (one, other); Belarusian counts whole numbers as
    // Russian does (1, 2–4, 5 and more), which every browser has.
    if (lang === "be" && !r.resolvedOptions().locale.startsWith("be")) r = new Intl.PluralRules("ru-RU");
    rules.set(lang, r);
  }
  const form = r.select(n);
  // A fraction ("3.5 задачи") takes the form for a few.
  return typeset(form === "one" ? e[0] : form === "many" ? e[2] : e[1]);
}

/** `tr` in a language that is given, for the pages the server draws for whoever asks (the main page, sign-in). */
export const trIn = (lang: Lang) => (text: string, vars?: Vars) => fill(word(lang, text), vars);

/** `trn` in a language that is given. */
export const trnIn = (lang: Lang) => (n: number, one: string, other: string, vars?: Vars) => fill(counted(lang, n, one, other), { ...vars, n: format(lang, n) });

/** The first of the four languages a browser lists (its Accept-Language header), else English. */
export function langAsked(header: string | null): Lang {
  const asked = (header ?? "").split(",").map((part) => {
    const [tag, ...params] = part.trim().split(";");
    const q = params.map((x) => /^\s*q=([\d.]+)/.exec(x)?.[1]).find(Boolean);
    return { code: tag.split("-")[0].toLowerCase(), q: q ? Number(q) : 1 };
  });
  return asked.sort((a, b) => b.q - a.q).find((x): x is { code: Lang; q: number } => isLang(x.code))?.code ?? "en";
}

// ── The language on this device ──

let current: Lang = "en";
const listeners = new Set<() => void>();

export const getLang = () => current;
export function subscribeLang(fn: () => void) {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

function apply(lang: Lang) {
  current = lang;
  setDateLocale(lang);
  if (typeof document !== "undefined") document.documentElement.lang = lang;
}

/**
 * The browser's language, taken without asking: Belarusian, when the browser lists it before English, Russian and
 * Polish. Any other browser keeps English until Settings says otherwise.
 */
function browserLang(): Lang | null {
  const asked = navigator.languages?.length ? navigator.languages : [navigator.language];
  for (const tag of asked) {
    const code = (tag ?? "").split("-")[0].toLowerCase();
    if (isLang(code)) return code === "be" ? code : null;
  }
  return null;
}

/**
 * Reads the language kept on this device, else the browser's (not kept, so the browser decides until Settings does).
 * Called once, as the app's code loads, before anything is drawn.
 */
export function initLang() {
  if (typeof window === "undefined") return;
  let kept: string | null = null;
  try {
    kept = localStorage.getItem(STORE_KEY);
  } catch {}
  const lang = isLang(kept) ? kept : browserLang();
  if (lang) apply(lang);
}

/** Changes the language everywhere at once, and keeps the choice. */
export function setLang(lang: Lang) {
  apply(lang);
  try {
    localStorage.setItem(STORE_KEY, lang);
  } catch {}
  listeners.forEach((fn) => fn());
}

export const tr = (text: string, vars?: Vars) => fill(word(current, text), vars);
export const trn = (n: number, one: string, other: string, vars?: Vars) => fill(counted(current, n, one, other), { n: format(current, n), ...vars });
/** A number the way the language writes it: 10,000 / 10 000. */
export const num = (n: number) => format(current, n);
/** Marks a sentence kept as data (a list of options, a label worked out elsewhere); `tr` translates it when shown. */
export const m = (text: string) => text;

/** A sentence with pieces of the page in it: `rich("{n} more and it’s a typical day", { n: <b>2</b> })`. */
export function rich(text: string, parts: Record<string, ReactNode>): ReactNode[] {
  return word(current, text)
    .split(/(\{\w+\})/)
    .filter(Boolean)
    .map((piece, i) => {
      const key = /^\{(\w+)\}$/.exec(piece)?.[1];
      return key && key in parts ? createElement(Fragment, { key: i }, parts[key]) : piece;
    });
}
