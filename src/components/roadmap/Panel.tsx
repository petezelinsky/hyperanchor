"use client";

/*
 * The panel beside the map: everything about the goal that was clicked, a goal reached, or a week behind you. On a
 * computer it stands at the right behind a hairline, as wide as its edge is pulled, and the map makes room for it; on a
 * phone it is a sheet from below, and the map stays over it. A goal is planned right here, without leaving the map: the
 * next step first, then what was left behind, what is in the way, the steps after it; a new one is always one line away.
 */
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { formatLong } from "@/lib/dates";
import { num, rich, tr, trn } from "@/lib/i18n";
import type { Goal, Obstacle, Task } from "@/lib/types";
import { DueCalendar } from "../goals/DueCalendar";
import { dueLong } from "../goals/words";
import { ArrowUpIcon, CalendarIcon, ChevronDown, OpenIcon, PlusIcon, XIcon } from "../icons";
import { exitCopy } from "../motion";
import { barCircle, Stepper } from "../Toolbar";
import { Button, Modal, Popover } from "../ui";
import { Diamond } from "./bits";
import { reachedFacts, type Week } from "./cast";
import { between } from "./road";
import type { MapStep } from "./RoadmapView";
import { Head, Lines, StepRow, useInSight, type OnDay, type RowContext } from "./Rows";
import type { Hurdle } from "./snags";
import type { Plan } from "./usePlans";
import { farOf, forecast, fullDay, lineDay, midDay, planWords, remedyWords, shortDay, snagWords, stretchToPlan, weekDays, weekWords } from "./words";
import { dayDate, dayKey, dayNum, weekOf, type Ahead, type Line, type Step, type World } from "./world";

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

/** A day being picked: for a step, for the goal, or for the step being written. */
type Pick = { el: HTMLElement; at: DOMRect; value: string | null; onPick: (day: string) => void };
/** How wide it is, and may be; `done`: it was let go there. */
export type PanelSize = { width: number; least: number; most: number; onSize: (w: number, done?: boolean) => void; onReset: () => void };

export type PanelProps = {
  W: World;
  /** The goal, or the week. */
  line: Line | null;
  week: Week | null;
  /** What was clicked on the map: the list opens at it. */
  at: string | null;
  /** What is pointed at on the map: the same line here. */
  lit: string | null;
  /** A sheet from below (phones): how high, and how high once pulled up. */
  sheet: { half: number; full: number } | null;
  size: PanelSize;
  todayKey: string;
  ai: boolean;
  asked: Plan | undefined;
  /** A step is to be written now: its line takes the keyboard. */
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
  const { W, line, week, at, lit, sheet, size, todayKey, onStep, after, before, onClose, onPoint, act } = props;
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

  // The line open in the list: the one clicked on the map, then whichever is clicked here.
  const [open, setOpen] = useState<{ of: string; at: string | null; key: string | null }>({ of: id, at, key: at });
  if (open.of !== id || open.at !== at) setOpen({ of: id, at, key: at });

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
  const pickDay: OnDay = (el, value, onPick) => setPick({ el, at: el.getBoundingClientRect(), value, onPick });
  const row: RowContext = { NOW, lit, open: open.key, onOpen: (key) => setOpen((was) => ({ ...was, key })), onPoint, onDay: pickDay, onTick: act.onTick, onMove: act.onMove, onTask: act.onTask };

  return (
    <section
      ref={box}
      className={sheet ? "rd-panel rd-sheet" : "rd-panel rd-side"}
      data-sheet={sheet ? "" : undefined}
      data-foot={sheet ? "" : undefined}
      data-tall={tall || undefined}
      data-held={pull !== null || undefined}
      style={sheet ? { height: Math.max(high!, high! - (pull ?? 0)), transform: pull && pull > 0 ? `translateY(${pull}px)` : undefined } : undefined}
      aria-label={title}
      onFocus={(e) => (held.current = e.target)}
      onBlur={() => (held.current = null)}
    >
      {!sheet && <Edge {...size} />}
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
          {line && (
            <button type="button" aria-label={tr("Open in Goals")} data-tip={sheet ? undefined : tr("Open in Goals")} onClick={() => act.onGoal(line.id)} className={barCircle}>
              <OpenIcon size={15} />
            </button>
          )}
          <button type="button" aria-label={tr("Close")} data-tip={sheet ? undefined : `${tr("Close")} (Esc)`} onClick={onClose} className={barCircle}>
            <XIcon size={15} />
          </button>
        </div>
        <div key={id} className="rd-in">
          <h2 ref={name} tabIndex={-1} className="rd-title">
            {title}
          </h2>
          {line?.kind === "goal" && <GoalHead g={line} NOW={NOW} todayKey={todayKey} onDay={pickDay} act={act} />}
          {line?.kind === "reached" && (
            <>
              <p className="rd-sum">{[tr("Reached · {date}", { date: shortDay(line.n, NOW) }), reachedFacts(line)].filter(Boolean).join(" · ")}</p>
              <Note text={line.goal.description} />
            </>
          )}
          {week && <p className="rd-sum">{week.tasks.length ? [trn(week.tasks.length, "{n} task done", "{n} tasks done"), week.steps ? trn(week.steps, "{n} step toward goals", "{n} steps toward goals") : ""].filter(Boolean).join(" · ") : tr("Nothing done")}</p>}
        </div>
      </header>
      <div ref={list} className="rd-list" onPointerLeave={() => onPoint(null)}>
        <div key={id} className="rd-in">
          {line?.kind === "goal" && <GoalList {...props} g={line} c={row} />}
          {line?.kind === "reached" && <ReachedList {...props} done={line.done} c={row} />}
          {week && <WeekList {...props} week={week} c={row} />}
        </div>
      </div>
      {line?.kind === "goal" && (
        <Writer
          key={line.id}
          NOW={NOW}
          picking={!!pick}
          now={props.writing}
          onNow={() => props.onWriting(false)}
          draft={props.draft}
          onDraft={props.onDraft}
          onDay={pickDay}
          onAdd={(title, date) => act.onAdd([{ goalId: line.id, title, date }])}
        />
      )}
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

/** The panel's edge, to pull it wider or narrower (the arrow keys do it as well; a double click puts it back). */
function Edge({ width, least, most, onSize, onReset }: PanelSize) {
  const from = useRef<{ x: number; w: number; to: number } | null>(null);
  const [held, setHeld] = useState(false);
  const fit = (w: number) => between(w, least, most);
  const drop = () => {
    const f = from.current;
    from.current = null;
    setHeld(false);
    if (f && f.to !== f.w) onSize(f.to, true);
  };
  return (
    <div
      role="separator"
      aria-orientation="vertical"
      aria-label={tr("Panel width")}
      aria-valuenow={width}
      aria-valuemin={least}
      aria-valuemax={most}
      tabIndex={0}
      className="rd-edge"
      data-held={held || undefined}
      data-again=""
      onPointerDown={(e) => {
        if (e.button) return;
        e.preventDefault();
        e.currentTarget.setPointerCapture(e.pointerId);
        from.current = { x: e.clientX, w: width, to: width };
        setHeld(true);
      }}
      onPointerMove={(e) => {
        const f = from.current;
        if (!f) return;
        const to = fit(f.w + f.x - e.clientX);
        if (to === f.to) return;
        f.to = to;
        onSize(to);
      }}
      onPointerUp={drop}
      onPointerCancel={drop}
      onDoubleClick={onReset}
      onKeyDown={(e) => {
        const to = e.key === "ArrowLeft" ? width + 24 : e.key === "ArrowRight" ? width - 24 : e.key === "Home" ? least : e.key === "End" ? most : null;
        if (to === null) return;
        e.preventDefault();
        onSize(fit(to), true);
      }}
    />
  );
}

/** When it is due and how far that is; how much of it is done, and when it is likely to be reached; what it is for. */
function GoalHead({ g, NOW, todayKey, onDay, act }: { g: Ahead; NOW: number; todayKey: string; onDay: OnDay; act: PanelActions }) {
  const far = g.due === null ? "" : farOf(g, NOW).text;
  const due = g.due === null ? tr("No date") : dueLong(g.goal, todayKey);
  const total = g.count + g.ahead.length + g.missed.length;
  // Once there is nothing left to do, or its date has come: it is reached, or it needs another date.
  const passed = g.due !== null && g.due < NOW;
  const come = passed || g.due === NOW;
  const acts = come || (g.count > 0 && !g.ahead.length && !g.missed.length);
  const change = (e: React.MouseEvent<HTMLElement>) =>
    onDay(e.currentTarget, g.goal.due, (day) => (day !== g.goal.due || g.goal.dueKind !== "day") && act.onChange(g.goal, { due: day, dueKind: "day" }));
  return (
    <>
      <p className="rd-sum">
        <button type="button" className="rd-chip" data-tip={tr("Change the date")} aria-label={`${tr("Change the date")}: ${due}`} onClick={change}>
          <CalendarIcon size={14} />
          {due}
        </button>
        {far && <span>{far}</span>}
      </p>
      {total > 0 && (
        <div className="rd-prog">
          <i aria-hidden="true">
            <b style={{ transform: `scaleX(${g.count / total})` }} />
          </i>
          <p>
            <span>{trn(total, "{done} of {n} step done", "{done} of {n} steps done", { done: num(g.count) })}</span>
            <span>{forecast(g, NOW)}</span>
          </p>
        </div>
      )}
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

type ListProps = PanelProps & { c: RowContext };

function GoalList(props: ListProps & { g: Ahead }) {
  const { g, W, at, ai, asked, act, c } = props;
  const { NOW } = W;
  const [next, ...later] = g.ahead;
  const past = useMemo(() => [...g.done].reverse(), [g.done]);
  const snags = g.hurdles;
  // What is open in it: the steps done, where one of them was clicked on the map; and of what is in the way the one that
  // was, else the nearest (null: none, it was closed).
  const from = (was: boolean) => ({ at, done: was || past.some((s) => s.key === at), snag: snags.some((h) => h.id === at) ? at : undefined });
  const [folds, setFolds] = useState<{ at: string | null; done: boolean; snag: string | null | undefined }>(() => from(false));
  if (folds.at !== at) setFolds(from(folds.done));
  const { done } = folds;
  const snag = folds.snag === undefined ? (snags.find((h) => !h.fix)?.id ?? null) : folds.snag;
  const [most, setMost] = useState(DONE);
  const shown = done ? past.slice(0, Math.max(most, past.findIndex((s) => s.key === at) + 1)) : [];
  const gap = <Gap g={g} NOW={NOW} ai={ai} asked={asked} act={act} />;

  const tasks = useMemo(() => new Set(g.done.map((s) => s.key)), [g.done]);
  const print = [g.ahead.map((s) => s.key), g.missed.map((s) => s.key), snags.map((h) => `${h.id}${h.fix ? "+" : ""}`), shown.map((s) => s.key), g.ideas.map((s) => s.key), c.open, snag, done, asked?.phase, g.empty[0]?.from].join("|");
  return (
    <Lines print={print} ticked={(key) => tasks.has(key)}>
      {next ? (
        <>
          <Head id="next">{tr("Next step")}</Head>
          <ul>
            <StepRow s={next} c={c} next />
          </ul>
        </>
      ) : (
        gap
      )}
      {g.missed.length > 0 && (
        <>
          <Head
            id="missed"
            more={
              <button
                type="button"
                className="rd-chip"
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
              <StepRow key={s.key} s={s} c={c} />
            ))}
          </ul>
        </>
      )}
      {snags.length > 0 && (
        <>
          <Head id="snags">{tr("In the way")}</Head>
          <ul>
            {snags.map((h) => (
              <SnagRow key={h.id} h={h} g={g} open={snag === h.id} onOpen={() => setFolds({ ...folds, snag: snag === h.id ? null : h.id })} c={c} act={act} />
            ))}
          </ul>
        </>
      )}
      {later.length > 0 && (
        <>
          <Head id="ahead">{tr("Then")}</Head>
          <ul>
            {later.map((s) => (
              <StepRow key={s.key} s={s} c={c} />
            ))}
          </ul>
        </>
      )}
      {next && gap}
      {past.length > 0 && (
        <>
          <button type="button" className="rd-part rd-fold-b" data-g="head:done" aria-expanded={done} onClick={() => setFolds({ ...folds, done: !done })}>
            <span>{tr("Done")}</span>
            <span>
              {num(g.count)}
              <ChevronDown size={14} />
            </span>
          </button>
          {done && (
            <ul>
              {shown.map((s) => (
                <StepRow key={s.key} s={s} c={c} />
              ))}
            </ul>
          )}
          {done && shown.length < past.length && <More n={past.length - shown.length} onClick={() => setMost(past.length)} />}
        </>
      )}
    </Lines>
  );
}

/** Steps done, until all of them are asked for. */
const DONE = 6;
const More = ({ n, onClick }: { n: number; onClick: () => void }) => (
  <button type="button" className="rd-chip rd-more" data-g="more" onClick={onClick}>
    {tr("Show {n} more", { n })}
  </button>
);

/** The days with nothing planned, and Claude's steps for them: asked for, on offer, taken or waved away. */
function Gap({ g, NOW, ai, asked, act }: { g: Ahead; NOW: number; ai: boolean; asked: Plan | undefined; act: PanelActions }) {
  const words = planWords(g, NOW);
  const thinking = asked?.phase === "think";
  const problem = asked?.phase === "error" ? asked.problem : null;
  if (g.ideas.length)
    return (
      <div className="rd-gap" data-g="gap:ideas">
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
    <div className="rd-gap" data-g="gap">
      <p role="status">{thinking ? tr("Looking at your weeks…") : problem ? tr(problem) : words}</p>
      {can && (
        <Button variant={g.ahead.length ? "secondary" : "primary"} className="rd-pill" disabled={thinking} onClick={() => act.onPlan(g)}>
          {problem ? tr("Try again") : tr("Plan next steps")}
        </Button>
      )}
    </div>
  );
}

/** Something in the way: what and when; opened, why it is there and the one thing to do about it. Once a step is planned
 *  for it, it has a tick in it, and says which. */
function SnagRow({ h, g, open, onOpen, c, act }: { h: Hurdle; g: Ahead; open: boolean; onOpen: () => void; c: RowContext; act: PanelActions }) {
  const { NOW } = c;
  const { title, why } = snagWords(h, NOW);
  const line = useInSight<HTMLLIElement>(open);
  const r = h.remedy;
  const o: Obstacle = h.what.by === "claude" ? h.what.o : { id: h.id, goalId: g.id, day: dayKey(h.n), title, why, step: "" };
  const answer = () => {
    if (r?.do === "add") act.onAdd([{ goalId: g.id, title: r.title, date: dayKey(r.n) }]);
    else if (r?.do === "move") act.onMove([r.task], dayKey(r.n));
    else if (r) act.onChange(g.goal, { due: dayKey(r.n), dueKind: "day" });
  };
  return (
    <li ref={line} className="rd-snag" data-g={h.id} data-row={h.id} data-open={open || undefined} data-met={!!h.fix || undefined} data-lit={c.lit === h.id || undefined} onPointerEnter={(e) => e.pointerType !== "touch" && c.onPoint(h.fix || h.n <= NOW ? null : h.id)}>
      <button type="button" className="rd-snag-h" aria-expanded={open} onClick={onOpen}>
        <span className="rd-snag-i">
          <Diamond r={9} edge={1.7} met={!!h.fix} />
        </span>
        <span className="rd-li-t">{title}</span>
        <span className="rd-li-d">{h.n > NOW ? shortDay(h.n, NOW) : tr("Now")}</span>
      </button>
      {open && (
        <div className="rd-snag-x">
          {why && <p>{why}</p>}
          {h.fix ? (
            <p>{rich("{step} is planned for it", { step: <b>{h.fix.title}</b> })}</p>
          ) : (
            <>
              {r?.do === "add" && <p>{rich("Claude suggests: {step}", { step: <b>{r.title}</b> })}</p>}
              {r?.do === "move" && r.n > NOW && <p>{rich("{step} would fit better on {day}", { step: <b>{r.task.title}</b>, day: midDay(r.n, NOW) })}</p>}
              <div className="rd-acts">
                {r && (
                  <Button className="rd-pill" onClick={answer}>
                    {remedyWords(h, NOW)}
                  </Button>
                )}
                <button type="button" className="rd-plain" onClick={() => act.onRemoveObstacle(o)}>
                  {tr("Not an obstacle")}
                </button>
              </div>
            </>
          )}
        </div>
      )}
    </li>
  );
}

/** What got done for a goal reached, the latest first. */
function ReachedList({ done, c }: ListProps & { done: Step[] }) {
  const [all, setAll] = useState(false);
  const list = [...done].reverse();
  const shown = all ? list : list.slice(0, 20);
  if (!list.length) return <p className="rd-none-yet">{tr("No steps were tied to it.")}</p>;
  return (
    <Lines print={[shown.length, shown[0]?.key, c.open].join("|")} ticked={() => false}>
      <Head id="done">{tr("Done")}</Head>
      <ul>
        {shown.map((s) => (
          <StepRow key={s.key} s={s} c={c} />
        ))}
      </ul>
      {shown.length < list.length && <More n={list.length - shown.length} onClick={() => setAll(true)} />}
    </Lines>
  );
}

/** A week behind you, day by day. */
function WeekList({ W, week, act, c }: ListProps & { week: Week }) {
  const days = new Map<number, Task[]>();
  for (let n = Math.min(week.first + 6, W.NOW); n >= week.first; n--) {
    const list = W.doneOn(n);
    if (list.length) days.set(n, list);
  }
  return (
    <Lines print={[...days.values()].flatMap((list) => list.map((t) => t.id)).join("|") + c.open} ticked={() => false}>
      {!days.size && <p className="rd-none-yet">{week.first === weekOf(W.NOW) ? tr("Nothing done yet this week.") : tr("Nothing was done that week.")}</p>}
      {[...days].map(([n, list]) => (
        <div key={n}>
          <Head id={String(n)}>{n === W.NOW ? tr("Today") : formatLong(dayDate(n))}</Head>
          <ul>
            {list.map((t) => (
              <StepRow key={t.id} s={{ key: t.id, title: t.title, n, done: true, task: t }} c={c} />
            ))}
          </ul>
        </div>
      ))}
      <button type="button" className="rd-chip rd-more" data-g="week" onClick={() => act.onOpenWeek(week.first)}>
        {tr("Open in Tasks")}
      </button>
    </Lines>
  );
}

/** A step of one's own, always at the panel's foot: its words, and its day once there are any (today unless another is
 *  picked). Enter adds it, and the line waits for the next one. What is written stays with the goal until it is added, or
 *  put away with Esc. */
function Writer({
  NOW,
  picking,
  now,
  onNow,
  draft,
  onDraft,
  onDay,
  onAdd,
}: {
  NOW: number;
  picking: boolean;
  /** It takes the keyboard now. */
  now: boolean;
  onNow: () => void;
  draft: Draft | undefined;
  onDraft: (d: Draft | null) => void;
  onDay: OnDay;
  onAdd: (title: string, date: string) => void;
}) {
  const [{ text, day }, setState] = useState<Draft>(draft ?? { text: "", day: NOW });
  const change = (to: Partial<Draft>) => {
    const now = { text, day, ...to };
    setState(now);
    onDraft(now.text.trim() ? now : null);
  };
  const field = useRef<HTMLInputElement>(null);
  const done = useRef(onNow);
  done.current = onNow;
  useEffect(() => {
    if (!now) return;
    field.current?.focus();
    done.current();
  }, [now]);
  // The day picked, the keyboard is back in the line.
  const picked = useRef(false);
  useEffect(() => {
    if (picked.current && !picking) field.current?.focus();
    if (!picking) picked.current = false;
  }, [picking]);
  const at = Math.max(day, NOW);
  return (
    <form
      className="rd-write"
      data-on={!!text.trim() || undefined}
      onSubmit={(e) => {
        e.preventDefault();
        const title = text.trim();
        if (!title) return;
        onAdd(title, dayKey(at));
        change({ text: "" });
        field.current?.focus();
      }}
      onKeyDown={(e) => {
        // Only the line is let go: the panel stays open.
        if (e.key !== "Escape") return;
        e.preventDefault();
        e.stopPropagation();
        change({ text: "", day: NOW });
        field.current?.blur();
      }}
    >
      <label>
        <PlusIcon size={16} />
        <input ref={field} value={text} onChange={(e) => change({ text: e.target.value })} placeholder={tr("Add a step")} aria-label={tr("Add a step")} maxLength={500} enterKeyHint="done" autoComplete="off" />
      </label>
      <button
        type="button"
        className="rd-chip"
        aria-label={tr("Change the day: {day}", { day: fullDay(at, NOW) })}
        onMouseDown={(e) => e.preventDefault()}
        onClick={(e) => {
          picked.current = true;
          onDay(e.currentTarget, dayKey(at), (d) => change({ day: dayNum(d) }));
        }}
      >
        {lineDay(at, NOW)}
      </button>
      <button type="submit" className="rd-send" aria-label={tr("Add")} disabled={!text.trim()} onMouseDown={(e) => e.preventDefault()}>
        <ArrowUpIcon size={16} />
      </button>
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
