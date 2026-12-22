"use client";

/*
 * The map: the road from the farthest goal down to you, and what is behind you. From afar only the main things have
 * their words; coming nearer, every step and everything in the way comes up on the road (layout.ts says how much of
 * each). The rest of what is known comes up beside whatever is pointed at. A click opens it in the panel, and then the
 * map is that goal's own.
 *
 * Pointing at something never moves anything: its name darkens, its way comes up in ink over the one you are on (which
 * stays), and what there is to know fades in at the right, always in the same column. From one thing to the next there is
 * nothing in between.
 */
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { rich, tr, trn } from "@/lib/i18n";
import type { Task } from "@/lib/types";
import { ChevronDown } from "../icons";
import { Button } from "../ui";
import { Dashed, Diamond, line, Ring, WordButton, Words, type Tone } from "./bits";
import type { Week } from "./cast";
import { Passed, Shapes, You } from "./Drawing";
import { roadCame, roadsAhead, roadsBehind, roadTo, signsOn, weekY, wonAt, type Route } from "./draw";
import { DOT, SMALL, WEEK, type Placed, type Plan, type Seen, type View } from "./layout";
import { between, mix } from "./road";
import { Soft, useLinger } from "./soft";
import { LEAD, type Measure } from "./type";
import type { SeenBy } from "./useShift";
import { farOf, forecast, fullDay, midDay, planWords, snagWords, weekWords } from "./words";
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

/** Pointed at: a thing on the way, by its key (in the panel's list: the map only shows which one it is), or a week behind you. */
export type Point = { key: string; from?: "panel" } | { week: number } | null;
export const samePoint = (a: Point, b: Point) =>
  a === b || (!!a && !!b && ("key" in a ? "key" in b && a.key === b.key && a.from === b.from : "week" in b && a.week === b.week));
const isMouse = (e: React.PointerEvent) => e.pointerType !== "touch";

/** A pointer that only crosses a thing brings nothing up; one that goes on to the next thing has it at once; and one that
 *  has left them all keeps the last a moment. */
const FIRST = 70;
const NEXT = 30;
const HOLD = 260;

/** As wide as what comes up beside a thing gets. */
const CARD = 292;

export function Way({
  W,
  m,
  p,
  v,
  seen,
  was,
  weeks,
  lead,
  open,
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
  /** How much showed of what is leaving. */
  was: SeenBy;
  weeks: Week[];
  /** The goal you are on the way to; and the one open in the panel. */
  lead: Ahead | null;
  open: string | null;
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

  /* What is pointed at. */
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const want = useRef<Point>(null);
  const has = useRef(false);
  useEffect(() => {
    has.current = !!point;
    if (!point) want.current = null;
  }, [point]);
  useEffect(() => () => clearTimeout(timer.current), []);
  const enter = useCallback(
    (to: Point, now = false) => {
      if (!now && samePoint(want.current, to)) return;
      want.current = to;
      clearTimeout(timer.current);
      if (now) onPoint(to);
      else timer.current = setTimeout(() => onPoint(to), has.current ? NEXT : FIRST);
    },
    [onPoint],
  );
  const leave = useCallback(() => {
    want.current = null;
    clearTimeout(timer.current);
    timer.current = setTimeout(() => onPoint(null), HOLD);
  }, [onPoint]);
  /** Pointed at with a mouse, or reached from the keyboard. (It is the pointer that comes to it: what the map brings
   *  under a pointer that stands still says nothing.) */
  const at = (key: string) => ({
    onPointerMove: (e: React.PointerEvent) => isMouse(e) && enter({ key }),
    onPointerLeave: (e: React.PointerEvent) => isMouse(e) && leave(),
    onFocus: (e: React.FocusEvent) => (e.target as Element).matches(":focus-visible") && enter({ key }, true),
    onBlur: leave,
  });
  const key = point && "key" in point ? point.key : null;
  const listed = !!point && "from" in point;
  /** The goal pointed at on the map. */
  const over = key !== null && !listed ? W.by.get(key) : undefined;
  const opened = open ? W.by.get(open) : undefined;

  /* The roads. The way you are on is in ink, and stays so: another one pointed at comes up over it. With a goal open, its
     own is. */
  const signs = useMemo(() => p.ahead.flatMap((x, i) => (x.kind === "goal" ? [i] : [])), [p]);
  const wons = useMemo(() => p.behind.flatMap((x, i) => (x.kind === "won" ? [i] : [])), [p]);
  const ends = useMemo(() => signs.map((i) => ({ y: v.ahead[i], planned: (W.by.get(p.ahead[i].key) as Ahead).ahead.length > 0 })), [signs, v, p, W]);
  const gray = useMemo(() => roadsAhead(v, ends), [v, ends]);
  const behind = useMemo(
    () =>
      roadsBehind(
        v,
        wons.map((i) => v.behind[i]),
      ),
    [v, wons],
  );
  const inked = useLinger(opened?.kind === "goal" ? [`${opened.id}+`] : [lead?.id ?? "", ...(opened ? [`${opened.id}+`] : over ? [`${over.id}+`] : [])]);
  const layers = useMemo(() => {
    const doneOf = (id: string) => p.behind.flatMap((x, i) => (x.kind === "done" && x.goal === id ? [i] : []));
    return inked.map((l) => {
      const full = l.key.endsWith("+");
      const id = full ? l.key.slice(0, -1) : l.key;
      const g = W.by.get(id);
      const none = { ...l, edge: [], ink: [], signs: [] };
      if (g?.kind === "reached") {
        const i = p.behind.findIndex((x) => x.key === id);
        return i < 0
          ? none
          : {
              ...none,
              ink: roadCame(
                v,
                v.behind[i],
                doneOf(id).map((j) => v.behind[j]),
              ),
            };
      }
      if (!g) return id ? none : { ...none, ...roadTo(v, ends, null) };
      const next = p.ahead[p.next];
      const route: Route = {
        i: signs.findIndex((i) => p.ahead[i].key === id),
        own: p.ahead.flatMap((x, i) => (x.goal === id && (x.kind === "step" || (x.kind === "next" && g.ahead.length > 0)) ? [{ days: x.days!, y: v.ahead[i] }] : [])),
        first: next.goal === id && g.ahead.length > 0,
        empty: g.empty.map((e) => ({ from: e.from - NOW, to: e.to === null ? null : e.to - NOW })),
        later: full ? 1 : Math.min(1, v.z * 2.5),
      };
      // From afar, what stands on it: holes in the road (nearer, everything there has a sign of its own).
      const far = full ? between((0.36 - v.z) / 0.12, 0, 1) : 0;
      const on = (kind: Placed["kind"]) => (far && id !== open ? p.ahead.flatMap((x, i) => (x.goal === id && x.kind === kind ? [v.ahead[i]] : [])) : []);
      const past = far ? [...new Set(doneOf(id).map((j) => p.behind[j].week!))].map((w) => weekY(p, v, w)) : [];
      return { ...none, ...roadTo(v, ends, route), signs: signsOn(v, on("step"), on("snag"), past) };
    });
  }, [inked, p, v, W, ends, signs, open, NOW]);

  /* The weeks behind you, from afar. */
  const ago = point && "week" in point ? weeks.findIndex((w) => w.first === point.week) : -1;
  // One mark goes from week to week; come back to later, it is another one, right where it is needed.
  const [mark, setMark] = useState({ run: 0, at: 0, on: false });
  if (ago >= 0 ? !mark.on || mark.at !== ago : mark.on) setMark(ago >= 0 ? { run: mark.on ? mark.run : mark.run + 1, at: ago, on: true } : { ...mark, on: false });
  const weekDot = (i: number) => ({ cy: weekY(p, v, i), r: v.gone(weekY(p, v, i)) / 2 + 1 });
  const openAgo = v.z < 0.3 && openWeek !== null ? weeks.findIndex((w) => w.first === openWeek) : -1;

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
  /** The steps left behind on this map, the latest first. */
  const late = useMemo(() => p.behind.filter((x) => x.kind === "late"), [p]);
  const inSight = (y: number) => y > shows.from && y < shows.to;
  /** How much shows of what has just come. */
  const some = (x: Placed) => p.shift?.fresh.get(x.key);
  /** Where a line stands. (`lit`: pointed at in the panel.) */
  const row = (x: Placed, y: number, o = 1) => ({
    className: "rd-at",
    "data-lit": (listed && key === x.key) || undefined,
    style: { transform: `translateY(${y}px)`, opacity: o * (some(x) ?? 1) },
  });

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

  const main = opened?.kind === "goal" ? opened.id : lead?.id;
  const goalRow = (x: Placed, i: number) => {
    const y = v.ahead[i];
    const s = seen.ahead[i];
    const me = signs.indexOf(i);
    const [up0, down0] = [y - (v.ahead[signs[me + 1]] ?? -1e4), (v.ahead[signs[me - 1]] ?? v.next) - y];
    // From afar one goal's room begins where the last one's ends; nearer, the steps between them have theirs.
    const reachy = mix(64, 21, between(v.z / 0.5, 0, 1));
    const [up, low] = [Math.min(up0 / 2, reachy), Math.min(down0 / 2, reachy + (F.phone ? 14 : 0))];
    const mine = x.key === main;
    const tone: Tone = mine || over?.id === x.key ? "ink" : opened ? "quiet" : "soft";
    const left = F.phone ? F.X + 14 : F.M;
    return (
      <li key={x.key} {...row(x, y)}>
        <button
          type="button"
          data-goal={x.key}
          className="rd-goal"
          style={{ left, right: F.phone ? 0 : Math.max(0, F.right - F.c2 - 330), top: -up, height: up + low }}
          aria-label={[x.title, x.date, ...x.more].filter(Boolean).join(", ")}
          onClick={() => act.onGoal(x.key)}
          {...at(x.key)}
        >
          <Words s={{ ...x.name, weight: mine ? 600 : 500 }} m={m} x={F.c2 - left} y={up} tone={tone} className="rd-name" />
          {F.phone && <Under x={x} left={F.c2 - left} top={up} />}
        </button>
        {!F.phone && <Words s={line(x.date, SMALL)} m={m} right={F.W - F.c1} tone={tone === "ink" ? "soft" : "quiet"} className="rd-mute rd-name" />}
        {smalls(x, F.c2, s.small, F.phone ? 18 : 0)}
      </li>
    );
  };

  const nextRow = (x: Placed, i: number) => {
    const t = taskOf.get(x.key);
    const start = () => (t ? act.onGoal(x.goal!, x.key) : x.goal ? act.onWrite(x.goal) : act.onNewGoal());
    // A phone has nothing to point with: whose step it is stands under it.
    const facts = F.phone ? 1 : seen.ahead[i].small;
    return (
      <li key={`next:${x.key}`} {...row(x, v.next)} {...at(x.key)}>
        {dayOf(x)}
        <span className="rd-on" style={{ left: F.X }}>
          <Ring r={F.ring} edge={F.phone ? 4.5 : 5} hit={48} kind={t ? "tick" : "plus"} label={x.title} onClick={() => (t ? act.onTick(t) : start())} />
        </span>
        <WordButton ref={big} s={x.name} m={m} x={F.step} tone="ink" data-next="" data-key={x.key} onClick={start} />
        {smalls(x, F.step, facts, 3)}
      </li>
    );
  };

  /** What stands for a thing on the road. */
  const signOf = (x: Placed) =>
    x.kind === "snag" ? (
      <span className="rd-hold" aria-hidden="true" onClick={() => act.onGoal(x.goal!, x.key)}>
        <Diamond r={DOT + 1} />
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
        onClick={() => {
          const t = taskOf.get(x.key);
          if (t) act.onTick(t);
        }}
      />
    );
  const toneOf = (x: Placed): Tone => (x.kind === "done" ? "quiet" : x.kind === "idea" ? "soft" : "ink");

  const stepRow = (x: Placed, y: number, s: Seen) => {
    const says = s.words > 0.03;
    if (s.dot < 0.05 && !says && !s.some) return null;
    const t = taskOf.get(x.key);
    const many = x.kind === "late" && late.length > 1;
    return (
      <li key={`${x.kind}:${x.key}`} data-key={x.key} data-live={s.dot > 0.6} {...row(x, y)} {...at(x.key)}>
        <span className="rd-on" style={{ left: F.X, transform: `scale(${s.dot.toFixed(3)})` }}>
          {signOf(x)}
        </span>
        {(says || s.some) && (
          <div className="rd-fade" style={{ opacity: s.words, visibility: says ? undefined : "hidden" }}>
            {(!F.phone || !(x.kind === "late" && !many)) && dayOf(x)}
            <WordButton s={x.name} m={m} x={F.step} tone={toneOf(x)} onClick={() => act.onGoal(x.goal!, x.key)} />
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
      <li key={x.key} {...row(x, y, s.words)} {...at(x.key)}>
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
          onClick={() => act.onCatchUp(late.flatMap((l) => taskOf.get(l.key) ?? []))}
        />
      </li>
    );

  const wonRow = (x: Placed, y: number, s: Seen) => {
    const left = F.X + 26;
    return (
      <li key={x.key} {...row(x, y)}>
        <button
          type="button"
          data-goal={x.key}
          className="rd-goal"
          style={{ left, right: 0, top: -17, height: F.phone ? 46 : 34 }}
          aria-label={[x.title, x.date, ...x.more].join(", ")}
          onClick={() => act.onGoal(x.key)}
          {...at(x.key)}
        >
          <Words s={x.name} m={m} x={F.c2 - left} y={17} tone={x.key === over?.id || x.key === open ? "ink" : "quiet"} className="rd-name" />
          {F.phone && <Under x={x} left={F.c2 - left} top={17} />}
        </button>
        {!F.phone && dayOf(x)}
        {smalls(x, F.c2, s.small, F.phone ? 18 : 0)}
      </li>
    );
  };

  /** What has just left its line, on its way: ticked, if that is why. */
  const goneRow = ({ x, up, o }: NonNullable<Plan["shift"]>["gone"][number]) => {
    const s = was.get(x.key);
    const y = v.you - (v.z <= 1 ? mix(up[0], up[1], v.z) : mix(up[1], up[2], v.z - 1));
    if (!s || (s.dot < 0.05 && s.words < 0.05) || !inSight(y)) return null;
    const own = x.kind === "goal" || x.kind === "won";
    const done = x.kind !== "done" && !!taskOf.get(x.key)?.done;
    return (
      <li key={`gone:${x.kind}:${x.key}`} className="rd-at rd-gone" aria-hidden="true" inert style={{ transform: `translateY(${y}px)`, opacity: o }}>
        {!F.phone && s.words > 0.05 && dayOf(x)}
        {!own && (
          <span className="rd-on" style={{ left: F.X, transform: x.kind === "next" ? undefined : `scale(${s.dot.toFixed(3)})` }}>
            {x.kind === "next" ? <Ring r={F.ring} edge={F.phone ? 4.5 : 5} hit={48} kind={done ? "ticked" : taskOf.has(x.key) ? "tick" : "plus"} label="" /> : done ? <Ring r={DOT} edge={2.4} hit={30} kind="ticked" label="" /> : x.kind === "fold" ? null : signOf(x)}
          </span>
        )}
        {s.words > 0.05 && <Words s={x.name} m={m} x={own ? F.c2 : F.step} tone={own ? "soft" : x.kind === "next" ? "ink" : toneOf(x)} />}
      </li>
    );
  };

  /* What there is to know about the thing pointed at, always in the same column: past the longest name on the map. */
  const shown = key === null || listed ? -1 : p.ahead.findIndex((x) => x.key === key);
  const gone = key === null || listed || shown >= 0 ? -1 : p.behind.findIndex((x) => x.key === key);
  const thing = shown >= 0 ? { x: p.ahead[shown], y: v.ahead[shown], s: seen.ahead[shown] } : gone >= 0 ? { x: p.behind[gone], y: v.behind[gone], s: seen.behind[gone] } : null;
  const endOf = useCallback((x: Placed) => (x.kind === "goal" || x.kind === "won" ? F.c2 : F.step) + Math.max(...x.name.lines.map((t) => m.wide(t, x.name.size, x.name.weight))), [F, m]);
  const column = useMemo(() => {
    const said = (list: Placed[], of: Seen[]) => list.filter((_, i) => of[i].words > 0.5).map(endOf);
    return Math.min(Math.max(...said(p.ahead, seen.ahead), ...said(p.behind, seen.behind)) + 26, F.W - 14 - CARD);
  }, [p, seen, endOf, F]);
  const card = (() => {
    if (F.phone || !thing) return null;
    const { x, y, s } = thing;
    const says = s.words > 0.5;
    // (The open goal's own steps are in the panel, with all there is to know.)
    if (opened && x.goal === opened.id && x.kind !== "snag" && says) return null;
    const body = bodyOf(x, x.goal ? W.by.get(x.goal) : undefined, W, late, p.ahead[p.next].key, says, s.small > 0.5);
    if (!body) return null;
    const pill = x.kind === "late" || x.kind === "fold" ? 128 : 0;
    const from = endOf(x) + 22 + pill;
    return (
      <Beside x={says ? Math.max(from, column) : F.X + 26} y={y} low={(x.kind === "goal" || x.kind === "won" ? F.c2 : F.step) - 16} shows={shows} W={F.W}>
        {body}
      </Beside>
    );
  })();
  const week = !F.phone && ago >= 0 && v.z < 0.3 && (
    <Beside x={F.X + 26} y={weekY(p, v, 0)} low={F.X + 26} shows={shows} W={F.W}>
      <WeekBody w={weeks[ago]} NOW={NOW} />
    </Beside>
  );

  return (
    <>
      <svg className="rd-svg" width={F.W} height={Math.ceil(v.height)} aria-hidden="true">
        <Shapes list={behind} />
        <Shapes list={gray} />
        {(["edge", "ink", "signs"] as const).map((part) => (
          <g key={part}>
            {layers.map((l) => (
              <g key={l.key} className="rd-layer" data-on={l.on} data-late={l.late || undefined}>
                <Shapes list={l[part]} />
              </g>
            ))}
          </g>
        ))}
        {openAgo >= 0 && <circle cx={F.X} {...weekDot(openAgo)} fill="var(--ink)" />}
        {v.z < 0.3 && mark.run > 0 && <circle key={mark.run} className="rd-ago" data-on={mark.on} cx={F.X} {...weekDot(mark.at)} fill="var(--ink)" />}
        {wons.map((i) => (
          <g key={p.behind[i].key} className="rd-won" opacity={some(p.behind[i])}>
            <Passed x={wonAt(F)} y={v.behind[i]} r={F.phone ? 8 : 8.5} on={p.behind[i].key === over?.id || p.behind[i].key === open} />
          </g>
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
        {p.shift?.gone.map(goneRow)}
      </ul>

      {!F.phone && weeks.length > 0 && v.z < 0.05 && !open && <Weeks weeks={weeks} at={ago} p={p} v={v} onPoint={enter} onLeave={leave} onOpen={act.onWeek} />}
      <Soft id={week ? "week" : card && thing ? thing.x.key : null}>{week || card}</Soft>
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
    if (fits && top + h > floor - 86) el.style.maxWidth = `${Math.min(CARD, W - 70 - x)}px`;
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
    {snag ? <path d="M7 3.4 12.6 9 7 14.6 1.4 9ZM7 6.6v2.9M7 11.3v.1" strokeLinecap="round" /> : <circle cx="7" cy="9" r="4.1" />}
  </svg>
);

/** What there is to know about the thing pointed at, as far as it isn't on the map already. (`next`: the step that is
 *  the big ring.) */
function bodyOf(x: Placed, l: Line | undefined, W: World, late: Placed[], next: string, says: boolean, close: boolean): React.ReactNode {
  const { NOW } = W;
  const title = !says && (
    <li>
      <b>{x.title}</b>
    </li>
  );
  if (x.kind === "goal" && l?.kind === "goal") return <GoalCard g={l} NOW={NOW} next={next} close={close} />;
  if (x.kind === "fold")
    return (
      <ul>
        {late.slice(0, 4).map((step) => (
          <li key={step.key} className="truncate">
            {step.title}
          </li>
        ))}
        {late.length > 4 && <li>{trn(late.length - 4, "and {n} more", "and {n} more")}</li>}
      </ul>
    );
  if (close || (x.kind === "next" && !x.more.length)) return null;
  // Its day, where the map doesn't have it beside it.
  const when = x.real && x.kind !== "won" && !(says && x.date) ? fullDay(NOW + x.real, NOW) : "";
  const h = x.kind === "snag" && l?.kind === "goal" ? l.hurdles.find((q) => q.id === x.key) : undefined;
  const why = h && snagWords(h, NOW).why;
  if (!title && !h && !x.more.length && !when) return null;
  return (
    <ul>
      {title}
      {h ? (
        <>
          {why && <li>{why}</li>}
          {h.remedy?.do === "add" && <li>{rich("Claude suggests: {step}", { step: <b>{h.remedy.title}</b> })}</li>}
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
function GoalCard({ g, NOW, next, close }: { g: Ahead; NOW: number; next: string; close: boolean }) {
  const far = close ? "" : farOf(g, NOW).text;
  const likely = close ? "" : forecast(g, NOW);
  const plan = close ? null : planWords(g, NOW);
  const h = g.hurdles.find((q) => !q.fix && q.n > NOW);
  const steps = g.ahead.filter((q) => q.key !== next).slice(0, 2);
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
          <b>{snagWords(h, NOW).title}</b> {midDay(h.n, NOW)}
        </li>
      )}
    </ul>
  );
}

/** A week behind you, pointed at: how much got done in it, and what. */
const WeekBody = ({ w, NOW }: { w: Week; NOW: number }) => (
  <ul className="rd-week">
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
);
