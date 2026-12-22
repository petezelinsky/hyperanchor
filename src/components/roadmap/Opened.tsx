"use client";

/*
 * One goal's way, opened: every step of it on the road, from you up to the goal, with what stands between: the days with
 * nothing planned (and the steps Claude offers for them), what is in the way, the roads to the other goals. Behind you,
 * the steps left on days gone by and the last ones done. Everything is done right here: a ring ticks its step, a day is
 * a button that changes it, words open what they name.
 */
import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { tr, trn } from "@/lib/i18n";
import type { Goal, Obstacle, Task } from "@/lib/types";
import { DueCalendar } from "../goals/DueCalendar";
import { PlusIcon, XIcon } from "../icons";
import { Button, IconButton, Modal, Popover } from "../ui";
import { line, Pill, Ring, WordButton, Words } from "./bits";
import { openRoads } from "./draw";
import { DATE, opened, pillHeight, pillsIn, pillWidth, SMALL, SMALL_LEAD, type Frame, type Mark, type MarkAt } from "./layout";
import { Shapes, Signs, You } from "./Drawing";
import type { MapStep } from "./RoadmapView";
import { fit, LEAD, type Measure } from "./type";
import type { Plan } from "./usePlans";
import { addWords, dateOf, distance, forecast, fullDay, lineDay, overdue, planWords, shortDay, stretchToPlan } from "./words";
import { dayKey, dayNum, type Ahead, type Hurdle, type Step, type World } from "./world";

export type GoalMove = { reached: boolean } | { due: string; dueKind: "day" };
type OpenActions = {
  onOther: (id: string) => void;
  onTick: (t: Task) => void;
  onTask: (t: Task) => void;
  onMove: (list: Task[], date: string) => void;
  onAdd: (steps: MapStep[]) => void;
  onChange: (goal: Goal, change: GoalMove) => void;
  onGoal: (id: string) => void;
  onRemoveObstacle: (o: Obstacle) => void;
  /** Steps for the nearest days with nothing planned: ask for them, take the ones on offer, wave them away. */
  onPlan: (g: Ahead) => void;
  onTake: (g: Ahead) => void;
  onDrop: (g: Ahead) => void;
  /** Every step done, not only the last few. */
  onAll: () => void;
};
/** What a step being written says so far, and its day. */
export type Draft = { text: string; day: number };

/** A line over the next step, with what it stands for. */
type Row = Mark & { key: string; step?: Step; hurdle?: Hurdle; other?: Ahead };
/** The other goals shown beside this one's way: the nearest few, by their dates (not on a phone: there is no room). */
const OTHERS = 5;
/** Steps done, behind you, until all of them are asked for. */
const DONE = 5;
/** The step round an obstacle comes a week before it. */
const fixDay = (h: Hurdle, NOW: number) => dayKey(Math.max(NOW, h.n - 7));

/** Everything the opened page says, and where it stands. */
export function useOpened(
  W: World,
  g: Ahead | null,
  m: Measure | null,
  F: Frame | null,
  /** Where you stand in the window; what Claude was asked; whether this server can plan steps; a step is being written; every step done is shown. */
  { you, asked, ai, writing, all }: { you: number; asked: Plan | undefined; ai: boolean; writing: boolean; all: boolean },
) {
  return useMemo(() => {
    if (!g || !m || !F) return null;
    const { NOW } = W;
    const { phone } = F;
    const thinking = asked?.phase === "think";
    const problem = asked?.phase === "error" ? asked.problem : null;
    const offer = g.ideas;
    const pills = (...labels: string[]) => labels.map((p) => pillWidth(F, p, m));
    /** To take what Claude suggests, all of it, or not. */
    const answer = offer.length ? pills(trn(offer.length, "Add {n} step", "Add {n} steps"), tr("Not now")) : [];

    // The nearest line is the biggest: the next step; with none, Claude's first one; else a place for one.
    const next = g.ahead[0] ?? null;
    const lead = next ? null : (offer[0] ?? null);
    const words = (next ?? lead)?.title ?? addWords(g);
    /** How many days off that one is. */
    const near = ((next ?? lead)?.n ?? NOW) - NOW;

    const rows: Row[] = [];
    for (const s of g.ahead.slice(1)) rows.push({ kind: "step", key: s.key, days: s.n - NOW, title: s.title, date: lineDay(s.n, NOW), step: s });
    (lead ? offer.slice(1) : offer).forEach((s, i) => rows.push({ kind: "idea", key: s.key, days: s.n - NOW, title: s.title, date: lineDay(s.n, NOW), pills: lead || i ? [] : answer, step: s }));
    const stretch = stretchToPlan(g, NOW);
    if (stretch && !offer.length && (next || ai))
      rows.push({
        kind: "gap",
        key: "gap",
        // Just before its first day: after a step of the day before.
        days: Math.max(0, stretch.from - NOW - 0.9),
        title: thinking ? tr("Looking at your weeks…") : problem ? tr(problem) : (planWords(g, NOW) ?? ""),
        pills: thinking || !ai || (asked?.phase === "error" && asked.spent) ? [] : pills(problem ? tr("Try again") : tr("Plan next steps")),
      });
    for (const h of g.hurdles)
      if (!h.fix)
        rows.push({
          kind: "snag",
          key: h.id,
          days: h.n - NOW,
          title: h.o.title,
          date: lineDay(h.n, NOW),
          why: h.o.why,
          idea: h.o.step ? tr("Claude suggests: {step}", { step: h.o.step }) : "",
          pills: [...(h.o.step ? pills(tr("Add step")) : []), pillHeight(F)],
          hurdle: h,
        });

    // The goal: how far it is, how it is doing; and, once there is nothing left to do or its date has come, what to do with it.
    const passed = g.due !== null && g.due < NOW;
    const come = passed || g.due === NOW;
    /** (A phone has its date among the rest: there "Due today" says it all.) */
    const date = phone && g.due === NOW ? tr("Due today") : dateOf(g, NOW);
    const acts = come || (g.count > 0 && !g.ahead.length && !g.missed.length);
    rows.push({
      kind: "goal",
      key: g.id,
      // (After everything on its way: the days to plan and the steps on offer may come later than a date gone by.)
      days: g.eta === null ? null : Math.max(g.eta, stretch?.from ?? 0, ...offer.map((s) => s.n)) - NOW,
      title: g.goal.title,
      date,
      facts: [
        phone ? date : "",
        g.due === null ? "" : passed ? overdue(NOW - g.due) : come ? tr("Due today") : distance(g.due - NOW),
        forecast(g, NOW) ?? "",
        phone && g.count ? trn(g.count, "{n} step done", "{n} steps done") : "",
      ].filter((x, i, list) => x && list.indexOf(x) === i),
      note: g.goal.description.trim().replace(/\s+/g, " "),
      pills: acts ? pills(tr("Mark as reached"), ...(passed ? [tr("Change the date")] : [])) : [],
    });
    // The nearest of the other goals; not those that come before the next step, which would stand on its way out of turn.
    const at = W.goals.indexOf(g);
    const others: Row[] = W.goals
      .map((o, i) => ({ o, far: Math.abs(i - at) }))
      .filter(({ o, far }) => far > 0 && !phone && (o.due === null || o.due - NOW >= near))
      .sort((p, q) => p.far - q.far)
      .slice(0, OTHERS)
      .map(({ o }) => ({ kind: "other", key: o.id, days: o.due === null ? null : o.due - NOW, title: o.goal.title, date: dateOf(o, NOW), other: o }));
    // By their days; the goal after everything on its own day, those with no date last, in their order.
    const place = (r: Row) => (r.kind === "goal" ? at : r.other ? W.goals.indexOf(r.other) : -1);
    const inOrder = (list: Row[]) => list.sort((p, q) => (p.days ?? 1e9) - (q.days ?? 1e9) || place(p) - place(q));

    // Behind you, in the order of their days, the latest first.
    const behind = [...[...g.done].reverse(), ...g.missed].sort((p, q) => q.n - p.n);
    /** How many of the lines come before the next step. */
    const before = (marks: Row[]) => (next || lead ? marks.filter((r) => (r.days ?? Infinity) < near).length : 0);
    const set = (marks: Row[]) =>
      opened(F, m, {
        marks,
        first: before(marks),
        next: near,
        words,
        behind: behind.map((s) => ({ title: s.title, date: lineDay(s.n, NOW), missed: !s.done })),
        most: all ? Infinity : DONE,
        you,
        lead: lead ? answer : [],
        foot: phone && writing ? pillHeight(F) + 8 : 0,
      });
    // The way itself comes first: a long one that fills the window goes without the other goals.
    let marks = inOrder([...rows, ...others]);
    let plan = set(marks);
    if (!plan.fits && others.length) {
      marks = inOrder(rows);
      plan = set(marks);
    }
    return { g, rows: marks, first: before(marks), words, next, lead, near, offer, answer, thinking, problem, come, behind, plan };
  }, [W, g, m, F, you, asked, ai, writing, all]);
}
export type Opening = NonNullable<ReturnType<typeof useOpened>>;

/** A day being picked: for a step, for the goal, or for the step being written. */
type Pick = { el: HTMLElement; at: DOMRect; value: string | null; onPick: (day: string) => void };

export function Opened({
  W,
  m,
  open,
  writing,
  onWriting,
  draft,
  onDraft,
  act,
}: {
  W: World;
  m: Measure;
  open: Opening;
  writing: boolean;
  onWriting: (on: boolean) => void;
  /** What was being written for this goal when it was left. */
  draft: Draft | undefined;
  onDraft: (d: Draft | null) => void;
  act: OpenActions;
}) {
  const { g, rows, next, lead, offer, answer, thinking, problem, plan: p } = open;
  const { F } = p;
  const { phone } = F;
  const { NOW } = W;
  const [pick, setPick] = useState<Pick | null>(null);
  const h = pillHeight(F);
  const pickDay = (el: HTMLElement, value: string | null, onPick: Pick["onPick"]) => setPick({ el, at: el.getBoundingClientRect(), value, onPick });
  /** The goal's own day: another one is picked the same way. */
  const pickDue = (el: HTMLElement) => pickDay(el, g.goal.due, (due) => (due !== g.goal.due || g.goal.dueKind !== "day") && act.onChange(g.goal, { due, dueKind: "day" }));

  const roads = useMemo(() => {
    const planned = new Map(rows.map((r, i) => [i, !r.other || r.other.ahead.length > 0]));
    const empty = g.empty.map((e) => ({ from: e.from - NOW, to: e.to === null ? null : e.to - NOW }));
    return openRoads(p, rows, { empty, next: next ? next.n - NOW : null, planned, beyond: W.goals.indexOf(g) < W.goals.length - 1, before: p.yMore !== null });
  }, [p, rows, g, next, W, NOW]);

  // Opened, it is read from its name on (and Tab goes on from there), unless the focus is on the app's bar: its arrows go
  // from goal to goal.
  const name = useRef<HTMLHeadingElement>(null);
  const written = useRef(writing);
  useEffect(() => {
    const a = document.activeElement;
    if (!written.current && (!a || a === document.body || a.closest(".rd"))) name.current?.focus({ preventScroll: true });
  }, []);
  // What had the focus may go with its line (ticked, moved, answered): what came of it takes the focus (`wanted`, the
  // steps asked for), else the goal's name, until then.
  const box = useRef<HTMLDivElement>(null);
  const held = useRef<Element | null>(null);
  const wanted = useRef<string | null>(null);
  useLayoutEffect(() => {
    const at = document.activeElement;
    const lost = at === document.body && !!held.current && !held.current.isConnected;
    if (!lost && !(wanted.current && at === name.current)) return;
    const to = wanted.current ? box.current?.querySelector<HTMLElement>(wanted.current) : null;
    if (to) wanted.current = null;
    if (to || lost) (to ?? name.current)?.focus({ preventScroll: true });
  });

  /** Taking Claude's steps, or not. */
  const answers = (x: number, y: number) => {
    const [take, not] = pillsIn(answer, phone ? F.right - x : Infinity, h).at;
    return (
      <>
        <Pill F={F} x={x + take.x} y={y + take.y} solid data-asked="" onClick={() => act.onTake(g)}>
          {trn(offer.length, "Add {n} step", "Add {n} steps")}
        </Pill>
        <Pill F={F} x={x + not.x} y={y + not.y} onClick={() => act.onDrop(g)}>
          {tr("Not now")}
        </Pill>
      </>
    );
  };
  /** A line's day, in the first column (a phone: at the line's end): for a step of the person's, a button that changes it. */
  const when = (t: Task | null, n: number, date: string, size: number, y: number) => {
    const s = line(date, phone ? DATE : size);
    const at = phone ? { right: F.M, y } : { right: F.W - F.c1, y };
    return t ? <DayButton s={s} m={m} {...at} n={n} NOW={NOW} onClick={(e) => pickDay(e.currentTarget, t.date, (day) => day !== t.date && act.onMove([t], day))} /> : <Words s={s} m={m} {...at} />;
  };

  const nextTask = next?.task ?? null;
  const nextN = NOW + open.near;
  const nextLow = p.yNext + (p.big.lines.length - 1) * p.big.size * LEAD + p.big.size * 0.55;
  const day = lineDay(nextN, NOW);
  const bigDay = line(day, fit(day, Math.min(Math.round(46 * F.k), p.big.size), 600, F.c1 - F.M, m), 600);
  const write = () => onWriting(true);
  /** Every step done: read on from the first one that comes in. */
  const more = () => {
    const first = open.behind.findIndex((_, i) => !p.behind.some((x) => x.i === i));
    if (first >= 0) wanted.current = `[data-line="${CSS.escape(open.behind[first].key)}"]`;
    act.onAll();
  };
  // A narrow phone has "Today" and "Add a step" on one line only as a word and a plus.
  const today = line(tr("Today"), 20, 600);
  const own = line(tr("Add a step"), phone ? 16 : 18);
  const bare = phone && m.wide(today.text, 20, 600) + m.wide(own.text, 16, 400) + 24 + 14 > F.room;

  /** The lines of the way ahead from one of them up to another, the farthest first (as they stand, and as they are read). */
  const ahead = (from: number, to = rows.length) =>
    rows
      .slice(from, to)
      .map((r, i) => aheadLine(r, p.marks[from + i]))
      .reverse();
  const aheadLine = (r: Row, s: MarkAt) => {
    const { y, title, low } = s;
    if (r.kind === "goal") {
      const under = low + 6 + (s.facts.length + s.note.length) * SMALL_LEAD;
      const due = { tip: tr("Change the date"), "aria-label": `${tr("Change the date")}: ${r.date}`, onClick: (e: React.MouseEvent<HTMLButtonElement>) => pickDue(e.currentTarget) };
      return (
        <section key={r.key}>
          <h2 ref={name} tabIndex={-1}>
            <WordButton s={title} m={m} x={F.c2} y={y} tone="ink" tip={tr("Open in Goals")} onClick={() => act.onGoal(g.id)} />
          </h2>
          {/* (After the name, which has the focus when the way opens.) */}
          {!phone && <WordButton s={line(r.date, s.date)} m={m} right={F.W - F.c1} y={y} tone="ink" {...due} />}
          <Small x={F.c2} y={low + 6}>
            {s.facts.map((items, i) => (
              <span key={i} className="rd-flow">
                {items.map((x, j) => (
                  <i key={x}>
                    {j > 0 && " "}
                    {phone && x === r.date ? (
                      <button type="button" className="rd-b rd-due" aria-label={due["aria-label"]} onClick={due.onClick}>
                        {x}
                      </button>
                    ) : (
                      x
                    )}
                  </i>
                ))}
              </span>
            ))}
            {s.note.map((l, i) => (
              <span key={`n${i}`}>{l}</span>
            ))}
          </Small>
          {r.pills.length > 0 && <Reached F={F} y={under + 10 + h / 2} pills={r.pills} open={open} onChange={act.onChange} onDay={pickDue} />}
        </section>
      );
    }
    if (r.kind === "other")
      return (
        <button key={r.key} type="button" className="rd-other" style={{ top: y - 13 }} aria-label={[r.title, r.date].join(", ")} onClick={() => act.onOther(r.key)}>
          <Words s={line(r.date, s.date)} m={m} right={F.W - F.c1} y={13} />
          <Words s={title} m={m} x={F.c2} y={13} />
        </button>
      );
    if (r.kind === "gap")
      return (
        <div key={r.key}>
          <Words s={title} m={m} x={F.c2} y={y} />
          {r.pills.length > 0 && (
            <Pill
              F={F}
              x={F.c3}
              y={phone ? low + 12 + h / 2 : y}
              solid
              data-asked=""
              onClick={() => {
                wanted.current = "[data-asked]";
                act.onPlan(g);
              }}
            >
              {problem ? tr("Try again") : tr("Plan next steps")}
            </Pill>
          )}
        </div>
      );
    if (r.kind === "snag") {
      const { o } = r.hurdle!;
      const text = low + 5;
      const yp = phone ? text + (s.why.length + s.idea.length) * SMALL_LEAD + 12 + h / 2 : s.idea.length ? text + (s.why.length + 0.5) * SMALL_LEAD : y;
      const add = tr("Add step");
      return (
        <div key={r.key} role="group" aria-label={r.title}>
          {when(null, r.hurdle!.n, r.date, s.date, y)}
          <Words s={title} m={m} x={F.c2} y={y} tone="ink" />
          <Small x={F.c2} y={text}>
            {s.why.map((l, i) => (
              <span key={i}>{l}</span>
            ))}
            <Toned lines={s.idea} from={r.idea.indexOf(o.step)} />
          </Small>
          {o.step && (
            <Pill F={F} x={F.c3} y={yp} onClick={() => act.onAdd([{ goalId: g.id, title: o.step, date: fixDay(r.hurdle!, NOW) }])}>
              {add}
            </Pill>
          )}
          <IconButton
            label={tr("Not an obstacle")}
            variant="secondary"
            className="rd-pill rd-round"
            style={{ left: F.c3 + (o.step ? pillWidth(F, add, m) + 8 : 0), top: yp - h / 2, width: h, height: h }}
            onClick={() => act.onRemoveObstacle(o)}
          >
            <XIcon size={14} />
          </IconButton>
        </div>
      );
    }
    const step = r.step!;
    const t = step.task;
    return (
      <div key={r.key} role="group" aria-label={r.title}>
        {when(t, step.n, r.date, s.date, y)}
        {t && <Ring x={F.X} y={y} r={phone ? 12 : Math.max(11, Math.round(13.4 - r.days! / 14))} edge={3} hit={phone ? 44 : 34} label={r.title} onClick={() => act.onTick(t)} />}
        {t ? <WordButton s={title} m={m} x={F.c2} y={y} tone="ink" onClick={() => act.onTask(t)} /> : <Words s={title} m={m} x={F.c2} y={y} />}
        {r.kind === "idea" && r.pills.length > 0 && (
          <>
            {phone ? (
              <Small x={F.c2} y={low + 4}>
                {tr("Claude suggests")}
              </Small>
            ) : (
              <Words s={line(tr("Claude suggests"), SMALL)} m={m} x={F.c3} y={y - 33} />
            )}
            {answers(F.c3, phone ? low + 4 + SMALL_LEAD + 8 + h / 2 : y)}
          </>
        )}
      </div>
    );
  };

  return (
    <div ref={box} className="rd-page" style={{ height: p.height }} data-phone={phone} onFocus={(e) => (held.current = e.target)} onBlur={() => (held.current = null)}>
      <p role="status" className="sr-only">
        {thinking ? tr("Looking at your weeks…") : problem ? tr(problem) : offer.length ? `${tr("Claude suggests")}: ${offer.map((s) => s.title).join(", ")}` : ""}
      </p>
      <svg className="rd-svg" width={F.W} height={p.height} aria-hidden="true">
        <Shapes list={roads.gray} />
        <Shapes list={roads.ink} />
        <Signs d={roads.signs} />
        {roads.ideas.map((y) => (
          <Asked key={y} x={F.X} y={y} r={11} edge={2.5} dashes={10} />
        ))}
        {lead && <Asked x={F.X} y={p.yNext} r={F.ring - 2} edge={4} dashes={12} />}
        <You x={F.X} y={p.yYou} r={F.ring} />
      </svg>

      {/* The way ahead, the goal at its end. */}
      {ahead(open.first)}

      {/* The next step, in front of you; with none, a place to write one. */}
      {nextTask ? (
        <DayButton
          {...(phone ? { s: line(day, 16), x: F.c2, y: nextLow + 16 } : { s: bigDay, right: F.W - F.c1, y: p.yNext })}
          m={m}
          tone="ink"
          n={nextN}
          NOW={NOW}
          onClick={(e) => pickDay(e.currentTarget, nextTask.date, (d) => d !== nextTask.date && act.onMove([nextTask], d))}
        />
      ) : (
        !phone && <Words s={bigDay} m={m} right={F.W - F.c1} y={p.yNext} tone={lead ? "quiet" : "ink"} />
      )}
      {!lead && <Ring x={F.X} y={p.yNext} r={F.ring} edge={phone ? 5 : 5.5} hit={48} kind={next ? "tick" : "plus"} label={open.words} onClick={() => (nextTask ? act.onTick(nextTask) : write())} />}
      {lead ? (
        <Words s={p.big} m={m} x={F.c2} y={p.yNext} />
      ) : (
        <WordButton s={p.big} m={m} x={F.c2} y={p.yNext} tone="ink" onClick={() => (nextTask ? act.onTask(nextTask) : write())} />
      )}
      {lead && (
        <>
          {phone && (
            <Small x={F.c2} y={nextLow + 5}>
              <span className="rd-flow">
                <i>{tr("Claude suggests")}</i>
                <i> {day}</i>
              </span>
            </Small>
          )}
          {answers(F.c3, phone ? nextLow + 36 + h / 2 : p.yYou)}
        </>
      )}

      {/* What comes before it (days with nothing planned, something in the way). */}
      {ahead(0, open.first)}

      {/* You, today. A step of one's own starts here. */}
      {phone ? (
        !writing && <Words s={today} m={m} x={F.c2} y={p.yYou} tone="ink" />
      ) : nextN > NOW ? (
        <Words s={line(tr("Today"), 18, 600)} m={m} right={F.W - F.c1} y={p.yYou} tone="ink" />
      ) : (
        <Words s={line(shortDay(NOW, NOW), 18)} m={m} right={F.W - F.c1} y={p.yYou} />
      )}
      {writing ? (
        <Writer
          F={F}
          y={p.yYou}
          foot={phone || F.H - (p.yYou - p.above) < 92}
          NOW={NOW}
          picking={!!pick}
          draft={draft}
          onDraft={onDraft}
          onDay={(el, value, onPick) => pickDay(el, value, onPick)}
          onAdd={(title, date) => act.onAdd([{ goalId: g.id, title, date }])}
          onClose={() => onWriting(false)}
        />
      ) : (
        <>
          {lead && !phone && <Words s={line(tr("Claude suggests"), 18)} m={m} x={F.c2} y={p.yYou} />}
          {/* (With no step at all, the biggest words are this button.) */}
          {next && (
            <button
              type="button"
              className="rd-new"
              style={{ ...(phone ? { right: F.M } : { left: F.c2 }), top: p.yYou - 22, width: bare ? 16 : 24 + Math.ceil(m.wide(own.text, own.size, 400)) }}
              aria-label={own.text}
              onClick={write}
            >
              <PlusIcon size={16} />
              {!bare && <Words s={own} m={m} x={24} y={22} />}
            </button>
          )}
          {!lead && !phone && g.count > 0 && <Words s={line(trn(g.count, "{n} step done", "{n} steps done"), 18)} m={m} x={next ? F.c3 : F.c2} y={p.yYou} />}
        </>
      )}

      {/* Behind you, day by day: what is done, and what was left. */}
      {p.behind.map(({ i, y, title }) => {
        const s = open.behind[i];
        const t = s.task!;
        return (
          <div key={s.key} role="group" aria-label={s.title}>
            {when(s.done ? null : t, s.n, lineDay(s.n, NOW), title.size, y)}
            <Ring x={F.X} y={y} r={s.done ? 9 : 10} edge={s.done ? 0 : 2.5} hit={s.done ? 30 : phone ? 44 : 34} kind={s.done ? "done" : "late"} label={s.title} onClick={() => act.onTick(t)} />
            <WordButton s={title} m={m} x={F.c2} y={y} tone={s.done ? "quiet" : "ink"} data-line={s.key} onClick={() => act.onTask(t)} />
            {!s.done && (
              <Pill F={F} x={F.c3} y={phone ? y + (title.lines.length - 1) * title.size * LEAD + 16 + h / 2 : y} onClick={() => act.onMove([t], dayKey(NOW))}>
                {tr("Move to today|short")}
              </Pill>
            )}
          </div>
        );
      })}
      {p.yMore !== null && <WordButton s={line(tr("Show {n} more", { n: open.behind.length - p.behind.length }), phone ? 16 : 17)} m={m} x={F.c2} y={p.yMore} className="rd-day" onClick={more} />}

      {pick && (
        <DayPicker
          pick={pick}
          phone={phone}
          today={dayKey(NOW)}
          onClose={() => {
            setPick(null);
            if (pick.el.isConnected) pick.el.focus({ preventScroll: true });
          }}
        />
      )}
    </div>
  );
}

/** The ring of a step Claude suggests: dashes, on a disc of the page's own color. */
function Asked({ x, y, r, edge, dashes }: { x: number; y: number; r: number; edge: number; dashes: number }) {
  const dash = (2 * Math.PI * r) / dashes;
  return (
    <>
      <circle cx={x} cy={y} r={r + edge / 2 + 1} fill="var(--surface)" />
      <circle className="rd-idea" cx={x} cy={y} r={r} strokeWidth={edge} strokeDasharray={`${dash * 0.62} ${dash * 0.38}`} strokeDashoffset={dash * 0.31} />
    </>
  );
}

/** The small lines under a name. */
function Small({ x, y, children }: { x: number; y: number; children: React.ReactNode }) {
  return (
    <p className="rd-small" style={{ left: x, top: y }}>
      {children}
    </p>
  );
}

/** Lines in two tones: quiet as far as the letter `from`, then in ink. */
function Toned({ lines, from }: { lines: string[]; from: number }) {
  let at = 0;
  return lines.map((l, i) => {
    const cut = Math.max(0, Math.min(l.length, from - at));
    at += l.length + 1;
    return (
      <span key={`t${i}`}>
        {l.slice(0, cut)}
        <b>{l.slice(cut)}</b>
      </span>
    );
  });
}

/** The day a step is on: a click gives it another one. */
function DayButton({ n, NOW, ...props }: React.ComponentProps<typeof WordButton> & { n: number; NOW: number }) {
  return <WordButton {...props} className="rd-day" tip={tr("Change the day")} aria-label={tr("Change the day: {day}", { day: fullDay(n, NOW) })} />;
}

/** The goal has come to its end, or its date has: it is reached, or it needs another date. */
function Reached({ F, y, pills, open, onChange, onDay }: { F: Frame; y: number; pills: number[]; open: Opening; onChange: OpenActions["onChange"]; onDay: (el: HTMLElement) => void }) {
  const [done, date] = pillsIn(pills, F.right - F.c2, pillHeight(F)).at;
  return (
    <>
      <Pill F={F} x={F.c2 + done.x} y={y + done.y} solid={open.come} onClick={() => onChange(open.g.goal, { reached: true })}>
        {tr("Mark as reached")}
      </Pill>
      {date && (
        <Pill F={F} x={F.c2 + date.x} y={y + date.y} onClick={(e) => onDay(e.currentTarget)}>
          {tr("Change the date")}
        </Pill>
      )}
    </>
  );
}

/** A step of one's own, written where you stand: its words and its day (today unless another is picked). Enter adds it, and
 *  the line waits for the next one. What is written stays with the goal until it is added, or put away with Esc. */
function Writer({
  F,
  y,
  foot,
  NOW,
  picking,
  draft,
  onDraft,
  onDay,
  onAdd,
  onClose,
}: {
  F: Frame;
  y: number;
  /** It stands at the window's foot, where the app's toasts come up: they make way. */
  foot: boolean;
  NOW: number;
  picking: boolean;
  draft: Draft | undefined;
  onDraft: (d: Draft | null) => void;
  onDay: (el: HTMLElement, value: string, onPick: (day: string) => void) => void;
  onAdd: (title: string, date: string) => void;
  onClose: () => void;
}) {
  const [{ text, day }, setState] = useState<Draft>(draft ?? { text: "", day: NOW });
  const change = (to: Partial<Draft>) => {
    const now = { text, day, ...to };
    setState(now);
    onDraft(now.text.trim() ? now : null);
  };
  const form = useRef<HTMLFormElement>(null);
  const field = useRef<HTMLInputElement>(null);
  // At first (unless it was left here half written), and again once a day is picked.
  const kept = useRef(!!draft);
  useEffect(() => {
    if (!picking && !kept.current) field.current?.focus();
    kept.current = false;
  }, [picking]);
  // An empty line goes when it is left. Left by a press on something else, only once that is let go: the lines under this
  // one move up then, and the press is meant for what stands there now.
  const pressed = useRef(false);
  useEffect(() => {
    const down = () => void (pressed.current = true);
    const up = () => void (pressed.current = false);
    window.addEventListener("mousedown", down, true);
    window.addEventListener("mouseup", up, true);
    return () => {
      window.removeEventListener("mousedown", down, true);
      window.removeEventListener("mouseup", up, true);
    };
  }, []);
  const leave = () => {
    if (pressed.current) window.addEventListener("mouseup", () => setTimeout(onClose), { once: true });
    else onClose();
  };
  const at = Math.max(day, NOW);
  return (
    <form
      ref={form}
      className="rd-write"
      data-foot={foot || undefined}
      style={{ left: F.c2, top: y - 22, width: F.right - F.c2 }}
      onSubmit={(e) => {
        e.preventDefault();
        const title = text.trim();
        if (!title) return;
        onAdd(title, dayKey(at));
        change({ text: "" });
        field.current?.focus();
      }}
      onKeyDown={(e) => {
        // Only the line goes: the way stays open.
        if (e.key !== "Escape") return;
        e.preventDefault();
        e.stopPropagation();
        onDraft(null);
        onClose();
      }}
      onBlur={(e) => {
        if (!text.trim() && !picking && !form.current?.contains(e.relatedTarget)) leave();
      }}
    >
      <input ref={field} value={text} onChange={(e) => change({ text: e.target.value })} placeholder={tr("Add a step")} aria-label={tr("Add a step")} maxLength={500} enterKeyHint="done" autoComplete="off" />
      <span>
        <Button
          className="rd-act"
          style={{ height: pillHeight(F) }}
          aria-label={tr("Change the day: {day}", { day: fullDay(at, NOW) })}
          onMouseDown={(e) => e.preventDefault()}
          onClick={(e) => onDay(e.currentTarget, dayKey(at), (d) => change({ day: dayNum(d) }))}
        >
          {lineDay(at, NOW)}
        </Button>
        <Button type="submit" variant="primary" className="rd-act" style={{ height: pillHeight(F) }} disabled={!text.trim()} onMouseDown={(e) => e.preventDefault()}>
          {tr("Add")}
        </Button>
      </span>
    </form>
  );
}

function DayPicker({ pick, phone, today, onClose }: { pick: Pick; phone: boolean; today: string; onClose: () => void }) {
  const month = (
    <DueCalendar
      value={pick.value && pick.value >= today ? pick.value : null}
      todayKey={today}
      around={today}
      large={phone}
      plain
      onPick={(day) => {
        pick.onPick(day);
        onClose();
      }}
    />
  );
  return phone ? (
    <Modal label={tr("Pick a day")} sheet onClose={onClose} className="max-w-[400px] p-3">
      {/* (The app's toasts make way for it.) */}
      <div data-foot="">{month}</div>
    </Modal>
  ) : (
    <Popover anchor={pick.at} trigger={pick.el} label={tr("Pick a day")} onClose={onClose} className="w-[272px] p-3">
      {month}
    </Popover>
  );
}
