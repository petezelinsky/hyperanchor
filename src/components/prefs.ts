/** Preferences remembered on this device: the theme (light / dark), the first day of the week, the order of tasks, sounds. */

import type { WeekStart } from "@/lib/dates";
import { DEFAULT_SORT, type Sort } from "@/lib/tasks";

export type Theme = "light" | "dark";

const THEME_KEY = "hyperanchor:theme";
const WEEK_KEY = "hyperanchor:week-start";

declare global {
  interface Window {
    /** Installed by PREFS_BOOT: switches the theme in place. */
    __hyperanchorTheme?: { set: (t: Theme) => void };
  }
}

/**
 * Runs in <head> before the first paint, so a saved theme never flashes the default.
 * Sets html[data-theme] to the saved "light" or "dark" (until someone picks one, the device's setting at load)
 * and keeps the browser's theme-color in step. While the theme changes, html[data-switching] holds color
 * transitions back for a frame (see globals.css), so the whole page changes at once instead of in a ripple.
 */
export const PREFS_BOOT = `(function(){
var d=document.documentElement;
function get(k){try{return localStorage.getItem(k)}catch(e){return null}}
var t=get("${THEME_KEY}");
if(t!=="light"&&t!=="dark")t=window.matchMedia&&window.matchMedia("(prefers-color-scheme: dark)").matches?"dark":"light";
function apply(){
d.dataset.theme=t;
var c=document.querySelector('meta[name="theme-color"]');
if(!c){c=document.createElement("meta");c.name="theme-color";document.head.appendChild(c)}
c.content=t==="dark"?"#141414":"#ffffff"}
function quiet(){d.dataset.switching="";requestAnimationFrame(function(){requestAnimationFrame(function(){delete d.dataset.switching})})}
apply();
window.__hyperanchorTheme={set:function(v){t=v;quiet();apply()}};
})()`;

/** The theme on screen: the saved choice, or the device's setting until there is one. */
export function readTheme(): Theme {
  return typeof document !== "undefined" && document.documentElement.dataset.theme === "dark" ? "dark" : "light";
}

export function applyTheme(t: Theme) {
  try {
    localStorage.setItem(THEME_KEY, t);
  } catch {
    // Private mode or storage disabled: applies for this visit only.
  }
  window.__hyperanchorTheme?.set(t);
}

export function readWeekStart(): WeekStart {
  try {
    return localStorage.getItem(WEEK_KEY) === "sunday" ? 0 : 1;
  } catch {
    return 1;
  }
}

export function saveWeekStart(w: WeekStart) {
  try {
    localStorage.setItem(WEEK_KEY, w === 0 ? "sunday" : "monday");
  } catch {
    // As above.
  }
}

const ROAD_PANEL_KEY = "hyperanchor:roadmap-panel";

/** How wide the panel beside the Roadmap was left, in px (null: never changed). */
export function readRoadPanel(): number | null {
  try {
    const w = Number(localStorage.getItem(ROAD_PANEL_KEY));
    return Number.isFinite(w) && w > 0 ? w : null;
  } catch {
    return null;
  }
}

export function saveRoadPanel(w: number | null) {
  try {
    if (w === null) localStorage.removeItem(ROAD_PANEL_KEY);
    else localStorage.setItem(ROAD_PANEL_KEY, String(Math.round(w)));
  } catch {
    // As above.
  }
}

const WAVED_KEY = "hyperanchor:not-obstacles";

/** What the plan itself said was in the way (roadmap/snags.ts) and the person waved away, by its id, the latest last. */
export function readWaved(): string[] {
  try {
    const list: unknown = JSON.parse(localStorage.getItem(WAVED_KEY) ?? "[]");
    return Array.isArray(list) ? list.filter((id): id is string => typeof id === "string") : [];
  } catch {
    return [];
  }
}

export function saveWaved(ids: string[]) {
  try {
    localStorage.setItem(WAVED_KEY, JSON.stringify(ids.slice(-80)));
  } catch {
    // As above.
  }
}

const SORT_KEY = "hyperanchor:sort";
const SOUNDS_KEY = "hyperanchor:sounds";
const FOCUS_MINUTES_KEY = "hyperanchor:focus-minutes";

/** The order tasks are listed in (Settings): the person's own, newest first, or by name. */
export function readSort(): Sort {
  try {
    const s = JSON.parse(localStorage.getItem(SORT_KEY) ?? "null") as Sort | null;
    if (s && ["manual", "added", "title"].includes(s.key) && (s.dir === "asc" || s.dir === "desc")) return { key: s.key, dir: s.dir };
  } catch {
    // Nothing saved, or storage disabled.
  }
  return DEFAULT_SORT;
}

export function saveSort(s: Sort) {
  try {
    localStorage.setItem(SORT_KEY, JSON.stringify(s));
  } catch {
    // As above.
  }
}

/** Whether the app may make its small sounds (listening starts, tasks are ready, the focus timer ends). */
export function readSounds(): boolean {
  try {
    return localStorage.getItem(SOUNDS_KEY) !== "off";
  } catch {
    return true;
  }
}

export function saveSounds(on: boolean) {
  try {
    localStorage.setItem(SOUNDS_KEY, on ? "on" : "off");
  } catch {
    // As above.
  }
}

const SIZE_GUESSES_KEY = "hyperanchor:size-guesses";

/** Whether Claude guesses how big tasks are from their titles (Settings; on until turned off). */
export function readSizeGuesses() {
  try {
    return localStorage.getItem(SIZE_GUESSES_KEY) !== "off";
  } catch {
    return true;
  }
}

export function saveSizeGuesses(on: boolean) {
  try {
    localStorage.setItem(SIZE_GUESSES_KEY, on ? "on" : "off");
  } catch {
    // As above.
  }
  // Every open part of the page hears of it (the background guesses, a task being written).
  window.dispatchEvent(new Event("hyperanchor:size-guesses"));
}

const OBSTACLES_KEY = "hyperanchor:obstacles";

/** Whether Claude looks ahead at the goals for obstacles on the Roadmap (Settings; on until turned off). */
export function readObstacles() {
  try {
    return localStorage.getItem(OBSTACLES_KEY) !== "off";
  } catch {
    return true;
  }
}

export function saveObstacles(on: boolean) {
  try {
    localStorage.setItem(OBSTACLES_KEY, on ? "on" : "off");
  } catch {
    // As above.
  }
  window.dispatchEvent(new Event("hyperanchor:obstacles"));
}

/**
 * The lengths the focus timer offers, in minutes, and the ends of a length set by hand (any whole number of minutes
 * between them); the last one picked is remembered.
 */
export const FOCUS_MINUTES = [5, 10, 15, 25, 45, 60];
export const FOCUS_MIN = 1;
export const FOCUS_MAX = 180;

export function readFocusMinutes(): number {
  try {
    const n = Number(localStorage.getItem(FOCUS_MINUTES_KEY));
    if (Number.isInteger(n) && n >= FOCUS_MIN && n <= FOCUS_MAX) return n;
  } catch {
    // As above.
  }
  return 25;
}

export function saveFocusMinutes(n: number) {
  try {
    localStorage.setItem(FOCUS_MINUTES_KEY, String(n));
  } catch {
    // As above.
  }
}

const REST_KEY = "hyperanchor:goals-rested";

/** The goals whose step for today was already added or waved away (Tasks offers one a day for each goal). */
export function readRested(todayKey: string): ReadonlySet<string> {
  try {
    const v = JSON.parse(localStorage.getItem(REST_KEY) ?? "null");
    if (v && v.day === todayKey && Array.isArray(v.goals)) return new Set(v.goals.filter((g: unknown): g is string => typeof g === "string"));
  } catch {}
  return new Set();
}

export function saveRested(todayKey: string, goals: ReadonlySet<string>) {
  try {
    localStorage.setItem(REST_KEY, JSON.stringify({ day: todayKey, goals: [...goals] }));
  } catch {}
}

/**
 * What the person waved away of the things offered from their history ("Suggested" on a day): a thing's key
 * (src/lib/suggest.ts) → the days it was waved away for. Kept on this device, for this account, for four weeks.
 */
export type Passed = Readonly<Record<string, readonly string[]>>;
const PASS_DAYS = 28;
/** Waved away on this many days within that time, a thing rests until the oldest of them is forgotten. */
const PASS_REST = 3;
const passKey = (account: string) => `hyperanchor:habits-passed:${account}`;
const daysBack = (key: string, n: number) => {
  const [y, m, d] = key.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d - n)).toISOString().slice(0, 10);
};

export function readPassed(account: string, todayKey: string): Passed {
  try {
    const v: unknown = JSON.parse(localStorage.getItem(passKey(account)) ?? "null");
    if (!v || typeof v !== "object" || Array.isArray(v)) return {};
    const from = daysBack(todayKey, PASS_DAYS);
    return Object.fromEntries(
      Object.entries(v).flatMap(([key, days]): [string, string[]][] => {
        const kept = Array.isArray(days) ? days.filter((d): d is string => typeof d === "string" && d >= from) : [];
        return kept.length ? [[key, kept]] : [];
      }),
    );
  } catch {
    return {};
  }
}

export function savePassed(account: string, passed: Passed) {
  try {
    localStorage.setItem(passKey(account), JSON.stringify(passed));
  } catch {}
}

const NO_DAYS: readonly string[] = [];
/** The days a thing was waved away for. (Its own entry only: a key is a task's words, and "constructor" is a word.) */
const passesOf = (passed: Passed, key: string) => (Object.hasOwn(passed, key) ? passed[key] : NO_DAYS);

/** Whether a thing was waved away for `day`. */
export const isPassed = (passed: Passed, key: string, day: string) => passesOf(passed, key).includes(day);
/** Whether a thing was waved away often enough lately to be let alone for a while. */
export const isMuted = (passed: Passed, key: string) => passesOf(passed, key).length >= PASS_REST;

/** `passed` with a thing waved away for `day` (`on`), or with that taken back. */
export function withPass(passed: Passed, key: string, day: string, on: boolean): Passed {
  const days = passesOf(passed, key).filter((d) => d !== day);
  const { [key]: _, ...rest } = passed;
  const next = on ? [...days, day] : days;
  return next.length ? { ...rest, [key]: next } : rest;
}

/** `passed` without anything said about a thing: it was added, so it is wanted after all. */
export function withoutPasses(passed: Passed, key: string): Passed {
  if (!Object.hasOwn(passed, key)) return passed;
  const { [key]: _, ...rest } = passed;
  return rest;
}
