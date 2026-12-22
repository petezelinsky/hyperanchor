"use client";

/*
 * The map: the road from the farthest goal down to you, and what is behind you. From afar only the main things have
 * their words; coming nearer, every step and everything in the way comes up on the road (layout.ts says how much of
 * each). The rest of what is known comes up beside whatever is pointed at. A click opens it in the panel.
 */
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { rich, tr, trn } from "@/lib/i18n";
import type { Task } from "@/lib/types";
import { ChevronDown } from "../icons";
import { Button } from "../ui";
import { Dashed, Diamond, line, Ring, WordButton, Words, type Tone } from "./bits";
import { roadCame, roadsAhead, roadsBehind, weekDot, weekY, wonAt, type Route } from "./draw";
import { DOT, SMALL, WEEK, type Placed, type Plan, type Seen, type View } from "./layout";
import { Passed, Shapes, You } from "./Drawing";
import { LEAD, type Measure } from "./type";
import type { Week } from "./cast";
import { farOf, forecast, fullDay, midDay, planWords, weekWords } from "./words";
import type { Ahead, Line, World } from "./world";

export type WayActions = {
  /** What is known about a goal, in the panel; `at`: the thing on its way that was clicked. */
  onGoal: (id: string, at?: string) => void;
  onWeek: (first: number) => void;
  /** Write the next step of a goal that has none. */
  onWrite: (id: string) => void;
  onNewGoal: () => void;
  onTick: (t: Task) => void;
  onCatchUp: (list: Task[]) => void;
  /** The steps left behind, one by one. */
  onUnfold: () => void;
};

/** Pointed at: a thing on the way, by its key (in the panel's list: on the map it only shows which one it is), or a week behind you. */
export type Point = { key: string; from?: "panel" } | { week: number } | null;
export const samePoint = (a: Point, b: Point) =>
  a === b || (!!a && !!b && ("key" in a ? "key" in b && a.key === b.key && a.from === b.from : "week" in b && a.week === b.week));
const isMouse = (e: React.PointerEvent) => e.pointerType !== "touch";

export function Way({
  W,
  m,
  p,
  v,
  seen,
  weeks,
  lead,
  open,
  lit,
  openWeek,
  point,
  onPoint,
  shows,
  act,
}: {
  W: World;
  m: Measure;
  p: Plan;
  v: View;
  seen: { ahead: Seen[]; behind: Seen[] };
  weeks: Week[];
  /** The goal you are on the way to; the one open in the panel; the one pointed at. */
  lead: Ahead | null;
  open: string | null;
  lit: string | null;
  /** The week open in the panel, by its first day. */
  openWeek: number | null;
  point: Point;
  onPoint: (to: Point) => void;
  /** What of the page is worth drawing, from where to where; and the window: where it begins, and how high it is. */
  shows: { from: number; to: number; top: number; H: number };
  act: WayActions;
}) {
  const { F } = p;
  const { NOW } = W;
  // From one thing to the next the pointer crosses the page between them: what is shown waits a moment before it goes.
  const leaving = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(leaving.current), []);
  const enter = useCallback(
    (to: Point) => {
      clearTimeout(leaving.current);
      onPoint(to);
    },
    [onPoint],
  );
  const leave = useCallback(() => {
    clearTimeout(leaving.current);
    leaving.current = setTimeout(() => onPoint(null), 90);
  }, [onPoint]);
  /** Pointed at with a mouse, or reached from the keyboard. (It is the pointer that comes to it: what the map brings
   *  under a pointer that stands still says nothing.) */
  const at = (key: string) => ({
    onPointerMove: (e: React.PointerEvent) => isMouse(e) && enter({ key }),
    onPointerLeave: (e: React.PointerEvent) => isMouse(e) && leave(),
    onFocus: (e: React.FocusEvent) => (e.target as Element).matches(":focus-visible") && enter({ key }),
    onBlur: leave,
  });
  const key = point && "key" in point ? point.key : null;

  // The way in ink: to the goal pointed at, else to the open one, else the one you are on.
  const on = W.goals.find((g) => g.id === (lit ?? open)) ?? lead;
  const signs = useMemo(() => p.ahead.flatMap((x, i) => (x.kind === "goal" ? [i] : [])), [p]);
  const roads = useMemo(() => {
    const planned = new Map(W.goals.map((g) => [g.id, g.ahead.length > 0]));
    const route: Route | null = on && {
      i: signs.findIndex((i) => p.ahead[i].key === on.id),
      own: p.ahead.flatMap((x, i) => (x.goal === on.id && (x.kind === "step" || (x.kind === "next" && on.ahead.length > 0)) ? [{ days: x.days!, y: v.ahead[i] }] : [])),
      first: p.ahead[p.next].goal === on.id && on.ahead.length > 0,
      empty: on.empty.map((e) => ({ from: e.from - NOW, to: e.to === null ? null : e.to - NOW })),
      later: lit === on.id || open === on.id ? 1 : Math.min(1, v.z * 2.5),
    };
    return roadsAhead(
      v,
      signs.map((i) => ({ y: v.ahead[i], planned: planned.get(p.ahead[i].key) ?? false })),
      route,
    );
  }, [W, p, v, signs, on, lit, open, NOW]);

  const wons = useMemo(() => p.behind.flatMap((x, i) => (x.kind === "won" ? [i] : [])), [p]);
  const behind = useMemo(
    () =>
      roadsBehind(
        p,
        v,
        wons.map((i) => v.behind[i]),
      ),
    [p, v, wons],
  );
  /** The goal reached that is pointed at (or open): the way it came along, in ink. */
  const won = W.by.get(lit ?? open ?? "")?.kind === "reached" ? (lit ?? open) : null;
  const came = useMemo(() => {
    const i = p.behind.findIndex((x) => x.key === won);
    return i < 0 ? [] : roadCame(v, v.behind[i], p.behind.flatMap((x, j) => (x.kind === "done" && x.goal === won ? [v.behind[j]] : [])));
  }, [p, v, won]);
  /** The weeks with something done for the goal pointed at, from afar. */
  const marks = v.z < 0.3 && lit && !won ? [...new Set(p.behind.flatMap((x) => (x.kind === "done" && x.goal === lit ? [x.week!] : [])))] : [];
  const ago = point && "week" in point ? weeks.findIndex((w) => w.first === point.week) : -1;
  const agos = v.z < 0.3 ? [ago, weeks.findIndex((w) => w.first === openWeek)].filter((i, k, all) => i >= 0 && all.indexOf(i) === k) : [];

  // What had the focus may go with its line (moved to today, ticked): the next step takes it.
  const held = useRef<Element | null>(null);
  const big = useRef<HTMLButtonElement>(null);
  useLayoutEffect(() => {
    if (!held.current || held.current.isConnected || document.activeElement !== document.body) return;
    held.current = null;
    big.current?.focus({ preventScroll: true });
  });

  const taskOf = useMemo(() => {
    const out = new Map<string, Task>();
    for (const l of W.by.values()) for (const s of [...l.done, ...(l.kind === "goal" ? [...l.ahead, ...l.missed] : [])]) if (s.task) out.set(s.key, s.task);
    return out;
  }, [W]);
  const inSight = (y: number) => y > shows.from && y < shows.to;
  const toneOf = (x: Placed): Tone => (open && x.goal !== open ? "quiet" : "ink");

  /** The small lines under a name, once you are close by. */
  const smalls = (x: Placed, left: number, o: number, y = 0) =>
    o > 0.02 && x.small.length > 0 && (
      <span className="rd-small" style={{ left, top: (x.name.lines.length - 1) * x.name.size * LEAD + y + 12, opacity: o }}>
        {x.small.map((l, i) => (
          <span key={i}>{l}</span>
        ))}
      </span>
    );
  const dayOf = (x: Placed, tone: Tone = "quiet") => x.date && <Words s={line(x.date, SMALL)} m={m} right={F.phone ? F.M : F.W - F.c1} tone={tone} />;

  const goalRow = (x: Placed, i: number) => {
    const y = v.ahead[i];
    const s = seen.ahead[i];
    const me = signs.indexOf(i);
    const [over, under] = [y - (v.ahead[signs[me + 1]] ?? -1e4), (v.ahead[signs[me - 1]] ?? v.next) - y];
    const reachy = 30 - 9 * Math.min(1, v.z);
    const [up, low] = [Math.min(over / 2, reachy), Math.min(under / 2, reachy + (F.phone ? 14 : 0))];
    const tone: Tone = on?.id === x.key ? "ink" : lit || open ? "quiet" : "soft";
    const left = F.phone ? F.X + 14 : F.M;
    return (
      <li key={x.key} className="rd-at" style={{ transform: `translateY(${y}px)` }}>
        <button
          type="button"
          data-goal={x.key}
          className="rd-goal"
          style={{ left, right: F.phone ? 0 : Math.max(0, F.right - F.c2 - 330), top: -up, height: up + low }}
          aria-label={[x.title, x.date, ...x.more].filter(Boolean).join(", ")}
          onClick={() => act.onGoal(x.key)}
          {...at(x.key)}
        >
          <Words s={{ ...x.name, weight: tone === "ink" ? 600 : 500 }} m={m} x={F.c2 - left} y={up} tone={tone} className="rd-name" />
          {F.phone && <Under x={x} left={F.c2 - left} top={up} />}
        </button>
        {!F.phone && <Words s={line(x.date, SMALL)} m={m} right={F.W - F.c1} tone={tone === "ink" ? "soft" : "quiet"} className="rd-mute" />}
        {smalls(x, F.c2, s.small, F.phone ? 18 : 0)}
      </li>
    );
  };

  const nextRow = (x: Placed, i: number) => {
    const step = W.queue[0]?.step;
    const start = () => (step ? act.onGoal(x.goal!, x.key) : x.goal ? act.onWrite(x.goal) : act.onNewGoal());
    // A phone has nothing to point with: whose step it is stands under it.
    const facts = F.phone ? 1 : seen.ahead[i].small;
    return (
      <li key="next" className="rd-at" style={{ transform: `translateY(${v.next}px)` }} {...at(x.key)}>
        {dayOf(x)}
        <span className="rd-on" style={{ left: F.X }}>
          <Ring r={F.ring} edge={F.phone ? 4.5 : 5} hit={48} kind={step ? "tick" : "plus"} label={x.title} onClick={() => (step?.task ? act.onTick(step.task) : start())} />
        </span>
        <WordButton ref={big} s={x.name} m={m} x={F.step} tone="ink" data-next="" data-key={x.key} onClick={start} />
        {smalls(x, F.step, facts, 3)}
      </li>
    );
  };

  const stepRow = (x: Placed, y: number, s: Seen) => {
    const t = taskOf.get(x.key);
    const says = s.words > 0.03;
    if (s.dot < 0.05 && !says) return null;
    const back = x.kind === "done" || x.kind === "late";
    const tone: Tone = back ? (x.kind === "late" && toneOf(x) === "ink" ? "ink" : "quiet") : x.kind === "idea" ? "soft" : toneOf(x);
    const live = s.dot > 0.6;
    const many = x.kind === "late" && W.missed.length > 1;
    return (
      <li key={x.key} className="rd-at" data-key={x.key} data-live={live} style={{ transform: `translateY(${y}px)` }} {...at(x.key)}>
        <span className="rd-on" style={{ left: F.X, transform: `scale(${s.dot.toFixed(3)})` }}>
          {x.kind === "snag" ? (
            <span className="rd-hold" aria-hidden="true" onClick={() => act.onGoal(x.goal!, x.key)}>
              <Diamond r={DOT} />
            </span>
          ) : x.kind === "idea" ? (
            <Dashed r={DOT} />
          ) : (
            <Ring
              r={x.kind === "done" ? DOT - 0.5 : DOT}
              edge={x.kind === "done" ? 0 : 2.4}
              hit={F.phone ? 40 : 30}
              kind={x.kind === "done" ? "done" : x.kind === "late" ? "late" : "tick"}
              label={x.title}
              onClick={() => t && act.onTick(t)}
            />
          )}
        </span>
        {says && (
          <div className="rd-fade" style={{ opacity: s.words }}>
            {(!F.phone || !(x.kind === "late" && !many)) && dayOf(x)}
            <WordButton s={x.name} m={m} x={F.step} tone={tone} onClick={() => act.onGoal(x.goal!, x.key)} />
            {smalls(x, F.step, s.small)}
            {x.kind === "late" && (!F.phone || !many) && (
              <CatchUp left={F.phone ? undefined : F.step + m.wide(x.name.lines[0], x.name.size, x.name.weight) + 14} right={F.phone ? F.M : undefined} onClick={() => t && act.onCatchUp([t])} />
            )}
          </div>
        )}
      </li>
    );
  };

  const foldRow = (x: Placed, y: number, s: Seen) =>
    s.words > 0.03 && (
      <li key={x.key} className="rd-at" style={{ transform: `translateY(${y}px)`, opacity: s.words }} {...at(x.key)}>
        {!F.phone && dayOf(x)}
        <span className="rd-on" style={{ left: F.X }}>
          <span className="rd-fold" aria-hidden="true" onClick={act.onUnfold}>
            <ChevronDown size={11} />
          </span>
        </span>
        <WordButton s={x.name} m={m} x={F.step} tone="ink" onClick={act.onUnfold} />
        <CatchUp
          left={F.phone ? undefined : F.step + m.wide(x.name.text, x.name.size, x.name.weight) + 14}
          right={F.phone ? F.M : undefined}
          onClick={() => act.onCatchUp(W.missed.map((q) => q.step.task!))}
        />
      </li>
    );

  const wonRow = (x: Placed, y: number, s: Seen) => {
    const left = F.X + 26;
    return (
      <li key={x.key} className="rd-at" style={{ transform: `translateY(${y}px)` }}>
        <button
          type="button"
          data-goal={x.key}
          className="rd-goal"
          style={{ left, right: 0, top: -17, height: F.phone ? 46 : 34 }}
          aria-label={[x.title, x.date, ...x.more].join(", ")}
          onClick={() => act.onGoal(x.key)}
          {...at(x.key)}
        >
          <Words s={x.name} m={m} x={F.c2 - left} y={17} tone={x.key === won ? "ink" : "quiet"} className="rd-name" />
          {F.phone && <Under x={x} left={F.c2 - left} top={17} />}
        </button>
        {!F.phone && dayOf(x)}
        {smalls(x, F.c2, s.small, F.phone ? 18 : 0)}
      </li>
    );
  };

  const shown = key === null ? -1 : p.ahead.findIndex((x) => x.key === key);
  const gone = key === null || shown >= 0 ? -1 : p.behind.findIndex((x) => x.key === key);
  const quiet = !!point && "from" in point;
  const card = shown >= 0 ? { x: p.ahead[shown], y: v.ahead[shown], s: seen.ahead[shown] } : gone >= 0 ? { x: p.behind[gone], y: v.behind[gone], s: seen.behind[gone] } : null;

  return (
    <>
      <svg className="rd-svg" width={F.W} height={Math.ceil(v.height)} aria-hidden="true">
        <Shapes list={behind} />
        <Shapes list={roads.gray} />
        <Shapes list={roads.ink} />
        <Shapes list={came} />
        {marks.map((w) => (
          <circle key={w} cx={F.X} cy={weekY(p, v, w)} r={weekDot(v, weekY(p, v, w))} fill="var(--ink)" />
        ))}
        {agos.map((i) => (
          <circle key={`week${i}`} cx={F.X} cy={weekY(p, v, i)} r={v.gone(weekY(p, v, i)) / 2 + 1} fill="var(--ink)" />
        ))}
        {wons.map((i) => (
          <Passed key={p.behind[i].key} x={wonAt(F)} y={v.behind[i]} r={F.phone ? 8 : 8.5} on={p.behind[i].key === won} />
        ))}
        <You x={F.X} y={v.you} r={F.ring} />
      </svg>

      <ul onFocus={(e) => (held.current = e.target)} onBlur={() => (held.current = null)}>
        {/* The way ahead, the farthest at the top. */}
        {p.ahead
          .map((x, i) => (x.kind === "next" ? nextRow(x, i) : !inSight(v.ahead[i]) ? null : x.kind === "goal" ? goalRow(x, i) : stepRow(x, v.ahead[i], seen.ahead[i])))
          .reverse()}
        {/* You, today. */}
        <li className="rd-at" style={{ transform: `translateY(${v.you}px)` }}>
          <Words s={line(tr("Today"), SMALL, 600)} m={m} {...(F.phone ? { x: F.step } : { right: F.W - F.c1 })} tone="ink" />
        </li>
        {/* Behind you, the latest first. */}
        {p.behind.map((x, i) => {
          const [y, s] = [v.behind[i], seen.behind[i]];
          return !inSight(y) ? null : x.kind === "won" ? wonRow(x, y, s) : x.kind === "fold" ? foldRow(x, y, s) : stepRow(x, y, s);
        })}
      </ul>

      {!F.phone && weeks.length > 0 && v.z < 0.05 && <Weeks weeks={weeks} at={ago} p={p} v={v} onPoint={enter} onLeave={leave} onOpen={act.onWeek} />}
      {!F.phone && card && !(quiet && card.s.words > 0.5) && <Card key={card.x.key} {...card} W={W} m={m} v={v} shows={shows} />}
      {!F.phone && ago >= 0 && v.z < 0.3 && <WeekCard w={weeks[ago]} y={weekY(p, v, ago)} v={v} NOW={NOW} shows={shows} />}
    </>
  );
}

/** A phone has a goal's date under its name. */
const Under = ({ x, left, top }: { x: Placed; left: number; top: number }) => (
  <span className="rd-small" style={{ left, top: top + (x.name.lines.length - 1) * x.name.size * LEAD + 11 }}>
    {x.date}
  </span>
);

/** Steps left behind, moved to today: comes up beside them when they are pointed at. */
const CatchUp = ({ onClick, left, right }: { onClick: () => void; left?: number; right?: number }) => (
  <span className="rd-catch" style={{ left, right }}>
    <Button className="rd-pill" onClick={onClick}>
      {tr("Move to today|short")}
    </Button>
  </span>
);

/** The weeks behind you, seen from afar: pointed at on the road, one by one. */
function Weeks({ weeks, at, p, v, onPoint, onLeave, onOpen }: { weeks: Week[]; at: number; p: Plan; v: View; onPoint: (to: Point) => void; onLeave: () => void; onOpen: (first: number) => void }) {
  const { F } = p;
  const top = weekY(p, v, 0) - WEEK;
  const under = (e: React.MouseEvent) => weeks[Math.max(0, Math.min(weeks.length - 1, Math.round((e.clientY - e.currentTarget.getBoundingClientRect().top - WEEK) / WEEK)))];
  return (
    <div
      className="rd-weeks"
      style={{ left: F.X - 60, width: 84, top, height: (weeks.length + 1) * WEEK }}
      onPointerMove={(e) => {
        const w = isMouse(e) && under(e);
        if (w && w !== weeks[at]) onPoint({ week: w.first });
      }}
      onPointerLeave={(e) => isMouse(e) && onLeave()}
      onClick={(e) => onOpen(under(e).first)}
    />
  );
}

/** Beside what is pointed at, or under it where there is no room; always in the window. */
function Beside({ x, y, low, shows, W, children }: { x: number; y: number; low: number; shows: { top: number; H: number }; W: number; children: React.ReactNode }) {
  const box = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    const [w, h] = [el.offsetWidth, el.offsetHeight];
    const fits = x + w <= W - 14;
    const left = fits ? x : Math.max(14, Math.min(low, W - w - 14));
    let top = fits ? y - 21 : y + 20;
    const floor = shows.top + shows.H - 14;
    // (Clear of the zoom, in the corner.)
    if (fits && top + h > floor - 86) el.style.maxWidth = `${Math.min(292, W - 70 - x)}px`;
    if (top + h > floor) top = fits ? floor - h : y - 20 - h;
    el.style.left = `${Math.round(left)}px`;
    el.style.top = `${Math.round(Math.max(shows.top + 10, top))}px`;
  });
  return (
    <div ref={box} className="rd-card">
      {children}
    </div>
  );
}

const Sign = ({ snag = false }: { snag?: boolean }) => (
  <svg width="14" height="18" viewBox="0 0 14 18" fill="none" stroke="currentColor" strokeWidth="1.4" strokeLinejoin="round" aria-hidden="true">
    {snag ? <path d="M7 4 12 9 7 14 2 9Z" /> : <circle cx="7" cy="9" r="4.1" />}
  </svg>
);

/** What there is to know about the thing pointed at, as far as it isn't on the map already. */
function Card({ x, y, s, W, m, v, shows }: { x: Placed; y: number; s: Seen; W: World; m: Measure; v: View; shows: { top: number; H: number } }) {
  const { F } = v;
  const l = x.goal ? W.by.get(x.goal) : undefined;
  const own = x.kind === "goal" || x.kind === "won";
  const left = own ? F.c2 : F.step;
  const wide = Math.max(...x.name.lines.map((t) => m.wide(t, x.name.size, x.name.weight)));
  const says = s.words > 0.5;
  const body = bodyOf(x, l, W, says, s.small > 0.5);
  if (!body) return null;
  const pill = x.kind === "late" || x.kind === "fold" ? 128 : 0;
  return (
    <Beside x={says ? left + wide + 22 + pill : F.X + 26} y={y} low={left - 16} shows={shows} W={F.W}>
      {body}
    </Beside>
  );
}

function bodyOf(x: Placed, l: Line | undefined, W: World, says: boolean, close: boolean): React.ReactNode {
  const { NOW } = W;
  const title = !says && (
    <li>
      <b>{x.title}</b>
    </li>
  );
  if (x.kind === "goal" && l?.kind === "goal") return <GoalCard g={l} W={W} close={close} />;
  if (x.kind === "fold")
    return (
      <ul>
        {W.missed.slice(0, 4).map(({ step }) => (
          <li key={step.key} className="truncate">
            {step.title}
          </li>
        ))}
        {W.missed.length > 4 && <li>{trn(W.missed.length - 4, "and {n} more", "and {n} more")}</li>}
      </ul>
    );
  if (close || (x.kind === "next" && !x.more.length)) return null;
  // Its day, where the map doesn't have it beside it.
  const when = x.real && x.kind !== "won" && !(says && x.date) ? fullDay(NOW + x.real, NOW) : "";
  const h = x.kind === "snag" && l?.kind === "goal" ? l.hurdles.find((q) => q.id === x.key) : undefined;
  return (
    <ul>
      {title}
      {h ? (
        <>
          {h.o.why && <li>{h.o.why}</li>}
          {h.o.step && <li>{rich("Claude suggests: {step}", { step: <b>{h.o.step}</b> })}</li>}
        </>
      ) : (
        x.more.map((t, i) => <li key={i}>{t}</li>)
      )}
      {when && <li>{when}</li>}
    </ul>
  );
}

/** A goal: how far it is, when it is likely to be reached, how far its plan goes (`close`: the map says so under its name
 *  already); what comes next, what is in the way. */
function GoalCard({ g, W, close }: { g: Ahead; W: World; close: boolean }) {
  const { NOW } = W;
  const far = close ? "" : farOf(g, NOW).text;
  const likely = close ? "" : forecast(g, NOW);
  const plan = close ? null : planWords(g, NOW);
  const h = g.hurdles.find((q) => !q.fix);
  const steps = g.ahead.filter((q) => q !== W.queue[0]?.step).slice(0, 2);
  if (!far && !likely && !plan && !steps.length && !h) return null;
  return (
    <ul>
      {(far || likely) && (
        <li>
          <b>{[far, likely].filter(Boolean).join(" · ")}</b>
        </li>
      )}
      {/* (A goal with no date and no step says so in place of how far it is.) */}
      {plan && !(g.due === null && !g.ahead.length) && <li>{plan}</li>}
      {steps.map((q) => (
        <li key={q.key} data-sign="">
          <Sign />
          <b>{q.title}</b> {midDay(q.n, NOW)}
        </li>
      ))}
      {h && (
        <li data-sign="">
          <Sign snag />
          <b>{h.o.title}</b> {midDay(h.n, NOW)}
        </li>
      )}
    </ul>
  );
}

/** A week behind you, pointed at: how much got done in it, and what. */
function WeekCard({ w, y, v, NOW, shows }: { w: Week; y: number; v: View; NOW: number; shows: { top: number; H: number } }) {
  return (
    <Beside x={v.F.X + 26} y={y} low={v.F.X + 26} shows={shows} W={v.F.W}>
      <ul>
        <li>
          <b>{weekWords(w.first, NOW)}</b>
        </li>
        <li>{w.tasks.length ? trn(w.tasks.length, "{n} task done", "{n} tasks done") : tr("Nothing done")}</li>
        {w.tasks.slice(0, 3).map((t) => (
          <li key={t.id} className="truncate">
            {t.title}
          </li>
        ))}
      </ul>
    </Beside>
  );
}
