/**
 * What a day could hold, read from what the person has done before: the things they keep coming back to (a run every
 * Saturday, push-ups every other day), offered for the day they would fall on. There is no AI in it and nothing is
 * kept: it is worked out from the person's own tasks each time it is asked for, and it would rather offer nothing than
 * guess. (The goals' steps, which the AI writes once a week, are offered beside these: see the day's "Suggested".)
 */

/** A task as this reads it: what it says, its day, whether it got done, and the goal it is a step towards (if any). */
export type Past = { title: string; date: string; done: boolean; goalId: string | null };
/** Something to offer for a day. `key` tells it from the others, and from what is already on the day. */
export type Habit = { key: string; title: string; goalId: string | null };

/** How far back it looks (days), how far ahead of the day (days), and how many it offers at most. */
export const HABIT_DAYS = 70;
export const HABIT_AHEAD = 3;
export const HABIT_MOST = 6;
/** How far ahead of today a day can be asked about (days). */
export const HABIT_REACH = 31;

/** A day as a number, one more for each day after it (calendar arithmetic only, so no time zone can shift it). */
export const dayNumber = (key: string) => Math.round(Date.UTC(Number(key.slice(0, 4)), Number(key.slice(5, 7)) - 1, Number(key.slice(8, 10))) / 86_400_000);

/**
 * A title as it is compared: its letters, in lower case. Numbers are left out, since they change from one time to the
 * next ("Run 5 km", "Run 7 km"; "Push-ups: 3 sets", "Push-ups: 4 sets") and it is still the same thing to do.
 */
export const habitKey = (title: string) => title.toLowerCase().replace(/[^\p{L}]+/gu, " ").trim();

/** The middle one of some numbers. */
export const median = (list: number[]) => {
  const s = [...list].sort((a, b) => a - b);
  const m = s.length >> 1;
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};

/**
 * What to offer for `day` (today or later), from the tasks of the weeks before it (`past`: at least HABIT_DAYS back from
 * the day and HABIT_AHEAD on from it, oldest first). A thing is offered when it has a rhythm the day fits:
 * - it is done on this weekday (two of the last five, one of them in the last two weeks);
 * - or most days lately (four of the last fourteen, the latest no more than four days back);
 * - or every few days (two to six), steadily, and its usual gap has passed (but not twice over: then it has been let
 *   go). A weekly thing belongs to its weekday alone: it isn't chased through the days after.
 * Never what is already on the day; what is done or planned within a few days of it instead; what was left open the last
 * time (it waits in "From earlier days"); or what gets put down again and again and is seldom done. The surest first,
 * with the words it was last written in.
 */
export function habitsFor(day: string, today: string, past: Past[]): Habit[] {
  const at = dayNumber(day);
  const now = dayNumber(today);
  type Seen = { days: Set<number>; done: Set<number>; last: Past; lastAt: number };
  const seen = new Map<string, Seen>();
  for (const t of past) {
    const key = habitKey(t.title);
    // (a few letters at least: a lone number or a letter doesn't say what it was)
    if (key.length < 3) continue;
    const d = dayNumber(t.date);
    let s = seen.get(key);
    if (!s) seen.set(key, (s = { days: new Set(), done: new Set(), last: t, lastAt: d }));
    s.days.add(d);
    if (t.done) s.done.add(d);
    if (d >= s.lastAt) {
      s.last = t;
      s.lastAt = d;
    }
  }

  const found: { habit: Habit; sure: number; last: number }[] = [];
  for (const [key, s] of seen) {
    const has = (d: number) => s.days.has(d);
    if (has(at)) continue;
    const before = [...s.days].filter((d) => d < at && d >= at - HABIT_DAYS).sort((a, b) => a - b);
    if (before.length < 2) continue;
    const last = before[before.length - 1];
    const since = at - last;
    const gone = before.filter((d) => d < now);
    // Left open the last time: it is waiting to be brought along, not to be written again.
    if (gone.length && !s.done.has(gone[gone.length - 1])) continue;
    // Put down three times or more and done less than one time in three: experience says no.
    if (gone.length >= 3 && gone.filter((d) => s.done.has(d)).length * 3 < gone.length) continue;

    // On this weekday, unless this week it went to a day close by that isn't one of its own (done early, or put off).
    const weeks = [7, 14, 21, 28, 35].filter((k) => has(at - k)).length;
    const nearby = Array.from({ length: HABIT_AHEAD }, (_, i) => [at - 1 - i, at + 1 + i]).flat();
    const moved = nearby.some((d) => has(d) && !has(d - 7) && !has(d - 14));
    const weekly = weeks >= 2 && (has(at - 7) || has(at - 14)) && !moved ? weeks / 5 + (has(at - 7) ? 0.2 : 0) : 0;
    // Most days lately.
    const lately = before.filter((d) => d >= at - 14).length;
    const often = lately >= 4 && since <= 4 ? lately / 14 : 0;
    // Every few days, steadily.
    let steady = 0;
    const near = before.filter((d) => d >= at - 42);
    if (near.length >= 3) {
      const gaps = near.slice(1).map((d, i) => d - near[i]);
      const usual = median(gaps);
      const even = gaps.filter((g) => Math.abs(g - usual) <= Math.max(1, usual * 0.3)).length;
      if (usual >= 2 && usual <= 6 && even * 2 >= gaps.length && since >= usual && since <= usual * 2 + 1) steady = 0.35;
    }
    // Planned for one of the next days already: it comes round then, not on this day.
    if (nearby.some((d) => d > at && has(d))) steady = 0;
    const sure = Math.max(weekly, often, steady);
    if (sure > 0) found.push({ habit: { key, title: s.last.title.replace(/\s+/g, " ").trim(), goalId: s.last.goalId }, sure, last });
  }
  return found
    .sort((a, b) => b.sure - a.sure || b.last - a.last || (a.habit.key < b.habit.key ? -1 : 1))
    .slice(0, HABIT_MOST)
    .map((f) => f.habit);
}

/**
 * How many tasks a day of theirs usually holds: the middle one of the days that had any, over the four weeks before
 * `today`. 0 when there are too few such days to go by.
 */
export function usualDay(today: string, past: Pick<Past, "date">[]): number {
  const now = dayNumber(today);
  const per = new Map<number, number>();
  for (const t of past) {
    const d = dayNumber(t.date);
    if (d < now && d >= now - 28) per.set(d, (per.get(d) ?? 0) + 1);
  }
  return per.size >= 5 ? Math.round(median([...per.values()])) : 0;
}

/** A day is light with this many tasks or fewer: that is when something is offered for it. */
export const LIGHT_DAY = 2;

/**
 * How many things to offer a day that holds `have` tasks, for someone whose days usually hold `usual` (0: not known):
 * what would fill it to a usual day of theirs, counted as three tasks at least and five at most. One at least; nothing
 * once the day is no longer light.
 */
export function roomFor(have: number, usual: number): number {
  if (have > LIGHT_DAY) return 0;
  return Math.max(1, Math.min(5, Math.max(3, usual || 4)) - have);
}

/**
 * Something the person did with a day's offers while the page was open: took a step or a habit (`task`: the task it
 * became), or waved a step away. (A habit waved away is remembered for longer, on the device: `Passed` in prefs.) The
 * page is worked out as if none of that had happened and only then loses those lines, so the lines left stay where they
 * are: taking one neither pushes the others off the page nor pulls a new one in.
 */
export type Dealt = { day: string; task?: string; step?: { id: string; title: string; goalId: string }; habit?: string };

/**
 * What of `dealt` still stands for `day`, with the day's tasks (`onDay`) and the steps on offer (`steps`) as they are
 * now: the tasks that came from the day's offers (`took`), the steps that aren't on offer because of it (`held`), and
 * the habits taken (`habits`). What was taken stands while its task is on the day (Undo, a delete or a move to another
 * day ends that); a step waved away stands until it is on offer again.
 */
export function dealtOn(day: string, dealt: Dealt[], onDay: { id: string }[], steps: { id: string }[]) {
  const here = new Set(onDay.map((t) => t.id));
  const offered = new Set(steps.map((s) => s.id));
  const took = new Set<string>();
  const held = new Map<string, { id: string; title: string; goalId: string }>();
  const habits = new Set<string>();
  for (const x of dealt) {
    if (x.day !== day || (x.task && !here.has(x.task))) continue;
    if (x.task) took.add(x.task);
    if (x.step && !offered.has(x.step.id)) held.set(x.step.id, x.step);
    if (x.habit && x.task) habits.add(x.habit);
  }
  return { took, held: [...held.values()], habits };
}

/**
 * What a day's page offers, put together: the goals' steps on offer for it (`steps`, one a goal), then what the
 * person's history offers (`habits`, the surest first). The steps are a plan the person asked for and are always
 * there. The habits come only while the day is light: as many as would fill it to a usual day of theirs, and two at
 * least (one, when that is all the room there is) even where the steps alone would fill it, so that a day is offered
 * what the person does as well as what they are after. A habit is left out when it is already on the day (`onDay`),
 * says what a step says, or leads to a goal that has its step for the day already: one on offer, one among the day's
 * tasks, or one taken or waved away today (`resting`). A habit keeps its goal only while that goal is open (`open`).
 *
 * The lines stay where they are while the person goes through them. A habit taken or waved away for this day (`gone`)
 * goes and leaves its place empty: "not now" isn't a request for another. So does a step dealt with on this page
 * (`held`: no longer on offer, but counted as if it were). And the tasks the offers became aren't in `onDay`, so taking
 * a few doesn't make the day too full for the rest (see `dealtOn`). Only a habit waved away often enough to be let
 * alone for a while (`muted`) gives its place to the next.
 */
export function offersFor<S extends { title: string; goalId: string }>(o: {
  steps: S[];
  held?: { title: string; goalId: string }[];
  habits: Habit[];
  onDay: { title: string; goalId?: string | null }[];
  usual: number;
  open: ReadonlySet<string>;
  resting: ReadonlySet<string>;
  gone: (key: string) => boolean;
  muted: (key: string) => boolean;
}): { steps: S[]; habits: Habit[] } {
  const there = new Set(o.onDay.map((t) => habitKey(t.title)));
  const goals = new Set<string>(o.resting);
  for (const t of o.onDay) if (t.goalId) goals.add(t.goalId);
  // (one step a goal: counted by their goals, the ones dealt with among them)
  const planned = new Set<string>();
  for (const s of [...o.steps, ...(o.held ?? [])]) {
    there.add(habitKey(s.title));
    goals.add(s.goalId);
    planned.add(s.goalId);
  }
  const room = roomFor(o.onDay.length, o.usual);
  const habits = o.habits
    .filter((h) => !there.has(h.key) && !(h.goalId && goals.has(h.goalId)) && (o.gone(h.key) || !o.muted(h.key)))
    .slice(0, Math.max(room - planned.size, Math.min(room, 2)))
    .filter((h) => !o.gone(h.key))
    .map((h) => (h.goalId && !o.open.has(h.goalId) ? { ...h, goalId: null } : h));
  return { steps: o.steps, habits };
}
