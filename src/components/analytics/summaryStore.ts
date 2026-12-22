"use client";

import { useSyncExternalStore } from "react";
import { getLang } from "@/lib/i18n";
import type { SavedSummary, SummaryState } from "@/lib/summaries";
import type { PeriodInput } from "./summaryInput";

/**
 * The AI summaries as this page knows them, by account and period ("…:week:2026-11-09"): what the server keeps of each,
 * and what is going on with it here. It outlives whatever shows it: a period stepped away from is still being written,
 * and has its summary there at once when it is back on screen.
 */
type Known = {
  /** What the server keeps; null: not heard yet. */
  state: SummaryState | null;
  /** When the server was last asked for it. */
  asked: number;
  writing: boolean;
  /** Why it didn't come: the server's word for it, "offline", or "unread" (what is kept of it couldn't be read). */
  problem: { error: string; toGo?: number } | null;
  /** The one written here and not looked at yet: it is seen arriving. */
  fresh: string | null;
};

const NOTHING: Known = { state: null, asked: -Infinity, writing: false, problem: null, fresh: null };
/** What was heard less than a minute ago isn't asked for again. */
const RECENT = 60_000;

const known = new Map<string, Known>();
const listeners = new Set<() => void>();
const get = (key: string) => known.get(key) ?? NOTHING;

function set(key: string, change: Partial<Known>) {
  known.set(key, { ...get(key), ...change });
  for (const heard of listeners) heard();
}

const listen = (heard: () => void) => {
  listeners.add(heard);
  return () => void listeners.delete(heard);
};

export const summaryKey = (account: string, period: string, start: string) => `${account}:${period}:${start}`;

/** Whether a summary is being written, of whatever period. */
export const writingSummary = () => [...known.values()].some(({ writing }) => writing);

export const useSummary = (key: string) =>
  useSyncExternalStore(
    listen,
    () => get(key),
    () => NOTHING,
  );

/** Asks the server for the periods named ("week:2026-11-09"), in one request; `again`, whatever was heard already. */
export async function readSummaries(account: string, periods: string[], again = false) {
  const now = performance.now();
  const asked = periods.map((p) => ({ p, key: `${account}:${p}`, had: get(`${account}:${p}`) })).filter(({ had }) => !had.writing && (again || now - had.asked > RECENT));
  if (!asked.length) return;
  for (const { key } of asked) set(key, { asked: now });
  try {
    const res = await fetch(`/api/summaries?keys=${asked.map(({ p }) => p).join(",")}`);
    if (!res.ok) throw new Error(String(res.status));
    const { states } = (await res.json()) as { states: Record<string, SummaryState> };
    // One written or deleted here meanwhile knows better than this answer does. (So does a page whose data was all erased.)
    for (const { p, key, had } of asked) if (states[p] && known.has(key) && !get(key).writing && get(key).state === had.state) set(key, { state: states[p], ...(had.problem?.error === "unread" ? { problem: null } : {}) });
  } catch {
    for (const { key, had } of asked) if (known.has(key)) set(key, { asked: had.asked, ...(get(key).state ? {} : { problem: { error: "unread" } }) });
  }
}

/** Asks Claude for a summary, and keeps what comes back whether or not its period is still on screen. */
export async function writeSummary(account: string, input: PeriodInput) {
  const period = `${input.period}:${input.start}`;
  const key = `${account}:${period}`;
  if (get(key).writing) return;
  const lang = getLang();
  set(key, { writing: true, problem: null, fresh: null });
  try {
    const res = await fetch("/api/summary", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(lang === "en" ? input : { ...input, lang }),
    });
    if (res.status === 401) return window.location.reload();
    const body = (await res.json().catch(() => null)) as { saved?: SavedSummary | null; error?: string; done?: number; need?: number } | null;
    const saved = res.ok ? body?.saved : null;
    // (All data was erased meanwhile: there is nothing to keep it for.)
    if (!known.has(key)) return;
    if (saved) {
      // Every period of the account counts one summary more (the history is offered from any of them).
      for (const [k, { state }] of known) if (state && k.startsWith(`${account}:`)) set(k, { state: { ...state, total: state.total + 1 } });
      return set(key, { writing: false, fresh: saved.id, asked: performance.now(), state: { current: saved, since: saved.done, total: get(key).state?.total ?? 1 } });
    }
    const error = body?.error ?? "failed";
    set(key, { writing: false, problem: { error, toGo: (body?.need ?? 0) - (body?.done ?? 0) } });
    // It counts otherwise than this page does (one was written on another device, say): what it knows is read again.
    if (error === "locked") await readSummaries(account, [period], true);
  } catch {
    if (known.has(key)) set(key, { writing: false, problem: { error: "offline" } });
  }
}

/** The period's summary leaves the screen: it has been seen arriving, and what went wrong is not said again. */
export function leaveSummary(key: string) {
  const { fresh, problem } = get(key);
  if (fresh || problem) set(key, { fresh: null, problem: null });
}

/**
 * One was deleted from the history: its period's next one still waits (`since` stays), and its page shows the one before
 * it, if the server still keeps any.
 */
export function forgetSummary({ id, period, start }: SavedSummary) {
  const name = `${period}:${start}`;
  for (const [key, { state }] of known) {
    if (!state) continue;
    const shown = state.current?.id === id;
    set(key, { state: { ...state, current: shown ? null : state.current, total: Math.max(0, state.total - 1) } });
    if (shown) void readSummaries(key.slice(0, -name.length - 1), [name], true);
  }
}

/** All data was erased: what was known of the summaries is over. */
export function forgetSummaries() {
  known.clear();
  for (const heard of listeners) heard();
}
