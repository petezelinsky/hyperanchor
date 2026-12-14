"use client";

/*
 * Roadmap: your days as one line, from the first thing you did to your last goal. Ahead of you every goal is a circle on
 * it at its date, and the obstacles Claude sees coming on the way are small diamonds at the days they are likely to start;
 * behind you lies what got done, as wide as it was hard. The next step stands over the line. Point at a day, a goal or an
 * obstacle for what it is; click it and the panel opens with everything in it.
 */
import { useCallback, useEffect, useImperativeHandle, useMemo, useRef, useState } from "react";
import { rich, tr, trn } from "@/lib/i18n";
import type { Goal, GoalStep, Obstacle, Task } from "@/lib/types";
import { useLang } from "../lang";
import { Modal } from "../ui";
import { isStretch, type Mark } from "./draw";
import { DRAWER, MapEngine, same, type Card } from "./engine";
import { Diamond, PanelHead, PanelList } from "./Panel";
import { buildWorld, type World } from "./world";
import { cardOf, panelOf, relDay, shifted, spanLabel, type Panel } from "./words";

/** How much time the map shows at once: about a week, a month or a year to a screen. */
export type RoadmapScale = "week" | "month" | "year";

/** What the map shows now, for the bar: its span in words ("Aug 2026 – Jul 2027") and whether today is in sight. */
export type RoadmapSpan = { label: string; today: boolean };

/** What the bar asks of the map: its arrows move it a screen back or on; Back to today brings today into view; a scale
 *  picked again (the one already on) brings back its view, after the map was moved or zoomed away from it. */
export type RoadmapHandle = { shift: (dir: -1 | 1) => void; today: () => void; zoom: (scale: RoadmapScale) => void };

export type RoadmapProps = {
  ref?: React.Ref<RoadmapHandle>;
  /** Every task loaded: the app loads a year back and a year ahead while the map is open. */
  tasks: Record<string, Task>;
  goals: Goal[];
  /** The steps the AI suggested for goals this week (on offer, not yet tasks). */
  steps: GoalStep[];
  /** What Claude sees coming on the way to the goals (none when that is off). */
  obstacles: Obstacle[];
  todayKey: string;
  /** The year back and ahead has come back from the server. */
  ready: boolean;
  scale: RoadmapScale;
  /** Zooming with the wheel or the fingers lands nearer another scale: the bar's control follows. */
  onScale: (scale: RoadmapScale) => void;
  onSpan: (span: RoadmapSpan) => void;
  /** Opens a day in Tasks. */
  onOpenDay: (date: string) => void;
  /** Opens a goal's card on the Goals page. */
  onOpenGoal: (id: string) => void;
  /** Ticks the next step off from the map (it is one of today's tasks). Without it the step is only shown. */
  onToggle?: (task: Task) => void;
  /** Puts what to do about an obstacle into Tasks, on a day, tied to its goal. Without it the step is only shown. */
  onAddTask?: (goalId: string, title: string, date: string) => void;
  /** Takes an obstacle that isn't the person's off the map (Claude is told, and doesn't name it again). */
  onRemoveObstacle?: (o: Obstacle) => void;
  /** Opens Goals, for a person who has none yet. */
  onGoals?: () => void;
};

const WIDE = "(min-width: 768px)";
/** Computers and tablets: the panel lies over the map. Phones: it is a sheet. */
function useWide() {
  const [wide, setWide] = useState(() => typeof window === "undefined" || window.matchMedia(WIDE).matches);
  useEffect(() => {
    const mq = window.matchMedia(WIDE);
    const on = () => setWide(mq.matches);
    on();
    mq.addEventListener("change", on);
    return () => mq.removeEventListener("change", on);
  }, []);
  return wide;
}

/** Two marks open the same panel: the same goal, obstacle or stretch (a word of the ruler and the days it names are one). */
const sameMark = (p: Mark | null, q: Mark | null) => {
  if (!p || !q) return false;
  if (isStretch(p) && isStretch(q)) return p.kind === q.kind && p.a === q.a && p.b === q.b;
  return same(p, q);
};

const RING = 2 * Math.PI * 6;

/** The next step's words, as they were shown: they leave upward when another step takes their place. */
type Shown = { key: string; title: string; sub: string[]; line: string };

/** The Roadmap: the way behind (what was done, as wide as the work it took) and the way ahead to each goal. */
export function RoadmapView({ ref, tasks, goals, steps, obstacles, todayKey, ready, scale, onScale, onSpan, onOpenDay, onOpenGoal, onToggle, onAddTask, onRemoveObstacle, onGoals }: RoadmapProps) {
  const lang = useLang();
  const wide = useWide();
  // The words in the world (a goal's date, "No rush") are in the language on screen: a new one builds it again.
  const world = useMemo(() => buildWorld({ tasks, goals, steps, obstacles, todayKey }), [tasks, goals, steps, obstacles, todayKey, lang]); // eslint-disable-line react-hooks/exhaustive-deps
  const [shown, setShown] = useState(ready);
  if (ready && !shown) setShown(true); // once drawn, a reload in the background never blanks the map
  const [sel, setSel] = useState<Mark | null>(null);
  const [card, setCard] = useState<Card | null>(null);
  const [kb, setKb] = useState(false);

  const host = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const top = useRef<HTMLDivElement>(null);
  const you = useRef<HTMLDivElement>(null);
  const drawer = useRef<HTMLElement>(null);
  const engine = useRef<MapEngine | null>(null);
  const told = useRef<RoadmapScale>(scale); // the scale the map is at, as the page last heard it
  const span = useRef<{ a: number; b: number; today: boolean } | null>(null);
  const said = useRef("");
  const worldRef = useRef<World>(world);
  const props = useRef({ onScale, onSpan });
  useEffect(() => {
    props.current = { onScale, onSpan };
    worldRef.current = world;
  });

  /** The days in view, in words, to the page (only when the words change). */
  const sayOut = useCallback(() => {
    const s = span.current;
    if (!s) return;
    const label = spanLabel(s.a, s.b, worldRef.current.NOW);
    const key = `${label}|${s.today}`;
    if (key === said.current) return;
    said.current = key;
    props.current.onSpan({ label, today: s.today });
  }, []);

  const open = useCallback((m: Mark) => {
    setSel((cur) => (sameMark(cur, m) ? null : m)); // the same one again: close
    engine.current?.reveal(m);
  }, []);

  // ── the map: made once the data is there, and kept until the page goes
  useEffect(() => {
    if (!shown || !canvas.current || !host.current) return;
    const e = new MapEngine({ canvas: canvas.current, host: host.current, top: top.current, you: you.current }, worldRef.current, told.current, {
      card: setCard,
      open,
      span: (a, b, today) => {
        span.current = { a, b, today };
        sayOut();
      },
      scale: (s) => {
        told.current = s;
        props.current.onScale(s);
      },
      kb: setKb,
      escape: () => setSel(null),
    });
    engine.current = e;
    return () => {
      e.destroy();
      engine.current = null;
    };
  }, [shown, sayOut, open]);

  useEffect(() => {
    engine.current?.setWorld(world);
    sayOut();
  }, [world, sayOut]);
  useEffect(() => {
    said.current = "";
    sayOut();
  }, [lang, sayOut]);

  // the page picked a scale (not the one the map told it after a zoom)
  useEffect(() => {
    if (scale === told.current) return;
    told.current = scale;
    engine.current?.preset(scale);
  }, [scale]);

  useImperativeHandle(
    ref,
    () => ({
      shift: (dir) => engine.current?.step(dir),
      today: () => engine.current?.today(),
      zoom: (s) => {
        told.current = s;
        engine.current?.home(s);
      },
    }),
    [],
  );

  // what is open: the map steps back around it, and the panel takes the right side (computers)
  useEffect(() => {
    engine.current?.setSel(sel, wide && sel ? DRAWER : 0);
  }, [sel, wide]);
  // a goal or an obstacle that is gone closes its panel
  const gone = (sel?.kind === "goal" && !world.goals.has(sel.goal)) || (sel?.kind === "obstacle" && !world.hurdles.some((h) => h.id === sel.id));
  useEffect(() => {
    if (gone) setSel(null);
  }, [gone]);

  const panel = useMemo(() => (sel && !gone ? panelOf(world, sel, todayKey) : null), [world, sel, gone, todayKey]);
  // what the panel showed, kept while it slides away
  const [kept, setKept] = useState<Panel | null>(null);
  if (panel && panel !== kept) setKept(panel);
  const shownPanel = panel ?? kept;

  const cardWords = useMemo(() => (card && card.mark.kind !== "goal" ? cardOf(world, card.mark) : null), [world, card]);
  const openObstacle = (id: string) => {
    const m: Mark = { kind: "obstacle", id };
    setSel(m);
    engine.current?.reveal(m);
  };

  const shift = (dir: -1 | 1) => {
    if (!sel) return;
    const n = shifted(world, sel, dir);
    if (!n) return;
    setSel(n);
    engine.current?.reveal(n);
  };
  const close = () => {
    const inside = drawer.current?.contains(document.activeElement);
    setSel(null);
    if (inside) canvas.current?.focus({ preventScroll: true }); // the panel is gone: the keys go back to the map
  };
  const follow = () => {
    if (!sel || !panel?.link) return;
    if ("goal" in panel.link) onOpenGoal(panel.link.goal);
    else onOpenDay(panel.link.day);
  };

  // ── the next step, over the road
  const nx = world.next;
  const td = world.day(world.NOW);
  const all = td.done + td.open;
  const dest = world.dest;
  let title = tr("No step planned yet");
  let sub: string[] = [];
  let go: (() => void) | null = null;
  let tick: Task | null = null;
  if (nx?.kind === "task") {
    const t = nx.item.task;
    title = t.title || tr("Untitled");
    sub = [tr("Next step"), relDay(nx.item.n, world.NOW), world.goals.get(nx.item.g ?? "")?.title ?? ""];
    go = () => onOpenDay(t.date);
    if (nx.item.n === world.NOW && onToggle) tick = t;
  } else if (nx?.kind === "step") {
    const s = nx.step;
    title = s.title;
    sub = [tr("Suggested step"), relDay(nx.n, world.NOW), world.goals.get(s.goalId)?.title ?? ""];
    go = () => onOpenDay(s.day);
  } else if (!goals.some((g) => !g.reachedAt)) {
    sub = [tr("Set a goal, and the way to it shows here")];
    go = onGoals ?? null;
  } else {
    sub = [tr("Plan a step towards a goal in Tasks")];
    go = () => onOpenDay(todayKey);
  }
  const nextKey = nx?.kind === "task" ? nx.item.task.id : nx?.kind === "step" ? nx.step.id : "none";
  // another step takes the place of the one shown (it got done, say): the old words leave upward as the new ones come in
  const line = sub.join("\u0001");
  const [was, setWas] = useState<Shown | null>(null);
  const [leaving, setLeaving] = useState<Shown | null>(null);
  // The words the page opens with stand still (the whole step comes in with the map); only a step that takes another's
  // place comes up from below.
  const [swapped, setSwapped] = useState(false);
  if (!was || was.key !== nextKey || was.title !== title || was.line !== line) {
    if (was && was.key !== nextKey) {
      if (was.key !== "none") setLeaving(was);
      setSwapped(true);
    }
    setWas({ key: nextKey, title, sub, line });
  }
  const goClass = swapped ? "rm-go rm-swap" : "rm-go";

  // the words over the road changed size: the map measures again
  useEffect(() => {
    engine.current?.layout();
  }, [nextKey, title, all, td.done, dest?.g, lang]);

  // the goals and the obstacles, for the keyboard and screen readers
  const list: { mark: Mark; key: string; words: string }[] = world.strands
    .map((s) => ({ mark: { kind: "goal", goal: s.g } as Mark, key: s.g, words: `${s.name}: ${s.sub}` }))
    .concat(world.hurdles.map((h) => ({ mark: { kind: "obstacle", id: h.id } as Mark, key: `o${h.id}`, words: `${tr("Obstacle ahead")}: ${h.o.title} · ${h.goal} · ${relDay(h.n, world.NOW)}` })))
    .concat(world.reached.map((r) => ({ mark: { kind: "goal", goal: r.g } as Mark, key: r.g, words: `${r.name}: ${r.sub}` })));
  const todo = shownPanel?.todo;
  const mine = shownPanel?.obstacle;
  const head = shownPanel && {
    p: shownPanel,
    onPrev: () => shift(-1),
    onNext: () => shift(1),
    onClose: close,
    onLink: follow,
    onBar: (n: number) => {
      const m: Mark = { kind: "day", a: n, b: n + 1 };
      setSel(m);
      engine.current?.reveal(m);
    },
    onAdd: onAddTask && todo ? () => onAddTask(todo.goal, todo.step, todo.date) : undefined,
    onRemove: onRemoveObstacle && mine ? () => onRemoveObstacle(mine) : undefined,
    prevOff: !sel || !shifted(world, sel, -1),
    nextOff: !sel || !shifted(world, sel, 1),
  };

  return (
    <div ref={host} className="rm" aria-busy={!shown}>
      {shown && (
        <>
          <canvas
            ref={canvas}
            className="rm-cv"
            tabIndex={0}
            role="application"
            aria-roledescription={tr("map")}
            aria-label={tr("Your roadmap. Drag to move along it, scroll or pinch to zoom, and step with the arrow keys. Click a goal, an obstacle or a day to open it.")}
            data-kb={kb}
            data-cur="grab"
          />
          <div ref={you} className="rm-you" aria-hidden="true">
            <span className="rm-halo" />
            <span className="rm-dot">
              <svg viewBox="0 0 24 24">
                <path d="M12 4.6 18.1 18.4 12 15.5 5.9 18.4Z" />
              </svg>
            </span>
          </div>

          <div ref={top} className="rm-top">
            <div className="rm-banner">
              {tick ? (
                <button type="button" className="rm-do" aria-label={tr("Mark as done")} data-tip={tr("Mark as done")} onClick={() => tick && onToggle?.(tick)}>
                  <span className="rm-box">
                    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
                      <path d="M3.6 8.4 6.6 11.3 12.4 4.9" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
                    </svg>
                  </span>
                </button>
              ) : (
                <span className="rm-up" aria-hidden="true">
                  <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                    <path d="m6 11 6-6 6 6" />
                    <path d="M12 19V5.5" />
                  </svg>
                </span>
              )}
              <div className="rm-words">
                {leaving && (
                  <span key={`out-${leaving.key}`} className="rm-go rm-out" aria-hidden="true" onAnimationEnd={() => setLeaving(null)}>
                    <span className="rm-b1">{leaving.title}</span>
                    <Sub parts={leaving.sub} />
                  </span>
                )}
                {go ? (
                  <button key={nextKey} type="button" className={goClass} onClick={go} data-tip={nx ? tr("Open in Tasks") : undefined}>
                    <span className="rm-b1">{title}</span>
                    <Sub parts={sub} />
                  </button>
                ) : (
                  <span key={nextKey} className={goClass}>
                    <span className="rm-b1">{title}</span>
                    <Sub parts={sub} />
                  </span>
                )}
              </div>
            </div>
            <div className="rm-pill">
              <svg className="rm-ring" width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
                <circle className="t" cx="8" cy="8" r="6" />
                <circle className="p" cx="8" cy="8" r="6" style={{ strokeDasharray: `${(all ? (td.done / all) * RING : 0).toFixed(2)} ${RING.toFixed(2)}` }} />
              </svg>
              <span className="rm-pill-a">{all ? rich("{count} today", { count: <b>{tr("{done} of {total}", { done: td.done, total: all })}</b> }) : tr("Nothing planned today")}</span>
              {dest && dest.due !== null && (
                <>
                  <i aria-hidden="true" />
                  <span className="rm-pill-g">
                    {rich("{goal} in {days}", { goal: <span className="rm-pill-n">{dest.name}</span>, days: <b>{trn(dest.due - world.NOW, "{n} day", "{n} days")}</b> })}
                  </span>
                </>
              )}
            </div>
          </div>

          {card && cardWords && (
            <div
              className="rm-card"
              role="status"
              data-side={card.side}
              data-kind={card.mark.kind === "obstacle" ? "obstacle" : undefined}
              style={{ "--cx": `${card.x}px`, "--cy": `${card.y}px` } as React.CSSProperties}
            >
              <p className="rm-over">
                {card.mark.kind === "obstacle" && <Diamond size={13} />}
                {cardWords.over}
              </p>
              <p className="rm-title">{cardWords.title}</p>
              <p className="rm-sum">{cardWords.sum}</p>
              {cardWords.step && (
                <p className="rm-step">
                  <span>{tr("What to do")}</span>
                  {cardWords.step}
                </p>
              )}
            </div>
          )}

          {/* The goals and the obstacles, for the keyboard and screen readers: on one, the map shows it as under the pointer. */}
          <ul className="sr-only">
            {list.map((g) => (
              <li key={g.key}>
                <button
                  type="button"
                  onFocus={() => engine.current?.point(g.mark)}
                  onBlur={() => engine.current?.point(null)}
                  onClick={() => {
                    open(g.mark);
                    requestAnimationFrame(() => drawer.current?.focus({ preventScroll: true }));
                  }}
                >
                  {g.words}
                </button>
              </li>
            ))}
          </ul>

          {wide && (
            <aside
              ref={drawer}
              className="rm-dr"
              data-open={!!sel}
              aria-hidden={!sel}
              inert={!sel}
              tabIndex={-1}
              aria-label={shownPanel?.title}
              onKeyDown={(e) => {
                if (e.key !== "Escape") return;
                e.preventDefault();
                e.stopPropagation();
                setSel(null);
                canvas.current?.focus({ preventScroll: true });
              }}
            >
              {head && (
                <>
                  <PanelHead {...head} />
                  <div className="rm-dr-body">
                    <PanelList p={head.p} onObstacle={openObstacle} />
                  </div>
                </>
              )}
            </aside>
          )}
          {!wide && sel && panel && head && (
            <Modal label={panel.title} onClose={() => setSel(null)} sheet className="rm-sheet max-h-[84dvh]">
              <PanelHead {...head} />
              <PanelList p={panel} onObstacle={openObstacle} />
            </Modal>
          )}
        </>
      )}
    </div>
  );
}

/** "Next step · Today · Half-marathon", with quiet dots between. */
function Sub({ parts }: { parts: string[] }) {
  const list = parts.filter(Boolean);
  if (!list.length) return null;
  return (
    <span className="rm-b2">
      {list.map((s, i) => (
        <span key={i} className="rm-b2-p">
          {i > 0 && <i aria-hidden="true" />}
          <span>{s}</span>
        </span>
      ))}
    </span>
  );
}
