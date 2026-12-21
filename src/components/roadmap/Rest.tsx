"use client";

/*
 * The Roadmap at rest: every goal ahead by name, the next step in the biggest type there is, you, and the way behind
 * you. Only the main things stand here; what is known about a goal (or a week) comes when it is pointed at.
 */
import { useLayoutEffect, useMemo, useRef, useState } from "react";
import { rich, tr, trn } from "@/lib/i18n";
import type { Task } from "@/lib/types";
import { ChevronDown } from "../icons";
import { line, Pill, Ring, WordButton, Words } from "./bits";
import { cameRoad, pastRoads, restRoads, weekDot, type Route } from "./draw";
import { atRest, pillWidth, SMALL_LEAD, WEEK, type Frame, type RestPlan } from "./layout";
import { Passed, Shapes, Signs, You } from "./Drawing";
import { fit, LEAD, tracking, wrap, type Measure } from "./type";
import { addWords, arrival, dateOf, farOf, forecast, lineDay, midDay, planWords, shortDay, weekWords } from "./words";
import { justBehind, weekOf, type Ahead, type Next, type Reached, type Step, type World } from "./world";

/** How many weeks before this one a day's is. */
const weeksAgo = (n: number, NOW: number) => Math.max(0, Math.round((weekOf(NOW) - weekOf(n)) / 7));

/** A week behind you: its first day, how many tasks got done and how many of them were steps to goals; and what they
 *  were, a few of them (steps to goals, if there are any), the last one first. */
type Week = { first: number; done: number; steps: number; names: string[] };
const NAMES = 3;

/** The weeks behind you, this one first, back to the first one with something done. */
export function weeksOf(W: World): Week[] {
  const out: Week[] = [];
  const last = weekOf(W.first);
  for (let first = weekOf(W.NOW); first >= last; first -= 7) {
    const all: Task[] = [];
    for (let n = Math.min(first + 6, W.NOW); n >= first; n--) all.push(...W.doneOn(n));
    const steps = all.filter((t) => t.goalId && W.by.has(t.goalId));
    out.push({ first, done: all.length, steps: steps.length, names: (steps.length ? steps : all).slice(0, NAMES).map((t) => t.title) });
  }
  // Nothing before the first week with something done: the way begins there.
  while (out.length && !out[out.length - 1].done) out.pop();
  return out;
}

type RestActions = {
  onOpen: (id: string) => void;
  /** Write the next step of a goal that has none. */
  onWrite: (id: string) => void;
  onNewGoal: () => void;
  onReached: (id: string) => void;
  onTick: (t: Task) => void;
  onTask: (t: Task) => void;
  onCatchUp: (list: Task[]) => void;
  onWeek: (first: number) => void;
};

export function useRest(W: World, m: Measure | null, F: Frame | null) {
  const next = W.queue[0] ?? null;
  // The way you are on: to the next step's goal, else to the nearest one.
  const lead = next?.goal ?? W.goals[0] ?? null;
  const words = next ? next.step.title : lead ? addWords(lead) : W.reached.length ? tr("Set the next goal") : tr("Set your first goal");
  const weeks = useMemo(() => weeksOf(W), [W]);
  /** Several steps left behind are one line, which unfolds. */
  const [unfolded, setUnfolded] = useState(false);
  const left = W.missed.length;
  const plan = useMemo(() => {
    if (!m || !F) return null;
    return atRest(F, m, {
      signs: W.goals.map((g) => ({ name: g.goal.title, days: g.due === null ? null : Math.max(0, g.due - W.NOW), date: dateOf(g, W.NOW), far: farOf(g, W.NOW).text })),
      words,
      behind: justBehind(W),
      left: left > 1 && unfolded ? 1 + left : Math.min(left, 1),
      weeks: weeks.length,
      won: W.reached.map((r) => weeksAgo(r.n, W.NOW)),
    });
  }, [W, F, m, words, weeks, left, unfolded]);
  return { next, lead, words, weeks, plan, unfolded, setUnfolded };
}

export function Rest({ W, m, rest, plan: p, act }: { W: World; m: Measure; rest: ReturnType<typeof useRest>; plan: RestPlan; act: RestActions }) {
  const { next, lead, weeks } = rest;
  const { F } = p;
  const { NOW } = W;
  const [point, setPoint] = useState<string | null>(null);
  const [at, setWeek] = useState<number | null>(null);
  // (There may be fewer weeks than a moment ago: an Undo, a task deleted elsewhere.)
  const week = at === null ? undefined : weeks[at];
  // From one goal to the next the pointer crosses the page between them: what is shown waits a moment before it goes.
  const leaving = useRef<ReturnType<typeof setTimeout>>(undefined);
  const enter = (id: string) => {
    clearTimeout(leaving.current);
    setPoint(id);
  };
  const leave = () => {
    clearTimeout(leaving.current);
    leaving.current = setTimeout(() => setPoint(null), 90);
  };

  const lit = (point && !F.phone && W.goals.find((g) => g.id === point)) || null;
  const on = lit ?? lead;
  const planned = useMemo(() => W.goals.map((g) => g.ahead.length > 0), [W]);
  /** The next thing in the way of the goal pointed at. */
  const snag = lit?.hurdles.find((h) => !h.fix);
  const roads = useMemo(() => {
    const route: Route | null = on && {
      i: W.goals.indexOf(on),
      days: on.due === null ? null : Math.max(0, (on.eta ?? on.due) - NOW),
      next: next && next.goal === on ? next.step.n - NOW : null,
      empty: on.empty.map((e) => ({ from: e.from - NOW, to: e.to === null ? null : e.to - NOW })),
      lit: !!lit,
      stops: lit ? on.ahead.filter((s) => s !== next?.step).map((s) => s.n - NOW) : [],
      snags: snag ? [snag.n - NOW] : [],
    };
    return restRoads(p, planned, route);
  }, [p, planned, on, lit, next, snag, W, NOW]);

  const behind = useMemo(() => pastRoads(p), [p]);
  /** The goal reached that is pointed at: the way it came along shows, in ink. */
  const won = !point || F.phone || week ? -1 : W.reached.findIndex((r) => r.id === point);
  /** The weeks behind you with something done for a goal. */
  const workedOn = (done: Step[]) => [...new Set(done.map((s) => weeksAgo(s.n, NOW)))];
  const came = won < 0 ? [] : cameRoad(p, won, workedOn(W.reached[won].done), weeksAgo(W.reached[won].n, NOW));
  const went = won < 0 ? [] : how(W.reached[won]);

  const xWon = F.end - (F.phone ? 7 : 9);
  /** A line of a goal reached is there to point at from just beside the road on (the weeks are pointed at on it). */
  const wonAt = { x: F.X + 24, h: F.phone ? 44 : 30 };
  // What had the focus may go with its line (moved to today, ticked): the next step takes it.
  const held = useRef<Element | null>(null);
  const big = useRef<HTMLButtonElement>(null);
  useLayoutEffect(() => {
    if (!held.current || held.current.isConnected || document.activeElement !== document.body) return;
    held.current = null;
    big.current?.focus({ preventScroll: true });
  });

  const later = !!next && next.step.n > NOW;
  const nextTask = next?.step.task ?? null;
  const start = () => (next ? nextTask && act.onTask(nextTask) : lead ? act.onWrite(lead.id) : act.onNewGoal());
  const said = (text: string, max: number, size: number, weight = 400) => ({ text, size, weight, lines: wrap(text, size, weight, max, 1, m) });
  const nextLow = p.yNext + (p.big.lines.length - 1) * p.big.size * LEAD + p.big.size * 0.55;
  const small = F.phone ? 16 : 18;
  const label = later ? lineDay(next.step.n, NOW) : tr("Today");
  const weekAt = (e: React.MouseEvent) => Math.max(0, Math.min(weeks.length - 1, Math.round((e.clientY - e.currentTarget.getBoundingClientRect().top - WEEK) / WEEK)));

  return (
    <div
      className="rd-page"
      style={{ height: p.height }}
      data-phone={F.phone}
      data-look={!!week}
      onFocus={(e) => (held.current = e.target)}
      onBlur={() => (held.current = null)}
      // (A finger's week goes with its next tap elsewhere.)
      onPointerDown={(e) => e.pointerType === "touch" && !(e.target as Element).closest(".rd-weeks") && setWeek(null)}
    >
      <svg className="rd-svg" width={F.W} height={p.height} aria-hidden="true">
        <Shapes list={behind} />
        <Shapes list={roads.gray} />
        <Shapes list={roads.ink} />
        <Signs d={roads.signs} />
        <Shapes list={came} />
        {lit &&
          workedOn(lit.done)
            .map((i) => p.yPast + i * WEEK)
            .map((y) => <circle key={y} cx={F.X} cy={y} r={weekDot(p, y)} fill="var(--ink)" />)}
        {week && <circle cx={F.X} cy={p.yPast + at! * WEEK} r={p.back(p.yPast + at! * WEEK) / 2 + 1} fill="var(--ink)" />}
        {p.won.map((y, i) => (
          <Passed key={W.reached[i].id} x={xWon} y={y} r={F.phone ? 8 : 9} on={i === won} />
        ))}
        <You x={F.X} y={p.yYou} r={F.ring} />
      </svg>

      {/* The goals ahead, the farthest at the top. */}
      <ul>
        {W.goals
          .map((g, i) => ({ g, s: p.signs[i] }))
          .reverse()
          .map(({ g, s }) => {
            const far = farOf(g, NOW);
            const date = dateOf(g, NOW);
            const tone = g === on ? "ink" : lit ? "quiet" : "soft";
            const low = s.y + s.name.size * 0.55 + (s.name.lines.length - 1) * s.name.size * LEAD;
            return (
              <li key={g.id}>
                <button
                  type="button"
                  data-goal={g.id}
                  className="rd-row"
                  style={{ top: s.top, height: s.low - s.top }}
                  aria-label={[g.goal.title, date, far.text].filter(Boolean).join(", ")}
                  onClick={() => act.onOpen(g.id)}
                  onPointerEnter={(e) => e.pointerType !== "touch" && enter(g.id)}
                  onPointerLeave={(e) => e.pointerType !== "touch" && leave()}
                  onFocus={(e) => e.currentTarget.matches(":focus-visible") && enter(g.id)}
                  onBlur={leave}
                >
                  {!F.phone && <Words s={line(date, s.date)} m={m} right={F.W - F.c1} y={s.y - s.top} tone={g === lit ? "ink" : "quiet"} />}
                  <Words s={{ ...s.name, weight: g === lead ? 600 : 500 }} m={m} x={F.c2} y={s.y - s.top} tone={tone} className="rd-name" />
                  {F.phone ? (
                    <span className="rd-meta" style={{ left: F.c2, top: low - s.top + 2 }}>
                      {g.due !== NOW && <span>{date}</span>}
                      {far.text && <span data-warn={far.warn}>{far.text}</span>}
                    </span>
                  ) : (
                    // (Pointed at, it is the first of what there is to know: Say.)
                    !lit && far.text && <Words s={line(far.text, s.far)} m={m} x={F.c3} y={s.y - s.top} tone={far.warn ? (g === lead ? "ink" : "soft") : "quiet"} />
                  )}
                </button>
              </li>
            );
          })}
      </ul>

      {/* The next step, on the road in front of you. */}
      <Ring
        x={F.X}
        y={p.yNext}
        r={F.ring}
        edge={F.phone ? 5 : 5.5}
        hit={48}
        kind={next ? "tick" : "plus"}
        label={rest.words}
        onClick={() => (next ? nextTask && act.onTick(nextTask) : start())}
      />
      {!F.phone && <Words s={line(label, fit(label, Math.min(Math.round(46 * F.k), p.big.size), 600, F.c1 - F.M, m), 600)} m={m} right={F.W - F.c1} y={p.yNext} tone="ink" />}
      <WordButton ref={big} s={p.big} m={m} x={F.c2} y={p.yNext} tone="ink" data-next="" onClick={start} />
      {F.phone &&
        (lead ? (
          <button type="button" className="rd-meta rd-under rd-b" style={{ left: F.c2, right: F.M, top: nextLow + 6 }} onClick={() => act.onOpen(lead.id)}>
            {later && <span data-warn="true">{label}</span>}
            <span>{lead.goal.title}</span>
          </button>
        ) : (
          <span className="rd-meta rd-under" style={{ left: F.c2, right: F.M, top: nextLow + 6 }}>
            {tr("The way to it will show here")}
          </span>
        ))}
      {/* You, today. */}
      {F.phone ? (
        <Words s={line(tr("Today"), 20, 600)} m={m} x={F.c2} y={p.yYou} tone="ink" />
      ) : (
        <>
          {later ? <Words s={line(tr("Today"), small, 600)} m={m} right={F.W - F.c1} y={p.yYou} tone="ink" /> : <Words s={line(shortDay(NOW, NOW), small)} m={m} right={F.W - F.c1} y={p.yYou} />}
          {lead ? (
            <WordButton s={said(lead.goal.title, F.room, small)} m={m} x={F.c2} y={p.yYou} tabIndex={-1} onClick={() => act.onOpen(lead.id)} />
          ) : (
            <Words s={said(tr("The way to it will show here"), F.right - F.c2, small)} m={m} x={F.c2} y={p.yYou} />
          )}
        </>
      )}

      {/* Behind you: the step done last, the steps left on their days, then week by week. */}
      {p.yLast !== null && W.last && <Behind x={W.last} y={p.yLast} F={F} m={m} NOW={NOW} act={act} />}
      {p.left.length > 0 && <Left W={W} m={m} p={p} unfolded={rest.unfolded} onUnfold={rest.setUnfolded} act={act} />}
      {!F.phone && weeks.length > 0 && (
        <div
          className="rd-weeks"
          style={{ left: F.M, width: F.X + 24 - F.M, top: p.yPast - WEEK, height: (weeks.length + 1) * WEEK }}
          onPointerMove={(e) => e.pointerType !== "touch" && setWeek(weekAt(e))}
          onPointerLeave={(e) => e.pointerType !== "touch" && setWeek(null)}
          // (Under a finger nothing shows before it: the first tap says which week this is, the second one opens it.)
          onClick={(e) => (weekAt(e) === at ? act.onWeek(weeks[at].first) : setWeek(weekAt(e)))}
        />
      )}
      {W.reached.map((r, i) => {
        const y = p.won[i];
        const date = lineDay(r.n, NOW);
        const dateW = m.wide(date, 14, 400);
        const s = F.phone ? said(r.goal.title, F.room - dateW - 14, 16) : said(r.goal.title, F.room, 17);
        const tone = i === won ? "ink" : "quiet";
        return (
          <div key={r.id}>
            {F.phone ? <Words s={line(date, 14)} m={m} right={F.M} y={y} /> : <Words s={line(date, 17)} m={m} right={F.W - F.c1} y={y} tone={tone} className="rd-when" />}
            <button
              type="button"
              className="rd-won"
              style={{ left: wonAt.x, width: F.right - wonAt.x, top: y - wonAt.h / 2, height: wonAt.h }}
              aria-label={[r.goal.title, tr("Reached · {date}", { date }), ...how(r)].join(", ")}
              onClick={() => act.onReached(r.id)}
              onPointerEnter={(e) => e.pointerType !== "touch" && enter(r.id)}
              onPointerLeave={(e) => e.pointerType !== "touch" && leave()}
              onFocus={(e) => e.currentTarget.matches(":focus-visible") && enter(r.id)}
              onBlur={leave}
            >
              <Words s={s} m={m} x={F.c2 - wonAt.x} y={wonAt.h / 2} tone={tone} className="rd-name" />
            </button>
          </div>
        );
      })}
      {went.length > 0 && (
        <ul className="rd-say rd-week" style={{ left: F.c3, width: F.right - F.c3, top: p.won[won] - SMALL_LEAD / 2 }}>
          {went.map((x, i) => (
            <li key={x}>{i ? x : <b>{x}</b>}</li>
          ))}
        </ul>
      )}
      {week && <LookedAt w={week} y={p.yPast + at! * WEEK} p={p} m={m} NOW={NOW} />}
      {lit && <Say g={lit} next={next?.step ?? null} p={p} m={m} at={W.goals.indexOf(lit)} NOW={NOW} />}
    </div>
  );
}

/** How a goal reached went: by its date, and in how many steps. */
const how = (r: Reached) => [arrival(r), r.count > 0 && trn(r.count, "{n} step done", "{n} steps done")].filter((x) => !!x) as string[];

/** One step behind you, on a line of its own: its day, its ring (done: a click opens it again), its words. */
function Behind({ x: { step, goal }, y, F, m, NOW, named = false, act }: { x: Next; y: number; F: Frame; m: Measure; NOW: number; named?: boolean; act: RestActions }) {
  const t = step.task!;
  const date = lineDay(step.n, NOW);
  const size = F.phone ? 16 : 17;
  const clip = (text: string, max: number) => ({ text, size, weight: 400, lines: wrap(text, size, 400, max, 1, m) });
  return (
    <div role="group" aria-label={step.title}>
      {F.phone ? <Words s={line(date, 14)} m={m} right={F.M} y={y} /> : <Words s={line(date, fit(date, size, 400, F.c1 - F.M, m))} m={m} right={F.W - F.c1} y={y} />}
      <Ring x={F.X} y={y} r={step.done ? 9 : 10} edge={step.done ? 0 : 2.5} hit={F.phone ? 40 : 30} kind={step.done ? "done" : "late"} label={step.title} onClick={() => act.onTick(t)} />
      <WordButton s={clip(step.title, F.phone ? F.room - m.wide(date, 14, 400) - 14 : F.room)} m={m} x={F.c2} y={y} tone={step.done ? "quiet" : "ink"} onClick={() => act.onTask(t)} />
      {named && !F.phone && <Words s={clip(goal.goal.title, F.right - F.c3)} m={m} x={F.c3} y={y} />}
    </div>
  );
}

/** The steps left on days gone by, with the way to catch up: one by itself, several in one line that unfolds into them. */
function Left({ W, m, p, unfolded, onUnfold, act }: { W: World; m: Measure; p: RestPlan; unfolded: boolean; onUnfold: (on: boolean) => void; act: RestActions }) {
  const { F } = p;
  const [y, ...each] = p.left;
  const list = W.missed.map((x) => x.step.task!);
  const one = list.length === 1 ? W.missed[0].step : null;
  const oldest = W.missed[W.missed.length - 1].step.n;
  const pill = tr("Move to today|short");
  const size = F.phone ? 16 : 18;
  const max = F.phone ? F.room - pillWidth(F, pill, m) - 12 : F.room;
  const text = one ? one.title : trn(list.length, "{n} step left behind", "{n} steps left behind");
  // A phone's line beside the pill is short: its words may take two, and be a little smaller rather than cut.
  const set = (at: number) => ({ text, size: at, weight: 400, lines: wrap(text, at, 400, max, F.phone ? 2 : 1, m) });
  let s = set(size);
  while (F.phone && s.size > 14 && s.lines.at(-1)!.endsWith("…")) s = set(s.size - 1);
  const up = ((s.lines.length - 1) * s.size * LEAD) / 2;
  const when = one || oldest === W.NOW - 1 ? lineDay(oldest, W.NOW) : tr("Since {date}", { date: midDay(oldest, W.NOW) });
  const open = each.length > 0;
  return (
    <>
      <div role="group" aria-label={text}>
        {one ? (
          <Ring x={F.X} y={y} r={10} edge={2.5} hit={F.phone ? 44 : 32} kind="late" label={one.title} onClick={() => act.onTick(list[0])} />
        ) : (
          <span className="rd-fold" data-open={open} style={{ left: F.X - 9, top: y - 9 }} onClick={() => onUnfold(!unfolded)} aria-hidden="true">
            <ChevronDown size={12} />
          </span>
        )}
        {!F.phone && <Words s={line(when, fit(when, size, 400, F.c1 - F.M, m))} m={m} right={F.W - F.c1} y={y} />}
        <WordButton s={s} m={m} x={F.c2} y={y - up} tone="ink" {...(one ? {} : { "aria-expanded": open })} onClick={() => (one ? act.onTask(list[0]) : onUnfold(!unfolded))} />
        <Pill F={F} {...(F.phone ? { right: F.M } : { x: F.c3 })} y={y} onClick={() => act.onCatchUp(list)}>
          {pill}
        </Pill>
      </div>
      {each.map((at, i) => W.missed[i] && <Behind key={W.missed[i].step.key} x={W.missed[i]} y={at} F={F} m={m} NOW={W.NOW} named act={act} />)}
    </>
  );
}

/** Leaves out what is said least needed first (`data-spare`, the highest number) until the box is no higher than `room`: how high it is then. */
function fitted(el: HTMLElement, room: number) {
  const spare = [...el.querySelectorAll<HTMLElement>("[data-spare]")].sort((p, q) => Number(q.dataset.spare) - Number(p.dataset.spare));
  for (const x of spare) x.hidden = false;
  for (const x of spare) {
    if (el.offsetHeight <= room) break;
    x.hidden = true;
  }
  return el.offsetHeight;
}

/** A week behind you, pointed at: its days, how much got done, and what. */
function LookedAt({ w, y, p, m, NOW }: { w: Week; y: number; p: RestPlan; m: Measure; NOW: number }) {
  const { F } = p;
  const when = weekWords(w.first, NOW);
  const box = useRef<HTMLUListElement>(null);
  // From the week's own line down; near the window's foot (or the page's) it moves up as far as it must.
  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    const [roof, floor] = [p.yPast - SMALL_LEAD, Math.min(p.height, innerHeight - el.offsetParent!.getBoundingClientRect().top) - 10];
    const h = fitted(el, floor - roof);
    el.style.top = `${Math.max(roof, Math.min(y - SMALL_LEAD / 2, floor - h))}px`;
  });
  return (
    <>
      <Words s={line(when, fit(when, 17, 400, F.c1 - F.M, m))} m={m} right={F.W - F.c1} y={y} tone="ink" className="rd-looked" />
      <ul ref={box} className="rd-say rd-week" style={{ left: F.c3, width: F.right - F.c3 }}>
        <li>
          <b>{w.done ? trn(w.done, "{n} task done", "{n} tasks done") : tr("Nothing done")}</b>
        </li>
        {w.steps > 0 && <li data-spare="9">{trn(w.steps, "{n} step toward goals", "{n} steps toward goals")}</li>}
        {w.names.map((name, i) => (
          <li key={i} className="truncate" data-spare={i + 1}>
            {name}
          </li>
        ))}
      </ul>
    </>
  );
}

/** What there is to know about the goal pointed at: how far it is, when it will likely be reached, how far its plan goes, what comes next, what is in the way. */
function Say({ g, next, p, m, at, NOW }: { g: Ahead; next: Step | null; p: RestPlan; m: Measure; at: number; NOW: number }) {
  const { F } = p;
  const s = p.signs[at];
  const far = farOf(g, NOW);
  const box = useRef<HTMLUListElement>(null);
  // How far it is stands on its goal's line, and the rest hangs from it; near the next step it stands on that line
  // instead, the other way up. Where neither has room for all of it, the side with more of it keeps the main things.
  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    // The first line's own parts over and under the height it stands on.
    const head = far.text ? m.mid(s.far, 400) : SMALL_LEAD / 2;
    const foot = far.text ? s.far * LEAD - head : SMALL_LEAD / 2;
    const over = s.y + foot - (s.y < p.above + 40 ? 0 : p.above) - 10;
    const under = p.yNext - p.big.size * 0.5 - 12 - (s.y - head);
    const up = fitted(el, Infinity) > under && over > under;
    fitted(el, up ? over : under);
    el.dataset.up = String(up);
    el.style.top = `${up ? s.y + foot - el.getBoundingClientRect().height : s.y - head}px`;
  });
  const likely = forecast(g, NOW);
  const plan = planWords(g, NOW);
  const h = g.hurdles.find((x) => !x.fix);
  // (The next step of the way you are on is on the page already.)
  const steps = g.ahead.filter((x) => x !== next).slice(0, 2);
  return (
    <ul ref={box} className="rd-say" style={{ left: F.c3, width: F.right - F.c3 }}>
      {/* (Where it stood before, to the px: only its color changes.) */}
      {far.text && (
        <li className={s.far >= 22 ? "rd-far rd-big" : "rd-far"} style={{ fontSize: s.far, letterSpacing: `${tracking(s.far).toFixed(4)}em`, marginLeft: m.bearing(far.text, s.far, 400) }}>
          {far.text}
        </li>
      )}
      {(likely ?? (g.count > 0 && trn(g.count, "{n} step done", "{n} steps done"))) && (
        <li>
          <b>{likely ?? trn(g.count, "{n} step done", "{n} steps done")}</b>
        </li>
      )}
      {/* (A goal with no date and no step says so in place of how far it is.) */}
      {plan && !(g.due === null && !g.ahead.length) && <li data-spare="1">{plan}</li>}
      {steps.map((x, i) => (
        <li key={x.key} data-sign="" data-spare={i ? 4 : 2}>
          <Mark />
          <b>{x.title}</b> {midDay(x.n, NOW)}
        </li>
      ))}
      {h && (
        <li data-sign="">
          <Mark snag />
          <b>{h.o.title}</b> {midDay(h.n, NOW)}
          {h.o.step && <span data-spare="3">{rich("Claude suggests: {step}", { step: <b>{h.o.step}</b> })}</span>}
        </li>
      )}
    </ul>
  );
}

/** Before a line about a goal: a step, or something in the way, as they stand on its road. */
const Mark = ({ snag = false }: { snag?: boolean }) => (
  <svg width="16" height="21" viewBox="0 0 16 21" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round" aria-hidden="true">
    {snag ? <path d="M8 4.6 13.9 10.5 8 16.4 2.1 10.5Z" /> : <circle cx="8" cy="10.5" r="4.7" />}
  </svg>
);
