"use client";

/*
 * The panel beside the map: everything about the goal that was clicked, a goal reached, or a week behind you. On a
 * computer it stands at the right behind a hairline and the map makes room for it; on a phone it is a sheet from below,
 * and the map stays over it. A goal is planned right here: a ring ticks its step, a day is a button that changes it,
 * Claude's steps are asked for and taken, what is in the way gets a step of its own.
 */
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { formatLong } from "@/lib/dates";
import { num, rich, tr, trn } from "@/lib/i18n";
import type { Goal, Obstacle, Task } from "@/lib/types";
import { DueCalendar } from "../goals/DueCalendar";
import { dueLong } from "../goals/words";
import { PlusIcon, XIcon } from "../icons";
import { exitCopy } from "../motion";
import { barCircle, Stepper } from "../Toolbar";
import { Button, Modal, Popover } from "../ui";
import type { RingKind } from "./bits";
import type { MapStep } from "./RoadmapView";
import type { Plan } from "./usePlans";
import { reachedFacts, type Week } from "./cast";
import { farOf, forecast, fullDay, lineDay, planWords, shortDay, stretchToPlan, weekDays, weekWords } from "./words";
import { dayDate, dayKey, dayNum, weekOf, type Ahead, type Hurdle, type Line, type Reached, type Step, type World } from "./world";

export type GoalMove = { reached: boolean } | { due: string; dueKind: "day" };
/** What a step being written says so far, and its day. */
export type Draft = { text: string; day: number };
export type PanelActions = {
  onTick: (t: Task) => void;
  onTask: (t: Task) => void;
  onMove: (list: Task[], date: string) => void;
  onAdd: (steps: MapStep[]) => void;
  onChange: (goal: Goal, change: GoalMove) => void;
  /** The goal's own sheet, in Goals. */
  onGoal: (id: string) => void;
  onRemoveObstacle: (o: Obstacle) => void;
  /** Steps for the nearest days with nothing planned: ask for them, take the ones on offer, wave them away. */
  onPlan: (g: Ahead) => void;
  onTake: (g: Ahead) => void;
  onDrop: (g: Ahead) => void;
  /** The week in the calendar. */
  onOpenWeek: (first: number) => void;
};

/** Steps done, until all of them are asked for. */
const DONE = 6;
/** The step round an obstacle comes a week before it. */
const fixDay = (h: Hurdle, NOW: number) => dayKey(Math.max(NOW, h.n - 7));

/** A day being picked: for a step, for the goal, or for the step being written. */
type Pick = { el: HTMLElement; at: DOMRect; value: string | null; onPick: (day: string) => void };

export type PanelProps = {
  W: World;
  /** The goal, or the week. */
  line: Line | null;
  week: Week | null;
  /** What was clicked on the map: the list opens at it. */
  at: string | null;
  /** A sheet from below (phones): how high, and how high once pulled up. */
  sheet: { half: number; full: number } | null;
  todayKey: string;
  ai: boolean;
  asked: Plan | undefined;
  writing: boolean;
  onWriting: (on: boolean) => void;
  /** What was being written for this goal when it was left. */
  draft: Draft | undefined;
  onDraft: (d: Draft | null) => void;
  /** To the one after it (1) or before it (-1); whether there is one. */
  onStep: (dir: 1 | -1) => void;
  after: boolean;
  before: boolean;
  onClose: () => void;
  /** Pointed at in the list: the same thing on the map. */
  onPoint: (key: string | null) => void;
  act: PanelActions;
};

export function Panel(props: PanelProps) {
  const { W, line, week, at, sheet, todayKey, onStep, after, before, onClose } = props;
  const { NOW } = W;
  const box = useRef<HTMLElement>(null);
  const name = useRef<HTMLHeadingElement>(null);
  const [pick, setPick] = useState<Pick | null>(null);
  const [tall, setTall] = useState(false);

  // Leaving, it goes where it came from.
  useLayoutEffect(() => {
    const el = box.current;
    return () => exitCopy(el, el?.dataset.sheet ? "down" : "fade");
  }, []);

  // Opened, it is read from its name on (and Tab goes on from there), unless a step is being written.
  const id = line?.id ?? (week ? String(week.first) : "");
  const written = useRef(props.writing ? id : null);
  useEffect(() => {
    if (written.current === id) return;
    written.current = null;
    const a = document.activeElement;
    if (!a || a === document.body || a.closest(".rd")) name.current?.focus({ preventScroll: true });
  }, [id]);
  // What had the focus may go with its line (ticked, moved, answered): the name takes it.
  const held = useRef<Element | null>(null);
  useLayoutEffect(() => {
    if (document.activeElement === document.body && held.current && !held.current.isConnected) {
      held.current = null;
      name.current?.focus({ preventScroll: true });
    }
  });

  // The list opens at what was clicked.
  const list = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const row = at && list.current?.querySelector<HTMLElement>(`[data-row="${CSS.escape(at)}"]`);
    if (!list.current) return;
    if (!row) return void (list.current.scrollTop = 0);
    const [a, b] = [row.getBoundingClientRect(), list.current.getBoundingClientRect()];
    if (a.top < b.top + 40 || a.bottom > b.bottom - 16) list.current.scrollTop += a.top - b.top - 72;
  }, [at, id]);

  // A sheet's top follows a finger: up, it opens taller; far enough down, it closes.
  const [pull, setPull] = useState<number | null>(null);
  const grab = useRef<number | null>(null);
  const drag = sheet && {
    onPointerDown: (e: React.PointerEvent) => {
      if ((e.target as Element).closest("button")) return;
      grab.current = e.clientY;
      e.currentTarget.setPointerCapture(e.pointerId);
    },
    onPointerMove: (e: React.PointerEvent) => grab.current !== null && setPull(e.clientY - grab.current),
    onPointerUp: () => {
      const by = pull ?? 0;
      grab.current = null;
      setPull(null);
      if (by < -40) setTall(true);
      else if (by > 70) {
        if (tall && by < 260) setTall(false);
        else onClose();
      }
    },
    onPointerCancel: () => {
      grab.current = null;
      setPull(null);
    },
  };
  const high = sheet && (tall ? sheet.full : sheet.half);

  const over = week ? weekOver(week, NOW) : line?.kind === "goal" ? tr("Goal {i} of {n}", { i: num(W.goals.indexOf(line) + 1), n: num(W.goals.length) }) : tr("Goal reached");
  const title = week ? weekWords(week.first, NOW) : (line?.goal.title ?? "");
  const pickDay = (el: HTMLElement, value: string | null, onPick: Pick["onPick"]) => setPick({ el, at: el.getBoundingClientRect(), value, onPick });

  return (
    <section
      ref={box}
      className={sheet ? "rd-panel rd-sheet" : "rd-panel rd-side"}
      data-sheet={sheet ? "" : undefined}
      data-foot={sheet ? "" : undefined}
      data-held={pull !== null || undefined}
      style={sheet ? { height: Math.max(high!, high! - (pull ?? 0)), transform: pull && pull > 0 ? `translateY(${pull}px)` : undefined } : undefined}
      aria-label={title}
      onFocus={(e) => (held.current = e.target)}
      onBlur={() => (held.current = null)}
    >
      <header className="rd-head" {...drag}>
        {sheet && <i className="rd-grab" aria-hidden="true" />}
        <div className="rd-head-bar">
          <p>{over}</p>
          <Stepper
            upright
            prevLabel={week ? tr("Previous week") : tr("Previous goal")}
            nextLabel={week ? tr("Next week") : tr("Next goal")}
            onPrev={() => onStep(-1)}
            onNext={() => onStep(1)}
            prevDisabled={!before}
            nextDisabled={!after}
          />
          <button type="button" aria-label={tr("Close")} data-tip={sheet ? undefined : `${tr("Close")} (Esc)`} onClick={onClose} className={barCircle}>
            <XIcon size={15} />
          </button>
        </div>
        <h2 ref={name} tabIndex={-1} className="rd-title">
          {line ? (
            <button type="button" className="rd-link" data-tip={tr("Open in Goals")} onClick={() => props.act.onGoal(line.id)}>
              {title}
            </button>
          ) : (
            title
          )}
        </h2>
        {line?.kind === "goal" && <GoalHead g={line} NOW={NOW} todayKey={todayKey} onDay={pickDay} act={props.act} />}
        {line?.kind === "reached" && (
          <>
            <p className="rd-sum">{[tr("Reached · {date}", { date: shortDay(line.n, NOW) }), reachedFacts(line)].filter(Boolean).join(" · ")}</p>
            <Note text={line.goal.description} />
          </>
        )}
        {week && <p className="rd-sum">{week.tasks.length ? [trn(week.tasks.length, "{n} task done", "{n} tasks done"), week.steps ? trn(week.steps, "{n} step toward goals", "{n} steps toward goals") : ""].filter(Boolean).join(" · ") : tr("Nothing done")}</p>}
        {line && <Strip l={line} NOW={NOW} />}
      </header>
      <div ref={list} className="rd-list" onPointerLeave={() => props.onPoint(null)}>
        {line?.kind === "goal" && <GoalList key={line.id} {...props} g={line} onDay={pickDay} picking={!!pick} />}
        {line?.kind === "reached" && <DoneList key={line.id} {...props} l={line} most={20} />}
        {week && <WeekList {...props} week={week} />}
      </div>
      {pick && (
        <DayPicker
          pick={pick}
          sheet={!!sheet}
          today={todayKey}
          onClose={() => {
            setPick(null);
            if (pick.el.isConnected) pick.el.focus({ preventScroll: true });
          }}
        />
      )}
    </section>
  );
}

/** Its days, unless they are its name already. */
const weekOver = (w: Week, NOW: number) => (weekWords(w.first, NOW) === weekDays(w.first, NOW) ? tr("Week") : weekDays(w.first, NOW));

type OnDay = (el: HTMLElement, value: string | null, onPick: (day: string) => void) => void;

/** When it is due and how far that is; when it is likely to be reached; what it is for. */
function GoalHead({ g, NOW, todayKey, onDay, act }: { g: Ahead; NOW: number; todayKey: string; onDay: OnDay; act: PanelActions }) {
  const far = g.due === null ? "" : farOf(g, NOW).text;
  const due = g.due === null ? tr("No date") : dueLong(g.goal, todayKey);
  const facts = [forecast(g, NOW), g.count > 0 && trn(g.count, "{n} step done", "{n} steps done")].filter(Boolean).join(" · ");
  // Once there is nothing left to do, or its date has come: it is reached, or it needs another date.
  const passed = g.due !== null && g.due < NOW;
  const come = passed || g.due === NOW;
  const acts = come || (g.count > 0 && !g.ahead.length && !g.missed.length);
  const change = (e: React.MouseEvent<HTMLElement>) =>
    onDay(e.currentTarget, g.goal.due, (day) => (day !== g.goal.due || g.goal.dueKind !== "day") && act.onChange(g.goal, { due: day, dueKind: "day" }));
  return (
    <>
      <p className="rd-sum">
        <button type="button" className="rd-link" data-tip={tr("Change the date")} aria-label={`${tr("Change the date")}: ${due}`} onClick={change}>
          {due}
        </button>
        {far && ` · ${far}`}
      </p>
      {facts && <p className="rd-facts">{facts}</p>}
      <Note text={g.goal.description} />
      {acts && (
        <div className="rd-acts">
          <Button variant={come ? "primary" : "secondary"} className="rd-pill" onClick={() => act.onChange(g.goal, { reached: true })}>
            {tr("Mark as reached")}
          </Button>
          {passed && (
            <Button className="rd-pill" onClick={change}>
              {tr("Change the date")}
            </Button>
          )}
        </div>
      )}
    </>
  );
}

const Note = ({ text }: { text: string }) => (text.trim() ? <p className="rd-note">{text.trim()}</p> : null);

/** The goal week by week, from the first step (or the day it was set) to its end: done in ink, planned in gray, dots where nothing is. */
function Strip({ l, NOW }: { l: Line; NOW: number }) {
  const made = dayNum(l.goal.createdAt.slice(0, 10));
  const start = weekOf(Math.min(NOW, l.done[0]?.n ?? made, made));
  const end = l.kind === "reached" ? l.n : (l.eta ?? Math.max(NOW + 27, l.ahead.at(-1)?.n ?? 0));
  // So many bars at the most: on a long way each is a few weeks.
  const weeks = Math.floor((end - start) / 7) + 1;
  const each = 7 * Math.ceil(weeks / 44);
  if (weeks < 2) return null;
  const count = (list: Step[], a: number) => list.filter((s) => s.n >= a && s.n < a + each).length;
  const bars = Array.from({ length: Math.ceil((end - start + 1) / each) }, (_, i) => {
    const a = start + i * each;
    return { a, done: count(l.done, a), plan: l.kind === "goal" ? count(l.ahead, a) : 0 };
  });
  const most = Math.max(3, ...bars.map((b) => b.done + b.plan));
  const high = (n: number) => Math.round(6 + (Math.min(n, most) / most) * 20);
  return (
    <div className="rd-strip" aria-hidden="true">
      <div className="rd-bars">
        {bars.map((b) => (
          <span key={b.a}>
            {b.plan > 0 && <i className="rd-plan" style={{ height: high(b.plan) }} />}
            {b.done > 0 && <i className="rd-did" style={{ height: high(b.done) }} />}
            {!b.plan && !b.done && <i className="rd-none" />}
          </span>
        ))}
      </div>
      <p>
        <span>{shortDay(Math.max(start, Math.min(l.done[0]?.n ?? made, made)), NOW)}</span>
        <span>{l.kind === "goal" && l.due === null ? tr("No date") : shortDay(end, NOW)}</span>
      </p>
    </div>
  );
}

function Tick({ kind, label, onClick }: { kind: RingKind; label: string; onClick: () => void }) {
  return (
    <button type="button" role="checkbox" aria-checked={kind === "done"} aria-label={label} className="rd-tick" data-kind={kind} onClick={onClick}>
      <i>
        <svg width="10" height="10" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M3.4 8.4 6.6 11.5 12.6 5" />
        </svg>
      </i>
    </button>
  );
}

const Head = ({ children, more }: { children: React.ReactNode; more?: React.ReactNode }) => (
  <h3 className="rd-part">
    <span>{children}</span>
    {more}
  </h3>
);

type RowProps = { s: Step; at: string | null; NOW: number; onPoint: (key: string | null) => void; onDay?: OnDay; act: PanelActions };
/** A step: its ring, its words (they open it in its day), its day. */
function StepRow({ s, at, NOW, onPoint, onDay, act }: RowProps) {
  const t = s.task!;
  const kind = s.done ? "done" : s.n < NOW ? "late" : "tick";
  return (
    <li className="rd-li" data-row={s.key} data-on={at === s.key || undefined} data-kind={kind} onPointerEnter={(e) => e.pointerType !== "touch" && onPoint(s.key)}>
      <Tick kind={kind} label={s.title} onClick={() => act.onTick(t)} />
      <button type="button" className="rd-li-t" onClick={() => act.onTask(t)}>
        {s.title || tr("Untitled")}
      </button>
      {onDay && !s.done ? (
        <button
          type="button"
          className="rd-li-d"
          data-tip={tr("Change the day")}
          aria-label={tr("Change the day: {day}", { day: fullDay(s.n, NOW) })}
          onClick={(e) => onDay(e.currentTarget, t.date, (day) => day !== t.date && act.onMove([t], day))}
        >
          {lineDay(s.n, NOW)}
        </button>
      ) : (
        <span className="rd-li-d">{lineDay(s.n, NOW)}</span>
      )}
    </li>
  );
}

function GoalList(props: PanelProps & { g: Ahead; onDay: OnDay; picking: boolean }) {
  const { g, W, at, ai, asked, writing, onWriting, draft, onDraft, onDay, picking, onPoint, act } = props;
  const { NOW } = W;
  const row = { at, NOW, onPoint, onDay, act };
  // Ahead, by its days: the steps, and what stands in the way between them.
  const list = [...g.ahead.map((s) => ({ n: s.n, s, h: null })), ...g.hurdles.map((h) => ({ n: h.n - 0.1, s: null, h }))].sort((p, q) => p.n - q.n);
  return (
    <>
      <Gap g={g} NOW={NOW} ai={ai} asked={asked} act={act} />
      <Head>{tr("Ahead")}</Head>
      <ul>
        {list.map(({ s, h }) => (s ? <StepRow key={s.key} s={s} {...row} /> : h && <InTheWay key={h.id} h={h} g={g} {...row} />))}
        <li className="rd-li rd-li-new">
          {writing ? (
            <Writer
              NOW={NOW}
              picking={picking}
              draft={draft}
              onDraft={onDraft}
              onDay={onDay}
              onAdd={(title, date) => act.onAdd([{ goalId: g.id, title, date }])}
              onClose={() => onWriting(false)}
            />
          ) : (
            <button type="button" className="rd-new" onClick={() => onWriting(true)}>
              <span>
                <PlusIcon size={14} />
              </span>
              {tr("Add a step")}
            </button>
          )}
        </li>
      </ul>
      {g.missed.length > 0 && (
        <>
          <Head
            more={
              <button
                type="button"
                className="rd-link"
                onClick={() =>
                  act.onMove(
                    g.missed.map((s) => s.task!),
                    dayKey(NOW),
                  )
                }
              >
                {tr("Move to today|short")}
              </button>
            }
          >
            {tr("Left behind")}
          </Head>
          <ul>
            {g.missed.map((s) => (
              <StepRow key={s.key} s={s} {...row} />
            ))}
          </ul>
        </>
      )}
      <DoneList {...props} l={g} most={DONE} />
    </>
  );
}

/** The days with nothing planned, and Claude's steps for them: asked for, on offer, taken or waved away. */
function Gap({ g, NOW, ai, asked, act }: { g: Ahead; NOW: number; ai: boolean; asked: Plan | undefined; act: PanelActions }) {
  const words = planWords(g, NOW);
  const thinking = asked?.phase === "think";
  const problem = asked?.phase === "error" ? asked.problem : null;
  if (g.ideas.length)
    return (
      <div className="rd-gap">
        <p>
          <b>{tr("Claude suggests")}</b>
        </p>
        <ul>
          {g.ideas.map((s) => (
            <li key={s.key} className="rd-li" data-kind="idea">
              <span className="rd-tick" data-kind="idea" aria-hidden="true">
                <i />
              </span>
              <span className="rd-li-t">{s.title}</span>
              <span className="rd-li-d">{lineDay(s.n, NOW)}</span>
            </li>
          ))}
        </ul>
        <div className="rd-acts">
          <Button variant="primary" className="rd-pill" onClick={() => act.onTake(g)}>
            {trn(g.ideas.length, "Add {n} step", "Add {n} steps")}
          </Button>
          <Button className="rd-pill" onClick={() => act.onDrop(g)}>
            {tr("Not now")}
          </Button>
        </div>
      </div>
    );
  if (!g.empty.length || !words) return null;
  const spent = asked?.phase === "error" && !!asked.spent;
  // (With no date there is no rush: only when the next weeks are open is there something to plan.)
  const can = ai && !spent && !!stretchToPlan(g, NOW);
  return (
    <div className="rd-gap">
      <p role="status">{thinking ? tr("Looking at your weeks…") : problem ? tr(problem) : words}</p>
      {can && (
        <Button variant="primary" className="rd-pill" disabled={thinking} onClick={() => act.onPlan(g)}>
          {problem ? tr("Try again") : tr("Plan next steps")}
        </Button>
      )}
    </div>
  );
}

/** Something in the way: what and when, why, and the step round it. */
function InTheWay({ h, g, at, NOW, onPoint, act }: { h: Hurdle; g: Ahead } & Omit<RowProps, "s">) {
  const { o } = h;
  return (
    <li className="rd-li rd-li-way" data-row={h.id} data-on={at === h.id || undefined} onPointerEnter={(e) => e.pointerType !== "touch" && onPoint(h.fix ? null : h.id)}>
      <svg width="16" height="20" viewBox="-8 -10 16 20" aria-hidden="true">
        <path d="M0-5.8 5.8 0 0 5.8-5.8 0Z" fill="none" stroke={h.fix ? "var(--ink-4)" : "var(--ink)"} strokeWidth="1.6" strokeLinejoin="round" />
      </svg>
      <div>
        <p className="rd-way-t">
          <span>{o.title}</span>
          <span className="rd-li-d">{shortDay(h.n, NOW)}</span>
        </p>
        <p>{o.why}</p>
        {h.fix ? (
          <p>{rich("{step} is planned for it", { step: <b>{h.fix.title}</b> })}</p>
        ) : (
          <>
            {o.step && <p>{rich("Claude suggests: {step}", { step: <b>{o.step}</b> })}</p>}
            <div className="rd-acts">
              {o.step && (
                <Button className="rd-pill" onClick={() => act.onAdd([{ goalId: g.id, title: o.step, date: fixDay(h, NOW) }])}>
                  {tr("Add step")}
                </Button>
              )}
              <button type="button" className="rd-link" onClick={() => act.onRemoveObstacle(o)}>
                {tr("Not an obstacle")}
              </button>
            </div>
          </>
        )}
      </div>
    </li>
  );
}

/** What got done for a goal, the latest first: a few, then all of it. */
function DoneList({ W, l, most, at, onPoint, act }: PanelProps & { l: Ahead | Reached; most: number }) {
  const [all, setAll] = useState(false);
  const done = [...l.done].reverse();
  const deep = at ? done.findIndex((s) => s.key === at) : -1;
  const shown = all ? done : done.slice(0, Math.max(most, deep + 1));
  if (!done.length) return l.kind === "reached" ? <p className="rd-none-yet">{tr("No steps were tied to it.")}</p> : null;
  return (
    <>
      <Head more={<span>{num(l.count)}</span>}>{tr("Done")}</Head>
      <ul>
        {shown.map((s) => (
          <StepRow key={s.key} s={s} at={at} NOW={W.NOW} onPoint={onPoint} act={act} />
        ))}
      </ul>
      {shown.length < done.length && (
        <button type="button" className="rd-more" onClick={() => setAll(true)}>
          {tr("Show {n} more", { n: done.length - shown.length })}
        </button>
      )}
    </>
  );
}

/** A week behind you, day by day. */
function WeekList({ W, week, act }: PanelProps & { week: Week }) {
  const days = new Map<number, Task[]>();
  for (let n = Math.min(week.first + 6, W.NOW); n >= week.first; n--) {
    const list = W.doneOn(n);
    if (list.length) days.set(n, list);
  }
  return (
    <>
      {!days.size && <p className="rd-none-yet">{week.first === weekOf(W.NOW) ? tr("Nothing done yet this week.") : tr("Nothing was done that week.")}</p>}
      {[...days].map(([n, list]) => (
        <div key={n}>
          <Head>{n === W.NOW ? tr("Today") : formatLong(dayDate(n))}</Head>
          <ul>
            {list.map((t) => (
              <li key={t.id} className="rd-li" data-kind="done">
                <Tick kind="done" label={t.title} onClick={() => act.onTick(t)} />
                <button type="button" className="rd-li-t" onClick={() => act.onTask(t)}>
                  {t.title || tr("Untitled")}
                </button>
              </li>
            ))}
          </ul>
        </div>
      ))}
      <button type="button" className="rd-more" onClick={() => act.onOpenWeek(week.first)}>
        {tr("Open in Tasks")}
      </button>
    </>
  );
}

/** A step of one's own: its words and its day (today unless another is picked). Enter adds it, and the line waits for the
 *  next one. What is written stays with the goal until it is added, or put away with Esc. */
function Writer({
  NOW,
  picking,
  draft,
  onDraft,
  onDay,
  onAdd,
  onClose,
}: {
  NOW: number;
  picking: boolean;
  draft: Draft | undefined;
  onDraft: (d: Draft | null) => void;
  onDay: OnDay;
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
  const leave = useCallback(() => {
    if (pressed.current) window.addEventListener("mouseup", () => setTimeout(onClose), { once: true });
    else onClose();
  }, [onClose]);
  const at = Math.max(day, NOW);
  return (
    <form
      ref={form}
      className="rd-write"
      onSubmit={(e) => {
        e.preventDefault();
        const title = text.trim();
        if (!title) return;
        onAdd(title, dayKey(at));
        change({ text: "" });
        field.current?.focus();
      }}
      onKeyDown={(e) => {
        // Only the line goes: the panel stays open.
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
      <div className="rd-acts">
        <Button
          className="rd-pill"
          aria-label={tr("Change the day: {day}", { day: fullDay(at, NOW) })}
          onMouseDown={(e) => e.preventDefault()}
          onClick={(e) => onDay(e.currentTarget, dayKey(at), (d) => change({ day: dayNum(d) }))}
        >
          {lineDay(at, NOW)}
        </Button>
        <Button type="submit" variant="primary" className="rd-pill" disabled={!text.trim()} onMouseDown={(e) => e.preventDefault()}>
          {tr("Add")}
        </Button>
      </div>
    </form>
  );
}

function DayPicker({ pick, sheet, today, onClose }: { pick: Pick; sheet: boolean; today: string; onClose: () => void }) {
  const month = (
    <DueCalendar
      value={pick.value && pick.value >= today ? pick.value : null}
      todayKey={today}
      around={today}
      large={sheet}
      plain
      onPick={(day) => {
        pick.onPick(day);
        onClose();
      }}
    />
  );
  return sheet ? (
    <Modal label={tr("Pick a day")} sheet onClose={onClose} className="max-w-[400px] p-3">
      {/* (The app's toasts make way for it.) */}
      <div data-foot="">{month}</div>
    </Modal>
  ) : (
    <Popover anchor={pick.at} trigger={pick.el} label={tr("Pick a day")} align="end" onClose={onClose} className="w-[272px] p-3">
      {month}
    </Popover>
  );
}
