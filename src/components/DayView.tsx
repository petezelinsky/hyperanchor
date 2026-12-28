"use client";

import { useState } from "react";
import { dayDiff, dayTo, formatMedium, otherYear, parseYmd, relativeDay } from "@/lib/dates";
import { stepsToOffer } from "@/lib/goals";
import { dealtOn, offersFor, type Dealt, type Habit } from "@/lib/suggest";
import type { Goal, GoalStep, Task } from "@/lib/types";
import { num, tr, trn } from "@/lib/i18n";
import { ArrowRightIcon, GoalIcon, PlusIcon, XIcon } from "./icons";
import { BoxMark } from "./marks";
import { isMuted, isPassed, type Passed } from "./prefs";
import { ComposerRow, Fold, NewTaskRow } from "./table/ListRows";
import { TaskTable, type RowOf } from "./table/TaskTable";
import type { Section, TableActions, TableState } from "./table/types";
import { Button, IconButton, Kbd } from "./ui";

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
  ready,
  completedOpen,
  onCompletedOpen,
  byDate,
  onMoveToToday,
  carried,
  onSpeak,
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
  /** The day has come from the server: until then nothing says it is empty. (null: it is still on its way) */
  ready: boolean | null;
  completedOpen: boolean;
  onCompletedOpen: (open: boolean) => void;
  byDate: (key: string) => Task[];
  onMoveToToday: (tasks: Task[]) => void;
  /** Today only: tasks still open from earlier days. */
  carried: Task[];
  /** Opens the voice screen; absent where the server can't sort speech into tasks. */
  onSpeak?: () => void;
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
  const all = byDate(selected);
  const open = all.filter((t) => !t.done);
  const past = selected < todayKey;
  const isToday = selected === todayKey;
  const earlier = isToday ? carried : [];
  const nothing = !all.length && !earlier.length && !section.spoken;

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
  const more = offers.length > 0 && (
    <Suggested
      offers={offers}
      label={isToday ? tr("Suggested for today") : isTomorrow(selected, todayKey) ? tr("Suggested for tomorrow") : tr("Suggested for this day")}
      goals={state.goals}
      onOpenGoal={actions.openGoal}
      onAdd={(list) => onAddOffers(selected, list.flatMap((o) => o.step ?? []), list.flatMap((o) => o.habit ?? []))}
      onPass={(o) => (o.step ? onDismissStep(selected, o.step) : o.habit && onPassHabit(selected, o.habit))}
    />
  );

  // Still on its way, and nothing of it is known: the page stays blank for that moment, rather than call the day empty.
  if (ready === null && nothing && state.composer?.date !== selected) return null;

  // A day with nothing on it (and nothing left over from earlier days): the way to add stands in the middle of the page,
  // and what could be added, under it. (Not while the person is speaking tasks into it.)
  if (ready && nothing && !welcome) return <EmptyDay date={selected} state={state} actions={actions} onSpeak={onSpeak} more={more} />;

  return (
    <div className="mx-auto w-full max-w-[792px] pt-1 pb-6 md:px-6 md:pt-3 md:pb-16">
      {past && open.length > 0 && (
        // A quiet line above the list, its words where the boxes are (the button's too, where it goes under them).
        <div className="flex min-h-11 flex-wrap items-center gap-x-2 px-4 text-footnote text-ink-2 md:min-h-10 md:px-0">
          <span className="pl-3">{trn(open.length, "{n} left open on this day", "{n} left open on this day")}</span>
          <MoveButton label={tr("Move to today")} onClick={() => onMoveToToday(open)} />
        </div>
      )}
      <TaskTable
        key={selected}
        sections={[section]}
        state={state}
        actions={actions}
        onSpeak={onSpeak}
        completedOpen={completedOpen}
        onCompletedOpen={onCompletedOpen}
        between={(row) => (
          <>
            {welcome && nothing && <WelcomeNote welcome={welcome} onAdd={() => actions.openComposer(selected)} />}
            {more}
            {earlier.length > 0 && <Carried tasks={earlier} todayKey={todayKey} row={row} onMoveAll={() => onMoveToToday(earlier)} />}
          </>
        )}
        cleared={
          ready && !nothing ? (
            <p className="flex h-12 items-center pl-[42px] text-body text-ink-3">
              {!all.length ? tr("Nothing planned yet.") : isToday ? tr("All done for today.") : tr("Everything on this day is done.")}
            </p>
          ) : null
        }
      />
    </div>
  );
}

const isTomorrow = (key: string, todayKey: string) => dayDiff(parseYmd(key), parseYmd(todayKey)) === 1;

/**
 * An empty day: one line on it, and "New task" (with Speak) as a card in the middle of the page; the first task is
 * written in that card's place. (Phones have both in the bar at the foot, and here only the line; it steps up from the
 * keyboard.) What the day could hold (`more`) hangs under it without moving it: it comes a moment after the page, and the
 * page keeps still.
 */
function EmptyDay({ date, state, actions, onSpeak, more }: { date: string; state: TableState; actions: TableActions; onSpeak?: () => void; more: React.ReactNode }) {
  const { todayKey, composer } = state;
  const today = date === todayKey;
  const [title, line] =
    date < todayKey
      ? [tr("Nothing was planned on this day."), tr("You can still add what you did.")]
      : [
          today
            ? tr("Nothing planned for today.")
            : isTomorrow(date, todayKey)
              ? tr("Nothing planned for tomorrow yet.")
              : tr("Nothing planned for {day} yet.", { day: dayTo(parseYmd(date)) }),
          // (saying tasks is spoken of only where there is a Speak button)
          today
            ? onSpeak
              ? tr("Add the first task, or say everything that’s on your mind.")
              : tr("Add the first task.")
            : onSpeak
              ? tr("Get a head start: add a task, or say a few.")
              : tr("Get a head start: add a task."),
        ];
  return (
    // Phones: what is left of the screen between the page's head (112px) and the bar at its foot (66px, and 24 clear of
    // it); computers: the work area. A little above the middle, where the eye rests.
    <div className="mx-auto flex min-h-[calc(100dvh-202px-env(safe-area-inset-bottom))] w-full max-w-[792px] flex-col items-center justify-center px-4 pb-[calc(10dvh-48px)] md:h-full md:min-h-[320px] md:px-6 md:pb-[10dvh]">
      <div className="relative w-full max-w-[400px] animate-rise transition-[translate] duration-(--duration-move) max-md:translate-y-[calc(var(--keys,0px)*-0.42)]">
        <h2 className="text-center text-headline font-semibold text-balance text-ink">{title}</h2>
        <p className="mt-1 text-center text-footnote text-balance text-ink-3">{line}</p>
        {!state.bar && (
          <div className="mt-6">
            {composer?.date === date ? (
              <ComposerRow key={composer.nonce} composer={composer} actions={actions} sizing={state.sizing} />
            ) : (
              <NewTaskRow card onClick={() => actions.openComposer(date)} onSpeak={onSpeak} />
            )}
          </div>
        )}
        {more && <div className="absolute inset-x-0 top-full animate-rise pt-2 pb-6">{more}</div>}
      </div>
    </div>
  );
}

/** The way to today for tasks of another day, all of them at once. (The second click of a double one isn't meant for it.) */
function MoveButton({ label, onClick }: { label: string; onClick: () => void }) {
  return (
    <Button size="sm" variant="plain" onClick={(e) => e.detail < 2 && onClick()} className="gap-1!">
      {label}
      <ArrowRightIcon size={12} />
    </Button>
  );
}

/** How many tasks from earlier days show at first, and how many more each "Show more" adds. */
const FIRST = 12;
const MORE = 40;

/**
 * Every task left open on an earlier day, as one quiet line. It opens on the most recent ones, each a task as any other
 * with the day it was planned for under its title, to tick off, bring to today or let go one by one; its end offers to
 * bring them all. The list is part of the page (no box scrolling inside it) and shows a dozen at first, more on request:
 * hundreds of old tasks cost nothing until someone asks to see them.
 */
function Carried({ tasks, todayKey, row, onMoveAll }: { tasks: Task[]; todayKey: string; row: RowOf; onMoveAll: () => void }) {
  const [open, setOpen] = useState(false);
  const [limit, setLimit] = useState(FIRST);
  const n = tasks.length;
  const when = (date: string) => relativeDay(date, todayKey) ?? formatMedium(parseYmd(date)) + otherYear(parseYmd(date), todayKey);
  return (
    <Fold
      name="earlier"
      label={tr("From earlier days")}
      count={n}
      open={open}
      onToggle={() => {
        if (!open) setLimit(FIRST);
        setOpen(!open);
      }}
      action={n > 1 && <MoveButton label={tr("Move all to today")} onClick={onMoveAll} />}
    >
      <div role="list" className="flex flex-col gap-1.5">
        {tasks.slice(0, limit).map((t) => row(t, when(t.date)))}
      </div>
      {limit < n && (
        <Button size="sm" variant="plain" onClick={() => setLimit((l) => l + MORE)} className="mt-1.5 ml-[30px]">
          {tr("Show {n} more", { n: num(Math.min(MORE, n - limit)) })}
        </Button>
      )}
    </Fold>
  );
}

/** Whether "Suggested" is open is remembered here: folded once, it stays folded on every day. */
const SUGGESTED_KEY = "hyperanchor:suggested";

/**
 * What the day could also hold, as one quiet group of lines, each only its words between two circles: + (and the words)
 * makes it a task of the day, × waves it away; "Add all" takes the lot. A line is a step the AI wrote for a goal (marked
 * with the goal's ring, which leads to the goal), or something the person keeps doing (from their own history:
 * src/lib/suggest.ts). The group folds like the others on the page, and stays folded for whoever would rather not be
 * offered anything.
 */
function Suggested({
  offers,
  label,
  goals,
  onOpenGoal,
  onAdd,
  onPass,
}: {
  offers: Offer[];
  label: string;
  goals: Goal[];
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
  return (
    <Fold
      name="suggested"
      label={label}
      count={offers.length}
      open={open}
      onToggle={toggle}
      action={
        offers.length > 1 && (
          <Button size="sm" variant="plain" onClick={(e) => e.detail < 2 && onAdd(offers)} className="gap-1!">
            <PlusIcon size={12} />
            {tr("Add all")}
          </Button>
        )
      }
    >
      <ul className="rounded-[10px] outline-1 outline-line-2 outline-dashed">
        {offers.map((o, i) => {
          const goal = o.goalId ? goals.find((g) => g.id === o.goalId) : undefined;
          return (
            <li
              key={o.id}
              data-flip={o.id}
              className="flex items-center pr-3 transition-colors duration-(--duration-fast) first:rounded-t-[10px] last:rounded-b-[10px] pointer-fine:has-[[data-offer]:hover]:bg-surface-2 has-[[data-offer]:active]:bg-surface-3! pointer-coarse:pr-3.5"
            >
              <button
                type="button"
                data-offer=""
                onClick={(e) => {
                  onAdd([o]);
                  if (e.detail === 0) stay(i, "offer");
                }}
                aria-label={tr("Add “{title}” to Tasks", { title: o.title })}
                className="group/add flex min-w-0 flex-1 items-start rounded-[inherit] py-[11px] pr-3 pl-3 text-left focus-visible:-outline-offset-2 md:pointer-fine:py-[9px]"
              >
                <span className="flex h-[22px] w-[30px] flex-none items-center">
                  <BoxMark className="group-hover/add:bg-surface group-hover/add:text-ink">
                    <PlusIcon size={12} />
                  </BoxMark>
                </span>
                <span dir="auto" className="min-w-0 flex-1 text-task break-words text-ink-2 transition-colors duration-(--duration-fast) group-hover/add:text-ink">
                  {o.title}
                </span>
              </button>
              {goal && (
                // Under the tasks' sizes, as × is under their ⋯. (Under a finger × is under the sizes, and this beside it.)
                <IconButton label={tr("Goal: {title}", { title: goal.title })} size="sm" onClick={() => onOpenGoal(goal.id)} className="mr-[18px] text-ink-3 pointer-coarse:mr-3">
                  <GoalIcon size={13} />
                </IconButton>
              )}
              <IconButton
                label={tr("Not now")}
                size="sm"
                data-pass=""
                onClick={(e) => {
                  onPass(o);
                  if (e.detail === 0) stay(i, "pass");
                }}
                className="group/pass hover:bg-transparent! active:bg-transparent!"
              >
                <BoxMark className="group-hover/pass:bg-surface-3 group-hover/pass:text-ink group-active/pass:bg-line">
                  <XIcon size={12} />
                </BoxMark>
              </IconButton>
            </li>
          );
        })}
      </ul>
    </Fold>
  );
}

/**
 * First visit: what Hyperanchor is for, the four moves that matter (keys on the left, as a legend), and a way to try
 * them. A note on the page under "New task", with the same left edge, where the day's tasks will be.
 */
function WelcomeNote({ welcome, onAdd }: { welcome: NonNullable<Welcome>; onAdd: () => void }) {
  const steps: { title: string; how: React.ReactNode; touch: string }[] = [
    { title: tr("Add what’s on your mind"), how: <Kbd>N</Kbd>, touch: tr("Tap New task") },
    { title: tr("Tick tasks off as you go"), how: <Kbd>{tr("Space")}</Kbd>, touch: tr("Tap the circle, or swipe right") },
    { title: tr("Stuck? Do one thing at a time"), how: <Kbd>F</Kbd>, touch: tr("Tap the focus button") },
    { title: tr("Plans change: move a task to another day"), how: <span className="text-caption text-ink-3">{tr("Drag")}</span>, touch: tr("Swipe left for tomorrow") },
  ];
  return (
    <div className="max-w-[520px] px-3 pt-5">
      <h2 className="font-display text-title-2 font-semibold tracking-[-0.02em]">{welcome.name ? tr("Welcome, {name}.", { name: welcome.name }) : tr("Welcome.")}</h2>
      <p className="mt-1 text-body text-ink-2">{tr("Hyperanchor keeps your day calm: one list, one clear next step.")}</p>
      {/* The first column is as wide as its longest word, in any language. */}
      <dl className="mt-5 grid grid-cols-[minmax(56px,auto)_minmax(0,1fr)] gap-x-4 border-t border-line pointer-coarse:grid-cols-1">
        {steps.map((s) => (
          <div key={s.title} className="col-span-full grid min-h-11 grid-cols-subgrid items-center border-b border-line py-2">
            <dt className="pointer-coarse:hidden">{s.how}</dt>
            <dd>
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
