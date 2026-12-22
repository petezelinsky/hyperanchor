"use client";

/*
 * The Roadmap: one road that goes straight up from where you stand, and a way of its own to every goal ahead; behind
 * you, what got done. From afar only the main things stand on it; coming nearer, the steps and what is in the way come
 * up (useCamera.ts). Whatever is pointed at says what is known about it, and a click opens it in the panel beside the map.
 *
 * The keyboard: + and − come nearer and go further off, 0 shows all of it, up and down go from goal to goal, Enter opens
 * one, Esc closes it, T comes back to where you are.
 */
import { useCallback, useEffect, useImperativeHandle, useLayoutEffect, useMemo, useRef, useState } from "react";
import type { WeekStart } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import type { Goal, Obstacle, Task } from "@/lib/types";
import { useAiGate } from "../AiConsent";
import type { LoadError } from "../goals/useGoals";
import { MinusIcon, PlusIcon } from "../icons";
import { useLang } from "../lang";
import { reducedMotion } from "../motion";
import { Button } from "../ui";
import { frameOf, framing, NEAREST, planOf, seenAt, viewAt, youAt, type Plan } from "./layout";
import { Panel, type Draft, type GoalMove } from "./Panel";
import { useCamera } from "./useCamera";
import { usePage } from "./usePage";
import { usePlans } from "./usePlans";
import { samePoint, Way, type Point } from "./Way";
import { castOf, leadOf, weekAt, weeksOf } from "./cast";
import { buildWorld, dayKey, weekOf, type Ahead } from "./world";

export type RoadmapHandle = {
  /** Back to where you are on it. */
  today: () => void;
  /** Closes the panel, if it is open. */
  close: () => void;
};
/** A step to put into Tasks. */
export type MapStep = { goalId: string; title: string; date: string; minutes?: number };

const isTyping = (t: EventTarget | null) => t instanceof HTMLElement && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.tagName === "SELECT" || t.isContentEditable);
/** How wide the panel beside the map is. */
const panelWidth = (W: number) => (W >= 1000 ? 364 : 328);

export function RoadmapView({
  ref,
  tasks,
  goals,
  obstacles,
  todayKey,
  weekStart,
  ready,
  loadError,
  tasksError,
  ai,
  waiting,
  openId,
  onOpenId,
  onReload,
  onTick,
  onMove,
  onAdd,
  onChange,
  onRemoveObstacle,
  onOpenTask,
  onOpenGoal,
  onNewGoal,
  onOpenWeek,
}: {
  ref?: React.Ref<RoadmapHandle>;
  tasks: Record<string, Task>;
  goals: Goal[];
  obstacles: Obstacle[];
  todayKey: string;
  weekStart: WeekStart;
  ready: boolean;
  /** Why the goals, or the tasks, couldn't be loaded. */
  loadError: LoadError;
  tasksError: LoadError;
  /** Whether this server can plan steps. */
  ai: boolean;
  /** The tasks with changes still to be saved. */
  waiting: () => Set<string>;
  /** The goal open in the panel, one ahead or one reached. */
  openId: string | null;
  onOpenId: (id: string | null) => void;
  onReload: () => void;
  onTick: (task: Task) => void;
  onMove: (tasks: Task[], date: string) => void;
  /** `onUndo`: what else to put back when they are taken out again. */
  onAdd: (steps: MapStep[], onUndo?: () => void) => void;
  onChange: (goal: Goal, change: GoalMove) => void;
  onRemoveObstacle: (o: Obstacle) => void;
  onOpenTask: (task: Task) => void;
  onOpenGoal: (id: string) => void;
  onNewGoal: () => void;
  /** A week behind you, by its first day. */
  onOpenWeek: (date: string) => void;
}) {
  // Its words are measured before they are placed: in another language, or with weeks that begin on another day, all of
  // it is built again.
  const lang = useLang();
  const gate = useAiGate();
  const { plans, ideas, ask, drop, offer } = usePlans(todayKey, waiting);
  const W = useMemo(() => buildWorld({ tasks, goals, obstacles, ideas, todayKey }), [tasks, goals, obstacles, ideas, todayKey, weekStart, lang]);
  // Once drawn, a reload in the background never blanks it.
  const [shown, setShown] = useState(ready);
  if (ready && !shown) setShown(true);

  /* What is open in the panel. */
  const line = (openId && W.by.get(openId)) || null;
  const [weekFirst, setWeekFirst] = useState<number | null>(null);
  const weeks = useMemo(() => weeksOf(W), [W]);
  const week = useMemo(() => (line || weekFirst === null ? null : weekAt(W, weekFirst)), [W, line, weekFirst]);
  const opened = !!(line || week);
  /** What was clicked on the map: the panel opens at it. */
  const [clicked, setClicked] = useState<string | null>(null);
  const [writingFor, setWritingFor] = useState<string | null>(null);
  /** The page puts the keyboard somewhere by itself: that isn't pointing at it. */
  const hush = useRef(false);
  /** Steps being written, by goal: one left half written is there again. */
  const drafts = useRef(new Map<string, Draft>());

  /* The map in its window: how much room it has, and everything on it. (Over a sheet pulled all the way up there is still
     room for a toast.) */
  const { box, map, probe, page, top, go, heard } = usePage();
  const sheet = useMemo(() => (opened && page && !page.inner ? { half: Math.round(Math.min(440, page.H * 0.56)), full: Math.round(page.H - 60) } : null), [opened, page]);
  const side = opened && page?.inner ? panelWidth(page.W) : 0;
  const foot = sheet?.half ?? 0;
  const F = useMemo(() => (page?.W && shown ? frameOf(page.W - side - page.bar, page.H) : null), [page, side, shown]);
  const cast = useMemo(() => castOf(W, weeks.length), [W, weeks]);
  const plan = useMemo(() => (F && page ? planOf(F, page.m, cast) : null), [F, page, cast]);
  const sheetOf = useRef<HTMLDivElement>(null);
  const pageOf = useCallback(() => sheetOf.current, []);
  const cam = useCamera({ plan, H: page?.H ?? 0, foot, pageOf, top, go });
  const { z, moving, away, hands, frameWay, reveal, fly, nudge, today, scrolled } = cam;
  useEffect(() => {
    heard.current = scrolled;
  }, [heard, scrolled]);

  const [point, setPoint] = useState<Point>(null);
  const pointAt = useCallback((to: Point) => void (hush.current || setPoint((was) => (samePoint(was, to) ? was : to))), []);
  const pointed = point && "key" in point ? W.by.get(point.key) : undefined;
  const lit = pointed?.id ?? null;
  const v = useMemo(() => plan && viewAt(plan, z, !moving), [plan, z, moving]);
  const lead = leadOf(W).goal;
  const only = line?.kind === "goal" ? line.id : null;
  const seen = useMemo(() => plan && v && seenAt(plan, v, { only, lit: lit ?? only, last: cast.last, still: !moving }), [plan, v, only, lit, cast, moving]);

  // You stay where you are in the window whatever changes on the page meanwhile: it moves under you. A phone turned on
  // its side, or a window that was at rest, puts you back in your place; and with the way to the open goal just in the
  // window, it stays all in it, also when it gets longer (a step added, what is in the way come in).
  const last = useRef<{ plan: Plan; inner: boolean; foot: number } | null>(null);
  useLayoutEffect(() => {
    if (!plan || !page) return;
    const was = last.current;
    last.current = { plan, inner: page.inner, foot };
    const you = youAt(plan, z);
    if (!was || was.inner !== page.inner) return go(you - plan.you);
    if (was.plan === plan) return;
    const down = youAt(was.plan, z) - top();
    const [framed, now] = only ? [framing(was.plan, only, was.foot), framing(plan, only, foot)] : [];
    if (framed && now && Math.abs(framed.z - z) < 0.001 && Math.abs(framed.down - down) < 2) fly(now.z, cam.you, now.down, 0);
    go(you - (Math.abs(down - was.plan.you) < 3 && was.plan.F.H !== plan.F.H ? plan.you : down));
  }, [plan, page, z, foot, only, go, top, fly, cam.you]);

  // The panel opens: the map makes room for it and comes near enough for the way to be told, all of it in the window.
  // Closed again, it is looked at from where it was before (unless the person has come nearer or gone further off meanwhile).
  const before = useRef<{ z: number; down: number } | null>(null);
  const was = useRef<{ id: string | null } | null>(null);
  const openLine = line?.id ?? null;
  useLayoutEffect(() => {
    if (!plan) return;
    const old = was.current;
    was.current = { id: openLine };
    if (opened && !before.current) {
      before.current = { z, down: old ? youAt(plan, z) - top() : plan.you };
      hands.current = false;
    } else if (!opened && before.current) {
      const { z: z0, down } = before.current;
      before.current = null;
      if (!hands.current) fly(z0, cam.you, down);
    }
    if (!openLine || old?.id === openLine) return;
    if (only) frameWay(only, !old);
    else reveal(openLine);
  }, [plan, openLine, opened]); // eslint-disable-line react-hooks/exhaustive-deps
  // The road glides over to make room.
  const stood = useRef<{ X: number; side: number } | null>(null);
  useLayoutEffect(() => {
    if (!F) return;
    const from = stood.current;
    stood.current = { X: F.X, side };
    if (from && from.side !== side && from.X !== F.X && !reducedMotion())
      sheetOf.current?.animate([{ transform: `translateX(${from.X - F.X}px)` }, { transform: "none" }], { duration: 560, easing: "cubic-bezier(0.2, 0.8, 0.2, 1)" });
  }, [F, side]);

  const openGoal = useCallback(
    (id: string, at: string | null = null, write = false) => {
      setWritingFor(write || drafts.current.has(id) ? id : null);
      setClicked(at);
      setWeekFirst(null);
      setPoint(null);
      onOpenId(id);
    },
    [onOpenId],
  );
  const openWeek = useCallback(
    (first: number) => {
      setClicked(null);
      setPoint(null);
      setWeekFirst(first);
      onOpenId(null);
    },
    [onOpenId],
  );
  const close = useCallback(() => {
    setWritingFor(null);
    setWeekFirst(null);
    setClicked(null);
    setPoint(null);
    onOpenId(null);
  }, [onOpenId]);

  // Closed, the keyboard is back on the goal that was open; on the next step, when that goal is no longer there.
  const read = useRef<string | null>(null);
  useEffect(() => {
    if (openId) read.current = openId;
    else if (read.current) {
      const [page, id] = [box.current, read.current];
      read.current = null;
      if (document.activeElement && document.activeElement !== document.body) return;
      // (It has just been read about: nothing comes up beside it now.)
      hush.current = true;
      (page?.querySelector<HTMLElement>(`[data-goal="${CSS.escape(id)}"]`) ?? page?.querySelector<HTMLElement>("[data-next]"))?.focus({ preventScroll: true });
      hush.current = false;
    }
  }, [openId, box]);

  // On to the next one: a goal further up the road (those reached are behind you), or the week after.
  const order = useMemo(() => [...W.reached.map((r) => r.id).reverse(), ...W.goals.map((g) => g.id)], [W]);
  const at = line ? order.indexOf(line.id) : -1;
  const [canUp, canDown] = line ? [at < order.length - 1, at > 0] : week ? [week.first < weekOf(W.NOW), week.first > (weeks.at(-1)?.first ?? weekOf(W.NOW))] : [false, false];
  const step = useCallback(
    (dir: 1 | -1) => {
      if (!(dir > 0 ? canUp : canDown)) return;
      if (line) openGoal(order[at + dir]);
      else if (week) openWeek(weekOf(week.first + 3 + dir * 7));
    },
    [canUp, canDown, line, week, order, at, openGoal, openWeek],
  );

  useImperativeHandle(ref, () => ({ today, close }), [today, close]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey || isTyping(e.target) || document.querySelector("[data-floating], [aria-modal='true']")) return;
      if (e.key === "+" || e.key === "=") nudge(1);
      else if (e.key === "-" || e.key === "_") nudge(-1);
      else if (e.key === "0") fly(0, cam.you, plan?.you ?? 0);
      else if ((e.key === "ArrowUp" || e.key === "ArrowDown") && !e.shiftKey) {
        const dir = e.key === "ArrowUp" ? 1 : -1;
        if (opened) step(dir);
        else {
          // The farthest goal comes first on the page.
          const rows = [...(box.current?.querySelectorAll<HTMLElement>("[data-goal]") ?? [])].reverse();
          const now = rows.indexOf(document.activeElement as HTMLElement);
          const first = rows.findIndex((r) => W.goals.some((g) => g.id === r.dataset.goal));
          rows[now < 0 ? Math.max(0, first) : Math.max(0, Math.min(rows.length - 1, now + dir))]?.focus();
        }
      } else return;
      e.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [opened, step, box, nudge, fly, plan, W, cam.you]);

  // What was clicked often goes, and the next thing takes its place at once: the second click of a double one would tick a
  // step nobody did. It counts for nothing (a keyboard's clicks all do, those on the zoom, and those in the day picker, over the page).
  const pressed = useRef({ at: -Infinity, x: 0, y: 0 });
  const onClickCapture = (e: React.MouseEvent) => {
    if (!e.detail || !e.currentTarget.contains(e.target as Node) || (e.target as Element).closest("[data-again]")) return;
    const was = pressed.current;
    pressed.current = { at: e.timeStamp, x: e.clientX, y: e.clientY };
    if (e.detail > 1 || (e.timeStamp - was.at < 400 && Math.hypot(e.clientX - was.x, e.clientY - was.y) < 24)) e.stopPropagation();
  };

  const ask0 = (g: Ahead) => (gate.allowed ? ask(g) : gate.ask(() => ask(g)));
  /** The steps on offer become tasks. Undo takes them out and has them on offer again. */
  const take = (g: Ahead) => {
    const was = plans.get(g.id);
    if (!g.ideas.length || was?.phase !== "offer") return;
    onAdd(
      g.ideas.map((s) => ({ goalId: g.id, title: s.title, date: dayKey(s.n), minutes: s.minutes })),
      () => offer(g.id, was.ideas),
    );
    drop(g.id);
  };

  const trouble = loadError ?? tasksError;
  const H = (page?.H ?? 0) - foot;
  const drawn = plan && v && seen && page;
  return (
    <div
      ref={box}
      className="rd"
      style={page?.inner ? ({ height: page.H, "--rd-side": `${side}px` } as React.CSSProperties) : undefined}
      aria-busy={!shown && !trouble}
      onClickCapture={onClickCapture}
    >
      <i ref={probe} className="rd-probe" aria-hidden="true" />
      <div className="rd-stage">
        <div ref={map} className="rd-map" data-moving={moving || undefined}>
          {!shown
            ? trouble && <Trouble offline={trouble === "offline"} what={loadError ? tr("Couldn’t load your goals.") : tr("Couldn’t load your tasks.")} onReload={onReload} />
            : drawn && (
                <div ref={sheetOf} className="rd-page" data-phone={v.F.phone} style={{ height: Math.max(Math.ceil(v.height) + foot, page.H), width: v.F.W }}>
                  <Way
                    W={W}
                    m={page.m}
                    p={plan}
                    v={v}
                    seen={seen}
                    weeks={weeks}
                    lead={lead}
                    open={line?.id ?? null}
                    lit={lit}
                    openWeek={week?.first ?? null}
                    point={moving ? null : point}
                    onPoint={pointAt}
                    shows={{ from: cam.top - H * 0.9, to: cam.top + H * 1.9, top: top(), H }}
                    act={{
                      onGoal: openGoal,
                      onWeek: openWeek,
                      onWrite: (id) => openGoal(id, null, true),
                      onNewGoal,
                      onTick,
                      onCatchUp: (list) => onMove(list, todayKey),
                      onUnfold: cam.back,
                    }}
                  />
                </div>
              )}
        </div>
        {drawn && W.by.size > 0 && (
          <div className="rd-tools" data-again="" style={foot ? { bottom: foot + 14 } : undefined}>
            {away !== 0 && (
              <button type="button" className="rd-tool rd-home" aria-label={tr("Back to today")} data-tip={`${tr("Back to today")} (T)`} onClick={today}>
                <svg width="16" height="16" viewBox="-11 -11 22 22" aria-hidden="true" style={away < 0 ? { transform: "scaleY(-1)" } : undefined}>
                  <path d="M0 10 8.4-7.6 0-3.6-8.4-7.6Z" fill="currentColor" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" />
                </svg>
              </button>
            )}
            <div role="group" aria-label={tr("Zoom")} className="rd-zoom">
              <button type="button" className="rd-tool" aria-label={tr("Zoom in")} data-tip={`${tr("Zoom in")} (+)`} aria-disabled={z >= NEAREST || undefined} onClick={() => nudge(1)}>
                <PlusIcon size={16} />
              </button>
              <button type="button" className="rd-tool" aria-label={tr("Zoom out")} data-tip={`${tr("Zoom out")} (−)`} aria-disabled={z <= 0 || undefined} onClick={() => nudge(-1)}>
                <MinusIcon size={16} />
              </button>
            </div>
          </div>
        )}
      </div>
      {drawn && opened && (
        <Panel
          W={W}
          line={line}
          week={week}
          at={clicked}
          sheet={sheet}
          todayKey={todayKey}
          ai={ai}
          asked={line ? plans.get(line.id) : undefined}
          writing={!!line && writingFor === line.id}
          onWriting={(on) => setWritingFor((was) => (on ? (line?.id ?? null) : was === line?.id ? null : was))}
          draft={line ? drafts.current.get(line.id) : undefined}
          onDraft={(d) => void (line && (d ? drafts.current.set(line.id, d) : drafts.current.delete(line.id)))}
          onStep={step}
          after={canUp}
          before={canDown}
          onClose={close}
          onPoint={(key) => setPoint(key ? { key, from: "panel" } : null)}
          act={{
            onTick,
            onTask: onOpenTask,
            onMove,
            onAdd,
            onChange,
            onGoal: onOpenGoal,
            onRemoveObstacle,
            onPlan: ask0,
            onTake: take,
            onDrop: (g) => drop(g.id),
            onOpenWeek: (first) => onOpenWeek(dayKey(first)),
          }}
        />
      )}
    </div>
  );
}

/** The goals or the tasks couldn't be loaded: why, and another try. */
function Trouble({ offline, what, onReload }: { offline: boolean; what: string; onReload: () => void }) {
  return (
    <div className="flex min-h-[calc(100dvh-124px)] flex-col items-center justify-center px-6 text-center md:min-h-[calc(100dvh-57px)]">
      <h2 className="text-headline font-semibold text-ink">{offline ? tr("You’re offline.") : what}</h2>
      <p className="mt-1 text-footnote text-ink-3">{offline ? tr("Your goals will show up when you’re back.") : tr("Something went wrong on our side. Try again in a moment.")}</p>
      <Button onClick={onReload} className="mt-5">
        {tr("Try again")}
      </Button>
    </div>
  );
}
