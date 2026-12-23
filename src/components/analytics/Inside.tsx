"use client";

import { useMemo } from "react";
import { dowIndex, formatShort, parseYmd, weekdayNames } from "@/lib/dates";
import { num, rich, tr, trn } from "@/lib/i18n";
import { sizeOf, SIZE_TIMES, SIZE_WORDS } from "@/lib/sizes";
import type { Task } from "@/lib/types";
import { ArrowRightIcon, CheckIcon, XIcon } from "../icons";
import { SizeTag } from "../SizeTag";
import { Button, IconButton } from "../ui";
import { days, doneOfSize, type Page, type reading, type Unit } from "./numbers";
import { often, told } from "./words";

/** The longest list it shows; the rest is only counted. */
const MOST = 60;

/*
 * What a mark of a chart holds, in brief: it opens beside the mark that was clicked, and the page stays where it is
 * (Pointed.tsx). A day shows its tasks; a month of the year, its days as a small patch of the rhythm and a few plain
 * numbers; a size of the effort, the tasks of that size. The way on to the day or the month is a button that says so.
 */

function Frame({ name, sum, foot, onClose, children }: { name: string; sum: React.ReactNode; foot?: React.ReactNode; onClose: () => void; children?: React.ReactNode }) {
  return (
    <div className="an-in">
      <div className="an-in-top">
        <h2>{name}</h2>
        <IconButton label={tr("Close")} size="sm" onClick={onClose}>
          <XIcon size={14} />
        </IconButton>
      </div>
      <p className="an-in-sum">{sum}</p>
      {children}
      {foot && <div className="an-in-foot">{foot}</div>}
    </div>
  );
}

/** How much of it is done, the number as large as it matters: "10 of 11 done", "4 tasks planned", or, with nothing in it, `none`. */
function Sum({ unit, none }: { unit: Unit; none: string }) {
  const { done, open, planned } = unit.tally;
  const ahead = planned > 0 && <small>{trn(planned, "{n} task planned", "{n} tasks planned")}</small>;
  if (done && !open)
    return (
      <>
        <b>{num(done)}</b> {trn(done, "task done", "tasks done")}
        {ahead}
      </>
    );
  if (done + open)
    return (
      <>
        {rich("{done} of {total} done", { done: <b>{num(done)}</b>, total: num(done + open) })}
        {ahead}
      </>
    );
  if (planned)
    return (
      <>
        <b>{num(planned)}</b> {trn(planned, "task planned", "tasks planned")}
      </>
    );
  return none;
}

/** Tasks, only to be read: a tick by what is done, an empty box by what isn't; at the end of each, its size or its date. */
function Tasks({ tasks, dated }: { tasks: Task[]; dated?: boolean }) {
  const more = tasks.length - MOST;
  return (
    <ul className="an-in-list">
      {tasks.slice(0, MOST).map((t) => (
        <li key={t.id} data-done={t.done}>
          {t.done ? <CheckIcon size={12} /> : <i aria-hidden="true" />}
          <span dir="auto">
            {!t.done && <span className="sr-only">{tr("Open")}: </span>}
            {t.title}
          </span>
          {dated ? <time dateTime={t.date}>{formatShort(parseYmd(t.date))}</time> : sizeOf(t) !== null && <SizeTag size={t.size} />}
        </li>
      ))}
      {more > 0 && <li className="an-in-more">{trn(more, "and {n} more", "and {n} more")}</li>}
    </ul>
  );
}

function Go({ label, onGo }: { label: string; onGo: () => void }) {
  return (
    <Button size="sm" onClick={onGo} className="ml-auto gap-1.5 pr-2">
      {label}
      <ArrowRightIcon size={12} className="text-ink-3" />
    </Button>
  );
}

/** A day: what was done on it first, then what wasn't. */
export function DayInside({ unit, todayKey, tasks, onOpen, onClose }: { unit: Unit; todayKey: string; tasks: Task[]; onOpen: () => void; onClose: () => void }) {
  const { effort, sized } = unit.tally;
  const { name, lines } = told(unit, todayKey);
  return (
    <Frame
      name={name}
      sum={<Sum unit={unit} none={lines[0]} />}
      onClose={onClose}
      foot={
        <>
          {sized > 0 && <span className="tabular">{tr("Effort {n}", { n: num(effort) })}</span>}
          <Go label={tr("Open day")} onGo={onOpen} />
        </>
      }
    >
      {tasks.length > 0 && <Tasks tasks={[...tasks.filter((t) => t.done), ...tasks.filter((t) => !t.done)]} />}
    </Frame>
  );
}

/** A month of the year: its days as the rhythm draws them, and what they come to; one still ahead, what is planned for it. */
export function MonthInside({
  unit,
  todayKey,
  read,
  byDate,
  onOpen,
  onClose,
}: {
  unit: Unit;
  todayKey: string;
  read: ReturnType<typeof reading>;
  byDate: (key: string) => Task[];
  onOpen: () => void;
  onClose: () => void;
}) {
  const { start, end, when, tally } = unit;
  const stars = useMemo(() => Array.from(days(start, end), read.star), [start, end, read]);
  // (the latest of the best ones; one or two tasks don't make a day the best)
  const best = stars.reduce<(typeof stars)[number] | null>((b, s) => (s.tally.done >= Math.max(3, b?.tally.done ?? 0) ? s : b), null);
  const { name, lines } = told(unit, todayKey, true);
  const numbers = [
    { v: tally.days ? often(tally.done / tally.days) : "–", name: tr("per day") },
    { v: num(tally.active), of: tally.days || undefined, name: trn(tally.active, "active day", "active days") },
    { v: tally.done && !tally.sized ? "–" : num(tally.effort), name: tr("effort") },
    best && { v: num(best.tally.done), name: tr("best day, {date}", { date: formatShort(best.start) }) },
  ];
  return (
    <Frame name={name} sum={<Sum unit={unit} none={lines[0]} />} onClose={onClose} foot={<Go label={tr("Open month")} onGo={onOpen} />}>
      {when === "ahead"
        ? tally.planned > 0 && <Tasks tasks={stars.flatMap((s) => byDate(s.key))} dated />
        : tally.done > 0 && (
            <div className="an-in-month">
              <div aria-hidden="true" className="an-in-days">
                {weekdayNames("letter").map((letter, i) => (
                  <span key={i}>{letter}</span>
                ))}
                {stars.map((s, i) => (
                  <i key={s.key} className="an-star" data-level={s.level ?? "none"} data-now={s.when === "now"} style={i ? undefined : { gridColumnStart: dowIndex(start) + 1 }} />
                ))}
              </div>
              <dl>
                {numbers.map(
                  (n) =>
                    n && (
                      <div key={n.name}>
                        <dt>{n.name}</dt>
                        <dd>
                          <b>{n.v}</b>
                          {n.of !== undefined && ` ${tr("of {n}", { n: num(n.of) })}`}
                        </dd>
                      </div>
                    ),
                )}
              </dl>
            </div>
          )}
    </Frame>
  );
}

/** A size of the effort: the tasks of that size done in the period, the latest first. */
export function SizeInside({ size, page, byDate, onClose }: { size: number; page: Page; byDate: (key: string) => Task[]; onClose: () => void }) {
  const tasks = useMemo(() => doneOfSize(size, page.start, page.end, byDate), [size, page, byDate]);
  return (
    <Frame
      name={tr(SIZE_WORDS[size])}
      onClose={onClose}
      sum={
        <>
          <b>{num(tasks.length)}</b> {trn(tasks.length, "task done", "tasks done")}
          <span>{tr(SIZE_TIMES[size])}</span>
        </>
      }
    >
      <Tasks tasks={tasks} dated />
    </Frame>
  );
}
