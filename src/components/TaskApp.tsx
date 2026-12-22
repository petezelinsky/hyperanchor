"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { addDays, dayDiff, dayName, formatDayMonth, formatLong, formatMedium, formatShort, midSentence, monthGrid, MONTHS, parseYmd, relativeDay, setWeekStart, shortRange, startOfWeek, type WeekStart, yearAfter, ymd } from "@/lib/dates";
import { periodBounds, type Period } from "@/lib/stats";
import { DEFAULT_SORT, placeBetween, placeOf, sortTasks, type Sort } from "@/lib/tasks";
import type { AppUser, Goal, GoalStep, Obstacle, SizeBy, SplitPart, Task, Usage } from "@/lib/types";
import { offerOf, partsFrom, sameParts, settleParts, SPLIT_FROM } from "@/lib/parts";
import { minutesToSize } from "@/lib/sizes";
import { HABIT_REACH, type Dealt, type Habit } from "@/lib/suggest";
import { initLang, m, num, tr, trn } from "@/lib/i18n";
import { AgentView } from "./agent/AgentView";
import { useAgent } from "./agent/useAgent";
import { forgetSummaries, SummaryToggle, type Dock, type SummaryMark } from "./analytics/AiSummary";
import { AiConsentProvider, useAiGate } from "./AiConsent";
import { AnalyticsView } from "./analytics/AnalyticsView";
import { analyticsRange } from "./analytics/numbers";
import { DayView, habitRow, type Focus, type Welcome } from "./DayView";
import { DragProvider, type DropTarget } from "./drag";
import { eraseData } from "./erase";
import { FocusPanel } from "./FocusPanel";
import { useLang } from "./lang";
import { GoalsView, NEW as NEW_GOAL, type GoalsHandle } from "./goals/GoalsView";
import { RoadmapView, type MapStep, type RoadmapHandle, type RoadmapOpen } from "./roadmap/RoadmapView";
import { useObstacles } from "./roadmap/useObstacles";
import { useGoals } from "./goals/useGoals";
import { FocusIcon, PlusIcon, XIcon } from "./icons";
import { MonthView } from "./MonthView";
import { appearOnRender, cancelLeaving, carryFlip, exitCopy, foldAway, motion, playFlip, prepareFlip, pulseDayOnRender, reducedMotion, slideAway, unfoldOnRender } from "./motion";
import { readObstacles, readPassed, readRested, readSizeGuesses, readSort, readWeekStart, savePassed, saveRested, saveSort, saveWeekStart, withoutPasses, withPass, type Passed } from "./prefs";
import { SearchPalette } from "./SearchPalette";
import { SettingsSheet, type SettingsTab } from "./SettingsSheet";
import { useSizeGuesses } from "./sizing";
import { SortButton } from "./SortButton";
import { AccountPanel, AppBar, DayCount, isPlanner, MiniMonth, Sidebar, type Head, type Nav, type Page, type View } from "./Sidebar";
import { barCircle, Stepper } from "./Toolbar";
import type { Composer, Editing, Section, TableActions } from "./table/types";
import { Button, Modal, Popover, SegmentedControl } from "./ui";
import { useHabits } from "./useHabits";
import { useTasks } from "./useTasks";
import { primeAudio } from "./voice/meter";
import { SpeakRoom } from "./voice/SpeakRoom";
import { useSpeak, type SpeakApp } from "./voice/useSpeak";
import { canShowWords, VoiceScreen } from "./voice/VoiceScreen";
import { WeekView } from "./WeekView";

const SAVE_DELAY = 600; // ms of typing inactivity before a PATCH
/** Each composer gets its own number: a new one starts afresh (a counter, so two in the same millisecond still differ). */
let composerNonce = 0;

/**
 * A new task as it is written: its words, its size (the person's pick, or Claude's guess for these words), and the parts
 * Claude offers for these words, which it keeps if it is big.
 */
type Draft = { title: string; description: string; size: number | null; sizeBy: SizeBy | null; split: SplitPart[] | null };
const EMPTY_DRAFT: Draft = { title: "", description: "", size: null, sizeBy: null, split: null };
/** No obstacles on the Roadmap (looks turned off): one list, so the map isn't built again on every render. */
const NO_OBSTACLES: Obstacle[] = [];
/** No goal rests yet today (see `rested`). */
const NO_GOALS: ReadonlySet<string> = new Set();
/** Nothing offered was waved away (see `passed`). */
const NO_PASSES: Passed = {};
/** Nothing offered was taken or waved away since the page was opened (see `dealt`). */
const NOTHING_DEALT: Dealt[] = [];
type Toast = { id: number; message: string; action?: { label: string; run: () => void } };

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

/** Whether a media query matches, kept up to date as the window changes. */
function useMedia(query: string) {
  const [on, setOn] = useState(() => typeof window !== "undefined" && window.matchMedia(query).matches);
  useEffect(() => {
    const mq = window.matchMedia(query);
    const update = () => setOn(mq.matches);
    update();
    mq.addEventListener("change", update);
    return () => mq.removeEventListener("change", update);
  }, [query]);
  return on;
}

/** Whether an element is at least `px` wide, kept up to date as it changes (measured before it is first seen). */
function useWide(el: HTMLElement | null, px: number) {
  const [on, setOn] = useState(false);
  useLayoutEffect(() => {
    if (!el) return;
    setOn(el.getBoundingClientRect().width >= px);
    const ro = new ResizeObserver(([e]) => setOn(e.contentRect.width >= px));
    ro.observe(el);
    return () => ro.disconnect();
  }, [el, px]);
  return on;
}

const isTyping = (t: EventTarget | null) =>
  t instanceof HTMLElement && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.tagName === "SELECT" || t.isContentEditable);

const monthOf = (key: string) => {
  const d = parseYmd(key);
  return { y: d.getFullYear(), m: d.getMonth() };
};

const VIEW_NAMES: View[] = ["day", "week", "month", "goals", "roadmap", "analytics", "agent"];

/**
 * The view and the date in the address (?view=week&date=2026-11-12), and the goal open on the Roadmap. A plain address
 * is Day, today; so is the Agent page's where the server has no AI (`agent` false).
 */
function fromAddress(agent: boolean): { view: View; date: string | null; goal: string | null } {
  const q = new URLSearchParams(window.location.search);
  const view = q.get("view") as View | null;
  const date = q.get("date");
  return {
    view: view && VIEW_NAMES.includes(view) && (agent || view !== "agent") ? view : "day",
    date: date && /^\d{4}-\d{2}-\d{2}$/.test(date) && ymd(parseYmd(date)) === date ? date : null,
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
type Undo = { run: () => boolean; done: string; /** It can't be taken back just now: it keeps its turn. */ busy?: () => boolean };

/** Wide enough for the sidebar to sit beside the work by default. */
const WIDE = "(min-width: 1024px)";
/**
 * How wide the work area must be for the AI summary's sidebar (380px) to stand beside Analytics, the page keeping room
 * for its two columns; narrower, the sidebar lies over the page's right side.
 */
const DOCK_BESIDE = 1100;

/** The arrows' names and the way back, for each of Analytics' periods. */
const PERIOD_WORDS = {
  day: { prev: m("Previous day"), next: m("Next day"), back: m("Back to today") },
  week: { prev: m("Previous week"), next: m("Next week"), back: m("Back to this week") },
  month: { prev: m("Previous month"), next: m("Next month"), back: m("Back to this month") },
  year: { prev: m("Previous year"), next: m("Next year"), back: m("Back to this year") },
} as const;

// The language kept on this device, read before anything is drawn (the app is drawn in the browser only).
initLang();

type AppProps = { user: AppUser; account: string; voice: boolean; transcribe: boolean };

/**
 * The app, inside the person's consent to the AI (AiConsent.tsx): nothing goes to Claude or OpenAI until they allow it.
 * Once all data is erased it starts afresh, here and in the other tabs: every page, list and Undo of what is gone goes at
 * once, on the page the person was on.
 */
export function TaskApp({ user: signedIn, account, voice, transcribe }: AppProps) {
  // Who is signed in; the name changes in Settings → Account.
  const [user, setUser] = useState(signedIn);
  const [start, setStart] = useState<{ n: number; word?: string }>({ n: 0 });
  const tabs = useRef<BroadcastChannel>(undefined);
  const startAfresh = useCallback((word?: string) => {
    forgetSummaries();
    setStart(({ n }) => ({ n: n + 1, word }));
  }, []);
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
  const [stats, setStats] = useState<{ period: Period; offset: number }>({ period: "week", offset: 0 });
  const roadmapRef = useRef<RoadmapHandle>(null);
  /** The goal whose way is open on the Roadmap (by its id): the bar has the way out of it, and on to the next one. */
  const [mapGoal, setMapGoal] = useState<string | null>(address.goal);
  const [mapOpen, setMapOpen] = useState<RoadmapOpen | null>(null);
  const goalsRef = useRef<GoalsHandle>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [editing, setEditing] = useState<Editing | null>(null);
  const [composer, setComposer] = useState<Composer | null>(null);
  // The task whose line for a new part is open (its menu's "Split into parts", or "Add a part").
  const [writingPart, setWritingPart] = useState<string | null>(null);
  // The order of tasks is a setting, remembered on this device.
  const [sort, setSortState] = useState<Sort>(readSort);
  const setSort = useCallback((s: Sort) => {
    setSortState(s);
    saveSort(s);
  }, []);
  // Just-completed tasks stay where they are for a moment (the tick plays) before moving to Completed.
  const [settling, setSettling] = useState<string[]>([]);
  const [completedOpen, setCompletedOpen] = useState(() => {
    try {
      return localStorage.getItem("hyperanchor:completed") !== "hidden";
    } catch {
      return true;
    }
  });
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
  const [wide, setWide] = useState(() => typeof window === "undefined" || window.matchMedia(WIDE).matches);
  useEffect(() => {
    const mq = window.matchMedia(WIDE);
    const update = () => setWide(mq.matches);
    update();
    mq.addEventListener("change", update);
    return () => mq.removeEventListener("change", update);
  }, []);
  const [sidePref, setSidePref] = useState(() => {
    try {
      return { wide: localStorage.getItem("hyperanchor:sidebar") !== "hidden", narrow: localStorage.getItem("hyperanchor:sidebar-narrow") === "shown" };
    } catch {
      return { wide: true, narrow: false };
    }
  });
  const sidebar = wide ? sidePref.wide : sidePref.narrow;
  const toggleSidebar = useCallback(() => {
    const isWide = window.matchMedia(WIDE).matches;
    setSidePref((p) => {
      const shown = !(isWide ? p.wide : p.narrow);
      try {
        localStorage.setItem(isWide ? "hyperanchor:sidebar" : "hyperanchor:sidebar-narrow", shown ? "shown" : "hidden");
      } catch {}
      return isWide ? { ...p, wide: shown } : { ...p, narrow: shown };
    });
  }, []);
  // The AI summary of Analytics: a sidebar on the right on a computer (beside the page on a wide window, over its right
  // side on a narrower one), a sheet on a phone. A computer remembers whether it was left open; a phone opens it when
  // asked. `summarySlot` is the place in the sidebar the summary is drawn into; `summaryMark`, whether the period on
  // screen has one written or being written (the button's name says which; its spark breathes while Claude writes).
  const onPhone = useMedia("(max-width: 767px)");
  const [workArea, setWorkArea] = useState<HTMLElement | null>(null);
  const dockBeside = useWide(workArea, DOCK_BESIDE);
  const besideNow = useRef(dockBeside);
  besideNow.current = dockBeside;
  const [summaryOpen, setSummaryOpen] = useState(() => {
    try {
      return !window.matchMedia("(max-width: 767px)").matches && localStorage.getItem("hyperanchor:summary") === "open";
    } catch {
      return false;
    }
  });
  const summaryNow = useRef(summaryOpen);
  summaryNow.current = summaryOpen;
  const [summarySlot, setSummarySlot] = useState<HTMLElement | null>(null);
  const [summaryMark, setSummaryMark] = useState<SummaryMark>("none");
  const toggleSummary = useCallback((next?: boolean) => {
    const open = next ?? !summaryNow.current;
    const inside = !!document.getElementById("ai-summary-panel")?.contains(document.activeElement);
    setSummaryOpen(open);
    if (!window.matchMedia("(max-width: 767px)").matches)
      try {
        localStorage.setItem("hyperanchor:summary", open ? "open" : "closed");
      } catch {}
    // Opened: reading starts in the sidebar. Closed from inside it: back to the button that opens it again.
    requestAnimationFrame(() => {
      if (open) document.getElementById("ai-summary-panel")?.focus({ preventScroll: true });
      // (The bar is drawn twice, for computers and for phones: the button that can be seen.)
      else if (inside) Array.from(document.querySelectorAll<HTMLElement>("[data-summary-toggle]")).find((b) => b.offsetParent)?.focus({ preventScroll: true });
    });
  }, []);
  const closeSummary = useCallback(() => toggleSummary(false), [toggleSummary]);
  // A window narrowed to a phone's width doesn't open the summary's sheet by itself: it opens when asked.
  useEffect(() => {
    if (onPhone) setSummaryOpen(false);
  }, [onPhone]);
  const dock = useMemo<Dock>(() => ({ open: summaryOpen, slot: summarySlot, phone: onPhone, onClose: closeSummary, onMark: setSummaryMark }), [summaryOpen, summarySlot, onPhone, closeSummary]);
  // The account panel, opened from the sidebar's foot (computers) or the avatar in the bar (phones).
  const [accountMenu, setAccountMenu] = useState<HTMLElement | null>(null);
  // What the AI has used today: asked as the app opens, each time the panel opens and after speaking (the last answer
  // stays while the next one loads). The voice screen opens knowing whether there's anything left to speak with.
  const [usage, setUsage] = useState<Usage | null>(null);
  const usageAsked = useRef(0);
  const askUsage = useCallback(() => {
    const asked = ++usageAsked.current;
    fetch("/api/usage")
      .then((r) => (r.ok ? (r.json() as Promise<Usage>) : null))
      .then((u) => u && asked === usageAsked.current && setUsage(u))
      .catch(() => {});
  }, []);
  useEffect(() => {
    if (voice) askUsage();
  }, [voice, askUsage]);
  // Settings shows what's left of today on its Usage line: fresh each time it opens.
  useEffect(() => {
    if (sheet && voice) askUsage();
  }, [sheet, voice, askUsage]);
  // The month to pick a day from, opened from the title in the bar.
  const [picking, setPicking] = useState<HTMLElement | null>(null);
  const [toast, setToast] = useState<Toast | null>(null);
  const toastTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const scroller = useRef<HTMLElement>(null);

  // Set when a toast takes another's place, so the old one doesn't linger behind it.
  const toastReplaced = useRef(false);
  /**
   * Says something at the foot of the window for a few seconds (`stay`: until it is acted on, or something else is said).
   * What it answers takes it back, if it is still there.
   */
  const notify = useCallback((message: string, action?: Toast["action"], stay = false) => {
    const said = { id: Date.now(), message, action };
    setToast((t) => {
      toastReplaced.current = !!t;
      return said;
    });
    clearTimeout(toastTimer.current);
    if (!stay) toastTimer.current = setTimeout(() => setToast(null), action ? 6000 : 4000);
    return () => setToast((t) => (t === said ? null : t));
  }, []);
  useEffect(() => {
    if (word) notify(word);
  }, [word, notify]);

  const { tasks, load, loadOpen, create, edit, remove, takeBack, restore, merge, linked, mark, stepsTaken, untie, sized, waitingIds, saving, waiting, trouble, loads, covers, missing } =
    useTasks(account, notify);
  // Speak: say (or type) everything at once, and each thing to do goes straight into the list while the person talks.
  const speakApp = useRef<SpeakApp | null>(null);
  const speech = useSpeak(speakApp, tasks);
  const said = speech.spoken;
  // The work area (its list comes into sight under the sky while the person speaks).
  const [column, setColumn] = useState<HTMLElement | null>(null);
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
  useSizeGuesses({ on: sizing && speech.stage === "off" && !said?.waiting, tasks, todayKey, waitingIds, sized });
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
  const remember = useCallback((run: () => boolean, done: string, busy?: () => boolean) => {
    const u: Undo = { run, done, busy };
    undos.current = [...undos.current.slice(-19), u];
    return u;
  }, []);
  const undoThis = useCallback((u: Undo) => {
    undos.current = undos.current.filter((x) => x !== u);
    u.run();
  }, []);
  const undoLast = useCallback(() => {
    // Skips steps that no longer apply (their task was deleted since, say).
    for (let u = undos.current.at(-1); u && !u.busy?.(); u = undos.current.at(-1)) {
      undos.current.pop();
      if (u.run()) return notify(u.done);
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
  // Its page reads from today on: two weeks, and two more at a time for as far ahead as the plan goes.
  const planAhead = dayDiff(parseYmd(planDays.at(-1) ?? todayKey), parseYmd(todayKey));
  const planEnd = ymd(addDays(parseYmd(todayKey), (Math.floor(Math.max(0, planAhead) / 14) + 1) * 14 - 1));

  // ── Data ────────────────────────────────────────────────────────────────────
  const mainRange = useMemo((): [string, string] => {
    // Analytics: the period, the one before it (to compare) and the sixteen weeks of its rhythm.
    if (view === "analytics") return analyticsRange(stats.period, stats.offset, todayKey);
    // The Roadmap: the way behind (a year of done work) and the way ahead (a year of what's planned).
    if (view === "roadmap") return roadmapRange(todayKey);
    if (view === "agent") return [todayKey, planEnd];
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
  }, [view, stats, cal, selected, todayKey, planEnd, weekStart]); // weekStart: the date helpers read it
  const miniRange = useMemo((): [string, string] => {
    const g = monthGrid(mini.y, mini.m);
    return [ymd(g.start), ymd(g.end)];
  }, [mini, weekStart]);
  useEffect(() => {
    load(...mainRange);
  }, [load, mainRange]);
  useEffect(() => {
    load(...miniRange);
  }, [load, miniRange]);
  // Today gathers every task left open on an earlier day, however long ago, so nothing quietly slips away; the Roadmap
  // shows the goals' steps among them.
  useEffect(() => {
    if (view === "day" || view === "roadmap") loadOpen(todayKey);
  }, [loadOpen, view, todayKey]);
  useEffect(() => {
    if (view === "roadmap") load(...roadmapBeyond(todayKey));
  }, [load, view, todayKey]);
  // The Roadmap often stays open while steps are done and planned on the phone. The tab looked at again, its steps are
  // read again, as the goals are (not more than every two minutes).
  useEffect(() => {
    if (view !== "roadmap") return;
    let readAt = Date.now();
    const shown = () => {
      if (document.visibilityState !== "visible" || Date.now() - readAt < 120_000) return;
      readAt = Date.now();
      load(...roadmapRange(todayKey));
      load(...roadmapBeyond(todayKey));
      loadOpen(todayKey);
    };
    document.addEventListener("visibilitychange", shown);
    return () => document.removeEventListener("visibilitychange", shown);
  }, [load, loadOpen, view, todayKey]);
  // Analytics starts counting on the person's first day, which it finds in the year before today.
  useEffect(() => {
    if (view === "analytics") load(ymd(addDays(parseYmd(todayKey), -365)), todayKey);
  }, [load, view, todayKey]);

  // Grouped by day first, then each day sorted: far less work than sorting everything, with hundreds of old tasks loaded.
  const byDateMap = useMemo(() => {
    const map = new Map<string, Task[]>();
    for (const t of Object.values(tasks)) {
      const list = map.get(t.date);
      if (list) list.push(t);
      else map.set(t.date, [t]);
    }
    for (const [key, list] of map) if (list.length > 1) map.set(key, sortTasks(list, DEFAULT_SORT));
    return map;
  }, [tasks]);
  const byDate = useCallback((key: string) => byDateMap.get(key) ?? [], [byDateMap]);
  // The earliest day with a task (of everything loaded, which reaches a year back): analytics starts counting there.
  const firstDay = useMemo(() => {
    let first: string | null = null;
    for (const key of byDateMap.keys()) if (!first || key < first) first = key;
    return first;
  }, [byDateMap]);

  const sections = useMemo((): Section[] => {
    const make = (date: string) => ({ date, tasks: sortTasks(byDate(date), sort) });
    if (view === "day") {
      // What's left first; finished tasks gather in a Completed group below.
      const day = make(selected);
      const completed = day.tasks.filter((t) => t.done && !settling.includes(t.id));
      const open = day.tasks.filter((t) => !completed.includes(t));
      if (said?.day !== selected) return [{ date: selected, tasks: open, completed }];
      // What has just been said leads the list, in the order it was said, whatever day it is for (useSpeak.ts).
      const all = said.ids.map((id) => tasks[id]).filter(Boolean);
      const first = all.filter((t) => !t.done || settling.includes(t.id));
      return [
        {
          date: selected,
          tasks: [...first, ...open.filter((t) => !said.ids.includes(t.id))],
          // (one for another day that is ticked meanwhile is in sight here, too)
          completed: [...completed, ...all.filter((t) => t.date !== selected && !first.includes(t))],
          spoken: { count: first.length, waiting: said.waiting },
        },
      ];
    }
    // The days of the week, or those the agent planned. Each lists what's left first; finished tasks sink below it (after
    // the tick plays).
    const days = view === "week" ? Array.from({ length: 7 }, (_, i) => ymd(addDays(startOfWeek(parseYmd(selected)), i))) : view === "agent" ? planDays : [];
    return days.map((day) => {
      const { date, tasks } = make(day);
      const completed = tasks.filter((t) => t.done && !settling.includes(t.id));
      return { date, tasks: tasks.filter((t) => !completed.includes(t)), completed };
    });
  }, [view, selected, planDays, byDate, sort, settling, weekStart, said, tasks]);
  // In screen order. A list of days always shows finished tasks; Day view folds them into a collapsible group.
  const visibleIds = useMemo(
    () => sections.flatMap((s) => [...s.tasks, ...(view !== "day" || completedOpen ? (s.completed ?? []) : [])].map((t) => t.id)),
    [sections, completedOpen, view],
  );

  // A selection that scrolled out of the list (filtered, collapsed into Completed, …) is dropped, so keys never act unseen.
  useEffect(() => {
    if (selectedId && !visibleIds.includes(selectedId)) setSelectedId(null);
  }, [selectedId, visibleIds]);

  // Most recent first: yesterday's leftovers lead, the long-forgotten follow.
  const carried = useMemo(
    () =>
      Object.values(tasks)
        .filter((t) => !t.done && t.date < todayKey)
        .sort((a, b) => (a.date !== b.date ? (a.date < b.date ? 1 : -1) : a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0)),
    [tasks, todayKey],
  );

  // What focus mode works through: open tasks in list order, "Not now" ones last. A task ticked off leaves at once (its
  // card turns to dust while the next one rises).
  const focusQueue = useMemo(() => {
    if (!focusOn || view !== "day") return [];
    const list = sortTasks(byDate(selected).filter((t) => !t.done), sort);
    const deferred = later.map((id) => list.find((t) => t.id === id)).filter((t): t is Task => !!t);
    return [...list.filter((t) => !later.includes(t.id)), ...deferred];
  }, [focusOn, view, byDate, selected, sort, later]);
  const hasOpen = byDate(selected).some((t) => !t.done);

  // Latest state for stable callbacks and global listeners.
  const focusTask = focusQueue[0];
  const focusNext = focusQueue[1];
  const latest = useRef({ tasks, sections, editing, composer, selectedId, visibleIds, view, selected, todayKey, focusOn, focusTask, focusNext, hasOpen, sort });
  latest.current = { tasks, sections, editing, composer, selectedId, visibleIds, view, selected, todayKey, focusOn, focusTask, focusNext, hasOpen, sort };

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
  /** Whether a list for `date` is on screen (then a task moving there travels to its place). */
  const dayShown = (date: string) => !!document.querySelector(`[data-drop-list][data-drop-date="${date}"], [role="grid"] > [data-drop-date="${date}"]`);

  /** "today", "tomorrow", or "Wed, Nov 18": a day as a message names it mid-sentence. */
  const dayLabel = useCallback((key: string) => relativeDay(key, latest.current.todayKey)?.toLowerCase() ?? midSentence(formatMedium(parseYmd(key))), []);
  // A new task's text while it's typed (the composer shows it; the app reads it on Enter).
  const draft = useRef<Draft>({ ...EMPTY_DRAFT });

  // ── Navigation ──────────────────────────────────────────────────────────────
  const selectDate = useCallback((key: string) => {
    setSelected(key);
    setMini(monthOf(key));
    setSelectedId(null);
    setLater([]);
  }, []);

  const showView = useCallback((v: View) => {
    if (v === "month") setCal(monthOf(latest.current.selected));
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
      const n = focusDone.current;
      if (!on && latest.current.focusOn && n > 0) notify(trn(n, "{n} done in focus.", "{n} done in focus."));
      focusDone.current = 0;
      setFocusOn(on);
      setLater([]);
      setSelectedId(null);
      setComposer(null);
      latest.current.composer = null;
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

  // ── Table actions ───────────────────────────────────────────────────────────
  const actions = useMemo((): TableActions => {
    const finishEdit = () => {
      const { editing, tasks } = latest.current;
      if (!editing) return;
      const t = tasks[editing.id];
      if (t) {
        const title = t.title.trim() || editing.snapshot.title || tr("Untitled");
        const description = t.description.trim();
        const patch: Partial<Task> = {};
        if (title !== t.title) patch.title = title;
        if (description !== t.description) patch.description = description;
        edit(t.id, patch); // also flushes any pending debounced save
        const { snapshot } = editing;
        if (title !== snapshot.title || description !== snapshot.description)
          remember(() => !!latest.current.tasks[t.id] && (edit(t.id, snapshot), true), tr("Edit undone"));
      }
      latest.current.editing = null;
      setEditing(null);
    };
    const composerSubmit = (keepOpen: boolean) => {
      const c = latest.current.composer;
      if (!c) return;
      const title = draft.current.title.trim();
      let id: string | undefined;
      if (title) {
        // At the top of the day's open tasks (where it was written), after any added just before it.
        const open = sortTasks(
          Object.values(latest.current.tasks).filter((t) => t.date === c.date && !t.done),
          DEFAULT_SORT,
        );
        const prev = c.after ? open.find((t) => t.id === c.after) : undefined;
        const position = placeBetween(prev, prev ? open[open.indexOf(prev) + 1] : open[0]);
        const { size, sizeBy, split } = draft.current;
        id = create({
          title,
          description: draft.current.description.trim(),
          date: c.date,
          done: false,
          position,
          size,
          sizeBy: size === null ? null : sizeBy,
          split: size !== null && size >= SPLIT_FROM ? split : null,
        });
      }
      draft.current = { ...EMPTY_DRAFT };
      const next = title && keepOpen ? { date: c.date, nonce: ++composerNonce, after: id } : null;
      latest.current.composer = next;
      setComposer(next);
    };
    /**
     * A task just finished stays where it is for a moment while its tick plays, then travels down to Done (about 600 ms
     * from the click in all). In focus the next card takes a little longer to come; without motion it moves on at once.
     */
    const settle = (id: string) => {
      setSettling((s) => [...s, id]);
      setTimeout(
        () => {
          prepareFlip(id);
          setSettling((s) => s.filter((x) => x !== id));
        },
        reducedMotion() ? motion().reduced : latest.current.focusOn ? 520 : motion().base,
      );
    };
    return {
      select: (id) => setSelectedId(id),
      startEdit: (id, field) => {
        const { editing, tasks } = latest.current;
        if (editing && editing.id !== id) finishEdit();
        const t = tasks[id];
        if (!t) return;
        const snapshot = editing?.id === id ? editing.snapshot : { title: t.title, description: t.description };
        const next = { id, field, snapshot };
        latest.current.editing = next;
        setEditing(next);
        setSelectedId(id);
      },
      finishEdit,
      cancelEdit: () => {
        const { editing, tasks } = latest.current;
        if (!editing) return;
        const t = tasks[editing.id];
        if (t && (t.title !== editing.snapshot.title || t.description !== editing.snapshot.description)) edit(t.id, editing.snapshot);
        latest.current.editing = null;
        setEditing(null);
      },
      change: (id, patch) => edit(id, patch, SAVE_DELAY),
      toggle: (task) => {
        // Reopened: it travels back up to what's left at once.
        if (task.done) prepareFlip(task.id);
        // A task in parts takes them along: ticked, its open parts are ticked with it; opened again, so are they (parts.ts).
        edit(task.id, { done: !task.done });
        remember(() => {
          const t = latest.current.tasks[task.id];
          if (!t || t.done === task.done) return false;
          prepareFlip(task.id);
          edit(task.id, { done: task.done });
          return true;
        }, task.done ? tr("“{title}” is done again", { title: task.title }) : tr("“{title}” is open again", { title: task.title }));
        if (!task.done) settle(task.id);
      },
      parts: (task, next, undone, toast) => {
        const was = { done: task.done, parts: task.parts ?? null, ...(task.split ? { split: task.split } : {}) };
        const { done } = settleParts(was, { parts: next });
        if (done === false && was.done) prepareFlip(task.id);
        // Sent with the parts they were made from, so only this change goes in. Parts written by hand answer Claude's
        // offer as well: it goes for good.
        edit(task.id, { parts: next, partsBase: was.parts, ...(task.split && next?.length ? { split: null } : {}) });
        // The last part done: the task ticks itself, then goes down to Done as a ticked task does.
        if (done && !was.done) settle(task.id);
        const u = remember(() => {
          const t = latest.current.tasks[task.id];
          if (!t || sameParts(t.parts, was.parts)) return false;
          if (t.done !== was.done) prepareFlip(task.id);
          edit(task.id, { ...was, partsBase: t.parts ?? null });
          return true;
        }, undone);
        if (toast) notify(toast, { label: tr("Undo"), run: () => undoThis(u) });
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
      move: (task, date) => {
        const from = task.date;
        // To a day on screen the row travels to its new place; to one off screen it slides toward it and the day's dot
        // in the calendar answers.
        const commit = () => {
          edit(task.id, { date });
          speech.act.moved(task.id);
          pulseDayOnRender(date);
        };
        if (dayShown(date)) {
          prepareFlip(task.id);
          commit();
        } else leave(task.id, (done) => slideAway(task.id, date > from, done), commit);
        const u = remember(() => {
          if (callOff(task.id)) return true;
          if (!latest.current.tasks[task.id]) return false;
          if (dayShown(from)) prepareFlip(task.id);
          else appearOnRender(task.id);
          edit(task.id, { date: from });
          return true;
        }, tr("Moved back to {day}", { day: dayLabel(from) }));
        notify(tr("Moved to {day}", { day: dayLabel(date) }), { label: tr("Undo"), run: () => undoThis(u) });
      },
      remove: (task) => {
        const { visibleIds, editing } = latest.current;
        const i = visibleIds.indexOf(task.id);
        setSelectedId(i >= 0 ? (visibleIds[i + 1] ?? visibleIds[i - 1] ?? null) : null);
        if (editing?.id === task.id) setEditing(null);
        // The row folds away, then it's gone; Undo opens it up again in the same place.
        leave(task.id, (done) => foldAway(task.id, done), () => remove(task.id));
        const u = remember(() => {
          if (callOff(task.id)) return true;
          if (latest.current.tasks[task.id]) return false;
          unfoldOnRender(task.id);
          restore(task);
          return true;
        }, tr("Restored “{title}”", { title: task.title }));
        notify(tr("Deleted “{title}”", { title: task.title }), { label: tr("Undo"), run: () => undoThis(u) });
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
        setSelectedId(null);
        setFocusOn(false);
        setView("goals");
      },
      openComposer: (date) => {
        finishEdit();
        draft.current = { ...EMPTY_DRAFT };
        const next = { date, nonce: ++composerNonce };
        latest.current.composer = next;
        setComposer(next);
      },
      // What's typed into a new task stays with it: the rest of the app doesn't redraw on every key.
      composerChange: (patch) => void Object.assign(draft.current, patch),
      composerSubmit,
      composerCancel: () => {
        draft.current = { ...EMPTY_DRAFT };
        latest.current.composer = null;
        setComposer(null);
      },
      sort: setSort,
    };
  }, [create, edit, remove, restore, notify, remember, undoThis, dayLabel, leave, callOff, speech.act]);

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
            const id = create({ title, description: "", date: selected, done: false });
            setLater((l) => [...l, id]); // a jotted-down thought waits until the end (the stage itself says it's kept)
          },
        }
      : null;

  // The tab shows what's left today — a gentle cue when the window is in the background.
  const leftToday = byDate(todayKey).filter((t) => !t.done).length;
  useEffect(() => {
    document.title = leftToday ? `${tr("{n} left today", { n: num(leftToday) })} · Hyperanchor` : "Hyperanchor";
  }, [leftToday, lang]);

  const moveAllToToday = (list: Task[]) => {
    prepareFlip();
    for (const t of list) edit(t.id, { date: todayKey });
    const u = remember(() => {
      const back = list.filter((t) => latest.current.tasks[t.id]);
      prepareFlip();
      back.forEach((t) => edit(t.id, { date: t.date }));
      return back.length > 0;
    }, trn(list.length, "Moved back", "Moved {n} tasks back"));
    notify(trn(list.length, "Moved {n} task to today", "Moved {n} tasks to today"), { label: tr("Undo"), run: () => undoThis(u) });
  };

  /** A new task at the top of its day, as everywhere a task is written above its list. */
  const atTop = useCallback((date: string) => {
    const first = sortTasks(
      Object.values(latest.current.tasks).filter((t) => t.date === date && !t.done),
      DEFAULT_SORT,
    )[0];
    return placeBetween(undefined, first);
  }, []);
  /** The same for steps that come from the Roadmap, one after another: under those that came from there before and still
   *  lead that day, so that several written or moved in a row stand in that order. */
  const fromMap = useRef(new Set<string>());
  const placesOnTop = useCallback(() => {
    // (The tasks known here refresh only on the next render: a day's room is looked up once, and shared out from there.)
    const rooms = new Map<string, { above?: number; below?: number }>();
    return (date: string) => {
      let room = rooms.get(date);
      if (!room) {
        const open = sortTasks(
          Object.values(latest.current.tasks).filter((t) => t.date === date && !t.done),
          DEFAULT_SORT,
        );
        const i = open.findIndex((t) => !fromMap.current.has(t.id));
        const [above, below] = [open[i < 0 ? open.length - 1 : i - 1], i < 0 ? undefined : open[i]];
        room = { above: above && placeOf(above), below: below && placeOf(below) };
      }
      const { above, below } = room;
      const place = above === undefined ? (below === undefined ? Date.now() : below - 1000) : below === undefined ? above + 1000 : (above + below) / 2;
      rooms.set(date, { above: place, below });
      return place;
    };
  }, []);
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
        { title: step.title, description: "", date, done: false, position: atTop(date), goalId: step.goalId, size: minutesToSize(step.minutes), sizeBy: "ai" },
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
    [create, takeBack, take, giveBack, rest, atTop, remember, undoThis, notify, dayLabel],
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
      // The tasks known here refresh only on the next render: the day's top is worked out once, and they stack under it.
      let position = atTop(date);
      const made: { id: string; row: string; step?: GoalStep; habit?: string }[] = [];
      for (const step of steps) {
        const id = create(
          { title: step.title, description: "", date, done: false, position: position++, goalId: step.goalId, size: minutesToSize(step.minutes), sizeBy: "ai" },
          step.id,
        );
        take(step);
        if (rests) rest(step.goalId, true);
        carryFlip(step.id, id);
        made.push({ id, row: step.id, step });
      }
      for (const habit of kept) {
        const id = create({ title: habit.title, description: "", date, done: false, position: position++, goalId: habit.goalId });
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
      const said = n > 1 ? trn(n, "Added {n} task", "Added {n} tasks") : date === today ? tr("Added to today") : tr("Added for {day}", { day: dayLabel(date) });
      notify(said, { label: tr("Undo"), run: () => undoThis(u) });
    },
    [create, remove, takeBack, take, giveBack, rest, pass, atTop, remember, undoThis, notify, dayLabel],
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
  const newStep = useCallback(
    (goal: Goal, title: string) => {
      const date = latest.current.todayKey;
      const id = create({ title, description: "", date, done: false, position: atTop(date), goalId: goal.id });
      remember(() => !!latest.current.tasks[id] && (remove(id), true), trn(1, "Task removed", "{n} tasks removed"));
    },
    [create, remove, atTop, remember],
  );
  /** Steps put into Tasks from the Roadmap (one's own, the way round an obstacle, or Claude's for the days with nothing
   *  planned): each a task at the top of its day (today, if that day has passed), tied to its goal. One Undo takes them
   *  all back. */
  const addFromMap = useCallback(
    (steps: MapStep[], onUndo?: () => void) => {
      const today = latest.current.todayKey;
      const placeOn = placesOnTop();
      const added = steps.map((s) => {
        const date = s.date < today ? today : s.date;
        const size = s.minutes ? { size: minutesToSize(s.minutes), sizeBy: "ai" as const } : {};
        const id = create({ title: s.title, description: "", date, done: false, position: placeOn(date), goalId: s.goalId, ...size });
        fromMap.current.add(id);
        return { date, id };
      });
      const n = added.length;
      if (!n) return;
      const u = remember(() => {
        const left = added.filter((a) => latest.current.tasks[a.id]);
        for (const a of left) remove(a.id);
        if (left.length) onUndo?.();
        return left.length > 0;
      }, trn(n, "Step removed", "{n} steps removed"));
      const date = added[0].date;
      const said = n > 1 ? trn(n, "Added {n} step", "Added {n} steps") : date === today ? tr("Added to today") : tr("Added for {day}", { day: dayLabel(date) });
      notify(said, { label: tr("Undo"), run: () => undoThis(u) });
    },
    [create, remove, placesOnTop, remember, notify, undoThis, dayLabel],
  );
  /** A step ticked off on the Roadmap (or opened again), with a way back. */
  const tickFromMap = useCallback(
    (task: Task) => {
      actions.toggle(task);
      // Toggling remembered how to take it back: the toast's Undo is that one.
      const u = undos.current.at(-1);
      notify(task.done ? tr("“{title}” is open again", { title: task.title }) : tr("“{title}” is done", { title: task.title }), u && { label: tr("Undo"), run: () => undoThis(u) });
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
      const placeOn = placesOnTop();
      for (const t of list) {
        edit(t.id, { date, position: placeOn(date) });
        fromMap.current.add(t.id);
      }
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
      const said = n > 1 && date === today ? trn(n, "Moved {n} step to today", "Moved {n} steps to today") : tr("Moved to {day}", { day: dayLabel(date) });
      notify(said, { label: tr("Undo"), run: () => undoThis(u) });
    },
    [placesOnTop, edit, remember, undoThis, notify, dayLabel],
  );
  /** A goal changed from the Roadmap (reached, or due on another day), with a way back. */
  const { update: updateGoal } = goalStore;
  const changeFromMap = useCallback(
    (goal: Goal, change: { reached: boolean } | { due: string; dueKind: "day" }) => {
      updateGoal(goal.id, change);
      const reached = "reached" in change;
      const u = remember(
        () => (updateGoal(goal.id, reached ? { reached: !change.reached } : { due: goal.due, dueKind: goal.dueKind }), true),
        reached ? tr("Goal is open again") : tr("Date put back"),
      );
      notify(reached ? tr("Goal reached") : tr("Moved to {day}", { day: dayLabel(change.due) }), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [updateGoal, remember, undoThis, notify, dayLabel],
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
    if (latest.current.editing) actions.finishEdit();
    if (latest.current.composer) actions.composerSubmit(false);
    // Started during the click (or the key press): Safari lets the microphone's meter run only then.
    primeAudio();
    speech.act.open();
  }, [actions, speech.act]);
  // Offered only where the server can do the sorting (it has an Anthropic key); until the AI is allowed, it asks first.
  const speakNow = useCallback(() => {
    if (!ai) return aiGate.ask(openVoice);
    // Allowed before the AI's window spoke of the words shown while speaking: whether they may is asked once, here,
    // where the browser can show them. Speak opens after either answer.
    if (aiGate.words === null && canShowWords(transcribe)) return aiGate.askWords(openVoice);
    openVoice();
  }, [ai, aiGate, openVoice, transcribe]);
  const speak = voice ? speakNow : undefined;
  // Today's AI tokens are used up: Speak gives way to a task written by hand (as N would open it).
  const writeInstead = useCallback(() => {
    speech.act.cancel();
    const l = latest.current;
    if (l.view !== "day" && l.view !== "week") setView("day");
    actions.openComposer(l.selected);
  }, [speech.act, actions]);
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
   * The list of `day` comes on under the sky, from its top. What this answers leads back once Speak is over: to the page
   * the person was on (`page`: nothing came of it), or only into focus, if that is where they were.
   */
  const showSpoken = useCallback(
    (day: string) => {
      const { view, selected, focusOn } = latest.current;
      let refocus = focusOn;
      if (view !== "day") setView("day");
      if (selected !== day) selectDate(day);
      setFocusOn(false);
      setSelectedId(null);
      scroller.current?.scrollTo({ top: 0 });
      window.scrollTo({ top: 0 });
      return (page: boolean) => {
        const l = latest.current;
        // (they have gone on to another page by themselves)
        if (l.view !== "day" || l.selected !== day) return;
        if (page && selected !== day) selectDate(selected);
        if (page && view !== "day") showView(view);
        if (refocus && (page || selected === day)) setFocusOn(true);
        refocus = false;
      };
    },
    [selectDate, showView],
  );
  // What was said leads its day's list for a while; with another page on, it simply stands where it belongs.
  useEffect(() => {
    if (said && (view !== "day" || selected !== said.day)) speech.act.forget();
  }, [said, view, selected, speech.act]);
  // Speak reads the app as it is when something is said (useSpeak.ts).
  speakApp.current = {
    tasks,
    todayKey,
    weekStart,
    day: view === "day" && selected >= todayKey ? selected : todayKey,
    editing: editing?.id ?? null,
    picked: selectedId,
    create,
    edit,
    remove,
    atTop,
    show: showSpoken,
    remember,
    undoThis,
    notify,
    dayLabel,
    titles: () => sample,
    onSpent: askUsage,
    speak: speakNow,
  };

  // ── Order and drag and drop ─────────────────────────────────────────────────
  /** The open tasks of a day in list order, without `except`. */
  const openOf = useCallback((date: string, except?: string) => {
    const l = latest.current;
    return sortTasks(
      Object.values(l.tasks).filter((t) => t.date === date && !t.done && t.id !== except),
      l.sort,
    );
  }, []);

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

  /** ⌥↑ / ⌥↓: nudges the selected task up or down its day. */
  const nudge = useCallback(
    (task: Task, dir: -1 | 1) => {
      if (latest.current.sort.key !== "manual" || task.done) return;
      const list = openOf(task.date);
      const j = list.findIndex((t) => t.id === task.id) + dir;
      if (j < 0 || j >= list.length) return;
      const rest = list.filter((t) => t.id !== task.id);
      const back = placeBack(task);
      prepareFlip(task.id);
      edit(task.id, { position: positionAt(rest, j) });
      speech.act.moved(task.id, rest[j]?.id);
      remember(back, tr("Order restored"));
    },
    [openOf, edit, positionAt, remember, placeBack, speech.act],
  );

  /** A dropped task takes the place it was dropped in — another day, or another spot on its own day. */
  const dropTask = useCallback(
    (dragged: Task, target: DropTarget) => {
      const task = latest.current.tasks[dragged.id] ?? dragged;
      let list = openOf(target.date, task.id);
      let index = target.index;
      let before = index === null ? undefined : list[index];
      const [day] = latest.current.sections;
      if (index !== null && day?.spoken && day.date === target.date) {
        // What was just said leads this list, some of it for other days: the place is counted among the day's own tasks.
        const rows = day.tasks.filter((t) => t.id !== task.id && !t.done);
        before = rows[index];
        index = rows.slice(0, index).filter((t) => t.date === target.date).length;
        list = rows.filter((t) => t.date === target.date);
      }
      let position: number | null;
      if (index !== null && latest.current.sort.key !== "manual") {
        // The list was sorted for show. Dropping a task into it makes what's on screen the day's own order, with the
        // task where it was dropped, and the order is the person's again.
        const base = Date.now();
        const at = index;
        list.forEach((t, i) => edit(t.id, { position: base + (i < at ? i : i + 1) * 1024 }));
        position = base + at * 1024;
        setSort(DEFAULT_SORT);
        if (target.date === task.date) notify(tr("Switched to My order"));
      } else position = index !== null ? positionAt(list, index) : target.date !== task.date ? placeBetween(list.at(-1), undefined) : task.position;
      speech.act.moved(task.id, before?.id);
      if (target.date === task.date && position === task.position) return;
      const back = placeBack(task);
      prepareFlip(task.id);
      edit(task.id, { date: target.date, position });
      setSelectedId(task.id);
      if (target.date === task.date) return void remember(back, tr("Order restored"));
      const u = remember(back, tr("Moved back to {day}", { day: dayLabel(task.date) }));
      notify(tr("Moved to {day}", { day: dayLabel(target.date) }), { label: tr("Undo"), run: () => undoThis(u) });
    },
    [openOf, edit, notify, positionAt, remember, undoThis, dayLabel, placeBack, setSort, speech.act],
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
    const touch = window.matchMedia("(pointer: coarse)").matches;
    const date = latest.current.todayKey;
    const examples = touch
      ? [
          tr("Tick this off: tap the circle, or swipe right"),
          tr("Swipe me left to move me to tomorrow"),
          tr("Tap the focus button to do one thing at a time"),
        ]
      : [tr("Tick this off: click the circle, or select it and press Space"), tr("Drag me onto another day in Week"), tr("Press F to focus on one task at a time")];
    const now = Date.now();
    examples.forEach((title, i) => create({ title, description: "", date, done: false, position: now + i }));
    markWelcomed();
  }, [create, markWelcomed]);
  const welcome: Welcome =
    loads >= 2 && !welcomed && !hasAny ? { name: user.name.split(" ")[0] || "there", onExamples: addExamples, onDismiss: markWelcomed } : null;

  /** Opens a search result: its day, with the task selected. */
  const openFound = useCallback(
    (task: Task) => {
      merge([task]);
      if (latest.current.focusOn) setFocus(false);
      openDay(task.date);
      setSelectedId(task.id);
    },
    [merge, openDay, setFocus],
  );

  // ── Global pointer + keyboard handling ─────────────────────────────────────
  useEffect(() => {
    const onDown = (e: PointerEvent) => {
      const el = e.target as Element;
      const l = latest.current;
      if (el.closest?.('[data-editing="true"]')) return;
      if (l.editing) actions.finishEdit();
      if (l.composer) actions.composerSubmit(false);
      if (!el.closest?.("[data-task-row], [data-floating]")) setSelectedId(null);
    };
    const step = (dir: number) => {
      const l = latest.current;
      if (l.view === "day" || l.view === "week") selectDate(ymd(addDays(parseYmd(l.selected), dir * (l.view === "day" ? 1 : 7))));
      else if (l.view === "month") setCal(({ y, m }) => monthOf(ymd(new Date(y, m + dir, 1))));
      else if (l.view === "analytics") setStats((s) => ({ ...s, offset: Math.min(0, s.offset + dir) }));
    };
    const onKey = (e: KeyboardEvent) => {
      // ⌘K / Ctrl K searches from anywhere, even mid-typing.
      if ((e.metaKey || e.ctrlKey) && !e.altKey && e.key.toLowerCase() === "k") {
        e.preventDefault();
        if (!document.querySelector("[data-floating]")) setSearching(true);
        return;
      }
      // ⌘Z / Ctrl Z takes back the last action; text fields keep their own undo.
      if ((e.metaKey || e.ctrlKey) && !e.altKey && !e.shiftKey && e.key.toLowerCase() === "z") {
        if (isTyping(e.target) || document.querySelector("[data-floating]")) return;
        e.preventDefault();
        return undoLast();
      }
      if (e.defaultPrevented || e.metaKey || e.ctrlKey || isTyping(e.target)) return;
      if (document.querySelector("[data-floating]")) return; // a menu or popover handles its own keys
      const l = latest.current;
      const k = e.key.length === 1 ? e.key.toLowerCase() : e.key;
      // A task's own controls answer Space and Enter themselves (a part's box ticks that part, not the picked task), and
      // so does a button reached from the keyboard (Tab to Focus mode's timer: Space opens its menu rather than finishing
      // the task). One just clicked keeps the focus but not the keys (a key makes it :focus-visible too; the pointer is
      // still on it).
      if (
        (k === " " || k === "Enter") &&
        e.target instanceof Element &&
        e.target.closest("[data-task-row] button, :is(button, a[href], [role='button']):focus-visible:not(:hover)")
      )
        return;
      const views: Record<string, View> = { d: "day", w: "week", m: "month", g: "goals", r: "roadmap", a: "analytics" };
      // Goals has keys of its own (the arrows go through the cards, Enter opens one): only the app-wide ones act there.
      if (l.view === "goals" && !views[k] && k !== "/" && k !== "[" && k !== "?" && k !== ",") return;
      const planner = l.view === "day" || l.view === "week";
      // So do the arrows on the Roadmap (from goal to goal).
      if (l.view === "roadmap" && k.startsWith("Arrow")) return;
      const table = planner || l.view === "agent";
      const i = l.selectedId ? l.visibleIds.indexOf(l.selectedId) : -1;
      const sel = l.selectedId ? l.tasks[l.selectedId] : undefined;
      if (e.altKey) {
        if (table && sel && (k === "ArrowUp" || k === "ArrowDown")) {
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
      else if (k === "f") {
        if (l.view !== "day") showView("day");
        if (l.hasOpen) setFocus(true);
      } else if (k === "t") {
        selectDate(l.todayKey);
        setCal(monthOf(l.todayKey));
        setStats((s) => ({ ...s, offset: 0 }));
        if (l.view === "roadmap") roadmapRef.current?.today();
      } else if (k === "n") {
        if (!planner) setView("day");
        actions.openComposer(l.selected);
      } else if (k === "v" && speak) speak();
      else if (k === "ArrowLeft" || k === "ArrowRight") step(k === "ArrowLeft" ? -1 : 1);
      else if (table && (k === "ArrowDown" || k === "ArrowUp") && l.visibleIds.length) {
        const n = l.visibleIds.length;
        const next = i < 0 ? (k === "ArrowDown" ? 0 : n - 1) : Math.min(n - 1, Math.max(0, i + (k === "ArrowDown" ? 1 : -1)));
        setSelectedId(l.visibleIds[next]);
      } else if (table && sel && k === "Enter") actions.startEdit(sel.id, "title");
      else if (table && sel && k === " ") actions.toggle(sel);
      else if (table && sel && (k === "Backspace" || k === "Delete")) actions.remove(sel);
      else if (k === "/") setSearching(true);
      else if (k === "[") toggleSidebar();
      else if (k === "]" && l.view === "analytics" && voice) toggleSummary();
      else if (k === "?") setSheet("shortcuts");
      else if (k === ",") setSheet("general");
      else if (k === "Escape") {
        // The summary lying over the page (a narrower window) goes with Esc, as anything over the page does.
        if (l.view === "analytics" && summaryNow.current && !besideNow.current) toggleSummary(false);
        // So does the Roadmap's open goal, wherever the keyboard is (a dialog or menu over it went first).
        if (l.view === "roadmap") roadmapRef.current?.close();
        setSelectedId(null);
      } else return;
      e.preventDefault();
    };
    window.addEventListener("pointerdown", onDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("pointerdown", onDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [actions, selectDate, showView, setFocus, nudge, undoLast, speak, toggleSidebar, toggleSummary, voice]);

  // The address follows the view and the date. A new view is a step in history, so Back returns to the last one; so is a
  // goal opened on the Roadmap, which Back closes. A new date, or the next goal, only replaces the address. A reload or a
  // bookmark comes back to the same place.
  const goingBack = useRef(false);
  useEffect(() => {
    const q = new URLSearchParams();
    if (view !== "day") q.set("view", view);
    const shownMonth = view === "month" && (cal.y !== monthOf(selected).y || cal.m !== monthOf(selected).m);
    const date = shownMonth ? ymd(new Date(cal.y, cal.m, 1)) : selected;
    if (isPlanner(view) && date !== todayKey) q.set("date", date);
    if (view === "roadmap" && mapGoal) q.set("goal", mapGoal);
    const search = q.toString() ? `?${q}` : "";
    if (search === window.location.search || goingBack.current) return;
    const was = fromAddress(voice);
    const to = search || window.location.pathname;
    // `overRoad`: a goal opened from the road itself, one step back. Closed, that is where it goes.
    const { overRoad = false } = (window.history.state ?? {}) as { overRoad?: boolean };
    if (was.view !== view || (mapGoal && !was.goal)) window.history.pushState({ overRoad: was.view === view }, "", to);
    else if (was.goal && !mapGoal && overRoad) {
      goingBack.current = true;
      window.history.back();
    } else window.history.replaceState({ overRoad }, "", to);
  }, [view, selected, cal, todayKey, voice, mapGoal]);
  // (The Roadmap finds your place on the road by itself: the browser isn't to scroll it on the way back.)
  useEffect(() => {
    window.history.scrollRestoration = view === "roadmap" ? "manual" : "auto";
  }, [view, mapGoal]);
  useEffect(() => {
    const back = () => {
      goingBack.current = false;
      const { view: v, date, goal } = fromAddress(voice);
      const key = date ?? latest.current.todayKey;
      if (v !== "day" && latest.current.focusOn) setFocus(false);
      setSelected(key);
      setMini(monthOf(key));
      setCal(monthOf(key));
      setSelectedId(null);
      setMapGoal(goal);
      setView(v);
    };
    window.addEventListener("popstate", back);
    return () => window.removeEventListener("popstate", back);
  }, [setFocus, voice]);

  // A new view starts at the top (the sheet scrolls on desktop, the page on phones); the Roadmap, where you are on it.
  useEffect(() => {
    if (view === "roadmap") return;
    scroller.current?.scrollTo({ top: 0 });
    window.scrollTo({ top: 0 });
  }, [view]);

  // Rows that changed place move from where they were (motion.ts), before the browser paints the new layout.
  useLayoutEffect(() => {
    playFlip();
  });

  // ── Layout ──────────────────────────────────────────────────────────────────
  const sync = { saving: saving || goalStore.saving, waiting: waiting + goalStore.waiting, trouble: trouble ?? goalStore.trouble };
  const tableState = { todayKey, goals: goalStore.goals, selectedId, editing, composer, sort, sizing, writingPart };
  const dayTasks = byDate(selected);
  const openAccount = (button: HTMLElement) => setAccountMenu((a) => (a ? null : button));
  const goToday = () => {
    selectDate(todayKey);
    setCal(monthOf(todayKey));
    setStats((st) => ({ ...st, offset: 0 }));
  };
  const goPage = (p: Page) => {
    if (p !== "tasks") return showView(p);
    if (!isPlanner(view)) return showView(lastPlanner.current);
    goToday();
    showView("day");
  };
  const startFocus = () => {
    if (view !== "day") showView("day");
    if (hasOpen) setFocus(true);
  };

  // What the bar says and where its arrows lead, for the page on screen.
  const sel = parseYmd(selected);
  const now = parseYmd(todayKey);
  const year = (d: Date) => (d.getFullYear() !== now.getFullYear() ? yearAfter(d.getFullYear()) : "");
  const pickDay = (button: HTMLElement) => setPicking((p) => (p ? null : button));
  let head: Head;
  let nav: Nav | undefined;
  if (view === "day") {
    const relative = relativeDay(selected, todayKey);
    head = {
      title: relative ?? dayName(sel),
      titleNarrow: relative ? undefined : `${formatMedium(sel)}${year(sel)}`,
      soft: `${relative ? formatLong(sel) : formatDayMonth(sel)}${year(sel)}`,
      softShort: `${relative ? formatMedium(sel) : formatShort(sel)}${year(sel)}`,
      onTitle: pickDay,
      titleOpen: !!picking,
    };
    nav = {
      prev: tr("Previous day"),
      next: tr("Next day"),
      onPrev: () => selectDate(ymd(addDays(sel, -1))),
      onNext: () => selectDate(ymd(addDays(sel, 1))),
      back: selected !== todayKey ? { label: tr("Back to today"), onClick: goToday } : undefined,
    };
  } else if (view === "week") {
    const start = startOfWeek(sel);
    const weeks = Math.round(dayDiff(start, startOfWeek(now)) / 7);
    head = {
      title: weeks === 0 ? tr("This week") : weeks === -1 ? tr("Last week") : weeks === 1 ? tr("Next week") : tr("Week of {date}", { date: formatShort(start) }),
      soft: shortRange(start, addDays(start, 6), now.getFullYear()),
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
    head = { title: MONTHS[cal.m], soft: String(cal.y) };
    nav = {
      prev: tr("Previous month"),
      next: tr("Next month"),
      onPrev: () => setCal(({ y, m }) => monthOf(ymd(new Date(y, m - 1, 1)))),
      onNext: () => setCal(({ y, m }) => monthOf(ymd(new Date(y, m + 1, 1)))),
      back: cal.y !== now.getFullYear() || cal.m !== now.getMonth() ? { label: tr("Back to this month"), onClick: goToday } : undefined,
    };
  } else if (view === "goals") {
    const open = goalStore.goals.filter((g) => !g.reachedAt).length;
    head = { title: tr("Goals"), soft: open ? trn(open, "{n} active", "{n} active") : undefined };
  } else if (view === "agent") {
    head = { title: tr("Agent") };
  } else if (view === "roadmap") {
    const open = goalStore.goals.filter((g) => !g.reachedAt).length;
    head = { title: tr("Roadmap"), soft: open ? trn(open, "{n} goal ahead", "{n} goals ahead") : undefined, inside: mapOpen?.title };
  } else {
    const b = periodBounds(stats.period, stats.offset, todayKey);
    head = {
      title: tr("Analytics"),
      soft:
        stats.period === "day"
          ? `${formatLong(b.start)}${year(b.start)}`
          : stats.period === "week"
            ? shortRange(b.start, b.end, now.getFullYear())
            : stats.period === "month"
              ? `${MONTHS[b.start.getMonth()]} ${b.start.getFullYear()}`
              : String(b.start.getFullYear()),
      softShort: stats.period === "day" ? `${formatMedium(b.start)}${year(b.start)}` : undefined,
    };
    nav = {
      prev: tr(PERIOD_WORDS[stats.period].prev),
      next: tr(PERIOD_WORDS[stats.period].next),
      onPrev: () => setStats((st) => ({ ...st, offset: st.offset - 1 })),
      onNext: () => setStats((st) => ({ ...st, offset: Math.min(0, st.offset + 1) })),
      nextDisabled: stats.offset === 0,
      back: stats.offset !== 0 ? { label: tr(PERIOD_WORDS[stats.period].back), onClick: goToday } : undefined,
    };
  }
  const center =
    view === "analytics" ? (
      <SegmentedControl
        label={tr("Period")}
        className="max-md:w-full max-md:max-w-[264px] max-md:[&>button]:px-1"
        value={stats.period}
        onChange={(period) => setStats({ period, offset: 0 })}
        options={[
          { value: "week", label: tr("Week") },
          { value: "month", label: tr("Month") },
          { value: "year", label: tr("Year") },
        ]}
      />
    ) : isPlanner(view) ? (
      <SegmentedControl
        label={tr("View")}
        className="max-md:w-full max-md:max-w-[204px] max-md:[&>button]:px-1"
        value={view}
        onChange={showView}
        options={[
          { value: "day", label: tr("Day"), tip: `${tr("Day")} (D)` },
          { value: "week", label: tr("Week"), tip: `${tr("Week")} (W)` },
          { value: "month", label: tr("Month"), tip: `${tr("Month")} (M)` },
        ]}
      />
    ) : undefined;
  // What the page offers, on the right: how much of the day is done, and Focus; on Goals, New goal (their words only
  // where the bar has room).
  const barMeter = view === "day" && dayTasks.length > 0 ? <DayCount key={selected} done={dayTasks.filter((t) => t.done).length} total={dayTasks.length} /> : undefined;
  const barActions = isPlanner(view) ? (
    <Button
      onClick={startFocus}
      disabled={!hasOpen}
      aria-label={tr("Focus")}
      data-tip={tr("Focus on one task at a time (F)")}
      className="@max-[700px]/appbar:w-8 @max-[700px]/appbar:px-0 @min-[700px]/appbar:pr-3 @min-[700px]/appbar:pl-2.5"
    >
      <FocusIcon size={15} />
      <span className="@max-[700px]/appbar:hidden">{tr("Focus")}</span>
    </Button>
  ) : view === "roadmap" && mapOpen ? (
    <div className="flex items-center gap-2">
      <Stepper
        upright
        prevLabel={tr("Previous goal")}
        nextLabel={tr("Next goal")}
        onPrev={() => roadmapRef.current?.step(-1)}
        onNext={() => roadmapRef.current?.step(1)}
        prevDisabled={!mapOpen.before}
        nextDisabled={!mapOpen.after}
      />
      <button type="button" aria-label={tr("Close")} data-tip={`${tr("Close")} (Esc)`} onClick={() => roadmapRef.current?.close()} className={barCircle}>
        <XIcon size={15} />
      </button>
    </div>
  ) : (view === "goals" || view === "roadmap") && goalStore.ready ? (
    <Button
      onClick={() => (view === "goals" ? goalsRef.current?.newGoal() : actions.openGoal(NEW_GOAL))}
      aria-label={tr("New goal")}
      data-tip={view === "goals" ? `${tr("New goal")} (N)` : undefined}
      className="@max-[700px]/appbar:w-8 @max-[700px]/appbar:px-0 @min-[700px]/appbar:pr-3 @min-[700px]/appbar:pl-2.5"
    >
      <PlusIcon size={15} />
      <span className="@max-[700px]/appbar:hidden">{tr("New goal")}</span>
    </Button>
  ) : view === "analytics" && voice && (!summaryOpen || onPhone) ? (
    // The AI summary: its button stands where the page's actions do; open, the sidebar takes its corner.
    <SummaryToggle open={summaryOpen} mark={summaryMark} onOpen={() => toggleSummary(true)} />
  ) : undefined;
  const phone = typeof window !== "undefined" && !window.matchMedia("(min-width: 768px)").matches;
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

  return (
    <DragProvider scroller={scroller} onDrop={dropTask}>
      {/* Edge to edge: the sidebar on the left (computers, unless hidden), the work area beside it with its bar on top. */}
      {/* While Speak has the whole screen, or focus is up, the app behind it is out of reach of the keyboard and of assistive tech. */}
      <div inert={speech.stage === "sky" || !!focus} className="min-h-dvh bg-surface md:flex md:h-dvh md:min-h-0">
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
          />
        )}
        {/* The work area and, on Analytics, the AI summary beside it: the lens of the summary rolls over the two. */}
        <div ref={setWorkArea} data-lens="" className="min-w-0 bg-surface md:flex md:flex-1">
          <div ref={setColumn} className="flex min-w-0 flex-1 flex-col">
            <SpeakRoom speech={speech} column={column} scroller={scroller} />
            <AppBar
              user={user}
              sync={sync}
              head={head}
              nav={nav}
              center={center}
              meter={barMeter}
              actions={barActions}
              sidebar={sidebar}
              onShowSidebar={toggleSidebar}
              onAccount={openAccount}
              accountOpen={!!accountMenu}
            />
            {/* Computers: the work area scrolls inside. Phones: the page scrolls. (The Roadmap is laid out for its width, so that
                stays the same whether there is a scroll bar or not.) */}
            <main
              ref={scroller}
              className={`min-h-0 flex-1 overflow-x-clip md:overflow-y-auto ${view === "agent" ? "md:scroll-pt-24" : "md:scroll-pt-4"} ${view === "roadmap" ? "md:[scrollbar-gutter:stable]" : ""} ${
                speech.stage === "list" ? "pb-[calc(env(safe-area-inset-bottom)+120px)]" : "pb-[calc(env(safe-area-inset-bottom)+24px)] md:pb-0"
              }`}
            >
              {view === "day" && (
                <DayView
                  selected={selected}
                  section={sections[0] ?? { date: selected, tasks: [] }}
                  state={tableState}
                  actions={actions}
                  completedOpen={completedOpen}
                  onCompletedOpen={(open) => {
                    setCompletedOpen(open);
                    try {
                      localStorage.setItem("hyperanchor:completed", open ? "shown" : "hidden");
                    } catch {}
                  }}
                  byDate={byDate}
                  onMoveToToday={moveAllToToday}
                  carried={carried}
                  onSpeak={speak}
                  tools={<SortButton sort={sort} onSort={setSort} />}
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
                  onAddStep={addStep}
                  onNewStep={newStep}
                  onOpenTasks={() => {
                    goToday();
                    showView("day");
                  }}
                  onReload={goalStore.reload}
                />
              )}
              {view === "week" && <WeekView selected={selected} sections={sections} state={tableState} actions={actions} />}
              {view === "month" && (
                <MonthView
                  year={cal.y}
                  month={cal.m}
                  selected={selected}
                  todayKey={todayKey}
                  byDate={byDate}
                  onShift={(n) => setCal(({ y, m }) => monthOf(ymd(new Date(y, m + n, 1))))}
                  onSelectDate={selectDate}
                  onOpenDay={openDay}
                  onToggle={actions.toggle}
                  onCreate={(date, title) => {
                    // At the top of the day, as everywhere a task is written above its list.
                    const first = sortTasks(
                      byDate(date).filter((t) => !t.done),
                      DEFAULT_SORT,
                    )[0];
                    create({ title, description: "", date, done: false, position: placeBetween(undefined, first) });
                  }}
                />
              )}
              {view === "roadmap" && (
                <RoadmapView
                  ref={roadmapRef}
                  tasks={tasks}
                  goals={goalStore.goals}
                  obstacles={voice && obstaclesOn ? obstacles : NO_OBSTACLES}
                  todayKey={todayKey}
                  weekStart={weekStart}
                  ready={covers(...roadmapRange(todayKey)) && goalStore.ready}
                  loadError={goalStore.loadError}
                  tasksError={missing(...roadmapRange(todayKey))}
                  ai={voice}
                  waiting={waitingIds}
                  scroller={scroller}
                  openId={mapGoal}
                  onOpenId={setMapGoal}
                  onReload={() => {
                    goalStore.reload();
                    load(...roadmapRange(todayKey));
                  }}
                  onOpened={setMapOpen}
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
                <AgentView agent={agent} sections={sections} state={tableState} actions={actions} ready={covers(...mainRange)} />
              )}
              {view === "analytics" && (
                <AnalyticsView
                  period={stats.period}
                  offset={stats.offset}
                  todayKey={todayKey}
                  firstDay={firstDay}
                  ready={covers(...analyticsRange(stats.period, stats.offset, todayKey))}
                  ai={voice}
                  account={account}
                  byDate={byDate}
                  onOffset={(offset) => setStats((s) => ({ ...s, offset: Math.min(0, offset) }))}
                  dock={dock}
                />
              )}
            </main>
          </div>
          {view === "analytics" && voice && (
            // The sidebar on the right: the summary draws itself into it (AiSummary). Closed, it takes no room and can't be
            // reached; it opens beside the page on a wide window and over its right side on a narrower one.
            <aside aria-label={tr("AI summary")} data-open={summaryOpen} data-beside={dockBeside} inert={!summaryOpen} className="an-dock">
              <div ref={setSummarySlot} className="an-dock-in" />
            </aside>
          )}
        </div>
      </div>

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
        (phone ? (
          <Modal label={tr("Pick a day")} sheet onClose={() => setPicking(null)} className="max-w-[400px] p-3 pt-3.5">
            {monthPicker(true)}
          </Modal>
        ) : (
          <Popover anchor={picking.getBoundingClientRect()} trigger={picking} label={tr("Pick a day")} onClose={() => setPicking(null)} className="w-[284px] p-3">
            {monthPicker(false)}
          </Popover>
        ))}
      {accountMenu && (
        <AccountPanel
          user={user}
          anchor={accountMenu}
          phone={phone}
          view={view}
          agent={agentMark}
          onPage={goPage}
          onSettings={() => setSheet("general")}
          onSearch={() => setSearching(true)}
          onClose={() => setAccountMenu(null)}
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
          column={column}
          onNewTask={writeInstead}
        />
      )}

      {/* One toast at a time: a new one takes the place of the last at once; the last one leaves gently. While something is
          being done where it stands (`data-foot`: a day picked, a step written on a phone), it is at the top. */}
      <div
        className={`pointer-events-none fixed inset-x-0 z-[120] grid justify-center px-4 in-[:root:has([data-foot])]:top-[calc(env(safe-area-inset-top)+60px)] in-[:root:has([data-foot])]:bottom-auto! ${
          focus || speech.stage === "list" ? "bottom-[calc(env(safe-area-inset-bottom)+84px)] md:bottom-24" : "bottom-[calc(env(safe-area-inset-bottom)+20px)] md:bottom-6"
        }`}
      >
        {toast && <ToastView key={toast.id} toast={toast} replaced={toastReplaced} onDone={() => setToast(null)} />}
      </div>
    </DragProvider>
  );
}

/** The toast: rises in; leaves gently when it times out or is acted on, at once when another takes its place. */
function ToastView({ toast, replaced, onDone }: { toast: Toast; replaced: React.RefObject<boolean>; onDone: () => void }) {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    replaced.current = false;
    return () => {
      if (!replaced.current) exitCopy(el, "down");
    };
  }, [replaced]);
  return (
    <div
      ref={ref}
      role="status"
      className={`pointer-events-auto flex min-h-10 animate-rise items-center gap-3 rounded-lg bg-ink text-footnote text-surface shadow-float [grid-area:1/1] ${
        toast.action ? "py-1.5 pr-1.5 pl-4" : "px-4 py-2"
      }`}
    >
      {/* As wide as a phone allows beside its button, so a longer sentence (Russian, Polish) is read whole. */}
      <span className={`line-clamp-3 ${toast.action ? "max-w-[min(100vw_-_9rem,420px)]" : "max-w-[min(100vw_-_4rem,420px)]"}`}>{toast.message}</span>
      {toast.action && (
        <button
          type="button"
          onClick={() => {
            toast.action?.run();
            onDone();
          }}
          className="tap relative flex h-7 items-center rounded-full bg-surface/12 px-3 font-semibold transition-colors hover:bg-surface/20"
        >
          {toast.action.label}
        </button>
      )}
    </div>
  );
}
