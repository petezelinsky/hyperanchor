"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { addDays, dayDiff, dayName, formatDayMonth, formatLong, formatMedium, formatShort, midSentence, monthGrid, MONTHS, MONTHS_SHORT, otherYear, parseYmd, relativeDay, setWeekStart, shortRange, startOfWeek, type WeekStart, ymd } from "@/lib/dates";
import { periodBounds, periodOffset, periodShift, type Period } from "@/lib/stats";
import { goalProgress } from "@/lib/goals";
import { placeBetween, placeOf, sortTasks } from "@/lib/tasks";
import type { AppUser, Goal, GoalStep, Obstacle, Part, Task, Usage } from "@/lib/types";
import { mergeParts, offerOf, partsFrom, sameParts, settleParts, SPLIT_FROM } from "@/lib/parts";
import { minutesToSize } from "@/lib/sizes";
import { HABIT_REACH, type Dealt, type Habit } from "@/lib/suggest";
import { initLang, num, tr, trn } from "@/lib/i18n";
import { LATELY } from "@/lib/newVersion";
import { keepAddress, pushAddress, replaceAddress } from "./address";
import { AgentView } from "./agent/AgentView";
import { useAgent } from "./agent/useAgent";
import { AiConsentProvider, useAiGate } from "./AiConsent";
import { AiSummary } from "./analytics/AiSummary";
import { AnalyticsView } from "./analytics/AnalyticsView";
import { analyticsRange } from "./analytics/numbers";
import { useSummaryDock } from "./analytics/SummaryDock";
import { SummaryToggle } from "./analytics/SummaryToggle";
import { forgetSummaries, summaryKey, writingSummary } from "./analytics/summaryStore";
import { PERIODS, periodWords } from "./analytics/words";
import { DayView, habitRow, type Focus } from "./DayView";
import { DragProvider, type DropTarget } from "./drag";
import { eraseData } from "./erase";
import { FocusPanel } from "./FocusPanel";
import { useLang } from "./lang";
import { GoalsView, NEW as NEW_GOAL, type GoalsHandle } from "./goals/GoalsView";
import { Moment } from "./goals/Moment";
import { RoadmapView, type MapStep, type RoadmapHandle } from "./roadmap/RoadmapView";
import { useObstacles } from "./roadmap/useObstacles";
import { stepsOnOffer } from "./roadmap/usePlans";
import { useGoals } from "./goals/useGoals";
import { FocusIcon, PlusIcon } from "./icons";
import { matches, PHONE, TOUCH, useMedia } from "./media";
import { forgetDraft, PhoneBar, writeInBar } from "./PhoneBar";
import { MonthView } from "./MonthView";
import { appearOnRender, cancelLeaving, carryFlip, foldAway, followOnRender, playFlip, prepareFlip, pulseDayOnRender, reducedMotion, slideAway, unfoldOnRender } from "./motion";
import { readObstacles, readPassed, readRested, readSizeGuesses, readWeekStart, savePassed, saveRested, saveWeekStart, withoutPasses, withPass, type Passed } from "./prefs";
import { afterPress, watchPresses } from "./press";
import { SearchPalette } from "./SearchPalette";
import { SettingsSheet, type SettingsTab } from "./SettingsSheet";
import { SidePanel } from "./SidePanel";
import { useSizeGuesses } from "./sizing";
import { NotLoaded } from "./SyncStatus";
import { AccountPanel, AppBar, DayCount, isPlanner, MiniMonth, Sidebar, type Head, type Nav, type Page, type View, type Way } from "./Sidebar";
import { shortDay } from "./table/dayState";
import type { Composer, Draft, Editing, Section, TableActions } from "./table/types";
import { quoted, ToastPlace, useToast } from "./Toast";
import { Button, isLayered, Modal, Popover, SegmentedControl } from "./ui";
import { useHabits } from "./useHabits";
import { useNewVersion } from "./useNewVersion";
import { useTasks } from "./useTasks";
import { WelcomeWays, type Welcome } from "./Welcome";
import { primeAudio } from "./voice/meter";
import { useSpeak, type SpeakApp } from "./voice/useSpeak";
import { canShowWords, VoiceScreen } from "./voice/VoiceScreen";
import { WeekView } from "./WeekView";

const SAVE_DELAY = 600; // ms of typing inactivity before a PATCH
/** How long tasks just finished stay in their places (ms) before they go down to Done together: each new tick starts it over. */
const SETTLE = 800;
/** Each composer gets its own number: a new one starts afresh (a counter, so two in the same millisecond still differ). */
let composerNonce = 0;
/** A new task being written on a day, right after the one written just before it (if any). */
const newComposer = (date: string, after?: string): Composer => ({ date, nonce: ++composerNonce, after, draft: { title: "", size: null, sizeBy: null, split: null } });

/** A page's own button in the bar: its sign and its words, or, where the bar is short of room, a circle with its sign. */
const ACTION = "@max-[700px]/appbar:w-9 @max-[700px]/appbar:px-0 @min-[700px]/appbar:pr-3.5 @min-[700px]/appbar:pl-3";

/** No obstacles on the Roadmap (looks turned off): one list, so the map isn't built again on every render. */
const NO_OBSTACLES: Obstacle[] = [];
/** No goal rests yet today (see `rested`). */
const NO_GOALS: ReadonlySet<string> = new Set();
/** Nothing offered was waved away (see `passed`). */
const NO_PASSES: Passed = {};
/** Nothing offered was taken or waved away since the page was opened (see `dealt`). */
const NOTHING_DEALT: Dealt[] = [];

/** Today's local date key; refreshes periodically and when the tab regains focus (e.g. after midnight). */
function useTodayKey() {
  const [key, setKey] = useState(() => ymd(new Date()));
  useEffect(() => {
    const refresh = () => setKey(ymd(new Date()));
    const id = setInterval(refresh, 60_000);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      clearInterval(id);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, []);
  return key;
}

const isTyping = (t: EventTarget | null) =>
  t instanceof HTMLElement && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.tagName === "SELECT" || t.isContentEditable);

const monthOf = (key: string) => {
  const d = parseYmd(key);
  return { y: d.getFullYear(), m: d.getMonth() };
};

/** Signs that share a key with a letter of another alphabet ("[" is х on a Russian keyboard). */
const SIGNS: Record<string, string> = { BracketLeft: "[", BracketRight: "]", Comma: ",", Slash: "/" };
/**
 * A key as the shortcuts name it: what it types, in lower case; with the keyboard set to another alphabet (Russian, Greek),
 * the Latin letter or the sign that stands on the same key.
 */
function keyOf(e: KeyboardEvent) {
  if (e.key.length !== 1 || e.key < "\u0080") return e.key.length === 1 ? e.key.toLowerCase() : e.key;
  return e.code.startsWith("Key") ? e.code.slice(3).toLowerCase() : (SIGNS[e.code] ?? e.key);
}

/** For a task written after another: its place is right under that one. */
const behind = (id?: string) => (id ? (open: Task[]) => open.findIndex((t) => t.id === id) + 1 : undefined);

/** The tasks on the page, as rows, from the top down (the ones in a group folding away don't count). */
const rowsShown = () => [...document.querySelectorAll<HTMLElement>("main [data-task-row]")].filter((row) => !row.closest("main [inert]"));
/** Whether a day's list is on the page: then a task moving there travels to its place. */
const dayShown = (date: string) => !!document.querySelector(`main [data-drop-list][data-drop-date="${date}"]`);
/** Whether a task stands in a day's own list, and not in the group of the earlier days under it. */
const inDay = (id: string) => !!document.querySelector(`main [data-list] [data-task-row="${id}"]`);

const VIEW_NAMES: View[] = ["day", "week", "month", "goals", "roadmap", "analytics", "agent"];

/** What Analytics shows: the week, the month or the year with `day` in it (null: the one running now). */
type Stats = { period: Period; day: string | null };

/**
 * The view and the date in the address (?view=week&date=2026-11-12), for Analytics its period, and the goal open on the
 * Roadmap. A plain address is Day, today; so is the Agent page's where the server has no AI (`agent` false).
 */
function fromAddress(agent: boolean): { view: View; date: string | null; stats: Stats; goal: string | null } {
  const q = new URLSearchParams(window.location.search);
  const asked = q.get("view") as View | null;
  const view = asked && VIEW_NAMES.includes(asked) && (agent || asked !== "agent") ? asked : "day";
  const day = q.get("date");
  const date = day && /^\d{4}-\d{2}-\d{2}$/.test(day) && ymd(parseYmd(day)) === day ? day : null;
  const period = q.get("period");
  // (Analytics has a day of its own: the planner's stays where it is.)
  const here = view === "analytics";
  return {
    view,
    date: here ? null : date,
    stats: { period: period === "month" || period === "year" ? period : "week", day: here ? date : null },
    goal: view === "roadmap" ? q.get("goal") : null,
  };
}

/** What the Roadmap reads: a year back and a year ahead of today; and, after it, the steps planned further off. */
const roadmapRange = (todayKey: string): [string, string] => {
  const today = parseYmd(todayKey);
  return [ymd(addDays(today, -365)), ymd(addDays(today, 365))];
};
const roadmapBeyond = (todayKey: string): [string, string] => {
  const today = parseYmd(todayKey);
  return [ymd(addDays(today, 366)), ymd(addDays(today, 1096))];
};

/** One step that can be taken back: `run` says whether there was still something to take back. */
type Undo = { run: () => boolean; done: string };

/** Wide enough for the sidebar to sit beside the work by default. */
const WIDE = "(width >= 64rem)";

// The language kept on this device, read before anything is drawn (the app is drawn in the browser only).
initLang();

type AppProps = { user: AppUser; account: string; voice: boolean; transcribe: boolean; version: string };

/**
 * The app, inside the person's consent to the AI (AiConsent.tsx): nothing goes to Claude or OpenAI until they allow it.
 * Once all data is erased it starts afresh, here and in the other tabs: every page, list and Undo of what is gone goes at
 * once, on the page the person was on.
 */
export function TaskApp({ user: signedIn, account, voice, transcribe, version }: AppProps) {
  // Who is signed in; the name changes in Settings → Account.
  const [user, setUser] = useState(signedIn);
  const [start, setStart] = useState<{ n: number; word?: string }>({ n: 0 });
  const tabs = useRef<BroadcastChannel>(undefined);
  const startAfresh = useCallback((word?: string) => {
    forgetSummaries();
    forgetDraft(account);
    setStart(({ n }) => ({ n: n + 1, word }));
  }, [account]);
  useEffect(() => {
    const channel = new BroadcastChannel(`hyperanchor:erased:${account}`);
    channel.onmessage = () => startAfresh();
    tabs.current = channel;
    return () => channel.close();
  }, [account, startAfresh]);
  const erase = useCallback(async () => {
    if (!(await eraseData(account))) return false;
    tabs.current?.postMessage(null);
    startAfresh(tr("All data erased"));
    return true;
  }, [account, startAfresh]);
  return (
    <AiConsentProvider account={account} offered={voice}>
      <TaskAppBody
        key={start.n}
        user={user}
        account={account}
        voice={voice}
        transcribe={transcribe}
        version={version}
        word={start.word}
        onRename={(name) => setUser((u) => ({ ...u, name }))}
        onErase={erase}
      />
    </AiConsentProvider>
  );
}

function TaskAppBody({
  user,
  account,
  voice,
  transcribe,
  version,
  word,
  onRename,
  onErase,
}: AppProps & {
  /** What the app says as it starts (it starts afresh after all data is erased). */
  word?: string;
  onRename: (name: string) => void;
  onErase: () => Promise<boolean>;
}) {
  // Everything below is drawn again when the language changes.
  const lang = useLang();
  const todayKey = useTodayKey();
  const [address] = useState(() => fromAddress(voice));
  const [view, setView] = useState<View>(address.view);
  const [selected, setSelected] = useState(address.date ?? todayKey);
  const [cal, setCal] = useState(() => monthOf(address.date ?? todayKey));
  const [mini, setMini] = useState(() => monthOf(address.date ?? todayKey));
  const [stats, setStats] = useState(address.stats);
  /** How many periods back from now that is, and the first day of it. */
  const offset = stats.day ? Math.min(0, periodOffset(stats.period, stats.day, todayKey)) : 0;
  const statsFrom = ymd(periodBounds(stats.period, offset, todayKey).start);
  const roadmapRef = useRef<RoadmapHandle>(null);
  /** The goal open in the panel beside the Roadmap (by its id). */
  const [mapGoal, setMapGoal] = useState<string | null>(address.goal);
  const goalsRef = useRef<GoalsHandle>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [editing, setEditing] = useState<Editing | null>(null);
  const [composer, setComposer] = useState<Composer | null>(null);
  // Phones: the bar at the foot is being written in, and the day picked for it in Week with that day's +.
  const [barWriting, setBarWriting] = useState(false);
  const [weekDay, setWeekDay] = useState<string | null>(null);
  // The task whose line for a new part is open (its menu's "Split into parts", or "Add a part").
  const [writingPart, setWritingPart] = useState<string | null>(null);
  // Just-completed tasks stay where they are for a moment (the tick plays) before moving to Completed.
  const [settling, setSettling] = useState<string[]>([]);
  const [completedOpen, setCompletedOpen] = useState(() => {
    try {
      return localStorage.getItem("hyperanchor:completed") !== "hidden";
    } catch {
      return true;
    }
  });
  const showCompleted = useCallback((open: boolean) => {
    setCompletedOpen(open);
    try {
      localStorage.setItem("hyperanchor:completed", open ? "shown" : "hidden");
    } catch {}
  }, []);
  const [sheet, setSheet] = useState<SettingsTab | null>(null);
  // The first day of the week lives in lib/dates (every date helper reads it); this state re-renders on a change.
  const [weekStart, setWeekStartState] = useState<WeekStart>(() => {
    const w = readWeekStart();
    setWeekStart(w);
    return w;
  });
  const changeWeekStart = useCallback((w: WeekStart) => {
    setWeekStart(w);
    saveWeekStart(w);
    setWeekStartState(w);
  }, []);
  // Focus mode (Day view): one task at a time. "Not now" sends a task to the back of the queue for this session.
  const [focusOn, setFocusOn] = useState(false);
  const [later, setLater] = useState<string[]>([]);
  const [searching, setSearching] = useState(false);
  // Computers: the sidebar can be hidden ([), and stays as it was left. A wide window and a narrow one each remember
  // their own answer: wide, it's there unless hidden; narrower than 1024px it stays out of the way unless asked for,
  // so a window pulled narrow gives its room to the work (and gets the sidebar back when pulled wide again).
  const wide = useMedia(WIDE);
  const [sidePref, setSidePref] = useState(() => {
    try {
      return { wide: localStorage.getItem("hyperanchor:sidebar") !== "hidden", narrow: localStorage.getItem("hyperanchor:sidebar-narrow") === "shown" };
    } catch {
      return { wide: true, narrow: false };
    }
  });
  const sidebar = wide ? sidePref.wide : sidePref.narrow;
  const toggleSidebar = useCallback(() => {
    const isWide = matches(WIDE);
    setSidePref((p) => {
      const shown = !(isWide ? p.wide : p.narrow);
      try {
        localStorage.setItem(isWide ? "hyperanchor:sidebar" : "hyperanchor:sidebar-narrow", shown ? "shown" : "hidden");
      } catch {}
      return isWide ? { ...p, wide: shown } : { ...p, narrow: shown };
    });
  }, []);
  const onPhone = useMedia(PHONE);
  // The AI summary of Analytics: a sidebar on the right on a computer, a sheet on a phone, opened from the bar.
  const summary = useSummaryDock(onPhone, view === "analytics");
  const { show: showSummary } = summary;
  // Computers: the account's menu, by the button at the sidebar's foot it is opened from. Phones: the page has stepped
  // aside for the list of pages, from the menu button in the bar.
  const [accountMenu, setAccountMenu] = useState<HTMLElement | null>(null);
  const [aside, setAside] = useState(false);
  const pageRef = useRef<HTMLDivElement>(null);
  const menuButton = useRef<HTMLElement>(null);
  // What the AI has used today (the last answer stays while the next one loads): asked as the app opens, on a new day,
  // after speaking or a summary, each time Settings (its Usage line says what is left) or the AI summary opens, and on
  // coming back to the page after a while. The voice screen opens knowing whether there's anything left to speak with.
  const [usage, setUsage] = useState<Usage | null>(null);
  const usageAsked = useRef(0);
  const askUsage = useCallback(() => {
    const asked = (usageAsked.current = Date.now());
    fetch("/api/usage")
      .then((r) => (r.ok ? (r.json() as Promise<Usage>) : null))
      .then((u) => u && asked === usageAsked.current && setUsage(u))
      .catch(() => {});
  }, []);
  const usageShown = !!sheet || (view === "analytics" && summary.open);
  useEffect(() => {
    if (voice) askUsage();
  }, [voice, usageShown, todayKey, askUsage]);
  useEffect(() => {
    if (!voice) return;
    const back = () => {
      if (document.visibilityState === "visible" && Date.now() - usageAsked.current > 120_000) askUsage();
    };
    document.addEventListener("visibilitychange", back);
    return () => document.removeEventListener("visibilitychange", back);
  }, [voice, askUsage]);
  // The month to pick a day from, opened from the title in the bar.
  const [picking, setPicking] = useState<HTMLElement | null>(null);
  // Laid out for a phone or for a computer, these stand in different places: a window that changes over closes them.
  useEffect(() => {
    setPicking(null);
    setAccountMenu(null);
    setAside(false);
  }, [onPhone]);
  const { toast, notify, hush, gone: toastGone, said, say } = useToast();
  useEffect(() => {
    if (word) notify(word);
  }, [word, notify]);
  const scroller = useRef<HTMLElement>(null);
  // The page with its bar (without the AI summary beside it): what the app says stands at the foot of it.
  const [column, setColumn] = useState<HTMLElement | null>(null);

  /** Puts in what the page still holds back, as it goes out of sight (said below, once all of that is known). */
  const holding = useRef<(closed: boolean) => void>(() => {});
  const {
    tasks,
    load,
    loadOpen,
    reload,
    openLoaded,
    create,
    edit,
    typed,
    keepWords,
    remove,
    takeBack,
    restore,
    merge,
    linked,
    mark,
    stepsTaken,
    untie,
    sized,
    waitingIds,
    saving,
    waiting,
    trouble,
    covers,
    missing,
    openMissing,
    first,
  } = useTasks(account, notify, holding);
  // Speak: say (or type) everything at once, and each thing to do goes straight into the list while the person talks.
  const speakApp = useRef<SpeakApp | null>(null);
  const speech = useSpeak(speakApp, tasks);
  const { spoken } = speech;
  // Its screen has the whole window.
  const speaking = speech.stage === "sky" || speech.stage === "settling";
  // The AI features work only once the person has allowed them (AiConsent.tsx); the server has to offer them too (`voice`).
  const aiGate = useAiGate();
  const ai = aiGate.allowed;
  // Claude guesses how big tasks are (where the AI is allowed, unless the person turned guesses off in Settings): a new
  // one as it is written, and the ones on the page that have no size yet, in the background.
  const [guessesOn, setGuessesOn] = useState(true);
  useEffect(() => {
    const read = () => setGuessesOn(readSizeGuesses());
    read();
    window.addEventListener("hyperanchor:size-guesses", read);
    return () => window.removeEventListener("hyperanchor:size-guesses", read);
  }, []);
  const sizing = ai && guessesOn;
  // (Not while the person speaks: the tasks they are saying may still change, and nothing should compete with them.)
  useSizeGuesses({ on: sizing && speech.stage === "off" && !speech.pending, tasks, todayKey, waitingIds, sized });
  // Goals, and the steps the AI suggests for them. Read once the app opens: tasks name their goal, and Today offers the
  // week's steps. (Planning needs the AI, allowed, like speaking tasks.)
  const goalStore = useGoals(account, notify, { ai, todayKey, weekStart, onLinked: linked, tasksMark: mark, stepsTaken, onGone: untie });
  // The obstacles Claude sees on the way to the goals (the Roadmap shows them), where the server can and unless the
  // person turned it off in Settings: read once there are goals to read them for (the Roadmap opens with them in
  // place), and looked for again while the Roadmap is open, once the goals are saved.
  const [obstaclesOn, setObstaclesOn] = useState(true);
  useEffect(() => {
    const read = () => setObstaclesOn(readObstacles());
    read();
    window.addEventListener("hyperanchor:obstacles", read);
    return () => window.removeEventListener("hyperanchor:obstacles", read);
  }, []);
  const {
    obstacles,
    waved,
    remove: takeOff,
    restore: putBack,
  } = useObstacles({
    read: ai && obstaclesOn && goalStore.ready && goalStore.goals.some((g) => !g.reachedAt),
    look: view === "roadmap" && goalStore.waiting === 0,
    goals: goalStore.goals,
    todayKey,
    account,
  });
  // A goal asked for by name (on a task): the Goals page brings its card to the front.
  const [goalFocus, setGoalFocus] = useState<{ id: string; open: boolean } | null>(null);

  // ── Undo ────────────────────────────────────────────────────────────────────
  // The last 20 actions can be taken back: ⌘Z / Ctrl Z takes back the latest, a toast's Undo its own.
  const undos = useRef<Undo[]>([]);
  const remember = useCallback((run: () => boolean, done: string) => {
    const u: Undo = { run, done };
    undos.current = [...undos.current.slice(-19), u];
    return u;
  }, []);
  const undoThis = useCallback((u: Undo) => {
    undos.current = undos.current.filter((x) => x !== u);
    u.run();
  }, []);
  const undoLast = useCallback(() => {
    // Skips steps that no longer apply (their task was deleted since, say).
    for (let u = undos.current.pop(); u; u = undos.current.pop()) {
      if (u.run()) return notify(u.done, undefined, "instead");
    }
  }, [notify]);

  // The agent (where the server has the AI): it lives with the app, so a plan goes on whatever page is on screen, and the
  // sidebar shows it at work. It adds and changes tasks as everything else here does.
  const agent = useAgent({
    open: voice && view === "agent",
    account,
    todayKey,
    weekStart,
    gate: aiGate,
    notify,
    tasks,
    store: { create, edit, remove, takeBack, restore, merge },
    sizes: guessesOn,
    waiting,
    trouble,
    goals: goalStore,
    rest: (goalId, on) => rest(goalId, on),
    remember,
    undoThis,
    onShow: () => showView("agent"),
  });
  const agentMark = voice ? { working: !!agent.doing } : undefined;
  const planDays = agent.days;
  // Its page shows this week and the next, and two more at a time for as far ahead as the plan goes.
  const planFrom = ymd(startOfWeek(parseYmd(todayKey)));
  const planPairs = Math.floor(Math.max(0, dayDiff(parseYmd(planDays.at(-1) ?? todayKey), parseYmd(planFrom))) / 14) + 1;
  const planWeeks = useMemo(
    () => Array.from({ length: planPairs * 2 }, (_, w) => Array.from({ length: 7 }, (_, i) => ymd(addDays(parseYmd(planFrom), w * 7 + i)))),
    [planFrom, planPairs],
  );
  const planEnd = planWeeks.at(-1)![6];

  // ── Data ────────────────────────────────────────────────────────────────────
  const mainRange = useMemo((): [string, string] => {
    // Analytics: the period, the one before it (to compare) and the sixteen weeks of its rhythm.
    if (view === "analytics") return analyticsRange(stats.period, offset, todayKey);
    // The Roadmap: the way behind (a year of done work) and the way ahead (a year of what's planned).
    if (view === "roadmap") return roadmapRange(todayKey);
    if (view === "agent") return [planFrom, planEnd];
    // Goals count by this week's steps, whichever day was last looked at.
    if (view === "goals") {
      const ws = startOfWeek(parseYmd(todayKey));
      return [ymd(ws), ymd(addDays(ws, 6))];
    }
    if (view === "month") {
      const g = monthGrid(cal.y, cal.m);
      return [ymd(g.start), ymd(g.end)];
    }
    const ws = startOfWeek(parseYmd(selected));
    return [ymd(ws), ymd(addDays(ws, 6))];
  }, [view, stats.period, offset, cal, selected, todayKey, planFrom, planEnd, weekStart]); // weekStart: the date helpers read it
  const miniRange = useMemo((): [string, string] => {
    const g = monthGrid(mini.y, mini.m);
    return [ymd(g.start), ymd(g.end)];
  }, [mini, weekStart]);
  // (The small month first: the days of the page are read with it when they are in it. Every step to another day or
  // period says that they are looked at, so what was read a while ago is read again.)
  const [from, to] = mainRange;
  const [miniFrom, miniTo] = miniRange;
  useEffect(() => {
    load(miniFrom, miniTo);
  }, [load, miniFrom, miniTo]);
  useEffect(() => {
    load(from, to);
  }, [load, view, selected, from, to, miniFrom, miniTo]);
  // Today gathers every task left open on an earlier day, however long ago, so nothing quietly slips away; the Roadmap
  // shows the goals' steps among them.
  useEffect(() => {
    if (view === "day" || view === "roadmap") loadOpen(todayKey);
  }, [loadOpen, view, todayKey]);
  useEffect(() => {
    if (view === "roadmap") load(...roadmapBeyond(todayKey));
  }, [load, view, todayKey]);
  // Behind the period on screen, Analytics reads this year and the last: every other period in them is there before it is
  // asked for.
  useEffect(() => {
    if (view === "analytics") load(...analyticsRange("year", 0, todayKey));
  }, [load, view, todayKey]);

  // Grouped by day first, then each day sorted: far less work than sorting everything, with hundreds of old tasks loaded.
  const byDateMap = useMemo(() => {
    const map = new Map<string, Task[]>();
    for (const t of Object.values(tasks)) {
      const list = map.get(t.date);
      if (list) list.push(t);
      else map.set(t.date, [t]);
    }
    for (const [key, list] of map) if (list.length > 1) map.set(key, sortTasks(list));
    return map;
  }, [tasks]);
  const byDate = useCallback((key: string) => byDateMap.get(key) ?? [], [byDateMap]);
  // The person's first day with a task (the server's, or an earlier one written since): Analytics starts counting there.
  const firstDay = useMemo(() => {
    let day = first ?? null;
    for (const key of byDateMap.keys()) if (!day || key < day) day = key;
    return day;
  }, [first, byDateMap]);
  // Its arrows go back as far as that (today, if there is none; until it is known, any day).
  const earliest = first === undefined ? "" : (firstDay ?? todayKey);

  // (some of what was said may still be on its way into the list)
  const talking = speech.stage !== "off" || speech.pending;
  // The days on the page, each with what's left first and what's done after it (a task just finished stays where it is
  // until it has settled). A day's tasks come in the person's own order: there is no other.
  const sections = useMemo((): Section[] => {
    const down = (t: Task) => t.done && !settling.includes(t.id);
    const dayOf = (date: string): Section => {
      const all = byDate(date);
      return { date, tasks: all.filter((t) => !down(t)), completed: all.filter(down) };
    };
    if (view === "agent") return planDays.map(dayOf);
    if (view === "week") {
      const ws = startOfWeek(parseYmd(selected));
      return Array.from({ length: 7 }, (_, i) => dayOf(ymd(addDays(ws, i))));
    }
    if (!isPlanner(view)) return [];
    const day = dayOf(selected);
    if (view === "month" || spoken?.day !== selected) return [day];
    // What has just been said leads the list, in the order it was said, whatever day it is for (useSpeak.ts).
    const all = spoken.ids.map((id) => tasks[id]).filter(Boolean);
    if (!all.length && !talking) return [day];
    return [
      {
        date: selected,
        tasks: [...all.filter((t) => !down(t)), ...day.tasks.filter((t) => !all.includes(t))],
        // (one for another day that is ticked meanwhile is in sight here, too)
        completed: [...day.completed, ...all.filter((t) => t.date !== selected && down(t))],
        spoken: true,
      },
    ];
  }, [view, selected, planDays, byDate, settling, weekStart, spoken, talking, tasks]);

  // Most recent first: yesterday's leftovers lead, the long-forgotten follow.
  const carried = useMemo(
    () =>
      Object.values(tasks)
        .filter((t) => t.date < todayKey && (!t.done || settling.includes(t.id)))
        .sort((a, b) => (a.date !== b.date ? (a.date < b.date ? 1 : -1) : a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0)),
    [tasks, todayKey, settling],
  );

  // What focus mode works through: open tasks in list order, "Not now" ones last. A task ticked off leaves at once (its
  // card turns to dust while the next one rises).
  const focusQueue = useMemo(() => {
    if (!focusOn || view !== "day") return [];
    const list = byDate(selected).filter((t) => !t.done);
    const deferred = later.map((id) => list.find((t) => t.id === id)).filter((t): t is Task => !!t);
    return [...list.filter((t) => !later.includes(t.id)), ...deferred];
  }, [focusOn, view, byDate, selected, later]);

  /**
   * The day a new task or Focus is meant for: the one on screen; in Week, where seven are, the picked task's, or today;
   * in Month the marked one, if the month on screen has it. Away from the planner, today.
   */
  const dayMeant = useMemo(() => {
    if (view === "day") return selected;
    if (view === "week") return (selectedId && tasks[selectedId]?.date) || (sections.some((s) => s.date === todayKey) ? todayKey : selected);
    if (view !== "month") return todayKey;
    const has = (key: string) => monthOf(key).y === cal.y && monthOf(key).m === cal.m;
    return has(selected) ? selected : has(todayKey) ? todayKey : ymd(new Date(cal.y, cal.m, 1));
  }, [view, sections, selectedId, tasks, todayKey, selected, cal]);
  // Phones: the day the bar at the foot is about, for a new task and for Focus: the one on screen; in Week the one picked
  // with its +, or today; in Month the one marked, whose tasks are under the month.
  const inWeek = (key: string | null) => !!key && sections.some((s) => s.date === key);
  const barDay = !onPhone || !isPlanner(view) ? null : view !== "week" ? selected : inWeek(weekDay) ? weekDay! : inWeek(todayKey) ? todayKey : selected;
  useEffect(() => setWeekDay(null), [view, selected]);
  const hasOpen = byDate(barDay ?? dayMeant).some((t) => !t.done);

  // Latest state for stable callbacks and global listeners.
  const focusTask = focusQueue[0];
  const focusNext = focusQueue[1];
  const current = { tasks, sections, spoken, editing, composer, selectedId, settling, view, selected, dayMeant, barDay, todayKey, earliest, completedOpen, focusOn, focusTask, focusNext, hasOpen };
  const latest = useRef(current);
  latest.current = current;

  // A change that waits for its row to finish leaving (folding away, sliding off): Undo in the meantime calls it off.
  const leaving = useRef(new Map<string, () => void>());
  const leave = useCallback((id: string, animate: (done: () => void) => void, commit: () => void) => {
    const run = () => {
      if (leaving.current.get(id) !== run) return;
      leaving.current.delete(id);
      commit();
    };
    leaving.current.set(id, run);
    animate(run);
  }, []);
  const callOff = useCallback((id: string) => {
    if (!leaving.current.delete(id)) return false;
    cancelLeaving(id);
    return true;
  }, []);

  /** "today", "tomorrow", or "Wed, Nov 18": a day as a message names it mid-sentence. */
  const dayLabel = useCallback((key: string) => relativeDay(key, latest.current.todayKey)?.toLowerCase() ?? midSentence(formatMedium(parseYmd(key))), []);

  // ── Navigation ──────────────────────────────────────────────────────────────
  // What is being written (a title, a new task) is kept before the page under it changes, as a click elsewhere keeps it.
  const wrapUp = useRef(() => {});
  const selectDate = useCallback((key: string) => {
    wrapUp.current();
    setSelected(key);
    setMini((m) => (m.y === monthOf(key).y && m.m === monthOf(key).m ? m : monthOf(key)));
    setSelectedId(null);
    setLater([]);
  }, []);

  const showView = useCallback((v: View) => {
    wrapUp.current();
    const { view: was, selected, dayMeant } = latest.current;
    if (v === "month") setCal(monthOf(selected));
    // From a month the chosen day isn't in, to a day of that month.
    else if (was === "month" && isPlanner(v)) setSelected(dayMeant);
    if (v !== "day") setFocusOn(false);
    setSelectedId(null);
    setMapGoal(null);
    setView(v);
  }, []);
  // Home is the planner (Day, Week, Month). From another page it returns to the one last on screen; from within, to today.
  const lastPlanner = useRef<View>(isPlanner(address.view) ? address.view : "day");
  useEffect(() => {
    if (isPlanner(view)) lastPlanner.current = view;
  }, [view]);

  // Leaving focus says how it went.
  const focusDone = useRef(0);
  const setFocus = useCallback(
    (on: boolean) => {
      wrapUp.current();
      const n = focusDone.current;
      if (!on && latest.current.focusOn && n > 0) notify(trn(n, "{n} done in focus.", "{n} done in focus."));
      focusDone.current = 0;
      setFocusOn(on);
      setLater([]);
      setSelectedId(null);
    },
    [notify],
  );

  // A tab left open overnight moves on to the new day if it was showing "today".
  const lastToday = useRef(todayKey);
  useEffect(() => {
    const was = lastToday.current;
    lastToday.current = todayKey;
    if (was === todayKey || latest.current.selected !== was) return;
    selectDate(todayKey);
    setCal((c) => (c.y === monthOf(was).y && c.m === monthOf(was).m ? monthOf(todayKey) : c));
  }, [todayKey, selectDate]);

  const openDay = useCallback(
    (key: string) => {
      selectDate(key);
      setView("day");
    },
    [selectDate],
  );
  /** Back to the present: today, this week, this month, the period we are in. */
  const goToday = useCallback(() => {
    const today = latest.current.todayKey;
    selectDate(today);
    setCal(monthOf(today));
    setStats((s) => (s.day ? { ...s, day: null } : s));
  }, [selectDate]);

  /** The planner's month with the day `key` in it. */
  const openMonth = (key: string) => {
    selectDate(key);
    setCal(monthOf(key));
    setView("month");
  };
  /** Analytics, `n` periods on: never past the one running now, nor back past the person's first one. */
  const stepStats = useCallback(
    (n: number) =>
      setStats((s) => {
        const { todayKey, earliest } = latest.current;
        const day = periodShift(s.period, s.day && s.day < todayKey ? s.day : todayKey, n);
        const offset = periodOffset(s.period, day, todayKey);
        if (n < 0 && ymd(periodBounds(s.period, offset, todayKey).end) < earliest) return s;
        return { ...s, day: offset < 0 ? day : null };
      }),
    [],
  );

  // ── Order ───────────────────────────────────────────────────────────────────
  // A day's tasks stand in the order the person gives them. New ones go on top, in the order they come (typed, spoken,
  // suggested); one moved from another day goes to the end, unless it was dropped in a place of its own.
  /** A day's open tasks in their order, without `except`. */
  const openOf = useCallback((date: string, except?: string) => sortTasks(Object.values(latest.current.tasks).filter((t) => t.date === date && !t.done && t.id !== except)), []);

  /**
   * The position that puts a task at `index` of `list` (a day's open tasks without it). Splitting the same gap over and
   * over eventually leaves no number in between; then the day is renumbered, in its order, to make room again.
   */
  const positionAt = useCallback(
    (list: Task[], index: number) => {
      const before = list[index - 1];
      const after = list[index];
      const p = placeBetween(before, after);
      if (!before || !after || (p > placeOf(before) && p < placeOf(after))) return p;
      const base = placeOf(list[0]);
      list.forEach((t, i) => edit(t.id, { position: base + i * 1024 }));
      return base + (index - 0.5) * 1024;
    },
    [edit],
  );

  /**
   * Places for new tasks at the top of their days, or `under` as many of a day's open tasks as it says: each call gives
   * the next one on that day, so tasks that come together keep their order (they aren't among `tasks` until the next
   * render).
   */
  const placesOnTop = useCallback(
    (under: (open: Task[]) => number = () => 0) => {
      const last = new Map<string, number>();
      return (date: string) => {
        const list = openOf(date);
        const at = under(list);
        const above = last.get(date) ?? (list[at - 1] && placeOf(list[at - 1]));
        const below = list[at] && placeOf(list[at]);
        // (right behind the one before it: that leaves room for the many that may follow)
        const position = above !== undefined && (below === undefined || above + 1 < below) ? above + 1 : positionAt(list, at);
        last.set(date, position);
        return position;
      };
    },
    [openOf, positionAt],
  );

  /**
   * The way back after a task changed place: to its old day, at its old place among that day's open tasks. (Its old
   * position number may mean something else by then: a day gets renumbered when its gaps run out.)
   */
  const placeBack = useCallback(
    (task: Task) => {
      const index = openOf(task.date).findIndex((t) => t.id === task.id);
      return () => {
        if (!latest.current.tasks[task.id]) return false;
        prepareFlip(task.id);
        const rest = openOf(task.date, task.id);
        edit(task.id, { date: task.date, position: index < 0 ? task.position : positionAt(rest, Math.min(index, rest.length)) });
        return true;
      };
    },
    [openOf, edit, positionAt],
  );

  /** Remembers how to take back tasks that were just added, however they came. `gone` is what Undo then says. */
  const rememberAdded = useCallback(
    (ids: string[], gone = trn(ids.length, "Task removed", "{n} tasks removed"), onUndo?: () => void) =>
      remember(() => {
        const left = ids.filter((id) => latest.current.tasks[id]);
        if (!left.length) return false;
        prepareFlip();
        left.forEach(remove);
        onUndo?.();
        return true;
      }, gone),
    [remember, remove],
  );
  /** A task written by hand: at the top of its day, or `under` as many of its open tasks as it says. */
  const write = useCallback(
    (task: Pick<Task, "title" | "date"> & Partial<Pick<Task, "goalId" | "size" | "sizeBy" | "split">>, under?: (open: Task[]) => number) => {
      const id = create({ description: "", done: false, position: placesOnTop(under)(task.date), ...task });
      rememberAdded([id]);
      return id;
    },
    [create, placesOnTop, rememberAdded],
  );
  /** The same for one that comes with its size (written on a line, or in the phone's bar). */
  const writeDraft = useCallback(
    ({ title, size, sizeBy, split }: Draft, date: string, under?: (open: Task[]) => number) => {
      const big = size !== null && size >= SPLIT_FROM;
      const id = write({ title, date, size, sizeBy: size === null ? null : sizeBy, split: big ? split : null }, under);
      say(tr("Added “{title}”", { title }));
      return id;
    },
    [write, say],
  );
  /**
   * Phones: a task written in the bar at the foot goes to the end of its day's open ones, right above the bar, where the
   * day has kept a place for it (as in the iPhone app). It comes in softly; what is under it makes room.
   */
  const addFromBar = useCallback(
    (draft: Draft) => {
      const { barDay } = latest.current;
      if (!barDay) return;
      prepareFlip();
      appearOnRender(writeDraft(draft, barDay, (open) => open.length));
    },
    [writeDraft],
  );
  const writingInBar = useCallback((on: boolean) => {
    // (what else is being written is kept, and the picked task let go, as with a tap elsewhere)
    if (on) {
      wrapUp.current();
      setSelectedId(null);
    }
    prepareFlip();
    setBarWriting(on);
  }, []);

  /** The task the keys go on from as this one leaves its place: the next one like it in its group, or the one before. */
  const neighbour = useCallback((task: Task) => {
    const rows = rowsShown();
    const own = rows.find((r) => r.dataset.taskRow === task.id);
    if (!own) return null;
    const like = rows.filter((r) => r === own || (r.parentElement === own.parentElement && latest.current.tasks[r.dataset.taskRow!]?.done === task.done));
    const at = like.indexOf(own);
    return (like[at + 1] ?? like[at - 1])?.dataset.taskRow ?? null;
  }, []);

  // ── What can be done to a task ──────────────────────────────────────────────
  const settleTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const actions = useMemo((): TableActions => {
    /** The title being written is closed: it stays as typed (left empty, the old one comes back), or, not `keep`, as it was. */
    const closeEdit = (keep: boolean) => {
      const { editing, tasks } = latest.current;
      if (!editing) return;
      latest.current.editing = null;
      setEditing(null);
      keepWords(null);
      const { id, was } = editing;
      const t = tasks[id];
      if (!t) return;
      const title = (keep && t.title.trim()) || was;
      edit(id, title === t.title ? {} : { title }); // (what was typed a moment ago goes out with it)
      if (title !== was) remember(() => !!latest.current.tasks[id] && (edit(id, { title: was }), true), tr("Edit undone"));
    };
    const finishEdit = () => closeEdit(true);
    /** Before anything else is done to a task its title is closed, if it was being written: the task as it is then. */
    const kept = (task: Task): Task => {
      const { editing } = latest.current;
      if (editing?.id !== task.id) return task;
      finishEdit();
      return { ...task, title: task.title.trim() || editing.was };
    };
    const compose = (next: Composer | null) => {
      latest.current.composer = next;
      setComposer(next);
    };
    const composerSubmit = (keepOpen: boolean) => {
      const c = latest.current.composer;
      if (!c) return;
      const title = c.draft.title.trim();
      if (!title) return compose(null);
      const id = writeDraft({ ...c.draft, title }, c.date, behind(c.after));
      compose(keepOpen ? newComposer(c.date, id) : null);
    };
    /**
     * Tasks just finished stay where they are while their ticks play, then go down to Done together; each new tick gives
     * them all a little longer, so a run of boxes can be ticked one after another without the list moving under the
     * pointer. Where there is no Done to see them go to (it is folded, or on an earlier day's page) they fold away.
     */
    const settle = (id: string) => {
      setSettling((s) => (s.includes(id) ? s : [...s, id]));
      clearTimeout(settleTimer.current);
      settleTimer.current = setTimeout(() => {
        const { settling: ids, tasks, view, selected, spoken, completedOpen } = latest.current;
        const settled = () => {
          const { selectedId: picked, editing } = latest.current;
          prepareFlip(ids);
          setSettling((s) => s.filter((x) => !ids.includes(x)));
          // The pick doesn't go down with a task that is done: with the keys it goes on to the next one, else it is let go.
          if (picked && !editing && ids.includes(picked) && tasks[picked]) select(document.activeElement?.matches(":focus-visible") ? neighbour(tasks[picked]) : null);
        };
        const seenOff = (t: Task) => (view !== "day" && view !== "month") || (completedOpen && (t.date === selected || !!spoken?.ids.includes(t.id)));
        const going = ids.filter((x) => tasks[x]?.done && !seenOff(tasks[x]));
        let left = going.length;
        if (!left) return settled();
        for (const x of going) foldAway(x, () => --left || settled());
      }, SETTLE);
    };
    /** Changes a task's parts. What it answers takes only this change back: what was done to the parts since stays done. */
    const changeParts = (task: Task, next: Part[] | null) => {
      const was = { done: task.done, parts: task.parts ?? null };
      const { done } = settleParts(was, { parts: next });
      if (done === false && was.done) prepareFlip(task.id);
      // Sent with the parts they were made from, so only this change goes in. Parts written by hand answer Claude's
      // offer as well: it goes for good.
      const offered = task.split && next?.length ? task.split : null;
      edit(task.id, { parts: next, partsBase: was.parts, ...(offered ? { split: null } : {}) });
      // The last part done: the task ticks itself, then goes down to Done as a ticked task does.
      if (done && !was.done) settle(task.id);
      return () => {
        const t = latest.current.tasks[task.id];
        if (!t) return false;
        const now = t.parts ?? null;
        const back = mergeParts(now, next, was.parts);
        if (sameParts(now, back)) return false;
        if (t.done !== was.done) prepareFlip(task.id);
        edit(task.id, { parts: back, partsBase: now, ...(back ? {} : { done: was.done, ...(offered ? { split: offered } : {}) }) });
        return true;
      };
    };
    const select = (id: string | null) => setSelectedId(id);
    return {
      select,
      startEdit: (id) => {
        const { editing } = latest.current;
        if (editing?.id === id) return;
        wrapUp.current();
        const t = latest.current.tasks[id];
        if (!t) return;
        const next = { id, was: t.title };
        latest.current.editing = next;
        setEditing(next);
        keepWords(id);
        select(id);
      },
      finishEdit,
      cancelEdit: () => closeEdit(false),
      rename: (id, title) => typed(id, title, SAVE_DELAY),
      toggle: (given, byKeys = false) => {
        const task = kept(given);
        if (byKeys) {
          // Ticked off, the keys go on to the next one left.
          select(task.done ? task.id : neighbour(task));
          say(task.done ? tr("“{title}” is open again", { title: task.title }) : tr("“{title}” is done", { title: task.title }));
        }
        // Opened again: it travels back up to what's left at once.
        if (task.done) {
          cancelLeaving(task.id);
          prepareFlip(task.id);
        }
        // A task in parts takes them along: ticked, its open parts are ticked with it; opened again, so are they (parts.ts).
        edit(task.id, { done: !task.done });
        const title = quoted(task.title);
        const u = remember(() => {
          const t = latest.current.tasks[task.id];
          if (!t || t.done === task.done) return false;
          cancelLeaving(task.id);
          prepareFlip(task.id);
          edit(task.id, { done: task.done });
          return true;
        }, task.done ? tr("“{title}” is done again", { title }) : tr("“{title}” is open again", { title }));
        if (task.done) return;
        settle(task.id);
        // One left open on an earlier day goes from today's page altogether: that is said, with the way back.
        const { view, selected, todayKey } = latest.current;
        if (view === "day" && selected === todayKey && task.date < todayKey) notify(tr("“{title}” is done", { title }), { label: tr("Undo"), run: () => undoThis(u) });
      },
      parts: (task, next, undone) => void remember(changeParts(task, next), undone),
      dropPart: (task, part) => {
        const rest = (task.parts ?? []).filter((p) => p.id !== part.id);
        // Its line folds away, then it's gone (as a deleted task's does).
        let back = () => false;
        leave(part.id, (done) => foldAway(part.id, done), () => void (back = changeParts(task, rest)));
        const u = remember(() => callOff(part.id) || back(), tr("Part brought back"));
        // With the last open one gone (others may still be folding away), the task is done: that is the news.
        const left = rest.filter((p) => !leaving.current.has(p.id));
        const news = !task.done && left.length > 0 && left.every((p) => p.done) ? tr("“{title}” is done", { title: quoted(task.title) }) : tr("Part removed");
        notify(news, { label: tr("Undo"), run: () => undoThis(u) });
      },
      split: (task) => {
        const offer = offerOf(task);
        if (!offer) return;
        edit(task.id, { parts: partsFrom(offer), partsBase: null, split: null });
        remember(() => {
          const t = latest.current.tasks[task.id];
          if (!t || !t.parts?.length || t.split) return false;
          edit(task.id, { parts: null, partsBase: t.parts, split: offer });
          return true;
        }, tr("Split undone"));
      },
      keepWhole: (task) => {
        const offer = offerOf(task);
        if (!offer) return;
        prepareFlip();
        edit(task.id, { split: null });
        const u = remember(() => {
          const t = latest.current.tasks[task.id];
          if (!t || t.split || t.parts?.length) return false;
          prepareFlip();
          edit(task.id, { split: offer });
          return true;
        }, tr("Split offer is back"));
        notify(tr("Kept as one task"), { label: tr("Undo"), run: () => undoThis(u) });
      },
      writePart: setWritingPart,
      move: (given, date) => {
        if (given.date === date) return;
        const task = kept(given);
        const back = placeBack(task);
        // To a day on screen the row travels to its new place; to one off screen it slides toward it and the day's dot
        // in the calendar answers.
        const commit = () => {
          edit(task.id, { date, position: placeBetween(openOf(date, task.id).at(-1), undefined) });
          speech.act.moved(task.id);
          pulseDayOnRender(date);
        };
        const picked = latest.current.selectedId === task.id;
        if (dayShown(date)) {
          // One brought from the earlier days leaves their group, and the keys go on from the next one there. (At once,
          // while the button they are on is still on the page: they go to its twin.)
          if (picked && !inDay(task.id)) flushSync(() => select(neighbour(task) ?? task.id));
          prepareFlip(task.id);
          commit();
        } else {
          if (picked) select(neighbour(task));
          leave(task.id, (done) => slideAway(task.id, date > task.date, done), commit);
        }
        const u = remember(() => {
          if (picked) select(task.id);
          if (callOff(task.id)) return true;
          if (!dayShown(latest.current.tasks[task.id]?.date ?? "")) appearOnRender(task.id);
          return back();
        }, tr("Moved back to {day}", { day: dayLabel(task.date) }));
        notify(tr("Moved to {day}", { day: dayLabel(date) }), { label: tr("Undo"), run: () => undoThis(u) });
      },
      remove: (given) => {
        const task = kept(given);
        const picked = latest.current.selectedId === task.id;
        if (picked) select(neighbour(task));
        // The row folds away, then it's gone; Undo opens it up again in the same place.
        leave(task.id, (done) => foldAway(task.id, done), () => remove(task.id));
        const title = quoted(task.title);
        const u = remember(() => {
          if (picked) select(task.id);
          if (callOff(task.id)) return true;
          if (latest.current.tasks[task.id]) return false;
          unfoldOnRender(task.id);
          restore(task);
          return true;
        }, tr("Restored “{title}”", { title }));
        notify(tr("Deleted “{title}”", { title }), { label: tr("Undo"), run: () => undoThis(u) });
      },
      goal: (task, goalId) => {
        const was = task.goalId ?? null;
        if (was === goalId) return;
        edit(task.id, { goalId });
        remember(() => {
          const t = latest.current.tasks[task.id];
          if (!t || (t.goalId ?? null) !== goalId) return false;
          edit(task.id, { goalId: was });
          return true;
        }, tr("Goal change undone"));
      },
      size: (task, size) => {
        const was = { size: task.size ?? null, sizeBy: task.sizeBy ?? null };
        if (was.size === size && was.sizeBy === "me") return;
        edit(task.id, { size, sizeBy: "me" });
        remember(() => {
          const t = latest.current.tasks[task.id];
          if (!t || t.size !== size) return false;
          edit(task.id, was);
          return true;
        }, tr("Size change undone"));
      },
      openGoal: (goalId) => {
        // The Roadmap has shown the goal already: from there its sheet opens too.
        setGoalFocus({ id: goalId, open: latest.current.view === "roadmap" });
        showView("goals");
      },
      openComposer: (date) => {
        // Phones: it is written in the bar at the foot, whichever day it is for. (The keys go there within the tap itself:
        // otherwise an iPhone keeps its keyboard to itself.)
        if (latest.current.barDay) {
          if (latest.current.view === "week") setWeekDay(date);
          return writeInBar();
        }
        // One already being written there goes on.
        if (latest.current.composer?.date === date) return void document.querySelector<HTMLElement>("[data-composer]")?.focus();
        wrapUp.current();
        select(null);
        compose(newComposer(date));
      },
      // What's typed into a new task stays with it: the rest of the app doesn't redraw on every key.
      composerChange: (patch) => void Object.assign(latest.current.composer?.draft ?? {}, patch),
      composerSubmit,
      composerCancel: () => compose(null),
    };
  }, [edit, typed, keepWords, writeDraft, remove, restore, notify, remember, undoThis, dayLabel, leave, callOff, openOf, placeBack, neighbour, showView, speech.act]);
  wrapUp.current = () => {
    actions.finishEdit();
    actions.composerSubmit(false);
  };
  // A change still waiting for its row to leave goes in once nobody sees the row: the tab goes behind another, or the page
  // is being closed. Closed, what is being written is kept as well.
  holding.current = (closed) => {
    if (closed) {
      // (Other words are kept as their field is left: a part's, a line in a window. A window that isn't in front takes
      // the keyboard from it without a word, so it is told.)
      const field = document.activeElement;
      if (field instanceof HTMLElement) field.blur();
      if (!document.hasFocus()) field?.dispatchEvent(new FocusEvent("focusout", { bubbles: true }));
      wrapUp.current();
    }
    for (const run of [...leaving.current.values()]) run();
  };

  const focus: Focus =
    focusOn && view === "day"
      ? {
          queue: focusQueue,
          onDone: (t) => {
            if (t.done) return;
            focusDone.current += 1;
            actions.toggle(t);
          },
          onLater: (t) => setLater((l) => [...l.filter((id) => id !== t.id), t.id]),
          onExit: () => setFocus(false),
          onCapture: (title) => {
            // A jotted-down thought waits until the end (the stage itself says it's kept).
            const id = create({ title, description: "", date: selected, done: false });
            rememberAdded([id]);
            setLater((l) => [...l, id]);
          },
        }
      : null;

  // The tab shows what's left today: a gentle cue when the window is in the background.
  const leftToday = byDate(todayKey).filter((t) => !t.done).length;
  useEffect(() => {
    document.title = leftToday ? `${tr("{n} to do today", { n: num(leftToday) })} · Hyperanchor` : "Hyperanchor";
  }, [leftToday, lang]);

  const moveAllToToday = (given: Task[]) => {
    // (one ticked a moment ago is still among them, on its way out: it is done where it was)
    const list = given.filter((t) => !t.done);
    if (!list.length) return;
    prepareFlip();
    // To the end of today, in the order they stood in.
    let position = placeBetween(openOf(todayKey).at(-1), undefined);
    for (const t of list) edit(t.id, { date: todayKey, position: position++ });
    const u = remember(() => {
      const back = list.filter((t) => latest.current.tasks[t.id]);
      prepareFlip();
      back.forEach((t) => edit(t.id, { date: t.date, position: t.position }));
      return back.length > 0;
    }, trn(list.length, "Moved back", "Moved {n} tasks back"));
    notify(trn(list.length, "Moved {n} task to today", "Moved {n} tasks to today"), { label: tr("Undo"), run: () => undoThis(u) });
  };

  /** The tasks that came from the Roadmap: one more goes under those that still lead its day, so several written or moved
   *  there in a row stand in that order. */
  const fromMap = useRef(new Set<string>());
  const placesFromMap = useCallback(
    () =>
      placesOnTop((open) => {
        const other = open.findIndex((t) => !fromMap.current.has(t.id));
        return other < 0 ? open.length : other;
      }),
    [placesOnTop],
  );
  const { take, giveBack, dismiss, offer } = goalStore;
  // Tasks offers one step a day for each goal: a goal whose step was added or waved away today rests until tomorrow.
  const [rested, setRested] = useState<ReadonlySet<string>>(NO_GOALS);
  useEffect(() => setRested(readRested(todayKey)), [todayKey, account]);
  const rest = useCallback((goalId: string, on: boolean) => {
    setRested((prev) => {
      if (prev.has(goalId) === on) return prev;
      const next = new Set(prev);
      if (on) next.add(goalId);
      else next.delete(goalId);
      saveRested(latest.current.todayKey, next);
      return next;
    });
  }, []);
  /** A step the AI suggested for a goal becomes a task on its day (today, if that day has passed). Undo takes it back. */
  const addStep = useCallback(
    (step: GoalStep) => {
      const today = latest.current.todayKey;
      const date = step.day < today ? today : step.day;
      prepareFlip();
      const id = create(
        { title: step.title, description: "", date, done: false, position: placesOnTop()(date), goalId: step.goalId, size: minutesToSize(step.minutes), sizeBy: "ai" },
        step.id,
      );
      take(step);
      rest(step.goalId, true);
      pulseDayOnRender(date);
      const u = remember(() => {
        if (!latest.current.tasks[id]) return false;
        prepareFlip();
        takeBack(id);
        giveBack(step);
        rest(step.goalId, false);
        return true;
      }, tr("Step taken back"));
      notify(date === today ? tr("Added to today") : tr("Added for {day}", { day: dayLabel(date) }), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [create, takeBack, take, giveBack, rest, placesOnTop, remember, undoThis, notify, dayLabel],
  );
  // What the person's own history offers for the day on screen (the Day view; today or one of the days ahead), and
  // what they waved away of it, kept on this device.
  const habitDay = view === "day" && selected >= todayKey && selected <= ymd(addDays(parseYmd(todayKey), HABIT_REACH)) ? selected : null;
  const { habits, usual } = useHabits(account, habitDay, todayKey);
  const [passed, setPassed] = useState<Passed>(NO_PASSES);
  useEffect(() => setPassed(readPassed(account, todayKey)), [todayKey, account]);
  const pass = useCallback(
    (change: (was: Passed) => Passed) => {
      setPassed((prev) => {
        const next = change(prev);
        if (next !== prev) savePassed(account, next);
        return next;
      });
    },
    [account],
  );
  // What was taken or waved away of a day's offers since the page was opened (not kept): the day's "Suggested" is
  // worked out as if it hadn't been and only then loses those lines, so the ones left stay where they are.
  const [dealt, setDealt] = useState<Dealt[]>(NOTHING_DEALT);
  /**
   * What a day's "Suggested" offers becomes tasks of that day, at its top, in the order offered: the goals' steps (each
   * taken up; on today, its goal then rests until tomorrow) and the things the person keeps doing. Each travels from
   * its line to its place among the tasks. One Undo takes them all back, and they are on offer again.
   */
  const addOffers = useCallback(
    (date: string, steps: GoalStep[], kept: Habit[]) => {
      const n = steps.length + kept.length;
      if (!n) return;
      const today = latest.current.todayKey;
      // Only what is done on today's page rests a goal (a day ahead offers its own steps, whatever today did).
      const rests = date === today;
      prepareFlip();
      const place = placesOnTop();
      const made: { id: string; row: string; step?: GoalStep; habit?: string }[] = [];
      for (const step of steps) {
        const id = create(
          { title: step.title, description: "", date, done: false, position: place(date), goalId: step.goalId, size: minutesToSize(step.minutes), sizeBy: "ai" },
          step.id,
        );
        take(step);
        if (rests) rest(step.goalId, true);
        carryFlip(step.id, id);
        made.push({ id, row: step.id, step });
      }
      for (const habit of kept) {
        const id = create({ title: habit.title, description: "", date, done: false, position: place(date), goalId: habit.goalId });
        carryFlip(habitRow(habit), id);
        made.push({ id, row: habitRow(habit), habit: habit.key });
      }
      setDealt((was) => [...was, ...made.map((x) => ({ day: date, task: x.id, step: x.step, habit: x.habit }))]);
      // Taken after all: what was said against it before no longer counts.
      if (kept.length) pass((was) => kept.reduce((p, h) => withoutPasses(p, h.key), was));
      pulseDayOnRender(date);
      const u = remember(
        () => {
          const left = made.filter((x) => latest.current.tasks[x.id]);
          if (!left.length) return false;
          prepareFlip();
          for (const x of left) {
            carryFlip(x.id, x.row);
            if (x.step) {
              takeBack(x.id);
              giveBack(x.step);
              // (the same day still: tomorrow the goal rests, or not, for what was done tomorrow)
              if (rests && latest.current.todayKey === today) rest(x.step.goalId, false);
            } else remove(x.id);
          }
          return true;
        },
        n === 1 && steps.length ? tr("Step taken back") : trn(n, "Task removed", "{n} tasks removed"),
      );
      const message = n > 1 ? trn(n, "Added {n} task", "Added {n} tasks") : date === today ? tr("Added to today") : tr("Added for {day}", { day: dayLabel(date) });
      notify(message, { label: tr("Undo"), run: () => undoThis(u) });
    },
    [create, remove, takeBack, take, giveBack, rest, pass, placesOnTop, remember, undoThis, notify, dayLabel],
  );
  /** A suggested step waved away (on the page of `day`): on today's, its goal then rests until tomorrow. */
  const dismissStep = useCallback(
    (day: string, step: GoalStep) => {
      const today = latest.current.todayKey;
      const rests = day === today;
      prepareFlip();
      dismiss(step);
      if (rests) rest(step.goalId, true);
      setDealt((was) => [...was, { day, step }]);
      const u = remember(() => {
        prepareFlip();
        offer(step);
        if (rests && latest.current.todayKey === today) rest(step.goalId, false);
        setDealt((was) => was.filter((x) => x.task || x.step?.id !== step.id));
        return true;
      }, tr("Suggestion brought back"));
      notify(tr("Suggestion dismissed"), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [dismiss, offer, rest, remember, undoThis, notify],
  );
  /** A thing offered from the person's history, waved away for that day. Undo brings it back. */
  const passHabit = useCallback(
    (day: string, habit: Habit) => {
      prepareFlip();
      pass((was) => withPass(was, habit.key, day, true));
      const u = remember(() => {
        prepareFlip();
        pass((was) => withPass(was, habit.key, day, false));
        return true;
      }, tr("Suggestion brought back"));
      notify(tr("Suggestion dismissed"), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [pass, remember, undoThis, notify],
  );
  /** A step of the person's own, written on a goal's sheet: a task for today, tied to the goal. */
  const newStep = useCallback((goal: Goal, title: string) => void write({ title, date: latest.current.todayKey, goalId: goal.id }), [write]);
  /** Steps put into Tasks from the Roadmap (one's own, the way round an obstacle, or Claude's for the days with nothing
   *  planned): each a task at the top of its day (today, if that day has passed), tied to its goal. One Undo takes them
   *  all back. */
  const addFromMap = useCallback(
    (steps: MapStep[], onUndo?: () => void) => {
      const n = steps.length;
      if (!n) return;
      const today = latest.current.todayKey;
      const dayOf = (s: MapStep) => (s.date < today ? today : s.date);
      const place = placesFromMap();
      const ids = steps.map((s) => {
        const date = dayOf(s);
        const size = s.minutes ? { size: minutesToSize(s.minutes), sizeBy: "ai" as const } : {};
        return create({ title: s.title, description: "", date, done: false, position: place(date), goalId: s.goalId, ...size });
      });
      ids.forEach((id) => fromMap.current.add(id));
      const u = rememberAdded(ids, trn(n, "Step removed", "{n} steps removed"), onUndo);
      const date = dayOf(steps[0]);
      const message = n > 1 ? trn(n, "Added {n} step", "Added {n} steps") : date === today ? tr("Added to today") : tr("Added for {day}", { day: dayLabel(date) });
      notify(message, { label: tr("Undo"), run: () => undoThis(u) });
    },
    [create, placesFromMap, rememberAdded, notify, undoThis, dayLabel],
  );
  /** A step ticked off on the Roadmap (or opened again), with a way back. */
  const tickFromMap = useCallback(
    (task: Task) => {
      actions.toggle(task);
      // Toggling remembered how to take it back: the toast's Undo is that one.
      const u = undos.current.at(-1);
      const title = quoted(task.title);
      notify(task.done ? tr("“{title}” is open again", { title }) : tr("“{title}” is done", { title }), u && { label: tr("Undo"), run: () => undoThis(u) });
    },
    [actions, notify, undoThis],
  );
  /** Steps given another day on the Roadmap, one of them or all the ones left behind: they go to the top of that day, in
   *  the order they were planned. One Undo puts them all back. */
  const moveFromMap = useCallback(
    (steps: Task[], date: string) => {
      if (!steps.length) return;
      const today = latest.current.todayKey;
      const list = [...steps].sort((p, q) => p.date.localeCompare(q.date) || placeOf(p) - placeOf(q));
      const place = placesFromMap();
      for (const t of list) edit(t.id, { date, position: place(date) });
      list.forEach((t) => fromMap.current.add(t.id));
      const n = list.length;
      const u = remember(
        () => {
          const back = list.filter((t) => latest.current.tasks[t.id]);
          back.forEach((t) => {
            edit(t.id, { date: t.date, position: t.position });
            fromMap.current.delete(t.id);
          });
          return back.length > 0;
        },
        n === 1 ? tr("Moved back to {day}", { day: dayLabel(list[0].date) }) : trn(n, "Moved {n} step back", "Moved {n} steps back"),
      );
      const message = n > 1 && date === today ? trn(n, "Moved {n} step to today", "Moved {n} steps to today") : tr("Moved to {day}", { day: dayLabel(date) });
      notify(message, { label: tr("Undo"), run: () => undoThis(u) });
    },
    [placesFromMap, edit, remember, undoThis, notify, dayLabel],
  );
  const { update: updateGoal } = goalStore;
  /** A goal marked as reached, said with a way back (on the Goals page its card comes back from the shelf). */
  const reachedGoal = useCallback(
    (goal: Goal) => {
      const u = remember(() => (goalsRef.current ? goalsRef.current.reopen(goal.id) : updateGoal(goal.id, { reached: false }), true), tr("Goal is open again"));
      notify(tr("Goal reached"), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [updateGoal, remember, undoThis, notify],
  );
  /** A goal marked as reached on the Roadmap, while its moment lasts (it is said once that is over). */
  const [onMap, setOnMap] = useState<Goal | null>(null);
  /** A goal changed from the Roadmap (reached, or due on another day), with a way back. */
  const changeFromMap = useCallback(
    (goal: Goal, change: { reached: true } | { due: string; dueKind: "day" }) => {
      updateGoal(goal.id, change);
      if ("reached" in change) return reducedMotion() ? reachedGoal(goal) : setOnMap({ ...goal, reachedAt: new Date().toISOString() });
      const u = remember(() => (updateGoal(goal.id, { due: goal.due, dueKind: goal.dueKind }), true), tr("Date put back"));
      notify(tr("Moved to {day}", { day: dayLabel(change.due) }), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [updateGoal, reachedGoal, remember, undoThis, notify, dayLabel],
  );
  /** An obstacle that isn't the person's, taken off the Roadmap. Undo puts it back. */
  const removeObstacle = useCallback(
    (o: Obstacle) => {
      void takeOff(o).then((ok) => {
        if (!ok) notify(tr("Couldn’t remove it just now. Try again in a moment."));
      });
      const u = remember(() => (void putBack(o), true), tr("Obstacle put back"));
      notify(tr("Obstacle removed"), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [takeOff, putBack, remember, undoThis, notify],
  );
  // What Today offers from the goals: the steps suggested for the open ones that have AI planning on.
  const suggested = useMemo(() => {
    if (!voice) return [];
    const planned = new Set(goalStore.goals.filter((g) => g.ai && !g.reachedAt).map((g) => g.id));
    return goalStore.steps.filter((s) => planned.has(s.goalId));
  }, [goalStore.goals, goalStore.steps, voice]);

  const openVoice = useCallback(() => {
    // A task being written is kept (as a click elsewhere would keep it) before the screen takes over.
    wrapUp.current();
    // Started during the click (or the key press): Safari lets the microphone's meter run only then.
    primeAudio();
    speech.act.open();
    // (what was said in passing a moment ago doesn't come back after it)
    hush();
  }, [speech.act, hush]);
  // Offered only where the server can do the sorting (it has an Anthropic key); until the AI is allowed, it asks first.
  const speakNow = useCallback(() => {
    if (!ai) return aiGate.ask(openVoice);
    // Allowed before the AI's window spoke of the words shown while speaking: whether they may is asked once, here,
    // where the browser can show them. Speak opens after either answer.
    if (aiGate.words === null && canShowWords(transcribe)) return aiGate.askWords(openVoice);
    openVoice();
  }, [ai, aiGate, openVoice, transcribe]);
  const speak = voice ? speakNow : undefined;
  /** A new task on the day it is meant for: in its place in Day and in Week; from any other page, on that day's page. */
  const newTask = useCallback(() => {
    const { view, dayMeant, barDay } = latest.current;
    if (barDay) return actions.openComposer(barDay);
    if (view !== "day" && view !== "week") openDay(dayMeant);
    // (phones: the bar comes with the page)
    if (matches(PHONE)) return writeInBar();
    actions.openComposer(dayMeant);
  }, [actions, openDay]);
  // Today's AI tokens are used up: Speak gives way to a task written by hand (as N would open it).
  const writeInstead = useCallback(() => {
    speech.act.cancel();
    newTask();
  }, [speech.act, newTask]);
  // What the spoken language is guessed from: the latest task titles (gathered only while someone needs them).
  const wantsSample = speech.stage !== "off" || !!sheet;
  const sample = useMemo(
    () =>
      wantsSample
        ? Object.values(latest.current.tasks)
            .sort((a, b) => (a.updatedAt < b.updatedAt ? 1 : -1))
            .slice(0, 40)
            .map((t) => t.title)
        : [],
    [wantsSample],
  );

  /**
   * The list of `day` comes on behind Speak's screen, from its top, to be there when the screen goes. What this answers
   * leads back to where the person was, for when nothing comes of it. In focus they stay with their task (null).
   */
  const showSpoken = useCallback(
    (day: string) => {
      const { view, selected, focusOn } = latest.current;
      if (focusOn) return null;
      const list = scroller.current;
      const from = { list: list?.scrollTop ?? 0, page: window.scrollY };
      const scroll = (to: typeof from) => {
        list?.scrollTo({ top: to.list });
        window.scrollTo({ top: to.page });
      };
      if (view !== "day") setView("day");
      if (selected !== day) selectDate(day);
      setSelectedId(null);
      scroll({ list: 0, page: 0 });
      return () => {
        if (selected !== day) selectDate(selected);
        if (view !== "day") showView(view);
        else scroll(from);
      };
    },
    [selectDate, showView],
  );
  // What was said leads its day's list for as long as the person looks at it; the next time, it stands where it belongs.
  useEffect(() => {
    if (spoken && (view !== "day" || selected !== spoken.day)) speech.act.forget();
  }, [spoken, view, selected, speech.act]);
  // Speak reads the app as it is when something is said (useSpeak.ts).
  speakApp.current = {
    tasks,
    todayKey,
    weekStart,
    day: view === "day" && selected >= todayKey ? selected : todayKey,
    editing: editing?.id ?? null,
    create: (task) => {
      const id = create(task);
      // (in focus it waits at the end, like a thought written down there)
      if (latest.current.focusOn) setLater((l) => [...l, id]);
      return id;
    },
    edit,
    remove,
    restore,
    atTop: (date) => placesOnTop()(date),
    show: showSpoken,
    remember,
    undoThis,
    notify,
    dayLabel,
    titles: () => sample,
    onSpent: askUsage,
    speak: speakNow,
  };

  // ── Moved by hand ───────────────────────────────────────────────────────────
  /** ⌥↑ / ⌥↓: nudges the selected task up or down its day. */
  const nudge = useCallback(
    (task: Task, dir: -1 | 1) => {
      // (one from an earlier day, on today's page, stands by its date)
      if (task.done || !dayShown(task.date)) return;
      const list = openOf(task.date);
      const j = list.findIndex((t) => t.id === task.id) + dir;
      if (j < 0 || j >= list.length) return;
      const rest = list.filter((t) => t.id !== task.id);
      const back = placeBack(task);
      prepareFlip(task.id);
      followOnRender(task.id);
      edit(task.id, { position: positionAt(rest, j) });
      speech.act.moved(task.id, rest[j]?.id);
      remember(back, tr("Order restored"));
      say(tr("{done} of {total}", { done: num(j + 1), total: num(list.length) }));
    },
    [openOf, edit, positionAt, remember, placeBack, say, speech.act],
  );

  /** A dropped task takes the place it was dropped in — another day, or another spot on its own day. */
  const dropTask = useCallback(
    (dragged: Task, target: DropTarget) => {
      const task = latest.current.tasks[dragged.id];
      if (!task) return;
      // What it was dropped among: the day's open tasks, with what was just said before them, some of it for other days
      // (Speak). Its place is counted among the day's own.
      const [day] = latest.current.sections;
      const shown = day?.spoken && day.date === target.date ? day.tasks.filter((t) => !t.done) : openOf(target.date);
      const own = shown.findIndex((t) => t.id === task.id);
      if (target.date === task.date && (target.index === null || own < 0 || own === target.index)) return;
      const rows = shown.filter((t) => t.id !== task.id);
      const ofDay = (list: Task[]) => list.filter((t) => t.date === target.date);
      const back = placeBack(task);
      prepareFlip(task.id);
      // Dropped on a place in a list: that place. Dropped on a day (in the calendar, in the month): the end of it.
      const index = target.index ?? rows.length;
      edit(task.id, { date: target.date, position: positionAt(ofDay(rows), ofDay(rows.slice(0, index)).length) });
      speech.act.moved(task.id, rows[index]?.id);
      setSelectedId(dayShown(target.date) ? task.id : null);
      if (target.date === task.date) return void remember(back, tr("Order restored"));
      const u = remember(back, tr("Moved back to {day}", { day: dayLabel(task.date) }));
      notify(tr("Moved to {day}", { day: dayLabel(target.date) }), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [openOf, edit, notify, positionAt, remember, undoThis, dayLabel, placeBack, speech.act],
  );

  // ── First visit ─────────────────────────────────────────────────────────────
  const [welcomed, setWelcomed] = useState(() => {
    try {
      return localStorage.getItem("hyperanchor:welcomed") === "yes";
    } catch {
      return true;
    }
  });
  const markWelcomed = useCallback(() => {
    setWelcomed(true);
    try {
      localStorage.setItem("hyperanchor:welcomed", "yes");
    } catch {}
  }, []);
  const hasAny = Object.keys(tasks).length > 0;
  useEffect(() => {
    if (hasAny && !welcomed) markWelcomed();
  }, [hasAny, welcomed, markWelcomed]);
  const addExamples = useCallback(() => {
    // (on a phone, short enough to be read whole on their one line)
    const examples = matches(TOUCH)
      ? [tr("Tap my circle to tick me off"), tr("Swipe me left for tomorrow"), tr("Try Focus: one task at a time")]
      : [tr("Tick this off: click the circle, or select it and press Space"), tr("Drag me onto another day in Week"), tr("Press F to focus on one task at a time")];
    const date = latest.current.todayKey;
    const place = placesOnTop();
    rememberAdded(examples.map((title) => create({ title, description: "", date, done: false, position: place(date) })));
    markWelcomed();
  }, [create, placesOnTop, rememberAdded, markWelcomed]);
  // Whether the days on screen are known whole: they have come from the server, and today what's left from earlier days
  // too. If not, why, once that is known.
  const today = view === "day" && selected === todayKey;
  const ready = (view === "day" ? covers(selected, selected) : covers(from, to)) && (!today || openLoaded);
  const unread = ready || !isPlanner(view) ? null : (missing(from, to) ?? (today ? openMissing : null));
  // (someone without a name comes with their address in its place: that is no way to greet a person)
  const firstName = user.name.includes("@") ? "" : user.name.split(" ")[0];
  const welcome: Welcome =
    today && ready && !welcomed && !hasAny
      ? {
          name: firstName,
          onExamples: addExamples,
          onOwn: () => {
            markWelcomed();
            newTask();
          },
        }
      : null;

  /** Opens a task's day, with the task picked (a done one: in Done, which opens for it). */
  const openTask = useCallback(
    (task: Task) => {
      if (latest.current.focusOn) setFocus(false);
      if (task.done) setCompletedOpen(true);
      openDay(task.date);
      setSelectedId(task.id);
    },
    [openDay, setFocus],
  );
  const openFound = useCallback(
    (task: Task) => {
      merge([task]);
      openTask(task);
    },
    [merge, openTask],
  );
  /** Focus, on the day it is meant for, if something is left to do there. */
  const startFocus = useCallback(() => {
    const { hasOpen, dayMeant, barDay } = latest.current;
    if (!hasOpen) return;
    openDay(barDay ?? dayMeant);
    setFocus(true);
  }, [openDay, setFocus]);

  // ── Global pointer + keyboard handling ─────────────────────────────────────
  useEffect(watchPresses, []);
  useEffect(() => {
    // A click elsewhere keeps what is being written, and lets go of the picked task. (A finger that scrolls does neither.)
    const onDown = (e: PointerEvent) => {
      const at = (sel: string) => (e.target as Element).closest?.(sel);
      // (a menu opened from what is being written, and what the app says in passing, aren't elsewhere)
      if (at('[data-editing="true"], [data-floating], [data-toast]')) return;
      const row = at("[data-task-row]");
      afterPress((clicked) => {
        if (!clicked) return;
        wrapUp.current();
        if (!row) setSelectedId(null);
      });
    };
    const step = (dir: number) => {
      const l = latest.current;
      if (l.view === "day" || l.view === "week") selectDate(ymd(addDays(parseYmd(l.selected), dir * (l.view === "day" ? 1 : 7))));
      else if (l.view === "month") setCal(({ y, m }) => monthOf(ymd(new Date(y, m + dir, 1))));
      else if (l.view === "analytics") stepStats(dir);
    };
    /** The keys that scroll a page, for the work area (on a computer it scrolls inside the window, which doesn't). */
    const scroll = (k: string) => {
      const el = scroller.current;
      if (!el || matches(PHONE)) return false;
      const page = el.clientHeight * 0.9;
      const top = { PageDown: el.scrollTop + page, PageUp: el.scrollTop - page, Home: 0, End: el.scrollHeight }[k];
      if (top === undefined) return false;
      el.scrollTo({ top });
      return true;
    };
    const views: Record<string, View> = { d: "day", w: "week", m: "month", g: "goals", r: "roadmap", a: "analytics" };
    const onKey = (e: KeyboardEvent) => {
      const k = keyOf(e);
      const command = (e.metaKey || e.ctrlKey) && !e.altKey;
      const layered = isLayered();
      // ⌘K / Ctrl K searches from anywhere, even mid-typing.
      if (command && k === "k") {
        e.preventDefault();
        if (!layered) setSearching(true);
        return;
      }
      // ⌘Z / Ctrl Z takes back the last action; text fields keep their own undo (the agent's has none until it is written in).
      if (command && !e.shiftKey && k === "z") {
        if ((isTyping(e.target) && !(e.target as HTMLElement).matches("[data-untouched]")) || layered) return;
        e.preventDefault();
        return undoLast();
      }
      if (e.defaultPrevented || e.isComposing || e.metaKey || e.ctrlKey || isTyping(e.target) || layered) return;
      const l = latest.current;
      const at = e.target instanceof Element ? e.target : null;
      const acts = k === " " || k === "Enter" || k === "Backspace" || k === "Delete";
      // A task's own controls answer these keys themselves (a part's box ticks that part, not the picked task), and so
      // does a button reached from the keyboard (Tab to Focus mode's timer: Space opens its menu rather than finishing
      // the task). One just clicked keeps the focus but not the keys (a key makes it :focus-visible too; the pointer is
      // still on it).
      if (acts && at?.closest("[data-task-row]") && !at.matches("[data-task-row]")) return;
      if ((k === " " || k === "Enter") && at?.closest(":is(button, a[href], [role='button']):focus-visible:not(:hover)")) return;
      // Held down, only the arrows go on: a key that ticks, deletes or opens does it once.
      if (e.repeat && !/^(Arrow|Page)/.test(k)) return void (acts && e.preventDefault());
      // Goals has keys of its own (the arrows go through the cards, Enter opens one): only the app-wide ones act there.
      if (l.view === "goals" && !views[k] && !["f", "t", "v", "/", "[", "?", ","].includes(k)) return;
      // So do the arrows on the Roadmap (from goal to goal).
      if (l.view === "roadmap" && k.startsWith("Arrow")) return;
      const rows = isPlanner(l.view) || l.view === "agent" ? rowsShown() : [];
      // The picked task, while its row is on the page and nothing is being written.
      const i = l.editing || l.composer ? -1 : rows.findIndex((r) => r.dataset.taskRow === l.selectedId);
      const sel = i < 0 ? undefined : l.tasks[l.selectedId!];
      if (e.altKey) {
        if (sel && (k === "ArrowUp" || k === "ArrowDown")) {
          e.preventDefault();
          nudge(sel, k === "ArrowUp" ? -1 : 1);
        }
        return;
      }

      if (l.focusOn && l.view === "day") {
        // Focus mode has no list to move through: Space finishes the task, → puts it off, N jots a thought down,
        // Esc or F leaves. The day stays put while focusing.
        if (k === " ") {
          if (l.focusTask && !l.focusTask.done) {
            focusDone.current += 1;
            actions.toggle(l.focusTask);
          }
        } else if (k === "ArrowRight") {
          const t = l.focusTask;
          if (t && !t.done && l.focusNext) setLater((ids) => [...ids.filter((id) => id !== t.id), t.id]);
        } else if (k === "n") document.getElementById("focus-capture")?.focus();
        else if (k === "Escape" || k === "f") setFocus(false);
        else if (k === "ArrowLeft" || k === "ArrowUp" || k === "ArrowDown" || k === "Enter" || k === "Backspace" || k === "Delete") return;
        if (k === " " || k === "ArrowRight" || k === "n" || k === "Escape" || k === "f") return e.preventDefault();
      }
      if (views[k]) showView(views[k]);
      else if (k === "f") startFocus();
      else if (k === "t") {
        goToday();
        if (l.view === "roadmap") roadmapRef.current?.today();
        else if (l.view === "goals" || l.view === "agent") showView("day");
      } else if (k === "n") newTask();
      else if (k === "v" && speak) speak();
      else if (k === "ArrowLeft" || k === "ArrowRight") step(k === "ArrowLeft" ? -1 : 1);
      else if ((k === "ArrowDown" || k === "ArrowUp") && rows.length && !l.editing && !l.composer) {
        // From the picked task; else from the row the keyboard is in (a box just ticked with the pointer); else from the end.
        const from = i < 0 ? rows.findIndex((r) => r.contains(document.activeElement)) : i;
        const to = k === "ArrowDown" ? from + 1 : from < 0 ? rows.length - 1 : from - 1;
        // (from one of its controls back to the row itself: the arrows go from row to row)
        if (at !== rows[i]) rows[i]?.focus({ preventScroll: true });
        setSelectedId(rows[Math.min(rows.length - 1, Math.max(0, to))].dataset.taskRow!);
      } else if (sel && k === "Enter") actions.startEdit(sel.id);
      else if (sel && k === " ") actions.toggle(sel, true);
      else if (sel && (k === "Backspace" || k === "Delete")) actions.remove(sel);
      else if (k === "/") setSearching(true);
      else if (k === "[") toggleSidebar();
      else if (k === "]" && l.view === "analytics" && voice) showSummary();
      else if (k === "?") setSheet("shortcuts");
      else if (k === ",") setSheet("general");
      else if (k === "Escape") {
        // The Roadmap's open goal closes, wherever the keyboard is (a dialog or menu over it went first).
        if (l.view === "roadmap") roadmapRef.current?.close();
        wrapUp.current();
        setSelectedId(null);
      } else if (!scroll(k)) return;
      e.preventDefault();
    };
    window.addEventListener("pointerdown", onDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("pointerdown", onDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [actions, selectDate, showView, goToday, newTask, startFocus, setFocus, nudge, undoLast, speak, say, toggleSidebar, showSummary, stepStats, voice]);

  // The address follows the view and the date. A new view is a step in history, so Back returns to the last one; so are
  // another kind of period in Analytics, and a goal opened on the Roadmap, which Back closes. A new date, or the next
  // goal, only replaces the address (address.ts). A reload or a bookmark comes back to the same place.
  const goingBack = useRef(false);
  useEffect(() => {
    const q = new URLSearchParams();
    if (view !== "day") q.set("view", view);
    if (view === "analytics") {
      if (stats.period !== "week") q.set("period", stats.period);
      if (offset) q.set("date", stats.day!);
    } else if (isPlanner(view)) {
      const shownMonth = view === "month" && (cal.y !== monthOf(selected).y || cal.m !== monthOf(selected).m);
      const date = shownMonth ? ymd(new Date(cal.y, cal.m, 1)) : selected;
      if (date !== todayKey) q.set("date", date);
    } else if (view === "roadmap" && mapGoal) q.set("goal", mapGoal);
    const search = q.toString() ? `?${q}` : "";
    if (search === window.location.search || goingBack.current) return keepAddress();
    const was = fromAddress(voice);
    const to = search || window.location.pathname;
    // `overRoad`: a goal opened from the road itself, one step back. Closed, that is where it goes.
    const { overRoad = false } = (window.history.state ?? {}) as { overRoad?: boolean };
    const opened = !!mapGoal && !was.goal;
    if (was.view !== view || opened || (view === "analytics" && was.stats.period !== stats.period))
      pushAddress(to, { overRoad: opened && was.view === view });
    else if (was.goal && !mapGoal && overRoad) {
      goingBack.current = true;
      keepAddress();
      window.history.back();
    } else replaceAddress(to, { overRoad });
  }, [view, selected, cal, stats, offset, todayKey, voice, mapGoal]);
  // (The Roadmap finds your place on the road by itself: the browser isn't to scroll it on the way back.)
  useEffect(() => {
    window.history.scrollRestoration = view === "roadmap" ? "manual" : "auto";
  }, [view, mapGoal]);
  useEffect(() => {
    const back = () => {
      goingBack.current = false;
      keepAddress();
      const { view: v, date, stats, goal } = fromAddress(voice);
      wrapUp.current();
      if (v !== "day" && latest.current.focusOn) setFocus(false);
      // (Only the planner's addresses say a day: behind any other page it stays where it was.)
      if (isPlanner(v)) {
        const key = date ?? latest.current.todayKey;
        setSelected(key);
        setMini(monthOf(key));
        setCal(monthOf(key));
      }
      if (v === "analytics") setStats(stats);
      setSelectedId(null);
      setMapGoal(goal);
      setView(v);
    };
    window.addEventListener("popstate", back);
    return () => window.removeEventListener("popstate", back);
  }, [setFocus, voice]);

  // A new page, and a new day, starts at its top before it is seen (the work area scrolls on computers, the window on
  // phones); a task picked on it then brings itself into view. Week sees to it itself (it may start at today), and so does
  // the Roadmap (it starts where you are on it).
  const dayOnTop = view === "day" ? selected : null;
  useLayoutEffect(() => {
    if (view === "week" || view === "roadmap") return;
    scroller.current?.scrollTo({ top: 0 });
    window.scrollTo({ top: 0 });
  }, [view, dayOnTop]);

  // Rows that changed place move from where they were (motion.ts), before the browser paints the new layout.
  useLayoutEffect(() => {
    playFlip();
  });

  // A page left open comes again by itself once the site has a newer version, but never in the middle of something: what is
  // being saved, said, planned or written by Claude here would be cut short, and words for the agent lost. What was done a
  // moment ago can still be taken back (⌘Z), and a line that was just opened written on.
  useNewVersion(
    version,
    scroller,
    (untouched) =>
      !(saving || waiting || goalStore.saving || goalStore.waiting || settling.length || leaving.current.size) &&
      !(toast || talking || agent.doing || agent.draft.current.trim() || stepsOnOffer() || writingSummary()) &&
      (untouched > LATELY || !(editing || composer || writingPart || undos.current.length)),
  );

  // ── Layout ──────────────────────────────────────────────────────────────────
  const sync = { saving: saving || goalStore.saving, waiting: waiting + goalStore.waiting, trouble: trouble ?? goalStore.trouble };
  const tableState = { todayKey, goals: goalStore.goals, selectedId, editing, composer, sizing, writingPart, bar: barDay ? { date: barDay, writing: barWriting } : null };
  const dayTasks = byDate(selected);
  const openAccount = (button: HTMLElement) => {
    if (!onPhone) return setAccountMenu((a) => (a ? null : button));
    menuButton.current = button;
    wrapUp.current();
    setAside(true);
  };
  const goPage = (p: Page) => {
    // (Analytics, from Analytics: back to the period running now.)
    if (p === "analytics" && view === p) return goToday();
    if (p !== "tasks") return showView(p);
    if (!isPlanner(view)) return showView(lastPlanner.current);
    showView("day");
    goToday(); // (last: from Month, showView goes to the day marked there)
  };

  // What the bar says and where its arrows lead, for the page on screen. (The last way is for the narrowest bars: there the
  // weekday, the year or the end of the month's name goes, so that nothing is cut off mid-word.)
  const sel = parseYmd(selected);
  const now = parseYmd(todayKey);
  const pickDay = (button: HTMLElement) => {
    setMini(monthOf(selected)); // (it opens on the month of the day on screen, wherever it was left)
    setPicking((p) => (p ? null : button));
  };
  let head: Head;
  let nav: Nav | undefined;
  if (view === "day") {
    const name = relativeDay(selected, todayKey);
    const y = otherYear(sel, todayKey);
    const ways: Way[] = name
      ? [[name, `${midSentence(formatLong(sel))}${y}`], [name, `${midSentence(formatMedium(sel))}${y}`], [name]]
      : [[dayName(sel), `${formatDayMonth(sel)}${y}`], [dayName(sel), `${formatShort(sel)}${y}`], [`${formatMedium(sel)}${y}`], [`${formatShort(sel)}${y}`]];
    head = { ways, onTitle: pickDay, titleOpen: !!picking };
    nav = {
      prev: tr("Previous day"),
      next: tr("Next day"),
      onPrev: () => selectDate(ymd(addDays(sel, -1))),
      onNext: () => selectDate(ymd(addDays(sel, 1))),
      back: selected !== todayKey ? { label: tr("Back to today"), onClick: goToday } : undefined,
    };
  } else if (view === "week") {
    const start = startOfWeek(sel);
    const end = addDays(start, 6);
    const weeks = Math.round(dayDiff(start, startOfWeek(now)) / 7);
    const range = shortRange(start, end, now.getFullYear());
    const days = shortRange(start, end, end.getFullYear());
    const near = weeks === 0 ? tr("This week") : weeks === -1 ? tr("Last week") : weeks === 1 ? tr("Next week") : null;
    head = {
      ways: near ? [[near, range], [near], [days]] : [[tr("Week of {date}", { date: formatShort(start) }), range], [range], [days]],
      onTitle: pickDay,
      titleOpen: !!picking,
    };
    nav = {
      prev: tr("Previous week"),
      next: tr("Next week"),
      onPrev: () => selectDate(ymd(addDays(sel, -7))),
      onNext: () => selectDate(ymd(addDays(sel, 7))),
      back: weeks !== 0 ? { label: tr("Back to this week"), onClick: goToday } : undefined,
    };
  } else if (view === "month") {
    const short = MONTHS_SHORT[cal.m];
    head = { ways: [[MONTHS[cal.m], String(cal.y)], [short[0].toUpperCase() + short.slice(1), String(cal.y)]] };
    nav = {
      prev: tr("Previous month"),
      next: tr("Next month"),
      onPrev: () => setCal(({ y, m }) => monthOf(ymd(new Date(y, m - 1, 1)))),
      onNext: () => setCal(({ y, m }) => monthOf(ymd(new Date(y, m + 1, 1)))),
      back: cal.y !== now.getFullYear() || cal.m !== now.getMonth() ? { label: tr("Back to this month"), onClick: goToday } : undefined,
    };
  } else if (view === "goals") {
    const open = goalStore.goals.filter((g) => !g.reachedAt).length;
    head = { ways: open ? [[tr("Goals"), trn(open, "{n} active", "{n} active")], [tr("Goals")]] : [[tr("Goals")]] };
  } else if (view === "agent") {
    head = { ways: [[tr("Agent")]] };
  } else if (view === "roadmap") {
    const open = goalStore.goals.filter((g) => !g.reachedAt).length;
    head = { ways: open ? [[tr("Roadmap"), trn(open, "{n} goal ahead", "{n} goals ahead")], [tr("Roadmap")]] : [[tr("Roadmap")]] };
  } else {
    const words = PERIODS[stats.period];
    const { dates, short } = periodWords(stats.period, offset, todayKey);
    // (Without the room for both: the page's name, or, away from now, the period's.)
    head = { ways: [[tr("Analytics"), dates], [offset ? short : tr("Analytics")]] };
    nav = {
      prev: tr(words.prev),
      next: tr(words.next),
      onPrev: () => stepStats(-1),
      onNext: () => stepStats(1),
      prevDisabled: statsFrom <= earliest,
      nextDisabled: !offset,
      back: offset ? { label: tr(words.back), onClick: goToday } : undefined,
    };
  }
  const center =
    view === "analytics" ? (
      <SegmentedControl
        label={tr("Period")}
        className="max-md:w-full max-md:max-w-[248px] max-md:[&>button]:px-1"
        value={stats.period}
        onChange={(period) => setStats((s) => ({ ...s, period }))}
        options={[
          { value: "week", label: tr("Week") },
          { value: "month", label: tr("Month") },
          { value: "year", label: tr("Year") },
        ]}
      />
    ) : isPlanner(view) ? (
      <SegmentedControl
        label={tr("View")}
        className="max-md:w-full max-md:max-w-[248px] max-md:[&>button]:px-1"
        value={view}
        onChange={showView}
        options={[
          { value: "day", label: tr("Day"), tip: `${tr("Day")} (D)` },
          { value: "week", label: tr("Week"), tip: `${tr("Week")} (W)` },
          { value: "month", label: tr("Month"), tip: `${tr("Month")} (M)` },
        ]}
      />
    ) : undefined;
  // What the page offers, on the right: how much of the day is done (counted anew for each day, so turning to one that is
  // all done throws no confetti), and Focus (a phone has it at the foot: PhoneBar); on Goals, New goal (their words only
  // where the bar has room).
  const barMeter = view === "day" && dayTasks.length > 0 ? <DayCount key={selected} done={dayTasks.filter((t) => t.done).length} total={dayTasks.length} /> : undefined;
  const barActions = isPlanner(view) ? (
    <Button
      onClick={startFocus}
      disabled={!hasOpen}
      aria-label={tr("Focus")}
      data-tip={tr("Focus on one task at a time (F)")}
      className={`max-md:hidden ${ACTION}`}
    >
      <FocusIcon size={16} />
      <span className="@max-[700px]/appbar:hidden">{tr("Focus")}</span>
    </Button>
  ) : (view === "goals" || view === "roadmap") && goalStore.ready ? (
    <Button
      onClick={() => (view === "goals" ? goalsRef.current?.newGoal() : actions.openGoal(NEW_GOAL))}
      aria-label={tr("New goal")}
      data-tip={view === "goals" ? `${tr("New goal")} (N)` : undefined}
      className={`max-md:h-11 max-md:w-11! max-md:[&>svg]:size-[18px] ${ACTION}`}
    >
      <PlusIcon size={16} />
      <span className="@max-[700px]/appbar:hidden">{tr("New goal")}</span>
    </Button>
  ) : view === "analytics" && voice && (!summary.open || onPhone) ? (
    // The AI summary: its button stands where the page's actions do; open, the sidebar takes its corner.
    <SummaryToggle of={summaryKey(account, stats.period, statsFrom)} open={summary.open} onOpen={() => showSummary(true)} />
  ) : undefined;
  const monthPicker = (large: boolean) => (
    <MiniMonth
      large={large}
      year={mini.y}
      month={mini.m}
      selected={selected}
      todayKey={todayKey}
      byDate={byDate}
      onShift={(n) => setMini(({ y, m }) => monthOf(ymd(new Date(y, m + n, 1))))}
      onSelect={(key) => {
        selectDate(key);
        setPicking(null);
      }}
    />
  );

  // What Analytics and its AI summary are about.
  const period = { period: stats.period, offset, todayKey, weekStart, firstDay, byDate, ready: view === "analytics" && covers(...mainRange) };
  /** The summary lies over the page (a window with no room for both): the page is out of reach until it goes. */
  const covered = summary.place === "over" && summary.open;

  return (
    <DragProvider scroller={scroller} onDrop={dropTask}>
      {/* Edge to edge: the sidebar on the left (computers, unless hidden), the work area beside it with its bar on top. */}
      {/* While Speak has the whole screen, or focus is up, the app behind it is out of reach of the keyboard and of assistive tech. */}
      {/* (On phones a finger that moves sideways is the page's own: a task's swipe, the list of pages.) */}
      <div
        ref={pageRef}
        inert={speaking || !!focus || aside}
        className="min-h-dvh bg-surface pr-[env(safe-area-inset-right)] pl-[env(safe-area-inset-left)] max-md:touch-pan-y max-md:touch-pinch-zoom md:flex md:h-dvh md:min-h-0"
      >
        {sidebar && (
          <Sidebar
            user={user}
            sync={sync}
            view={view}
            agent={agentMark}
            onPage={goPage}
            onHide={toggleSidebar}
            onAccount={openAccount}
            accountOpen={!!accountMenu}
            inert={covered}
          />
        )}
        {/* The work area and, on Analytics, the AI summary on its right: the lens of the summary rolls over the two. */}
        <div ref={summary.area} data-lens="" className="relative min-w-0 bg-surface md:flex md:flex-1 md:overflow-x-clip">
          <div ref={setColumn} inert={covered} className="flex min-w-0 flex-1 flex-col">
            <AppBar
              gliding={view === "analytics"}
              sync={sync}
              head={head}
              nav={nav}
              center={center}
              meter={barMeter}
              actions={barActions}
              sidebar={sidebar}
              onShowSidebar={toggleSidebar}
              onAccount={openAccount}
              accountOpen={onPhone ? aside : !!accountMenu}
            />
            {unread && <NotLoaded why={unread} onRetry={reload} />}
            {/* Computers: the work area scrolls inside (Day and Agent keep the scroll bar's place, so nothing shifts when it comes).
                Phones: the page scrolls, and ends clear of the bar at the foot, or of what the app says there. What is brought into view stops
                short of the top edge, and of the heads that stay there on the week board. */}
            <main
              ref={scroller}
              className={`min-h-0 flex-1 overflow-x-clip pb-[calc(var(--foot,env(safe-area-inset-bottom)+48px)+24px)] md:scroll-pt-4 md:overflow-y-auto md:pb-0 md:has-[[data-board]]:scroll-pt-[84px] ${
                view === "day" || view === "agent" ? "md:[scrollbar-gutter:stable]" : ""
              }`}
            >
              {view === "day" && (
                <DayView
                  selected={selected}
                  section={sections[0]}
                  state={tableState}
                  actions={actions}
                  ready={ready || (unread ? false : null)}
                  completedOpen={completedOpen}
                  onCompletedOpen={showCompleted}
                  byDate={byDate}
                  onMoveToToday={moveAllToToday}
                  carried={carried}
                  onSpeak={speak}
                  welcome={welcome}
                  suggested={suggested}
                  rested={rested}
                  habits={habits}
                  usual={usual}
                  passed={passed}
                  dealt={dealt}
                  onAddOffers={addOffers}
                  onDismissStep={dismissStep}
                  onPassHabit={passHabit}
                />
              )}
              {view === "goals" && (
                <GoalsView
                  ref={goalsRef}
                  goals={goalStore.goals}
                  steps={suggested}
                  tasks={tasks}
                  todayKey={todayKey}
                  ready={goalStore.ready}
                  loadError={goalStore.loadError}
                  planning={goalStore.planning}
                  ai={voice}
                  focus={goalFocus}
                  onFocused={() => setGoalFocus(null)}
                  onNewDone={() => showView("roadmap")}
                  scroller={scroller}
                  onCreate={goalStore.create}
                  onUpdate={goalStore.update}
                  onRemove={goalStore.remove}
                  onReached={reachedGoal}
                  onAddStep={addStep}
                  onNewStep={newStep}
                  onOpenTasks={() => {
                    goToday();
                    showView("day");
                  }}
                  onReload={goalStore.reload}
                />
              )}
              {view === "week" && <WeekView sections={sections} state={tableState} actions={actions} ready={ready} onOpenDay={openDay} />}
              {view === "month" && (
                <MonthView
                  year={cal.y}
                  month={cal.m}
                  selected={selected}
                  section={sections[0]}
                  byDate={byDate}
                  state={tableState}
                  actions={actions}
                  ready={ready}
                  onShift={(n) => setCal(({ y, m }) => monthOf(ymd(new Date(y, m + n, 1))))}
                  onSelectDate={(key) => {
                    selectDate(key);
                    if (barWriting) writeInBar();
                  }}
                  onOpenDay={openDay}
                  onOpenTask={openTask}
                  onCreate={(date, title, after) => write({ title, date }, behind(after))}
                  onSpeak={speak}
                  completedOpen={completedOpen}
                  onCompletedOpen={showCompleted}
                />
              )}
              {view === "roadmap" && (
                <RoadmapView
                  ref={roadmapRef}
                  tasks={tasks}
                  goals={goalStore.goals}
                  obstacles={voice && obstaclesOn ? obstacles : NO_OBSTACLES}
                  signs={obstaclesOn}
                  waved={waved}
                  todayKey={todayKey}
                  weekStart={weekStart}
                  ready={covers(...roadmapRange(todayKey)) && goalStore.ready}
                  loadError={goalStore.loadError}
                  tasksError={missing(...roadmapRange(todayKey))}
                  ai={voice}
                  waiting={waitingIds}
                  openId={mapGoal}
                  onOpenId={setMapGoal}
                  onReload={() => {
                    goalStore.reload();
                    load(...roadmapRange(todayKey));
                  }}
                  onTick={tickFromMap}
                  onMove={moveFromMap}
                  onAdd={addFromMap}
                  onChange={changeFromMap}
                  onRemoveObstacle={removeObstacle}
                  onOpenTask={openFound}
                  onOpenGoal={actions.openGoal}
                  onNewGoal={() => actions.openGoal(NEW_GOAL)}
                  onOpenWeek={(date) => {
                    selectDate(date);
                    showView("week");
                  }}
                />
              )}
              {view === "agent" && voice && (
                <AgentView agent={agent} sections={sections} state={tableState} actions={actions} weeks={planWeeks} byDate={byDate} weekStart={weekStart} />
              )}
              {view === "analytics" && (
                <AnalyticsView
                  // (Another language: every word anew, also those kept with the numbers.)
                  key={lang}
                  {...period}
                  onOpenDay={openDay}
                  // A month has a page of its own here (looked at from its middle); one still ahead, only in the planner.
                  onOpenMonth={(month, when) => (when === "ahead" ? openMonth(month) : setStats({ period: "month", day: when === "now" ? null : `${month.slice(0, 8)}15` }))}
                  onPlan={() => {
                    if (stats.period !== "week") return openMonth(todayKey);
                    goToday();
                    showView("week");
                  }}
                  onBack={goToday}
                />
              )}
            </main>
          </div>
          {view === "analytics" && voice && summary.place && (
            <AiSummary account={account} {...period} left={usage?.today.left ?? null} onSpent={askUsage} place={summary.place} open={summary.open} onClose={() => showSummary(false)} />
          )}
        </div>
      </div>

      {onPhone && (
        <PhoneBar
          account={account}
          date={barDay ?? selected}
          day={barDay && view !== "day" ? shortDay(barDay, todayKey) : undefined}
          shown={isPlanner(view)}
          away={speaking || !!focus || aside}
          sizing={sizing}
          canFocus={hasOpen}
          onFocus={startFocus}
          onSpeak={speak}
          onAdd={addFromBar}
          onWriting={writingInBar}
          first={welcome && <WelcomeWays welcome={welcome} tall />}
        />
      )}

      {onMap && (
        <Moment
          goal={onMap}
          progress={goalProgress(onMap, Object.values(tasks).filter((t) => t.goalId === onMap.id), todayKey)}
          todayKey={todayKey}
          ai={voice}
          onDone={() => {
            setOnMap(null);
            reachedGoal(onMap);
          }}
        />
      )}

      {focus && (
        <FocusPanel
          queue={focus.queue}
          done={dayTasks.filter((t) => t.done && !focus.queue.includes(t)).length}
          total={dayTasks.length}
          isToday={selected === todayKey}
          onDone={focus.onDone}
          onLater={focus.onLater}
          onExit={focus.onExit}
          onCapture={focus.onCapture}
        />
      )}
      {picking &&
        (onPhone ? (
          <Modal label={tr("Pick a day")} sheet onClose={() => setPicking(null)} className="max-w-[400px] p-3 pt-3.5">
            {monthPicker(true)}
          </Modal>
        ) : (
          <Popover anchor={picking} trigger={picking} label={tr("Pick a day")} onClose={() => setPicking(null)} className="w-[284px] p-3">
            {monthPicker(false)}
          </Popover>
        ))}
      {accountMenu && <AccountPanel anchor={accountMenu} onSettings={() => setSheet("general")} onClose={() => setAccountMenu(null)} />}
      {onPhone && (
        <SidePanel
          open={aside}
          onOpen={setAside}
          page={pageRef}
          button={menuButton.current}
          off={speaking || !!focus || !!sheet || searching || !!picking}
          user={user}
          view={view}
          agent={agentMark}
          onPage={goPage}
          onSettings={() => setSheet("general")}
          onSearch={() => setSearching(true)}
        />
      )}
      {sheet && (
        <SettingsSheet
          tab={sheet}
          user={user}
          weekStart={weekStart}
          onWeekStart={changeWeekStart}
          account={account}
          onRename={onRename}
          onErase={onErase}
          voice={voice}
          usage={usage}
          ai={ai}
          onAi={(on) => (on ? aiGate.ask() : aiGate.decline())}
          words={aiGate.words === true}
          onWords={(on) => (on ? aiGate.askWords() : aiGate.declineWords())}
          transcribe={transcribe}
          sample={sample}
          onClose={() => setSheet(null)}
        />
      )}
      {searching && <SearchPalette todayKey={todayKey} onOpen={openFound} onClose={() => setSearching(false)} />}
      {speech.stage !== "off" && (
        <VoiceScreen
          key={speech.session}
          speech={speech}
          todayKey={todayKey}
          server={transcribe}
          words={aiGate.words === true}
          sample={sample}
          left={usage?.today.left ?? null}
          onNewTask={writeInstead}
        />
      )}

      <ToastPlace toast={toast} said={said} onGone={toastGone} area={focus ? null : column} raised={!!focus} away={speaking || aside} />
    </DragProvider>
  );
}
