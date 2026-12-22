"use client";

import { useEffect, useState } from "react";
import { dayDiff, dayName, formatMedium, parseYmd, relativeDay, yearAfter } from "@/lib/dates";
import { stepsToOffer } from "@/lib/goals";
import { progressOf } from "@/lib/parts";
import { dealtOn, offersFor, type Dealt, type Habit } from "@/lib/suggest";
import type { Goal, GoalStep, Task } from "@/lib/types";
import { num, tr, trn } from "@/lib/i18n";
import { ArrowRightIcon, ChevronRight, GoalIcon, PlusIcon, TrashIcon, XIcon } from "./icons";
import { isMuted, isPassed, type Passed } from "./prefs";
import { CARD } from "./table/TaskRow";
import { FoldRow, NewTaskRow, TaskTable } from "./table/TaskTable";
import type { Section, TableActions, TableState } from "./table/types";
import { Accordion, Button, Checkbox, IconButton, Kbd } from "./ui";

/** Focus mode for the selected day (null when off): what's left, in the order it will come up. */
export type Focus = {
  queue: Task[];
  onDone: (t: Task) => void;
  onLater: (t: Task) => void;
  onExit: () => void;
  onCapture: (title: string) => void;
} | null;

/** First visit: a short welcome instead of an empty list. */
export type Welcome = { name: string; onExamples: () => void; onDismiss: () => void } | null;

/** One thing offered for the day: a step the AI wrote for a goal, or something the person keeps doing. */
type Offer = { id: string; title: string; goalId: string | null; step?: GoalStep; habit?: Habit };
/** How a thing the person keeps doing is told from the rest on the page (as a row that moves: see motion.ts). */
export const habitRow = (h: Habit) => `habit:${h.key}`;
/** No goal has had its step (a day that isn't today: see `rested`). */
const NO_GOALS: ReadonlySet<string> = new Set();

/**
 * The day: nothing but its tasks, in a column in the middle. A new task (or speaking them) starts at the top; what's
 * left follows; what the day could also hold ("Suggested"), earlier days and what's done fold away under it. The day's
 * name, date, count and controls live in the bar above.
 */
export function DayView({
  selected,
  section,
  state,
  actions,
  completedOpen,
  onCompletedOpen,
  byDate,
  onMoveToToday,
  carried,
  onSpeak,
  tools,
  welcome,
  suggested,
  rested,
  habits,
  usual,
  passed,
  dealt,
  onAddOffers,
  onDismissStep,
  onPassHabit,
}: {
  selected: string;
  section: Section;
  state: TableState;
  actions: TableActions;
  completedOpen: boolean;
  onCompletedOpen: (open: boolean) => void;
  byDate: (key: string) => Task[];
  onMoveToToday: (tasks: Task[]) => void;
  /** Today only: tasks still open from earlier days. */
  carried: Task[];
  /** Opens the voice screen; absent where the server can't sort speech into tasks. */
  onSpeak?: () => void;
  /** Quiet controls of the list (the order of tasks), at the end of the "New task" line. */
  tools?: React.ReactNode;
  welcome: Welcome;
  /** The steps the AI suggests for goals this week, still on offer. */
  suggested: GoalStep[];
  /** The goals whose step for today was already added or waved away. */
  rested: ReadonlySet<string>;
  /** What the person's own history offers for this day (the things they keep doing), the surest first. */
  habits: Habit[];
  /** How many tasks a day of theirs usually holds (0: not known). */
  usual: number;
  /** What they waved away of those. */
  passed: Passed;
  /** What was taken or waved away of a day's offers since the page was opened: the lines left keep their places. */
  dealt: Dealt[];
  /** Things offered for a day become its tasks, in this order. */
  onAddOffers: (day: string, steps: GoalStep[], habits: Habit[]) => void;
  onDismissStep: (day: string, step: GoalStep) => void;
  onPassHabit: (day: string, habit: Habit) => void;
}) {
  const { todayKey } = state;
  const d = parseYmd(selected);
  const all = byDate(selected);
  const open = all.filter((t) => !t.done);
  const past = selected < todayKey;
  const isToday = selected === todayKey;

  // What the day could also hold. One step for a goal: today its nearest one (a goal whose step was taken or waved away
  // today rests until tomorrow); a day ahead, its own. And, while the day is light, what the person usually does on a
  // day like it, as many as would make it a usual day of theirs. What the person has taken or waved away since they
  // opened the page is set aside first (`did`), so the lines left don't move: a line taken doesn't make the day too
  // full for the others, and none comes in its place.
  const steps = stepsToOffer(suggested, selected, todayKey, rested);
  const did = dealtOn(selected, dealt, all, steps);
  const fill = offersFor({
    steps,
    held: did.held,
    habits: past ? [] : habits,
    onDay: did.took.size ? all.filter((t) => !did.took.has(t.id)) : all,
    usual,
    open: new Set(state.goals.filter((g) => !g.reachedAt).map((g) => g.id)),
    resting: isToday ? rested : NO_GOALS,
    gone: (key) => isPassed(passed, key, selected) || did.habits.has(key),
    muted: (key) => isMuted(passed, key),
  });
  const offers: Offer[] = [
    ...steps.map((step) => ({ id: step.id, title: step.title, goalId: step.goalId, step })),
    ...fill.habits.map((habit) => ({ id: habitRow(habit), title: habit.title, goalId: habit.goalId, habit })),
  ];
  const more = (bare: boolean) =>
    offers.length > 0 && (
      <Suggested
        offers={offers}
        label={isToday ? tr("Suggested for today") : dayDiff(d, parseYmd(todayKey)) === 1 ? tr("Suggested for tomorrow") : tr("Suggested for this day")}
        goals={state.goals}
        bare={bare}
        onOpenGoal={actions.openGoal}
        onAdd={(list) => onAddOffers(selected, list.flatMap((o) => o.step ?? []), list.flatMap((o) => o.habit ?? []))}
        onPass={(o) => (o.step ? onDismissStep(selected, o.step) : o.habit && onPassHabit(selected, o.habit))}
      />
    );

  // A day with nothing on it (and nothing left over from earlier days): the way to add stands in the middle of the page,
  // and what could be added, under it. (Not while the person is speaking tasks into it.)
  if (!welcome && !all.length && !(isToday && carried.length) && state.composer?.date !== selected && !section.spoken)
    return <EmptyDay date={selected} todayKey={todayKey} onAdd={() => actions.openComposer(selected)} onSpeak={onSpeak} more={more(true)} />;

  return (
    <div className="mx-auto w-full max-w-[792px] pt-1 pb-6 md:px-6 md:pt-3 md:pb-16">
      {past && open.length > 0 && (
        <Notice action={<MoveButton label={tr("Move to today")} onClick={() => onMoveToToday(open)} />}>{trn(open.length, "{n} left open on this day", "{n} left open on this day")}</Notice>
      )}

      {welcome && !all.length && !carried.length && !section.spoken ? (
        <WelcomeCard welcome={welcome} onAdd={() => actions.openComposer(selected)} />
      ) : (
        <TaskTable
          key={selected}
          sections={[section]}
          state={state}
          actions={actions}
          placeholderRow
          onSpeak={onSpeak}
          tools={tools}
          completedOpen={completedOpen}
          onCompletedOpen={onCompletedOpen}
          between={
            <>
              {more(false)}
              {isToday && carried.length > 0 && <Carried tasks={carried} todayKey={todayKey} actions={actions} onMoveAll={() => onMoveToToday(carried)} />}
            </>
          }
          cleared={
            <p className="flex h-12 items-center pl-[42px] text-body text-ink-3">
              {all.length
                ? isToday
                  ? tr("All done for today.")
                  : tr("Everything on this day is done.")
                : past
                  ? tr("Nothing was planned.")
                  : isToday
                    ? tr("Nothing planned yet.")
                    : tr("Nothing planned for {day} yet.", { day: dayName(d) })}
            </p>
          }
        />
      )}
    </div>
  );
}

/**
 * An empty day: one line on it, and "New task" (with Speak) as a card in the middle of the page. What the day could
 * hold (`more`) hangs under the card without moving it: it comes a moment after the page, and the page keeps still.
 */
function EmptyDay({ date, todayKey, onAdd, onSpeak, more }: { date: string; todayKey: string; onAdd: () => void; onSpeak?: () => void; more?: React.ReactNode }) {
  const d = parseYmd(date);
  const tomorrow = dayDiff(d, parseYmd(todayKey)) === 1;
  const past = date < todayKey;
  const [title, line] = past
    ? [tr("Nothing was planned on this day."), tr("You can still add what you did.")]
    : date === todayKey
      ? [tr("Nothing planned for today."), tr("Add the first task, or say everything that’s on your mind.")]
      : [tomorrow ? tr("Nothing planned for tomorrow yet.") : tr("Nothing planned for {day} yet.", { day: dayName(d) }), tr("Get a head start: add a task, or say a few.")];
  return (
    // Phones: the screen under the two bars; computers: the work area. A little above the middle, where the eye rests.
    <div className="mx-auto flex min-h-[calc(100dvh-124px-env(safe-area-inset-bottom))] w-full max-w-[792px] flex-col items-center justify-center px-4 pb-[10dvh] text-center md:h-full md:min-h-[320px] md:px-6">
      <div className="relative flex w-full max-w-[400px] animate-rise flex-col items-center">
        <h2 className="text-headline font-semibold text-ink">{title}</h2>
        <p className="mt-1 text-footnote text-balance text-ink-3">{line}</p>
        <NewTaskRow onClick={onAdd} onSpeak={onSpeak} className={`mt-6 w-full pr-2.5 pl-3 text-left ${CARD} transition-shadow duration-(--duration-fast) hover:shadow-[0_0_0_1px_var(--ink-4)]`} />
        {more && <div className="absolute inset-x-0 top-full animate-rise pt-4">{more}</div>}
      </div>
    </div>
  );
}

/** How many tasks from earlier days show at first, and how many more each "Show more" adds. */
const FIRST = 12;
const MORE = 40;

/** A quiet line above the list, with its actions after the words; what it opens appears below it. */
function Notice({ children, action, more }: { children: React.ReactNode; action: React.ReactNode; more?: React.ReactNode }) {
  return (
    <div className="px-4 pt-2 pb-1 text-footnote text-ink-2 md:px-3">
      <div className="flex min-h-8 flex-wrap items-center gap-x-1 gap-y-1">
        <span className="min-w-0">{children}</span>
        {action}
      </div>
      {more}
    </div>
  );
}

function MoveButton({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <Button size="sm" variant="plain" onClick={onClick} className="gap-1 text-ink!">
      {label}
      <ArrowRightIcon size={12} />
    </Button>
  );
}

/**
 * Every task left open on an earlier day, as one quiet line. It opens on the most recent ones, to tick off, bring to
 * today or let go one by one, and offers to move them all. The list is part of the page (no box scrolling inside it)
 * and shows a dozen at first, more on request: hundreds of old tasks cost nothing until someone asks to see them.
 */
function Carried({ tasks, todayKey, actions, onMoveAll }: { tasks: Task[]; todayKey: string; actions: TableActions; onMoveAll: () => void }) {
  const [open, setOpen] = useState(false);
  const [limit, setLimit] = useState(FIRST);
  useEffect(() => {
    if (!open) setLimit(FIRST);
  }, [open]);
  const n = tasks.length;
  const thisYear = parseYmd(todayKey).getFullYear();
  const when = (date: string) => {
    const d = parseYmd(date);
    return relativeDay(date, todayKey) ?? `${formatMedium(d)}${d.getFullYear() !== thisYear ? yearAfter(d.getFullYear()) : ""}`;
  };
  return (
    <div data-flip="earlier">
      <FoldRow label={tr("From earlier days")} count={n} open={open} onToggle={() => setOpen(!open)} />
      <Accordion open={open}>
        <div className="px-3 pt-1 pb-3 md:px-0">
          {/* Bringing everything along is a choice made while looking at the list, not a button that's always there. */}
          <div className="flex min-h-9 items-center justify-between gap-3 pr-0.5 pl-3 text-footnote text-ink-3">
            <span>{tr("Most recent first. Tick off, bring to today, or let go.")}</span>
            <MoveButton label={n === 1 ? tr("Move to today") : tr("Move all to today")} onClick={onMoveAll} />
          </div>
          <ul className="mt-1 flex flex-col gap-1.5">
            {tasks.slice(0, limit).map((t) => (
              <li key={t.id} data-flip={t.id} className={`flex items-center gap-3 py-1.5 pr-1.5 pl-3 ${CARD}`}>
                <Checkbox size={18} checked={t.done} progress={progressOf(t)} onToggle={() => actions.toggle(t)} label={tr("Mark “{title}” as done", { title: t.title })} />
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-body text-ink">{t.title}</span>
                  <span className="block text-caption text-ink-3">{when(t.date)}</span>
                </span>
                <Button size="sm" variant="plain" onClick={() => actions.move(t, todayKey)} className="gap-1 text-ink!">
                  {tr("Today")}
                  <ArrowRightIcon size={12} />
                </Button>
                <IconButton label={tr("Delete “{title}”", { title: t.title })} tip={tr("Delete")} size="sm" onClick={() => actions.remove(t)} className="hover:text-red-ink!">
                  <TrashIcon size={14} />
                </IconButton>
              </li>
            ))}
          </ul>
          {limit < n && (
            <button
              type="button"
              onClick={() => setLimit((l) => l + MORE)}
              className="tap relative mt-2.5 ml-3 text-caption font-medium text-ink-2 underline decoration-ink-4 underline-offset-[3px] hover:text-ink hover:decoration-current"
            >
              {tr("Show {n} more", { n: num(Math.min(MORE, n - limit)) })}
            </button>
          )}
        </div>
      </Accordion>
    </div>
  );
}

/** Whether "Suggested" is open is remembered here: folded once, it stays folded on every day. */
const SUGGESTED_KEY = "hyperanchor:suggested";
/** The circle an offer's + and × both stand in: two answers, one button. */
const OFFER_SIGN = "flex size-[18px] items-center justify-center rounded-full bg-surface-2 text-ink-2 shadow-ring-line transition-colors duration-(--duration-fast)";

/**
 * What the day could also hold, as one quiet group of lines, each only its words: a step the AI wrote for a goal
 * (marked with the goal's ring, which leads to the goal), or something the person keeps doing (from their own history:
 * src/lib/suggest.ts). A line becomes a task of the day at a click; × waves it away; "Add all" takes the lot. The group
 * folds like the others on the page, and stays folded for whoever would rather not be offered anything. `bare`: on an
 * empty day, under the "New task" card.
 */
function Suggested({
  offers,
  label,
  goals,
  bare,
  onOpenGoal,
  onAdd,
  onPass,
}: {
  offers: Offer[];
  label: string;
  goals: Goal[];
  bare: boolean;
  onOpenGoal: (id: string) => void;
  onAdd: (offers: Offer[]) => void;
  onPass: (offer: Offer) => void;
}) {
  const [open, setOpen] = useState(() => {
    try {
      return localStorage.getItem(SUGGESTED_KEY) !== "hidden";
    } catch {
      return true;
    }
  });
  const toggle = () => {
    setOpen(!open);
    try {
      localStorage.setItem(SUGGESTED_KEY, open ? "hidden" : "shown");
    } catch {}
  };
  // Taken or waved away from the keyboard: the line that comes into its place takes the focus, on the same button, so
  // the rest can be gone through the same way. (Looked for on the page, not in this list: the first task of an empty
  // day draws the page anew, and the lines with it.)
  const stay = (i: number, button: "offer" | "pass") =>
    requestAnimationFrame(() => {
      const lines = document.querySelectorAll<HTMLElement>(`[data-${button}]`);
      (lines[i] ?? lines[i - 1])?.focus({ preventScroll: true });
    });
  // Open, with more than one line: the group's end says what can be done with all of them, not how many they are.
  const lot = open && offers.length > 1;
  return (
    <div data-flip={bare ? undefined : "suggested"} className={bare ? "w-full text-left" : undefined}>
      <div className={`flex items-center ${bare ? "h-9 pr-1 pl-3" : "mt-2 h-[42px] pr-5 pl-6 md:h-10 md:pr-2 md:pl-3"}`}>
        <button type="button" aria-expanded={open} onClick={toggle} className="group/fold relative flex h-full min-w-0 flex-1 items-center text-left">
          <span className="flex w-[30px] flex-none">
            <span className="flex size-[18px] items-center justify-center rounded-[6px] bg-surface-2 text-ink-2 shadow-ring-line transition-colors duration-(--duration-fast) group-hover/fold:text-ink">
              <ChevronRight size={12} className={`transition-transform duration-(--duration-fast) ${open ? "rotate-90" : ""}`} />
            </span>
          </span>
          <span className="min-w-0 flex-1 truncate text-footnote font-medium text-ink-2 transition-colors duration-(--duration-fast) group-hover/fold:text-ink">{label}</span>
          {!lot && <span className={`tabular text-caption text-ink-3 ${bare ? "pr-2" : "pr-1"}`}>{offers.length}</span>}
        </button>
        {lot && (
          <Button size="sm" variant="plain" onClick={() => onAdd(offers)} className="gap-1 text-ink!">
            <PlusIcon size={12} />
            {tr("Add all")}
          </Button>
        )}
      </div>
      <Accordion open={open}>
        <div className={bare ? "pt-1 pb-6" : "px-3 pt-1 pb-3 md:px-0"}>
          <ul className="rounded-[10px] outline-1 -outline-offset-1 outline-line-2 outline-dashed">
            {offers.map((o, i) => {
              const goal = o.goalId ? goals.find((g) => g.id === o.goalId) : undefined;
              return (
                <li
                  key={o.id}
                  data-flip={o.id}
                  className="group/offer flex h-11 items-center pr-1.5 transition-colors duration-(--duration-fast) first:rounded-t-[10px] last:rounded-b-[10px] pointer-fine:hover:bg-surface-2 md:h-10"
                >
                  <button
                    type="button"
                    data-offer=""
                    onClick={(e) => {
                      onAdd([o]);
                      if (e.detail === 0) stay(i, "offer");
                    }}
                    aria-label={tr("Add “{title}” to Tasks", { title: o.title })}
                    className="flex h-full min-w-0 flex-1 items-center rounded-[inherit] pl-3 text-left focus-visible:-outline-offset-2"
                  >
                    <span className="flex w-[30px] flex-none">
                      <span className={`${OFFER_SIGN} group-hover/offer:bg-surface group-hover/offer:text-ink`}>
                        <PlusIcon size={12} />
                      </span>
                    </span>
                    <span dir="auto" className="min-w-0 truncate text-[16px] leading-[22px] text-ink-2 transition-colors duration-(--duration-fast) group-hover/offer:text-ink md:text-callout">
                      {o.title}
                    </span>
                  </button>
                  {goal && (
                    <button
                      type="button"
                      onClick={() => onOpenGoal(goal.id)}
                      aria-label={tr("Goal: {title}", { title: goal.title })}
                      data-tip={tr("Goal: {title}", { title: goal.title })}
                      className="tap relative flex size-7 flex-none items-center justify-center rounded-full text-ink-3 transition-colors duration-(--duration-fast) hover:text-ink"
                    >
                      <GoalIcon size={13} />
                    </button>
                  )}
                  <IconButton
                    label={tr("Not now")}
                    size="sm"
                    data-pass=""
                    onClick={(e) => {
                      onPass(o);
                      if (e.detail === 0) stay(i, "pass");
                    }}
                    className="group/pass hover:bg-transparent!"
                  >
                    {/* The same circle as the + at the line's other end. */}
                    <span className={`${OFFER_SIGN} group-hover/pass:bg-surface group-hover/pass:text-ink`}>
                      <XIcon size={12} />
                    </span>
                  </IconButton>
                </li>
              );
            })}
          </ul>
        </div>
      </Accordion>
    </div>
  );
}

/** First visit: what Hyperanchor is for, the four moves that matter (keys on the left, as a legend), and a way to try them. */
function WelcomeCard({ welcome, onAdd }: { welcome: NonNullable<Welcome>; onAdd: () => void }) {
  const steps: { title: string; key: string; touch: string }[] = [
    { title: tr("Add what’s on your mind"), key: "N", touch: tr("Tap +") },
    { title: tr("Tick tasks off as you go"), key: tr("Space"), touch: tr("Tap the circle, or swipe right") },
    { title: tr("Stuck? Do one thing at a time"), key: "F", touch: tr("Tap the focus button") },
    { title: tr("Plans change: move a task to another day"), key: tr("Drag it"), touch: tr("Swipe left for tomorrow") },
  ];
  return (
    // A note on the page, not a card over it: the same left edge as the list it stands in for.
    <div className="max-w-[520px] px-4 pt-5 md:px-3">
      <h2 className="font-display text-title-2 font-semibold tracking-[-0.02em]">{tr("Welcome, {name}.", { name: welcome.name })}</h2>
      <p className="mt-1 text-body text-ink-2">{tr("Hyperanchor keeps your day calm: one list, one clear next step.")}</p>
      <dl className="mt-5 border-t border-line">
        {steps.map((s) => (
          <div key={s.title} className="flex min-h-11 items-center gap-4 border-b border-line py-2">
            <dt className="w-14 flex-none pointer-coarse:hidden">{s.key === "Drag it" ? <span className="text-caption text-ink-3">{tr("Drag")}</span> : <Kbd>{s.key}</Kbd>}</dt>
            <dd className="min-w-0 flex-1">
              <span className="block text-body text-ink">{s.title}</span>
              {/* Phones: the gesture under the step. */}
              <span className="hidden text-caption text-ink-3 pointer-coarse:block">{s.touch}</span>
            </dd>
          </div>
        ))}
      </dl>
      <div className="mt-6 flex flex-wrap gap-2">
        <Button variant="primary" onClick={welcome.onExamples}>
          {tr("Try it with three examples")}
        </Button>
        <Button
          variant="plain"
          onClick={() => {
            welcome.onDismiss();
            onAdd();
          }}
        >
          {tr("Start with my own")}
        </Button>
      </div>
    </div>
  );
}
