"use client";

/** A change waiting for the server; `n` is its place in the line. */
export type Waiting<Change> = Change & { n: string };

/**
 * The changes waiting for the server, kept in this browser (localStorage) until it has them, so nothing done without a
 * network is lost, not even across a reload. Each has a key of its own: a tab sees what another one stores a little
 * late, so two tabs rewriting one list would lose each other's changes. What can't be stored (no room left, or no
 * storage at all) is kept in memory.
 */
export function outbox<Change extends object>(key: string) {
  const prefix = `${key}:`;
  const tab = Math.random().toString(36).slice(2, 8);
  const memory = new Map<string, Waiting<Change>>();
  let last = 0;

  /** Everything that waits, the oldest first. */
  const read = (): Waiting<Change>[] => {
    const all = [...memory.values()];
    try {
      takeOver();
      for (const k of Object.keys(localStorage)) {
        const kept = k.startsWith(prefix) && parsed<Change>(localStorage.getItem(k));
        if (kept) all.push({ ...kept, n: k.slice(prefix.length) });
      }
    } catch {}
    return all.sort((a, b) => (a.n < b.n ? -1 : a.n > b.n ? 1 : 0));
  };
  const keep = (n: string, change: Change) => {
    try {
      localStorage.setItem(prefix + n, JSON.stringify(change));
    } catch {
      memory.set(n, { ...change, n });
    }
  };
  /** Puts a change at the end of the line: by the time it was made, and never before one that already waits there. */
  const add = (change: Change) => {
    last = Math.max(last + 1, Date.now(), (parseInt(read().at(-1)?.n ?? "", 36) || 0) + 1);
    keep(`${last.toString(36).padStart(9, "0")}.${tab}`, change);
  };
  /** Takes out the one that is done with. */
  const drop = (n: string) => {
    memory.delete(n);
    try {
      localStorage.removeItem(prefix + n);
    } catch {}
  };
  /** An earlier version of the app (a tab of it may still be open) keeps them as one list under `key`: they join the line. */
  const takeOver = () => {
    const list = parsed<Waiting<Change>[]>(localStorage.getItem(key));
    if (!list) return;
    localStorage.removeItem(key);
    for (const { n: _, ...change } of list) add(change as unknown as Change);
  };

  return {
    /** Names the line (for the lock that lets one tab send at a time). */
    key,
    read,
    add,
    keep,
    drop,
    /** Whether a storage event is about this line (no key: everything was cleared). */
    owns: (k: string | null) => k === null || k === key || k.startsWith(prefix),
  };
}

/** What was stored; null when there is nothing, or nothing that can be read. */
function parsed<T>(json: string | null): T | null {
  try {
    return JSON.parse(json ?? "null");
  } catch {
    return null;
  }
}
