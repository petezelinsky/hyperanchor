"use client";

/*
 * The Roadmap: one road that goes straight up from where you stand, and a way of its own to every goal ahead. The next
 * step is the biggest thing on it; behind you, what got done. A goal's name opens its way (Opened), with every step on
 * it; closed, only the main things stand here (Rest). Nothing on it moves by itself.
 *
 * The keyboard: up and down go from goal to goal, Enter opens one, Esc closes it, T comes back to where you are.
 */
import { useCallback, useEffect, useImperativeHandle, useLayoutEffect, useMemo, useRef, useState } from "react";
import type { WeekStart } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import type { Goal, Obstacle, Task } from "@/lib/types";
import { useAiGate } from "../AiConsent";
import type { LoadError } from "../goals/useGoals";
import { useLang } from "../lang";
import { Button } from "../ui";
import { frameOf } from "./layout";
import { Opened, useOpened, type Draft, type GoalMove } from "./Opened";
import { Rest, useRest } from "./Rest";
import { usePage } from "./usePage";
import { usePlans } from "./usePlans";
import { buildWorld, dayKey, type Ahead } from "./world";

export type RoadmapHandle = {
  /** Back to where you are on it. */
  today: () => void;
  /** Closes the open goal, if one is. */
  close: () => void;
  /** With a goal open: on to the one after it (1) or before it (-1). */
  step: (dir: 1 | -1) => void;
};
/** The goal that is open, for the app's bar: its name, whether there is one after it, and one before. */
export type RoadmapOpen = { title: string; after: boolean; before: boolean };
/** A step to put into Tasks. */
export type MapStep = { goalId: string; title: string; date: string; minutes?: number };

const isTyping = (t: EventTarget | null) => t instanceof HTMLElement && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.tagName === "SELECT" || t.isContentEditable);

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
  scroller,
  openId,
  onOpenId,
  onReload,
  onOpened,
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
  /** What scrolls the page on a computer. */
  scroller: React.RefObject<HTMLElement | null>;
  /** The goal whose way is open. One that is reached (or gone) closes by itself, and an Undo finds it open again. */
  openId: string | null;
  onOpenId: (id: string | null) => void;
  onReload: () => void;
  onOpened: (open: RoadmapOpen | null) => void;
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

  const { box, probe, page, top, go } = usePage(scroller);
  const m = page?.m ?? null;
  const [width, height] = [page?.W ?? 0, page?.H ?? 0];
  const F = useMemo(() => (width ? frameOf(width, height) : null), [width, height]);
  const rest = useRest(W, m, F);

  const goal = W.goals.find((g) => g.id === openId) ?? null;
  const id = goal?.id ?? null;
  /** The goal a step is being written for, and the one every step done of is asked for. */
  const [writingFor, setWritingFor] = useState<string | null>(null);
  const [allOf, setAllOf] = useState<string | null>(null);
  const [writing, all] = [id !== null && writingFor === id, id !== null && allOf === id];
  /** Steps being written, by goal: one left half written is there again. */
  const drafts = useRef(new Map<string, Draft>());
  const you = rest.plan ? rest.plan.yYou - rest.plan.above : 0;
  const open = useOpened(W, goal, m, F, { you, asked: goal ? plans.get(goal.id) : undefined, ai, writing, all });
  const at = goal ? W.goals.indexOf(goal) : -1;
  const [before, after] = [at > 0, at >= 0 && at < W.goals.length - 1];

  const openGoal = useCallback(
    (to: string, write = false) => {
      setWritingFor(write || drafts.current.has(to) ? to : null);
      setAllOf(null);
      onOpenId(to);
    },
    [onOpenId],
  );
  const close = useCallback(() => {
    setWritingFor(null);
    onOpenId(null);
  }, [onOpenId]);
  const plan = (g: Ahead) => (gate.allowed ? ask(g) : gate.ask(() => ask(g)));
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

  // You stay where you are in the window: opening a goal, closing it, and whatever changes on the page meanwhile, the
  // page moves under you. Closed again, it is where it was before. A phone turned on its side opens it anew.
  const above = shown ? (open ?? rest).plan?.above : undefined;
  const side = page && (page.inner ? "inner" : page.W);
  const last = useRef<{ id: string | null; above: number; side: typeof side } | null>(null);
  const kept = useRef(0);
  useLayoutEffect(() => {
    if (above === undefined) return;
    const was = last.current;
    last.current = { id, above, side };
    if (!was || was.side !== side) {
      kept.current = 0;
      return go(above);
    }
    if (was.id === id) {
      if (was.above !== above) go(top() + above - was.above);
      return;
    }
    if (was.id === null) kept.current = top() - was.above;
    go(id === null ? above + kept.current : above);
  }, [id, above, side, go, top]);

  // Closed, the keyboard is back on the goal that was open; on the next step, when that goal is reached now.
  const opened = useRef<string | null>(null);
  useEffect(() => {
    if (id) opened.current = id;
    else if (opened.current) {
      const [page, was] = [box.current, opened.current];
      (page?.querySelector<HTMLElement>(`[data-goal="${CSS.escape(was)}"]`) ?? page?.querySelector<HTMLElement>("[data-next]"))?.focus({ preventScroll: true });
      opened.current = null;
    }
  }, [id, box]);

  const step = useCallback(
    (dir: 1 | -1) => {
      const to = W.goals[at + dir];
      if (at >= 0 && to) openGoal(to.id);
    },
    [W, at, openGoal],
  );
  useImperativeHandle(ref, () => ({ today: () => above !== undefined && go(above), close, step }), [above, go, close, step]);

  // The app's bar has the way out, and on to the next goal.
  const title = goal?.goal.title ?? "";
  useEffect(() => onOpened(id === null || !shown ? null : { title, after, before }), [onOpened, id, shown, title, after, before]);
  useEffect(() => () => onOpened(null), [onOpened]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey || e.shiftKey || isTyping(e.target)) return;
      if ((e.key !== "ArrowUp" && e.key !== "ArrowDown") || document.querySelector("[data-floating]")) return;
      const dir = e.key === "ArrowUp" ? 1 : -1;
      if (id) step(dir);
      else {
        // The farthest goal comes first on the page.
        const rows = [...(box.current?.querySelectorAll<HTMLElement>("[data-goal]") ?? [])].reverse();
        const now = rows.indexOf(document.activeElement as HTMLElement);
        rows[now < 0 ? 0 : Math.max(0, Math.min(rows.length - 1, now + dir))]?.focus();
      }
      e.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [id, step, box]);

  // What was clicked often goes, and the next thing takes its place at once: the second click of a double one would tick a
  // step nobody did. It counts for nothing (a keyboard's clicks all do, and those in the day picker, over the page).
  const clicked = useRef({ at: -Infinity, x: 0, y: 0 });
  const onClickCapture = (e: React.MouseEvent) => {
    if (!e.detail || !e.currentTarget.contains(e.target as Node)) return;
    const was = clicked.current;
    clicked.current = { at: e.timeStamp, x: e.clientX, y: e.clientY };
    if (e.detail > 1 || (e.timeStamp - was.at < 400 && Math.hypot(e.clientX - was.x, e.clientY - was.y) < 24)) e.stopPropagation();
  };

  const trouble = loadError ?? tasksError;
  return (
    <div ref={box} className="rd" aria-busy={!shown && !trouble} onClickCapture={onClickCapture}>
      <i ref={probe} className="rd-probe" aria-hidden="true" />
      {!shown ? (
        trouble && <Trouble offline={trouble === "offline"} what={loadError ? tr("Couldn’t load your goals.") : tr("Couldn’t load your tasks.")} onReload={onReload} />
      ) : open && m ? (
        <Opened
          key={open.g.id}
          W={W}
          m={m}
          open={open}
          writing={writing}
          onWriting={(on) => setWritingFor((was) => (on ? open.g.id : was === open.g.id ? null : was))}
          draft={drafts.current.get(open.g.id)}
          onDraft={(d) => void (d ? drafts.current.set(open.g.id, d) : drafts.current.delete(open.g.id))}
          act={{
            onOther: openGoal,
            onTick,
            onTask: onOpenTask,
            onMove,
            onAdd,
            onChange,
            onGoal: onOpenGoal,
            onRemoveObstacle,
            onPlan: plan,
            onTake: take,
            onDrop: (g) => drop(g.id),
            onAll: () => setAllOf(open.g.id),
          }}
        />
      ) : (
        rest.plan &&
        m && (
          <Rest
            W={W}
            m={m}
            rest={rest}
            plan={rest.plan}
            act={{
              onOpen: openGoal,
              onWrite: (to) => openGoal(to, true),
              onNewGoal,
              onReached: onOpenGoal,
              onTick,
              onTask: onOpenTask,
              onCatchUp: (list) => onMove(list, todayKey),
              onWeek: (first) => onOpenWeek(dayKey(first)),
            }}
          />
        )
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
