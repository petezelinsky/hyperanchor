import { trIn, trnIn, type Lang } from "@/lib/i18n";

/**
 * What stands on the phone and in the pictures beside it. The iPhone app speaks these four languages since 1.1, so its
 * screens are in the reader's own, and in the app's own words (ios/Locales; the sample tasks: ios/Hyperanchor/Data/
 * DemoWords.swift). Made on the server: the page doesn't carry the word lists.
 */
export function wordsFor(lang: Lang) {
  const tr = trIn(lang);
  const trn = trnIn(lang);
  const days = (n: number) => trn(n, "{n} day", "{n} days");
  const twelfth = { n: 12, total: 30 };
  return {
    today: tr("Today"),
    date: tr("Mon, Dec 28"),
    longDate: tr("Monday, December 28"),
    meeting: [tr("Team call"), "11:00"],
    yoga: tr("30 days of yoga"),
    yogaDay: tr("Day {n} of {total}", twelfth),
    yogaCard: tr("Day {n} of {total}|card", twelfth),
    yogaHere: `${tr("Day {n} of {total}", twelfth)}, ${tr("under 30 min")}`,
    yogaNote: tr("Twenty minutes before breakfast."),
    client: tr("Reply to the client"),
    slides: tr("Prepare the presentation"),
    move: tr("Plan the move"),
    bills: tr("Pay the bills"),
    focus: tr("Focus"),
    splitInto: tr("Split into {n}", { n: 4 }),
    split: tr("Split"),
    whole: tr("Keep as one"),
    parts: [tr("Sort what to keep"), tr("Book a van"), tr("Pack the kitchen"), tr("Change the address")],
    partsDone: tr("{done} of {total}", { done: 1, total: 4 }),
    partsNone: tr("{done} of {total}", { done: 0, total: 4 }),
    groups: [tr("Suggested"), tr("Earlier"), tr("Done")] as [string, string, string],
    newTask: tr("New task"),
    goals: tr("Goals"),
    roadmap: tr("Roadmap"),
    everyDay: tr("Every day"),
    until: tr("Until {date}", { date: tr("Jan 15") }),
    ofDays: trn(30, "of {n} day", "of {n} days"),
    forToday: tr("Done for today?"),
    doneToday: tr("Done for today"),
    reached: tr("Reached|goals"),
    shelf: [
      [tr("Read 12 books this year"), tr("Dec 19")],
      [tr("Run 10 km without stopping"), tr("Oct 29")],
    ],
    // From the farthest goal down to the nearest one.
    road: [
      [tr("Save $5,000 for Japan"), tr("August"), days(246)],
      [tr("Speak Polish at the market"), tr("May"), days(154)],
      [tr("Half-marathon in April"), tr("April"), days(123)],
      [tr("Draw a portrait a week"), tr("March"), days(93)],
      [tr("Portfolio site"), tr("February"), days(62)],
      [tr("50 push-ups in a row"), tr("Jan 31"), days(34)],
      [tr("30 days of yoga"), tr("Jan 15"), days(18)],
    ],
    pushups: tr("Push-ups: 41"),
    yesterday: tr("Yesterday"),
    agent: tr("Agent"),
    rules: tr("Rules"),
    full: [`${tr("{day} is too full|near", { day: tr("Today") })}.`, trn(2, "Move “{title}” and {n} more?", "Move “{title}” and {n} more?", { title: tr("Plan the move") })],
    moved: `${trn(3, "{n} task moved", "{n} tasks moved")}.`,
    waited: [`${trn(21, "“{title}” has waited {n} day", "“{title}” has waited {n} days", { title: tr("Portrait 6: Tom") })}.`, tr("Give it ten minutes now?")],
    portrait: tr("Portrait 6: Tom"),
    pace: [`${tr("At this pace you reach {number} by {date}", { number: 50, date: tr("January 12") })}.`, tr("Do {number} today?", { number: 42 })],
    paceDays: [tr("Dec 13"), tr("Jan 12")],
    days: [tr("Today"), tr("Tue"), tr("Wed"), tr("Thu"), tr("Fri"), tr("Sat"), tr("Sun")],
    week: [tr("Mon"), tr("Tue"), tr("Wed"), tr("Today"), tr("Fri"), tr("Sat"), tr("Sun")],
    weekDone: trn(20, "task done this week", "tasks done this week"),
    notNow: tr("Not now"),
    move3: tr("Move {n}", { n: 3 }),
    start: tr("Start|goal"),
    addIt: tr("Add it"),
    ask: tr("Ask for a plan"),
    thirdOf: tr("{done} of {total}", { done: 3, total: 8 }),
    later: tr("Later"),
    done: tr("Done"),
    // Its reminders (ios/Hyperanchor/Model/Reminder.swift): the day ahead, one before what has a time, what is still open.
    morning: [trn(8, "{n} task today", "{n} tasks today"), [tr("30 days of yoga"), tr("Reply to the client"), tr("{title} and {n} more", { title: tr("Prepare the presentation"), n: 5 })].join("\n")],
    soon: [tr("Dentist at 10:00"), trn(15, "In {n} minute", "In {n} minutes")],
    evening: [trn(2, "{n} left today|tasks", "{n} left today|tasks"), [tr("Reply to the client"), tr("Evening workout")].join("\n")],
    now: tr("now"),
    // Said out loud, and what it becomes.
    said: tr("Send the contract today, call the bank tomorrow, and on Friday book the flights."),
    found: [
      [tr("Send the contract"), tr("Today"), "XS"],
      [tr("Call the bank"), tr("Tomorrow"), "S"],
      [tr("Book the flights"), tr("Friday"), "M"],
    ],
    // (on the phone: what to do there, how many tasks there are by now, and the two buttons)
    prompt: [tr("Say your tasks out loud"), tr("Each one lands on its day.")],
    counted: ["", ...[1, 2, 3].map((n) => trn(n, "{n} task in your list", "{n} tasks in your list"))],
    cancel: tr("Cancel"),
    ready: tr("Done|speaking"),
    listening: tr("Listening…"),
    added: trn(3, "Added {n} task", "Added {n} tasks"),
    undo: tr("Undo"),
  };
}
export type Words = ReturnType<typeof wordsFor>;
