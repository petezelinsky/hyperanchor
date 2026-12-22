import type { WeekStart } from "./dates";
import { dayNumber } from "./suggest";

/*
 * What a wish says by its words alone, without any AI: the days it is about and how many tasks it asks for, in English,
 * Russian, Polish and Belarusian. The Agent's page shows it on its days while the person is still writing, so that they see
 * what they are about to get. It would rather see nothing than guess: Claude reads the wish itself (agentPlan.ts), and what
 * it writes is what counts.
 */

/**
 * Tells whether a word is one of these (parted by spaces). At a bar a word may break off, and at its end it may go on:
 * "mon|day" is "mon", "monda" and "mondays", so that it stays the same day while it is typed; "задач|" is any of its
 * forms.
 */
function words(...lists: string[]) {
  const whole = new Set<string>();
  const open: [least: string, full: string][] = [];
  for (const word of lists.join(" ").split(" ")) {
    const [least, rest] = word.split("|");
    if (rest === undefined) whole.add(word);
    else open.push([least, least + rest]);
  }
  const begun = (w: string) => open.some(([least, full]) => w.startsWith(full) || (w.startsWith(least) && full.startsWith(w)));
  return (w: string) => whole.has(w) || begun(w);
}

// ── Days ──

export const isToday = words("today tonight сегодня сегодняшн| dziś dzisiaj dzisiejsz| сёння сённяшн|");
const isAfterTomorrow = words("послезавтра pojutrze паслязаўтра");
export const isTomorrow = words("tomorrow tmrw завтра завтрашн| послезавтра jutro jutrzejsz| pojutrze заўтра заўтрашн| паслязаўтра");
/** The days of the week, Sunday first. */
const WEEKDAYS = [
  words("sun|day вс вск воск|ресен niedz|iel ndz нядз|ел нд"),
  words("mon|day пн пнд пон|едельн pon|iedział pn панядз|ел"),
  words("tue|sday вт|орн втр wt|or аўт|ор ат"),
  words("wed|nesday ср|еда ср|еду ср|еды ср|еде срд śr|od сера|д"),
  words("thu|rsday чт чтв четв|ерг czw|art чц чацв|ер чацв|яр"),
  words("fri|day пт птн пятн|иц pt piąt|ek piąt|k пятн|іц"),
  words("sat|urday сб сбт субб|от sob|ot sob|ót субо|т"),
];
export const isWeekday = (w: string) => WEEKDAYS.some((is) => is(w));
/** Of today, unless another day is named. */
export const isEvening = words("evening вечер| wieczor| wieczór вечар|");
const MONTHS = [
  words("jan|uar янв|ар stycz|eń stycz|ni sty студз|ен"),
  words("feb|ruar фев|рал lut|y lut|ego лют|ы лют|аг"),
  words("mar|ch мар|т mar|c marz|ec сак|авік"),
  words("apr|il апр|ел kwi|ecień kwi|etni кра|савік"),
  words("may май мая мае maj maja maju"),
  words("jun|e июн| cze|rwiec cze|rwc чэр|вен"),
  words("jul|y июл| lip|iec lip|c ліп|ен"),
  words("aug|ust авг|уст sie|rpień sie|rpni жні|вень жні|ўн"),
  words("sep|tember сен|тябр wrz|esień wrz|eśni вер|асень вер|асн"),
  words("oct|ober окт|ябр paź|dziernik кас|трычнік"),
  words("nov|ember ноя|бр lis|topad ліс|тапад"),
  words("dec|ember дек|абр gru|dzień gru|dni сне|жань сне|жн"),
];
/** A month with no day by it is all of it, once its name is there in full. («Марта» is a name, and "may" a word.) */
const isShortMonth = words("june july март май июнь июль маі люты luty maj");
const isWhole = (w: string) => (w.length > 4 && !w.startsWith("март")) || isShortMonth(w);
/** The months that come before their day ("December 25"): the English ones. («List 5 tasks» is no «5 listopada».) */
const isEnglish = words("jan|uary feb|ruary mar|ch apr|il may jun|e jul|y aug|ust sep|tember oct|ober nov|ember dec|ember");
const isOrdinal = words("st nd rd th го е ое ого му га");

const isWeek = words("week weeks недел| тыдзень тыдн| tydzień tygod| wk");
const isWeekend = words("weekend| выходн| уикенд| викенд| выхадн|");
/** Only the days between two weekends. */
const isWorking = words("weekdays workdays будни будням буднях будние рабочие робочыя рабочыя robocze powszednie будні");
const isMonth = words("month months месяц| miesiąc| місяц|");
const isDays = words("day days день дня дней дни dzień dni dnia дзень дні дзён");
const isNext = words("next следующ| след будущ| przyszł| następn| наступн| будуч|");
const isThis = words("this rest end эт| остат| конца конец гэт| рэшт| канца канец tym ten tego reszt| końca koniec");
const isDaily = words("daily ежедневно codziennie dziennie штодня");
const isEach = words("each every per кажд| każd| кожн|");
/** "In 3 days", «через неделю»: a day far off, and not the days until then. */
const isIn = words("in через праз za");

/** What makes one stretch of two days ("Monday to Friday"), what makes one of the days until then, and where one begins. */
export const isTo = words("to till until through по до do па да");
const isUntil = words("till until through по до do па да");
export const isFrom = words("from с со из z ze od з са");

// ── Tasks, and how many ──

const NUMBERS = [
  words("one a один одну одна одно jeden jedno jedną адзін адну адна"),
  words("two couple два две пару пара парочк| dwa dwie parę дзве"),
  words("three few три несколько trzy kilka тры некалькі"),
  words("four четыре cztery чатыры"),
  words("five пять pięć пяць"),
  words("six шесть sześć шэсць"),
  words("seven семь siedem сем"),
  words("eight восемь osiem восем"),
  words("nine девять dziewięć дзевяць"),
  words("ten десять десяток dziesięć дзесяць"),
];
/** One of them, when no number is given; and any of them. */
const isTask = words("task todo задача задачу задачку дело пункт zadanie rzecz справу");
const isTasks = words("task| todo todos things items задач| дело дел дела штук| пункт| zada| rzecz| спраў справу справы");
const isAdding = words("add добав| докин| закин| dodaj| dorzuć дадай|");
const isMore = words("more extra another ещё еще плюс доп дополнительн| jeszcze dodatkow| kolejn| яшчэ дадатков|");
/** A lot of it; and little of it. */
const isMuch = words(
  "more full fill busy lots many больше побольше много максимум заполн| забей загруз| загруж| полн| плотн| насыщенн| ещё еще",
  "więcej dużo pełn| wypełni| zapełni| jeszcze больш болей шмат запоўн| поўн| яшчэ",
);
const isLight = words("light lighter easy relaxed легк| лёгк| полегч| спокойн| lekk| lżej| spokojn| спакойн|");

// ── What it wants of them ──

/** It asks for tasks, whatever they are about. */
const isPlanning = words(
  "plan| fill schedule generate suggest план| сплан| заплан| распл| распиш| накид| накин| подкин| наброс| сгенер| придум| предлож|",
  "заполн| состав| разлож| zaplanuj| rozplanuj| rozpisz| rozłóż wygeneruj zaproponuj wymyśl ułóż wypełnij складзі|",
  "распішы накідай прыдумай згенеруй запоўні прапануй",
);
/** It is about the tasks that are there, or about having none. */
const isStanding = words(
  "move shift postpone delete remove clear cancel drop less fewer without instead no not",
  "перенес| перенос| перекин| перекид| перемест| передвин| сдвин| отлож| удал| убер| убр| сотри отмен| освобо| очист| разгруз| меньше поменьше",
  "вместо без не нет никаких przenieś przesuń przełóż usuń skasuj odwołaj mniej zamiast bez nie",
  "перанясі| перанес| выдал| прыбяр| менш замест няма",
);
/** It begins with a question. */
const isQuestion = words("what which how show что какие сколько покаж| co jakie ile pokaż што якія колькі пакажы");
/** Small words, which say nothing of their own. */
const isSmall = words(
  "a an the one ones of for on in at to and my me please just only some something s let hey give make day days it up with go coming",
  "i want need",
  "на в во и мне мой мою мои пожалуйста просто только день дня дни что то нибудь давай дай ну чуть немного слушай сделай ближайш|",
  "хочу нужно надо",
  "na w we i mi mój moje proszę tylko dzień dnia dni trochę coś daj zrób chcę najbliższ|",
  "у і мой маю калі ласка дзень дні што толькі крыху небудзь дай зрабі хачу трэба бліжэйш|",
);

/** What only says which days, and how full they are to be. */
const SAYING = [isSmall, isThis, isFrom, isUntil, isEvening, isWorking, isDays, isAdding, isMuch, isLight, isMore, isEach];
const isSaying = (w: string) => SAYING.some((is) => is(w));

/** What a task or a day is asked for with ("5 for Friday"); and what a time begins with ("at 10.30", "until the holidays"). */
const isFor = words("for на na");
const isAt = words("at в во о w o а");
const isUntilWhen = words("till until до do да");

/** So many tasks, or as many as a plan of the day takes, a full day or a light one; null: it doesn't say, or wants none. */
export type Read = { days: string[]; ask: number | "plan" | "more" | "light" | null };
/** On the person's own calendar. `late`: today is nearly over, and what says nothing else begins with tomorrow. */
type Now = { today: string; weekStart: WeekStart; late: boolean };

const DAY_MS = 86_400_000;
const dayKey = (n: number) => new Date(n * DAY_MS).toISOString().slice(0, 10);
const dateOf = (n: number) => new Date(n * DAY_MS).getUTCDate();
const weekdayOf = (n: number) => new Date(n * DAY_MS).getUTCDay();
/** The furthest day it reads, and the most tasks. */
const FAR = 366;
const MANY = 60;

const isDash = (w: string) => /^[–—-]$/.test(w);
/** The number a word says (0: none). */
const numberOf = (w: string) => (/^\d+$/.test(w) ? Number(w) : NUMBERS.findIndex((is) => is(w)) + 1);

/**
 * The days a wish names, and what is left of its words (their places), which is what it is about. `each`: what it says goes
 * for every one of the days. `mixed`: a whole stretch of days is named, and one of them besides ("next week, Friday a light
 * one").
 */
function daysIn(said: string[], { today, weekStart, late }: Now) {
  const at = (i: number) => said[i] ?? "";
  const now = dayNumber(today);
  const start = late ? now + 1 : now;
  /** The first day of this week; and a weekday of the next one. */
  const monday = now - ((weekdayOf(now) - weekStart + 7) % 7);
  const inNext = (weekday: number) => monday + 7 + ((weekday - weekStart + 7) % 7);
  const [year, thisMonth] = [Number(today.slice(0, 4)), Number(today.slice(5, 7)) - 1];
  const dateIn = (i: number) => (/^\d{1,2}$/.test(at(i)) ? Number(at(i)) : 0);
  const monthIn = (i: number) => MONTHS.findIndex((is) => is(at(i)));

  // What is named from one word on: its days, and where its name ends.
  type Named = { end: number; from: number; to: number; weekday?: number };
  const one = (day: number, end: number): Named => ({ end, from: day, to: day });
  /** The next such date. (The year after it says nothing new.) */
  const dated = (date: number, month: number, end: number) => {
    const n = [year, year + 1].map((y) => Date.UTC(y, month, date) / DAY_MS).find((n) => n >= now);
    if (month < 0 || month > 11 || n === undefined || dateOf(n) !== date) return null;
    return one(n, /^20\d\d$/.test(at(end)) ? end + 1 : end);
  };
  /** "25.12", "25 December", "the 25th", "December 25", "25–28 December". */
  const dateAt = (i: number): Named | null => {
    const [, a, dot, b] = at(i).match(/^(\d+)([./])(\d+)/) ?? [];
    if (dot === "." && (b.length < 2 || isAt(at(i - 1)))) return null; // (an hour and a half, or half past ten)
    if (a && dot === "/" && Number(b) > 12) return dated(Number(b), Number(a) - 1, i + 1);
    if (a) return dated(Number(a), Number(b) - 1, i + 1);
    const english = isEnglish(at(i)) ? 1 : 0;
    const date = dateIn(i + english);
    if (!date) return null;
    const to = isDash(at(i + english + 1)) || isTo(at(i + english + 1)) ? dateIn(i + english + 2) : 0;
    const after = i + english + (to > date ? 3 : 1);
    const month = english ? monthIn(i) : monthIn(after);
    if (to > date && month >= 0) {
      const [first, last] = [dated(date, month, 0), dated(to, month, english ? after : after + 1)];
      return first && last && { ...last, from: Math.min(first.from, last.to) };
    }
    const nth = after + (isDash(at(after)) ? 1 : 0);
    if (english) return dated(date, month, isOrdinal(at(nth)) ? nth + 1 : after);
    if (month >= 0) return dated(date, month, after + 1);
    if (!isOrdinal(at(nth))) return null;
    const named = nth + (at(nth + 1) === "of" ? 2 : 1);
    if (monthIn(named) >= 0) return dated(date, monthIn(named), named + 1);
    for (let n = now; n < now + 62; n++) if (dateOf(n) === date) return one(n, nth + 1);
    return null;
  };
  const dayAt = (i: number): Named | null => {
    if (isToday(at(i))) return one(now, i + 1);
    if (isAfterTomorrow(at(i))) return one(now + 2, i + 1);
    if (at(i) === "day" && at(i + 1) === "after" && at(i + 2) === "tomorrow") return one(now + 2, i + 3);
    if (isTomorrow(at(i))) return one(now + 1, i + 1);
    const next = isNext(at(i)) ? 1 : 0;
    const weekday = WEEKDAYS.findIndex((is) => is(at(i + next)));
    if (weekday < 0) return dateAt(i);
    // ("Friday, January 1": the date says which one)
    const nearest = now + ((weekday - weekdayOf(now) + 7) % 7);
    return dateAt(i + next + 1) ?? { ...one(next ? inNext(weekday) : nearest, i + next + 1), weekday };
  };
  const stretchAt = (i: number): Named | null => {
    const next = isNext(at(i)) ? 1 : 0;
    const many = numberOf(at(i + next));
    const unit = i + next + (many ? (at(i + next + 1) === "of" ? 2 : 1) : 0);
    const end = unit + 1;
    const rest = said.slice(0, i).some(isThis);
    const last = (n: number) => ({ end, from: start, to: start + n - 1 });
    const month = (m: number, from: number) => {
      const [first, after] = [Date.UTC(year, m, 1), Date.UTC(year, m + 1, 1)].map((ms) => ms / DAY_MS);
      return { end, from: Math.max(from, first), to: after - 1 };
    };
    if (many && isDays(at(unit))) return last(many);
    if (isMonth(at(unit))) return next ? month(thisMonth + 1, now) : rest ? month(thisMonth, start) : last((many || 1) * 30);
    if (monthIn(i) >= 0 && isWhole(at(i))) return month(monthIn(i) + (monthIn(i) < thisMonth ? 12 : 0), start);
    if (isWeekend(at(unit))) {
      const saturday = next ? inNext(6) : weekdayOf(now) === 0 ? now - 1 : now + 6 - weekdayOf(now);
      return { end, from: saturday, to: saturday + 1 };
    }
    if (!isWeek(at(unit))) return null;
    if (many > 1) return last(many * 7);
    // (with a day or two of it left, "the week" is the next one)
    if (next || (monday + 7 - start <= 2 && !rest)) return { end, from: monday + 7, to: monday + 13 };
    return { end, from: start, to: monday + 6 };
  };
  const isNextWeek = (it: Named | null) => it?.from === monday + 7 && it.to === monday + 13;

  const days = new Set<number>();
  const rest: number[] = [];
  const named: Named[] = [];
  let each = false;
  let daily = false;
  for (let i = 0; i < said.length; ) {
    // "3 a day", «в день по 3»; "every day"
    const aDay = /^(?:a|per|в|у)$/.test(at(i)) && /^(?:day|день|дзень)$/.test(at(i + 1));
    const everyDay = isDaily(at(i)) || (isEach(at(i)) && isDays(at(i + 1)));
    if (aDay || everyDay) {
      each = true;
      daily ||= everyDay;
      i += isDaily(at(i)) ? 1 : 2;
      continue;
    }
    const far = isIn(at(i)) && monthIn(i + 1) < 0 && !isNext(at(i + 1)) ? stretchAt(i + (at(i + 1) === "a" ? 2 : 1)) : null;
    if (far) {
      i = far.end;
      continue;
    }
    const day = dayAt(i);
    const it = day ?? stretchAt(i);
    if (!it) {
      rest.push(i++);
      continue;
    }
    const before = named.at(-1) ?? null;
    const between = before ? said.slice(before.end, i) : [];
    const last = at(i - 1);
    if (it.weekday !== undefined && (isEach(last) || /(?:ам|ям|ах|ях|days|ki)$/.test(at(i)))) {
      // "every Monday", "on Mondays"
      days.add(it.from + 7);
      each = true;
    } else if (it.weekday !== undefined && isNextWeek(before)) {
      // "next week, Friday"
      it.from = it.to = inNext(it.weekday);
    } else if (isNextWeek(it) && before?.weekday !== undefined && between.every(isSmall)) {
      // "Friday next week"
      days.delete(before.from);
      it.from = it.to = inNext(before.weekday);
      named.pop();
    } else if (day && before && before.from === before.to && between.length === 1 && (isTo(last) || isDash(last)) && !said.some(isStanding)) {
      // "Thursday to Saturday" (and not a task moved from the one to the other)
      if (it.weekday !== undefined && it.to < before.from) it.to += 7;
      it.from = Math.min(before.from, it.to);
      named.pop();
      rest.pop();
    } else if (day && !before && isUntil(last)) {
      // "until Friday"
      it.from = Math.min(start, it.to);
      rest.pop();
    }
    for (let n = Math.max(now, it.from); n <= Math.min(it.to, now + FAR); n++) days.add(n);
    named.push(it);
    i = it.end;
  }
  const working = said.findIndex(isWorking);
  if (!days.size && said.some(isEvening)) days.add(now);
  if (!days.size && (daily || working >= 0)) for (let n = start; n < start + 7; n++) days.add(n);
  if (working >= 0) for (const n of days) if (weekdayOf(n) % 6 === 0) days.delete(n);
  const single = (it: Named) => it.from === it.to;
  return {
    days: [...days].sort((a, b) => a - b).map(dayKey),
    rest,
    each: each || /^(?:on|по|па)$/.test(at(working - 1)),
    mixed: named.some(single) && !named.every(single),
    start: dayKey(start),
  };
}

/** Reads a wish. `last`: the days of the plan just before, which "more" is about. */
export function readWish(text: string, now: Now & { last: string[] }): Read {
  const said = text.toLowerCase().match(/\d{1,2}:\d{2}|\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?(?!\d)|\d+|\p{L}+|[–—-]/gu) ?? [];
  const at = (i: number) => said[i] ?? "";
  const { days, rest, each, mixed, start } = daysIn(said, now);

  // How many: a number by the tasks it counts, by "more", or by the day ("5 for Friday"); "a task" is one; and a list of
  // them is as many as it has.
  const count = rest.find((i) => {
    const n = numberOf(at(i));
    if (!n || n > MANY) return false;
    const counted = [1, 2, 3].find((k) => isTasks(at(i + k)) || numberOf(at(i + k)));
    if (counted && isTasks(at(i + counted))) return true;
    if (at(i) === "a") return false;
    return isMore(at(i + 1)) || isMore(at(i - 1)) || (isFor(at(i + 1)) && i + 2 < said.length && !rest.includes(i + 2));
  });
  const items = text.split("\n").filter((l) => /^\s*(?:[-–—•*]|\d+[.)])\s+\S/.test(l)).length;
  const after = text.match(/:\s+(\S[^]*)$/)?.[1].split(/[,;\n]+/).filter((s) => s.trim()).length ?? 0;
  const some = count !== undefined ? numberOf(at(count)) : rest.some((i) => isTask(at(i))) ? 1 : items || after;

  const about = rest.filter((i) => i !== count && !isDash(at(i)));
  const has = (is: (w: string) => boolean) => about.some((i) => is(at(i)));
  /** It says nothing but the days, and how full they are to be. */
  const plain = about.every((i) => isSaying(at(i)));
  const wants = !!some || has(isPlanning) || has(isTasks) || (plain && (days.length > 0 || has(isMuch) || has(isLight)));
  // It is about the tasks that are there, or asks about them. («Что» asks, «что-нибудь» doesn't.)
  const standing = said.some(isStanding) || said.slice(0, 2).some((w, i) => isQuestion(w) && !isDash(at(i + 1)));
  if (standing || !wants) return { days, ask: null };

  const ask = some || (has(isLight) ? "light" : has(isMuch) ? "more" : "plan");
  if (days.length > 1) {
    // (one number for several days: for each of them, or for all?)
    const all = some > 0 && !(count !== undefined && (each || has(isEach) || /^(?:по|po|па)$/.test(at(count - 1))));
    return { days, ask: all || (mixed && ask !== "plan") ? null : ask };
  }
  if (days.length) return { days, ask };
  // No day named: it is more of what was just planned, or it is for today.
  if (now.last.length && (has(isMore) || has(isAdding) || has(isMuch)))
    return { days: now.last, ask: now.last.length === 1 ? ask : some ? null : 2 };
  // (Unless it does name a time, in words not known here.)
  const isTime = (i: number) => about.includes(i) && !isSmall(at(i)) && !isTasks(at(i));
  const unclear = about.some((i) => isUntilWhen(at(i)) || (isFor(at(i)) && isTime(i + 1)));
  return unclear || (ask === "light" && now.last.length) ? { days: [], ask: null } : { days: [start], ask };
}
