"use client";

/*
 * The Roadmap: one road that goes up, like a navigator. Today is a line across the map and the arrow on it is you:
 * under it what got done, over it a lane for every goal, up to where the goal is likely to be reached. Quiet at rest:
 * the next step waits in the black chip, and the rest comes on hover. A goal, a step or a week opens beside the map,
 * which makes room for it (on a phone, in a sheet from below).
 */
import { useCallback, useEffect, useImperativeHandle, useLayoutEffect, useMemo, useRef, useState } from "react";
import { tr } from "@/lib/i18n";
import type { Goal, Obstacle, Task } from "@/lib/types";
import { useLang } from "../lang";
import { SegmentedControl } from "../ui";
import { MapEngine, type Card, type Span } from "./engine";
import type { Scale, Sel } from "./geometry";
import { NextStep } from "./NextStep";
import { Panel } from "./Panel";
import { goalOrder, panelOf } from "./panel";
import { usePlans } from "./usePlans";
import { cardOf, foreOf, mapLabel, shortDay, spanLabel, type CardWords } from "./words";
import { buildWorld, dayKey, weekOf, type Hurdle } from "./world";

/** How much time the map shows at once: about a week, a month or a year to a screen. */
export type RoadmapScale = Scale;

/** What the map shows now, for the bar: its span in words ("Aug 2026 – Jul 2027"), and whether it can go further back or on. */
export type RoadmapSpan = { label: string; start: boolean; end: boolean };

/** What the bar asks of the map: its arrows move it most of a screen; Today brings today back into view; a scale
 *  picked again (the one already on) brings back its view, after the map was moved or zoomed away from it. */
export type RoadmapHandle = { shift: (dir: -1 | 1) => void; today: () => void; zoom: (scale: RoadmapScale) => void };

/** A step put into Tasks from the map: one of Claude's for where a goal's plan runs out, or the way round an obstacle. */
export type MapStep = { goalId: string; title: string; date: string; minutes?: number };

export type RoadmapProps = {
  ref?: React.Ref<RoadmapHandle>;
  /** Every task loaded: the app loads a year back and a year ahead while the map is open. */
  tasks: Record<string, Task>;
  goals: Goal[];
  /** What Claude sees coming on the way to the goals (none when that is off). */
  obstacles: Obstacle[];
  todayKey: string;
  /** The year back and ahead has come back from the server. */
  ready: boolean;
  /** The server can ask Claude: the panel offers to plan where a goal's plan runs out. */
  ai: boolean;
  /** The scale picked; null after a zoom of the person's own. */
  scale: RoadmapScale | null;
  onScale: (scale: RoadmapScale | null) => void;
  onSpan: (span: RoadmapSpan) => void;
  /** Ticks the next step off (it is one of today's tasks). */
  onTick: (task: Task) => void;
  /** Puts steps into Tasks, on their days, tied to their goal. */
  onAdd: (steps: MapStep[]) => void;
  /** Takes an obstacle that isn't the person's off the map (Claude is told, and doesn't name it again). */
  onRemoveObstacle: (o: Obstacle) => void;
  /** Opens Goals, for a person who has none ahead. */
  onGoals: () => void;
};

const WIDE = "(min-width: 768px)";
/** Computers and tablets: the map with its pointer, and the panel beside it. Phones: nothing hovers, and a sheet. */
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

/** What is open, the row of it to show, and whether the keyboard goes into the panel. */
type Open = { sel: Sel; row: string | null; focus: boolean };

const selKey = (s: Sel) => (s.kind === "goal" ? s.id : `w${s.a}`);

export function RoadmapView({ ref, tasks, goals, obstacles, todayKey, ready, ai, scale, onScale, onSpan, onTick, onAdd, onRemoveObstacle, onGoals }: RoadmapProps) {
  const lang = useLang();
  const wide = useWide();
  const plans = usePlans(todayKey);
  const world = useMemo(() => buildWorld({ tasks, goals, obstacles, ideas: plans.ideas, todayKey }), [tasks, goals, obstacles, plans.ideas, todayKey]);
  const [shown, setShown] = useState(ready);
  if (ready && !shown) setShown(true); // once drawn, a reload in the background never blanks the map
  const [open, setOpen] = useState<Open | null>(null);
  const [card, setCard] = useState<Card | null>(null);
  const [kb, setKb] = useState(false);

  const canvas = useRef<HTMLCanvasElement>(null);
  const you = useRef<HTMLDivElement>(null);
  const chip = useRef<HTMLDivElement>(null);
  const zoomBox = useRef<HTMLDivElement>(null);
  const box = useRef<HTMLElement | null>(null);
  const engine = useRef<MapEngine | null>(null);
  /** Where the keyboard was when the panel opened: it goes back there when the panel closes. */
  const opener = useRef<HTMLElement | null>(null);
  const told = useRef(scale); // the scale the map is at, as the page last heard it
  const span = useRef<Span | null>(null);
  const said = useRef("");
  const latest = useRef({ world, wide, open, onScale, onSpan });
  useEffect(() => {
    latest.current = { world, wide, open, onScale, onSpan };
  });

  /** The days in view, in words, to the page (only when the words change). */
  const sayOut = useCallback(() => {
    const s = span.current;
    if (!s) return;
    const label = spanLabel(s.a, s.b, latest.current.world.NOW);
    const key = `${label}|${s.start}|${s.end}`;
    if (key === said.current) return;
    said.current = key;
    latest.current.onSpan({ label, start: s.start, end: s.end });
  }, []);

  const openSel = useCallback((sel: Sel, row: string | null, focus: boolean) => {
    const at = document.activeElement;
    if (at instanceof HTMLElement && !box.current?.contains(at)) opener.current = at;
    setOpen({ sel, row, focus });
  }, []);
  const close = useCallback(() => {
    const inside = !!box.current?.contains(document.activeElement);
    setOpen(null);
    // The panel goes: the keyboard goes back to where it was (the map, the chip, a goal in the list).
    if (inside) (opener.current?.isConnected ? opener.current : canvas.current)?.focus({ preventScroll: true });
  }, []);
  /** The arrows: the goal (or the week) before or after the one open; with nothing open, the first goal. */
  const shiftSel = useCallback(
    (dir: -1 | 1) => {
      const { world: W, open: o } = latest.current;
      const order = goalOrder(W);
      const sel = o?.sel;
      if (!sel) {
        if (order.length) openSel({ kind: "goal", id: order[0] }, null, false);
      } else if (sel.kind === "week") {
        const a = sel.a + dir * 7;
        if (a >= weekOf(W.T0) && a <= weekOf(W.NOW)) openSel({ kind: "week", a }, null, false);
      } else {
        const next = order[order.indexOf(sel.id) + dir];
        if (next) openSel({ kind: "goal", id: next }, null, false);
      }
    },
    [openSel],
  );

  // ── the map: made once the data is there, and kept until the page goes
  useEffect(() => {
    if (!shown || !canvas.current) return;
    const e = new MapEngine(
      { canvas: canvas.current, you: you.current, parts: () => ({ chip: chip.current, zoom: zoomBox.current, panel: box.current }) },
      latest.current.world,
      told.current,
      !latest.current.wide,
      {
        card: setCard,
        open: (sel, row) => openSel(sel, row, false),
        close,
        span: (s) => {
          span.current = s;
          sayOut();
        },
        scale: (s) => {
          told.current = s;
          latest.current.onScale(s);
        },
        kb: setKb,
        step: shiftSel,
        escape: close,
      },
    );
    engine.current = e;
    return () => {
      e.destroy();
      engine.current = null;
    };
  }, [shown, openSel, close, sayOut, shiftSel]);

  useEffect(() => {
    engine.current?.setWorld(world);
    sayOut();
  }, [world, sayOut]);
  // A new language: the map's words and the bar's span in it.
  useEffect(() => {
    engine.current?.repaint();
    said.current = "";
    sayOut();
  }, [lang, sayOut]);
  useEffect(() => {
    engine.current?.setPhone(!wide);
  }, [wide]);
  // The page picked a scale (not the one the map told it after a zoom).
  useEffect(() => {
    if (scale === told.current) return;
    told.current = scale;
    if (scale) engine.current?.setScale(scale);
  }, [scale]);
  // What is open: the map makes room for it, in the same frame as the panel comes.
  const sel = open?.sel ?? null;
  useLayoutEffect(() => {
    engine.current?.setSel(sel);
  }, [sel]);

  useImperativeHandle(
    ref,
    () => ({
      shift: (dir) => engine.current?.shift(dir),
      today: () => engine.current?.today(),
      zoom: (s) => {
        told.current = s;
        engine.current?.setScale(s);
      },
    }),
    [],
  );

  // Escape closes what is open, wherever the keyboard is (the map and the panel handle it themselves first).
  const isOpen = !!sel;
  useEffect(() => {
    if (!isOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape" || e.defaultPrevented || document.querySelector("[data-floating]")) return;
      e.preventDefault();
      close();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [isOpen, close]);

  const plan = sel?.kind === "goal" ? plans.plans.get(sel.id) : undefined;
  const words = sel ? panelOf(world, sel, todayKey, plan) : null;
  // A goal that is gone (deleted elsewhere) closes its panel.
  const gone = !!sel && !words;
  useEffect(() => {
    if (gone) setOpen(null);
  }, [gone]);

  if (!shown) return <div className="rm" aria-busy="true" />;

  const W = world;
  const order = goalOrder(W);
  const at = sel?.kind === "goal" ? order.indexOf(sel.id) : -1;
  const lead = sel?.kind === "goal" ? W.by.get(sel.id) : undefined;
  const cardWords = wide && card ? cardOf(W, card.mark, todayKey) : null;
  const q = W.queue[0];

  const pickScale = (s: RoadmapScale) => {
    if (s === scale) engine.current?.setScale(s);
    else onScale(s);
  };
  const fix = (h: Hurdle) => onAdd([{ goalId: h.o.goalId, title: h.o.step, date: dayKey(Math.max(W.NOW, h.n - 7)) }]);
  const take = () => {
    if (lead?.kind !== "goal" || plan?.phase !== "offer") return;
    onAdd(plan.ideas.map((i) => ({ goalId: lead.id, title: i.title, date: i.day, minutes: i.minutes })));
    plans.drop(lead.id);
  };

  return (
    <div className="rm">
      <canvas ref={canvas} className="rm-cv" tabIndex={0} role="application" aria-label={mapLabel()} data-kb={kb} data-cur="grab" />
      <div ref={you} className="rm-you" aria-hidden="true">
        <span className="rm-dot">
          <svg viewBox="0 0 24 24">
            <path d="M20.4 12 4.8 4.6 8.7 12 4.8 19.4Z" />
          </svg>
        </span>
      </div>

      {/* The goals, for the keyboard and screen readers: on one, the map shows it as under the pointer. */}
      <ul className="sr-only">
        {W.goals.map((g) => {
          const fc = foreOf(g, W.NOW, todayKey);
          return (
            <li key={g.id}>
              <button
                type="button"
                onFocus={() => engine.current?.point(g.id)}
                onBlur={() => engine.current?.point(null)}
                onClick={() => openSel({ kind: "goal", id: g.id }, null, true)}
              >
                {`${g.goal.title}: ${fc.when} · ${fc.fore}`}
              </button>
            </li>
          );
        })}
        {W.reached.map((r) => (
          <li key={r.id}>
            <button
              type="button"
              onFocus={() => engine.current?.point(r.id)}
              onBlur={() => engine.current?.point(null)}
              onClick={() => openSel({ kind: "goal", id: r.id }, null, true)}
            >
              {`${r.goal.title}: ${tr("Reached · {date}", { date: shortDay(r.n, W.NOW) })}`}
            </button>
          </li>
        ))}
        <li>
          <button type="button" onClick={() => openSel({ kind: "week", a: weekOf(W.NOW) }, null, true)}>
            {tr("What got done this week")}
          </button>
        </li>
      </ul>

      <NextStep
        ref={chip}
        W={W}
        hidden={!wide && !!words}
        onTick={onTick}
        onOpen={() => {
          const id = q?.goal.id ?? W.goals[0]?.id;
          if (id) openSel({ kind: "goal", id }, q ? `s:${q.step.key}` : null, true);
          else onGoals();
        }}
      />

      <div ref={zoomBox} className="rm-zoom">
        <SegmentedControl
          label={tr("Zoom")}
          value={scale}
          onChange={pickScale}
          options={[
            { value: "week", label: tr("Week") },
            { value: "month", label: tr("Month") },
            { value: "year", label: tr("Year") },
          ]}
        />
      </div>

      {card && cardWords && <HoverCard card={card} words={cardWords} />}

      {sel && words && (
        <Panel
          key={selKey(sel)}
          box={box}
          words={words}
          sheet={!wide}
          row={open?.row ?? null}
          focus={!!open?.focus}
          plan={plan}
          ai={ai}
          prevOff={sel.kind === "week" ? sel.a - 7 < weekOf(W.T0) : at <= 0}
          nextOff={sel.kind === "week" ? sel.a + 7 > weekOf(W.NOW) : at < 0 || at >= order.length - 1}
          onPrev={() => shiftSel(-1)}
          onNext={() => shiftSel(1)}
          onClose={close}
          onPlan={() => {
            if (lead?.kind === "goal") void plans.ask(lead);
          }}
          onTake={take}
          onSkip={() => sel.kind === "goal" && plans.drop(sel.id)}
          onFix={fix}
          onRemove={onRemoveObstacle}
        />
      )}
    </div>
  );
}

/** The card beside what is pointed at: kept inside the map, top and bottom. */
function HoverCard({ card, words }: { card: Card; words: CardWords }) {
  const el = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const c = el.current;
    const host = c?.parentElement;
    if (!c || !host) return;
    const y = Math.round(Math.max(12, Math.min(card.y, host.clientHeight - c.offsetHeight - 16)));
    c.style.transform = `translate(${card.side === "left" ? `calc(${card.x}px - 100%)` : `${card.x}px`}, ${y}px)`;
  }, [card, words]);
  return (
    <div ref={el} className="rm-card" aria-hidden="true">
      <p className="rm-over">{words.over}</p>
      <p className="rm-title">{words.title}</p>
      {words.fc && (
        <p className="rm-fc" data-late={words.fc.late}>
          <span>{words.fc.when} · </span>
          <b>{words.fc.fore}</b>
        </p>
      )}
      {words.sum && <p className="rm-sum">{words.sum}</p>}
      {words.rows.length > 0 && (
        <ul className="rm-list">
          {words.rows.map((r, i) => (
            <li key={i} className="rm-row" data-k={r.k}>
              <span className="rm-row-i" />
              <span className="rm-row-t">{r.t}</span>
              {r.n && <span className="rm-row-n">{r.n}</span>}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
