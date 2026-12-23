"use client";

/** The lines of changes waiting for the server (outbox.ts), by their names, which are also the locks they are sent under. */
const queues = (account: string) => [`hyperanchor:outbox:${account}`, `hyperanchor:goals-outbox:${account}`];

/**
 * Forgets what this browser keeps about the person's tasks and goals: changes waiting to be sent, the plan's pause, what
 * was waved away of the suggestions, the goals resting today, and today's wishes to the agent. Settings stay.
 */
export function forgetData(account: string) {
  const lines = queues(account);
  const kept = new Set([...lines, `hyperanchor:goals-plan:${account}`, `hyperanchor:habits-passed:${account}`, "hyperanchor:goals-rested", `hyperanchor:agent:${account}`]);
  try {
    // (Each change of a line waits under a key of its own.)
    for (const key of Object.keys(localStorage)) if (kept.has(key) || lines.some((line) => key.startsWith(`${line}:`))) localStorage.removeItem(key);
  } catch {
    // Storage isn't available: nothing was kept.
  }
}

/**
 * Forgets everything this browser keeps for the account, once the account itself is deleted: the data above, and what the
 * person answered about the AI.
 */
export function forgetAccount(account: string) {
  forgetData(account);
  try {
    for (const key of Object.keys(localStorage)) if (key.startsWith("hyperanchor:") && key.endsWith(`:${account}`)) localStorage.removeItem(key);
  } catch {
    // Storage isn't available: nothing was kept.
  }
}

/** Runs `work` while no tab sends anything from the queues named (one tab sends at a time, under the queue's own lock). */
async function held([first, ...rest]: string[], work: () => Promise<boolean>): Promise<boolean> {
  return first && navigator.locks ? navigator.locks.request(first, () => held(rest, work)) : work();
}

/**
 * Erases every task, goal and summary on the server, then what this browser kept about them. A change on its way gets
 * there first and one still waiting is never sent, so nothing comes back afterwards. False: it didn't work, and nothing
 * here has changed.
 */
export const eraseData = (account: string) =>
  held(queues(account), async () => {
    const res = await fetch("/api/account/data", { method: "DELETE" }).catch(() => null);
    if (!res?.ok) return false;
    forgetData(account);
    return true;
  });
