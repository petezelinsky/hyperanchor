/*
 * What the Roadmap says, in the language on screen: when a goal is due, how far it is, and what there is to know about
 * the way to it.
 */
import { formatMedium, formatShort, midSentence, MONTHS, relativeDay, shortRange, yearAfter } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import type { Hurdle } from "./snags";
import { dayDate, dayKey, weekOf, type Ahead, type Reached, type Stretch } from "./world";

const yearOf = (n: number) => dayDate(n).getFullYear();
/** Days this far off say their year. */
const FAR = 330;
const yearIf = (n: number, NOW: number) => (Math.abs(n - NOW) > FAR ? yearAfter(yearOf(n)) : "");

/** "Dec 10", with the year when it is about a year off or more. */
export const shortDay = (n: number, NOW: number) => formatShort(dayDate(n)) + yearIf(n, NOW);
/** A day on a line of its own: "Today", "Tomorrow", "Yesterday", else "Dec 10". */
export const lineDay = (n: number, NOW: number) => relativeDay(dayKey(n), dayKey(NOW)) ?? shortDay(n, NOW);
/** The same after other words: "today", "Dec 10". */
export const midDay = (n: number, NOW: number) => {
  const rel = relativeDay(dayKey(n), dayKey(NOW));
  return rel ? rel.charAt(0).toLowerCase() + rel.slice(1) : midSentence(shortDay(n, NOW));
};
/** A day with its weekday, for a button's name: "Thu, Dec 10". */
export const fullDay = (n: number, NOW: number) => formatMedium(dayDate(n)) + yearIf(n, NOW);

/** When a goal is due, as exactly as its date was set: "Jan 20", "June", "June 2028", "2029", "No date". */
export function dateOf(g: Ahead, NOW: number) {
  if (g.due === null) return tr("No date");
  const d = dayDate(g.due);
  if (g.goal.dueKind === "year") return String(d.getFullYear());
  if (g.goal.dueKind === "month") return MONTHS[d.getMonth()] + (Math.abs(g.due - NOW) > FAR ? ` ${d.getFullYear()}` : "");
  return lineDay(g.due, NOW);
}

/** How far off a day is, as a road sign says it: "30 days", "18 months", "3 years". */
export function distance(days: number) {
  if (days < 365) return trn(days, "{n} day", "{n} days");
  const months = Math.round(days / 30.44);
  return months < 24 ? trn(months, "{n} month", "{n} months") : trn(Math.round(days / 365), "{n} year", "{n} years");
}
/** So many days, in months when there are many. */
const inMonths = (days: number) => (days < 60 ? 0 : Math.round(days / 30.44));
/** How long ago a goal's date was: "10 days overdue", "3 months overdue". */
export const overdue = (days: number) =>
  inMonths(days) ? trn(inMonths(days), "{n} month overdue", "{n} months overdue") : trn(days, "{n} day overdue", "{n} days overdue");

/** How a goal reached did by its date: "7 days early", "On time", "10 days late" (null: it had none). */
export function arrival(r: Reached): string | null {
  if (r.late === null) return null;
  if (r.late > 0) return inMonths(r.late) ? trn(inMonths(r.late), "{n} month late", "{n} months late") : trn(r.late, "{n} day late", "{n} days late");
  // (Due some time in a month or a year, there is no day to be early for.)
  const early = r.goal.dueKind === "day" ? -r.late : 0;
  if (!early) return tr("On time");
  return inMonths(early) ? trn(inMonths(early), "{n} month early", "{n} months early") : trn(early, "{n} day early", "{n} days early");
}

/** Beside a goal's name: how far its date is, or that it is here or has passed (`warn`: said a little louder). When its
 *  plan ends later than its date, that is a forecast, and only the goal pointed at (or open) says so. */
export function farOf(g: Ahead, NOW: number): { text: string; warn: boolean } {
  if (g.due === null) return { text: g.ahead.length ? "" : tr("Nothing planned"), warn: false };
  if (g.due < NOW) return { text: overdue(NOW - g.due), warn: true };
  if (g.due === NOW) return { text: tr("Due today"), warn: true };
  return { text: distance(g.due - NOW), warn: false };
}

/** When a goal is likely to be reached, by its plan: "Likely Jan 30", "On time" (every week planned and nothing left
 *  behind), else "On time so far" (null: nothing can be said). With more steps than there is time for, by the pace they
 *  get done at: "At this pace Mar 2". */
export function forecast(g: Ahead, NOW: number): string | null {
  if (g.due === null || g.eta === null || !g.ahead.length) return null;
  if (g.late) return tr("Likely {date}", { date: midDay(g.eta, NOW) });
  const pace = g.hurdles.find((h) => h.what.by === "pace")?.remedy;
  if (pace) return tr("At this pace {date}", { date: midDay(pace.n, NOW) });
  return g.empty.length || g.missed.length ? tr("On time so far") : tr("On time");
}

/** A date in a sentence is never torn in two (from one to another, the line may end after the dash). */
const whole = (date: string) => date.replace(/ /g, "\u00a0").replace("–\u00a0", "– ");

/** Where a goal's plan stops, or how far it goes; planned to its end, what of it was left behind (null: there is nothing
 *  to say but when it is likely reached). */
export function planWords(g: Ahead, NOW: number): string | null {
  const s: Stretch | undefined = g.empty[0];
  if (!s) return g.missed.length ? trn(g.missed.length, "{n} step left behind", "{n} steps left behind") : g.late ? null : tr("Planned all the way");
  if (!g.ahead.length) return tr("Nothing planned yet");
  // Steps after it as well: the days themselves.
  if (s.to !== null && g.ahead.some((x) => x.n > s.to!)) return tr("Nothing planned {days}", { days: whole(daysWords(s.from, s.to, NOW)) });
  if (s.from - 1 <= NOW) return tr("Nothing planned after today");
  return tr("Nothing planned after {date}", { date: whole(shortDay(s.from - 1, NOW)) });
}

/** "Dec 7 – 13", with the year when that is about a year off or more. */
const daysWords = (from: number, to: number, NOW: number) => shortRange(dayDate(from), dayDate(to), yearOf(Math.abs(to - NOW) > FAR ? NOW : to));

/** What is in the way, and why it is: in Claude's words, or in those of the plan it was counted from. */
export function snagWords({ what, n }: Hurdle, NOW: number): { title: string; why: string } {
  switch (what.by) {
    case "claude":
      return { title: what.o.title, why: what.o.why };
    case "full":
      return {
        title: tr("A day with too much on it"),
        why: `${trn(what.count, "{n} task is planned for {day}.", "{n} tasks are planned for {day}.", { day: whole(midSentence(fullDay(n, NOW))) })} ${trn(what.usual, "You usually get {n} done.", "You usually get {n} done.")}`,
      };
    case "past":
      return { title: tr("The plan runs past the date"), why: trn(what.count, "{n} step is planned after {date}.", "{n} steps are planned after {date}.", { date: whole(shortDay(n, NOW)) }) };
    case "pace":
      return {
        title: tr("More steps than time"),
        why: `${trn(what.left, "{n} step to go.", "{n} steps to go.")} ${trn(what.done, "You did {n} in the last 4 weeks.", "You did {n} in the last 4 weeks.")}`,
      };
    case "quiet": {
      const weeks = Math.floor((NOW - what.last) / 7);
      return {
        title: trn(weeks, "Quiet for {n} week", "Quiet for {n} weeks"),
        why: tr("The last step was done on {last}, the next one is planned for {next}.", { last: whole(midDay(what.last, NOW)), next: whole(midDay(what.next, NOW)) }),
      };
    }
  }
}
/** The one thing to do about it, as a button says it. */
export function remedyWords(h: Hurdle, NOW: number): string {
  const r = h.remedy;
  if (!r) return "";
  if (r.do === "add") return tr("Add step");
  if (r.do === "due") return tr("Move the date to {day}", { day: whole(midDay(r.n, NOW)) });
  return r.n === NOW ? tr("Move to today|short") : tr("Move the step to {day}", { day: whole(midDay(r.n, NOW)) });
}

/** A week behind you: "This week", "Last week", "Dec 7 – 13". */
export function weekWords(first: number, NOW: number) {
  const back = Math.round((weekOf(NOW) - first) / 7);
  if (back === 0) return tr("This week");
  if (back === 1) return tr("Last week");
  return weekDays(first, NOW);
}
/** Its days: "Dec 7 – 13". */
export const weekDays = (first: number, NOW: number) => daysWords(first, first + 6, NOW);

/** What to do about a goal with no step ahead. */
export const addWords = (g: Ahead) => (g.count || g.missed.length ? tr("Add the next step") : tr("Add the first step"));

/** The stretch worth planning: the nearest one, unless a goal with no date has its next weeks planned already. */
export function stretchToPlan(g: Ahead, NOW: number): Stretch | null {
  const s = g.empty[0];
  if (!s) return null;
  return s.to === null && s.from - NOW > 21 ? null : s;
}
