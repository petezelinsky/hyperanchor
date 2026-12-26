"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState, useTransition } from "react";
import { createPortal } from "react-dom";
import { signOutAction } from "@/app/actions";
import { addDays, formatLong, monthGrid, MONTHS, parseYmd, weekdayNames, ymd } from "@/lib/dates";
import type { AppUser, Task } from "@/lib/types";
import { m, tr } from "@/lib/i18n";
import { Avatar } from "./Avatar";
import { Wordmark } from "./Brand";
import { useDrag, useDropTarget } from "./drag";
import { EllipsisVerticalIcon, ICON_STROKE, NavAgentIcon, NavAnalyticsIcon, NavGoalsIcon, NavRoadmapIcon, NavTasksIcon, SidebarIcon } from "./icons";
import { SidebarEdge, useSidebarWidth } from "./SidebarEdge";
import { SyncStatus, type Sync } from "./SyncStatus";
import { barCircle, ReturnButton, Stepper } from "./Toolbar";
import { Burst, doneOf, IconButton, ProgressRing, Tally, useDismiss, useFloating, useFocusBack, useLeaveGently } from "./ui";

export type View = "day" | "week" | "month" | "goals" | "roadmap" | "analytics" | "agent";

/** The planner's own views (Tasks): the day, the week, the month. */
export const isPlanner = (v: View) => v === "day" || v === "week" || v === "month";

/** The pages of the app, as the sidebar (and the phone's account panel) lists them. */
export type Page = "tasks" | "goals" | "roadmap" | "analytics" | "agent";
export const pageOf = (v: View): Page => (isPlanner(v) ? "tasks" : v);

const PAGES: { page: Page; label: string; icon: React.ReactNode }[] = [
  { page: "tasks", label: m("Tasks"), icon: <NavTasksIcon /> },
  { page: "goals", label: m("Goals"), icon: <NavGoalsIcon /> },
  { page: "roadmap", label: m("Roadmap"), icon: <NavRoadmapIcon /> },
  { page: "analytics", label: m("Analytics"), icon: <NavAnalyticsIcon /> },
  { page: "agent", label: m("Agent"), icon: <NavAgentIcon /> },
];

/** The agent, as the pages list shows it: whether it is planning right now. */
export type AgentMark = { working: boolean };

/** At the end of the Agent row while a plan is being written: its cursor, said in words to assistive tech. */
const AgentBadge = () => (
  <span className="flex pr-1.5">
    <i aria-hidden="true" className="ag-mark" />
    <span className="sr-only">{tr("The agent is planning")}</span>
  </span>
);

/** How wide its edge can make it, and how wide it is until someone does. */
const WIDTH = { min: 216, max: 360, normal: 248 };

/**
 * Computers: the sidebar, on the left for the whole height. It can be hidden, and made wider or narrower by its right
 * edge (remembered on this device; a double click there sets it back). The name on top, the pages (Tasks: the day, the
 * week, the month; Goals; Roadmap; Analytics; Agent, where the server has the AI), and the account at the foot.
 */
export function Sidebar({
  user,
  sync,
  view,
  agent,
  onPage,
  onHide,
  onAccount,
  accountOpen,
  inert,
}: {
  user: AppUser;
  sync: Sync;
  view: View;
  /** The agent's mark on its row; undefined where there is no agent (the server has no AI). */
  agent?: AgentMark;
  onPage: (p: Page) => void;
  onHide: () => void;
  onAccount: (button: HTMLElement) => void;
  accountOpen: boolean;
  /** Something lies over the page: out of reach until it goes. */
  inert: boolean;
}) {
  const page = pageOf(view);
  const [width, setWidth] = useSidebarWidth("hyperanchor:sidebar-width", WIDTH);
  return (
    <aside
      aria-label={tr("Sidebar")}
      inert={inert}
      style={{ "--w": `${width}px` } as React.CSSProperties}
      className="relative hidden w-(--w) flex-none flex-col border-r border-line bg-canvas md:flex"
    >
      {/* (As tall as the bar beside it, line and all.) */}
      <div className="flex h-[57px] flex-none items-center justify-between border-b border-line pr-3 pl-5">
        <Wordmark size={18} />
        <IconButton label={tr("Hide sidebar")} tip={tr("Hide sidebar ([)")} size="sm" onClick={onHide} className="text-ink-3 hover:bg-line!">
          <SidebarIcon size={16} />
        </IconButton>
      </div>
      <nav aria-label={tr("Pages")} className="flex flex-none flex-col gap-0.5 px-2.5 py-3">
        {PAGES.filter((p) => p.page !== "agent" || agent).map((p) => (
          <SideRow
            key={p.page}
            icon={p.icon}
            label={tr(p.label)}
            on={page === p.page}
            trailing={p.page === "agent" && agent?.working ? <AgentBadge /> : undefined}
            onClick={() => onPage(p.page)}
          />
        ))}
      </nav>
      <div className="flex-1" />
      <SyncStatus sync={sync} className="px-5 pb-2 empty:hidden" />
      <div className="flex-none p-2.5">
        <button
          type="button"
          aria-haspopup="menu"
          aria-expanded={accountOpen}
          aria-label={tr("{name}: account", { name: user.name })}
          onClick={(e) => onAccount(e.currentTarget)}
          className={`group flex h-12 w-full items-center gap-2.5 rounded-[10px] px-2.5 text-left transition-colors duration-(--duration-fast) ${
            accountOpen ? "bg-line" : "hover:bg-line"
          }`}
        >
          <Avatar name={user.name} image={user.image} size={32} />
          <span className="min-w-0 flex-1">
            <span className="block truncate text-footnote font-semibold">{user.name}</span>
            <span className="block truncate text-caption text-ink-3">{user.email}</span>
          </span>
          <span data-dots="" className="flex-none">
            <EllipsisVerticalIcon size={16} className={`transition-colors duration-(--duration-fast) ${accountOpen ? "text-ink" : "text-ink-3 group-hover:text-ink"}`} />
          </span>
        </button>
      </div>
      <SidebarEdge side="right" label={tr("Sidebar width")} limits={WIDTH} width={width} onWidth={setWidth} />
    </aside>
  );
}

function SideRow({
  icon,
  label,
  on = false,
  trailing,
  onClick,
}: {
  icon: React.ReactNode;
  label: string;
  on?: boolean;
  /** At the end of the row: a mark of what waits there. */
  trailing?: React.ReactNode;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-current={on ? "page" : undefined}
      // The page you're on: a flat gray tile, no shadow (as on the iPad and in the iPhone's side panel).
      className={`flex h-9 w-full items-center gap-2.5 rounded-sm px-2.5 text-footnote text-ink transition-colors duration-(--duration-fast) pointer-coarse:h-11 ${
        on ? "bg-line font-semibold" : "font-medium hover:bg-line"
      }`}
    >
      <span className={`flex size-[18px] flex-none items-center justify-center ${on ? "text-ink" : "text-ink-2"}`}>{icon}</span>
      <span className="flex-1 text-left">{label}</span>
      {trailing}
    </button>
  );
}

/**
 * The month to pick a day from (it opens from the title in the bar; phones also see it in Month): plain numbers, no
 * dots. Today is the black circle, the chosen day has an outline; days with something still to do are dark, the rest
 * quieter, and the days of the months around it quieter still. One Tab stop for them all: the arrows go from day to day
 * (and over the month's edge into the next one), Page Up and Page Down from month to month.
 */
export function MiniMonth({
  year,
  month,
  selected,
  todayKey,
  byDate,
  onShift,
  onSelect,
  large = false,
  head = true,
}: {
  year: number;
  month: number;
  selected: string;
  todayKey: string;
  byDate: (key: string) => Task[];
  onShift: (n: number) => void;
  onSelect: (key: string) => void;
  /** Phones: bigger days to tap. */
  large?: boolean;
  /** Its own line with the month's name and arrows (not where the bar above has them). */
  head?: boolean;
}) {
  const { start, rows } = monthGrid(year, month);
  const { dragging } = useDrag();
  const target = useDropTarget();
  const keys = Array.from({ length: rows * 7 }, (_, i) => ymd(addDays(start, i)));
  // The day the keys are on: the one they went to last, else the chosen one, today, or the 1st.
  const [active, setActive] = useState<string | null>(null);
  const tabKey = [active, selected, todayKey, ymd(new Date(year, month, 1))].find((k) => k && keys.includes(k));
  const grid = useRef<HTMLDivElement>(null);
  // Set by the keys: the day they went to takes the focus once it is drawn (it may be in another month).
  const going = useRef(false);
  useEffect(() => {
    if (!going.current) return;
    going.current = false;
    grid.current?.querySelector<HTMLElement>(`[data-drop-date="${active}"]`)?.focus();
  }, [active, year, month]);
  const onGridKey = (e: React.KeyboardEvent) => {
    const from = (e.target as HTMLElement).dataset.dropDate;
    const step = ({ ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 } as Record<string, number>)[e.key];
    const months = ({ PageUp: -1, PageDown: 1 } as Record<string, number>)[e.key];
    if (!from || (!step && !months)) return;
    e.preventDefault();
    e.stopPropagation();
    const d = parseYmd(from);
    // (a month on: the same date, or the last one that month has)
    const to = step ? addDays(d, step) : new Date(d.getFullYear(), d.getMonth() + months, Math.min(d.getDate(), new Date(d.getFullYear(), d.getMonth() + months + 1, 0).getDate()));
    const key = ymd(to);
    going.current = true;
    setActive(key);
    if (months || !keys.includes(key)) onShift(months || Math.sign(step));
  };
  return (
    <div>
      {head && (
        <div className="flex items-center justify-between pl-2.5">
          <span className={`font-semibold ${large ? "text-body" : "text-footnote"}`}>
            {MONTHS[month]} <span className="font-normal text-ink-3">{year}</span>
          </span>
          <Stepper prevLabel={tr("Previous month")} nextLabel={tr("Next month")} onPrev={() => onShift(-1)} onNext={() => onShift(1)} />
        </div>
      )}
      <div aria-hidden="true" className={`grid grid-cols-7 text-center text-caption-2 font-medium tracking-[0.02em] text-ink-3 ${head ? "mt-1.5" : ""}`}>
        {weekdayNames("letter").map((d, i) => (
          <span key={i} className="flex h-6 items-center justify-center">
            {d}
          </span>
        ))}
      </div>
      <div ref={grid} className="grid grid-cols-7" onKeyDown={onGridKey}>
        {keys.map((key) => {
          const d = parseYmd(key);
          const sel = key === selected;
          const today = key === todayKey;
          const out = d.getMonth() !== month;
          const tasks = byDate(key);
          const done = tasks.filter((t) => t.done).length;
          const busy = done < tasks.length;
          // A task carried over the day: it lights up to take it.
          const hot = !!dragging && target?.zone === "calendar" && target.date === key;
          return (
            <button
              key={key}
              type="button"
              onClick={() => onSelect(key)}
              aria-label={tasks.length ? `${formatLong(d)}, ${doneOf(done, tasks.length)}` : formatLong(d)}
              aria-current={today ? "date" : undefined}
              aria-pressed={sel}
              tabIndex={key === tabKey ? 0 : -1}
              data-autofocus={key === tabKey ? "" : undefined}
              onFocus={() => setActive(key)}
              data-drop-date={key}
              data-drop-zone="calendar"
              className={`group relative flex items-center justify-center rounded-full ${large ? "h-11" : "h-9 pointer-coarse:h-11"}`}
            >
              <span
                data-day-dot={key}
                className={`tabular relative flex items-center justify-center rounded-full transition-[background-color,color,box-shadow] duration-(--duration-fast) ${large ? "size-10 text-callout" : "size-8 text-footnote"} ${
                  today
                    ? `bg-primary font-semibold text-on-primary ${hot ? "shadow-[0_0_0_2px_var(--surface),0_0_0_3.5px_var(--accent)]" : ""}`
                    : hot
                      ? "bg-accent-soft font-semibold text-ink shadow-ring-accent"
                      : sel
                        ? "bg-surface font-semibold text-ink shadow-[inset_0_0_0_1.5px_var(--ink)]"
                        : `${out ? "text-ink-3" : busy ? "font-medium text-ink" : "text-ink-2"} group-hover:bg-surface-3 group-active:bg-line`
                }`}
              >
                {d.getDate()}
              </span>
            </button>
          );
        })}
      </div>
    </div>
  );
}

/** A way to say where you are: a name ("Today"), and the quiet part beside it, if any ("Monday, December 21"). */
export type Way = [name: string, date?: string];

/** What the bar says about the page. */
export type Head = {
  /** The ways to say it, the longest first ("Wednesday, November 11", …, "Wed, Nov 11"): the bar takes the first that fits. */
  ways: Way[];
  /** Makes the name a button (Day and Week: it opens the month to pick a day from). */
  onTitle?: (button: HTMLElement) => void;
  titleOpen?: boolean;
};

/** The arrows to the day (week, month, period) before and after, and, away from the present, the way back to it. */
export type Nav = {
  prev: string;
  next: string;
  onPrev: () => void;
  onNext: () => void;
  prevDisabled?: boolean;
  nextDisabled?: boolean;
  back?: { label: string; onClick: () => void };
};

/** How the page's name is set. */
const NAME = "font-display text-[17px] leading-6 font-semibold tracking-[-0.014em]";

/** The page's name and its date on one line, sharing a baseline. */
const Words = ({ way: [name, date] }: { way: Way }) => (
  <span className="flex min-w-0 items-baseline gap-2">
    <span className={`truncate ${NAME}`}>{name}</span>
    {date && <span className="tabular flex-none text-body whitespace-nowrap text-ink-3 max-md:text-callout">{date}</span>}
  </span>
);

/** Where you are: a quiet button where a day can be picked from it, else plain words. */
function PageName({ head, way }: { head: Head; way: Way }) {
  const { onTitle, titleOpen } = head;
  return (
    <h1 className="flex min-w-0">
      {onTitle ? (
        <button
          type="button"
          onClick={(e) => onTitle(e.currentTarget)}
          aria-haspopup="dialog"
          aria-expanded={!!titleOpen}
          data-tip={titleOpen ? undefined : tr("Pick a day")}
          className={`tap relative flex h-9 min-w-0 items-center rounded-full px-2.5 text-left transition-colors duration-(--duration-fast) active:bg-line max-md:h-11 ${titleOpen ? "bg-surface-3" : "hover:bg-surface-3"}`}
        >
          <Words way={way} />
        </button>
      ) : (
        <span className="flex h-9 min-w-0 items-center px-2.5">
          <Words way={way} />
        </span>
      )}
    </h1>
  );
}

/**
 * The page's name in the longest of its ways that fits, and beside it the way back to the present. It fills the room the
 * bar leaves it and measures the ways against that, in whatever language they are; only when even the shortest is too
 * long is it cut, with "…".
 */
function FittedName({ head, back }: { head: Head; back?: Nav["back"] }) {
  const room = useRef<HTMLDivElement>(null);
  const [fits, setFits] = useState(0);
  const said = head.ways.map((w) => w.join(" ")).join("|");
  const returns = !!back;
  useLayoutEffect(() => {
    const el = room.current;
    if (!el) return;
    const measure = () => {
      const ways = [...el.querySelectorAll<HTMLElement>("[data-way]")];
      // (the way back beside it, and the gap before it)
      const beside = returns ? (el.querySelector<HTMLElement>("[data-return]")?.offsetWidth ?? 0) + 4 : 0;
      const at = ways.findIndex((w) => w.offsetWidth <= el.clientWidth - beside);
      setFits(at < 0 ? ways.length - 1 : at);
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    void document.fonts?.ready.then(measure);
    return () => ro.disconnect();
  }, [said, returns]);
  return (
    <div ref={room} className="relative flex min-w-0 flex-1 items-center gap-1">
      <PageName head={head} way={head.ways[Math.min(fits, head.ways.length - 1)]} />
      {back && <ReturnButton label={back.label} onClick={back.onClick} />}
      {/* What the ways are measured by. */}
      <span aria-hidden="true" className="invisible absolute top-0 left-0 h-0 overflow-hidden">
        {head.ways.map((way, i) => (
          <span key={i} data-way="" className="flex w-max px-2.5">
            <Words way={way} />
          </span>
        ))}
      </span>
    </div>
  );
}

/**
 * The one bar across the top of the work area. On the left, what's on screen: the arrows, then its name and date (the
 * arrows come first, so they stay put however long the date is), and the way back to the present once away from it.
 * Then the switch (Day / Week / Month, or Analytics' periods) and what the page offers: how much of the day is done,
 * and Focus.
 *
 * It arranges itself by its own width, not the window's (the sidebar can be wide, narrow or hidden):
 * - wide: three parts, the switch in the very middle, the date in full;
 * - less: the same with the date short;
 * - less still: one row, the switch moved to the right beside Focus (the day's count sits before it, so the switch
 *   doesn't shift when the count comes and goes);
 * - narrow: two rows, the switch across the top.
 * The name and the date are said in the longest way that fits (`FittedName`). Phones have two rows of their own: the menu
 * and the switch, which stay while the page scrolls away under them (into the page's own ground, no line between them);
 * then the arrows, the date and how much of the day is done, or what the page offers.
 *
 * A page whose width changes under the person's eyes (`gliding`: Analytics, as its sidebar opens or its edge is dragged)
 * keeps its three parts further down: the switch gives way to the date bit by bit, and never jumps to another place.
 */
export function AppBar({
  sync,
  head,
  nav,
  center,
  meter,
  actions,
  gliding = false,
  sidebar,
  onShowSidebar,
  onAccount,
  accountOpen,
}: {
  sync: Sync;
  head: Head;
  nav?: Nav;
  center?: React.ReactNode;
  /** How much of the day is done (Day). */
  meter?: React.ReactNode;
  /** The page's own actions, at the right end. */
  actions?: React.ReactNode;
  gliding?: boolean;
  /** Whether the sidebar is shown (computers). */
  sidebar: boolean;
  onShowSidebar: () => void;
  onAccount: (button: HTMLElement) => void;
  accountOpen: boolean;
}) {
  // Phones: the first row stays on top while the page scrolls; what goes under it goes softly.
  const [scrolled, setScrolled] = useState(false);
  useEffect(() => {
    const update = () => setScrolled(window.scrollY > 4);
    update();
    window.addEventListener("scroll", update, { passive: true });
    return () => window.removeEventListener("scroll", update);
  }, []);

  // Phones, on a page with neither a switch nor arrows (Goals): one row, as in the iPhone app — the menu, the page's
  // name in the middle, its actions at the right.
  const oneRow = !center && !nav;
  const left = (
    <div className={`flex min-w-0 flex-1 items-center gap-1 ${nav ? "" : "-ml-2.5"}`}>
      {nav && <Stepper prevLabel={nav.prev} nextLabel={nav.next} onPrev={nav.onPrev} onNext={nav.onNext} prevDisabled={nav.prevDisabled} nextDisabled={nav.nextDisabled} />}
      <FittedName head={head} back={nav?.back} />
    </div>
  );

  return (
    <>
      {/* Computers. */}
      <header className="@container/appbar hidden flex-none border-b border-line bg-surface md:block">
        <div
          className={`grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-3 px-4 @min-[560px]/appbar:h-14 @min-[560px]/appbar:grid-cols-[minmax(0,1fr)_auto_auto] @min-[860px]/appbar:gap-x-4 ${
            gliding
              ? "@min-[660px]/appbar:grid-cols-[minmax(max-content,1fr)_auto_minmax(max-content,1fr)]"
              : "@min-[860px]/appbar:grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)]"
          }`}
        >
          <div className="flex h-12 min-w-0 items-center gap-2 @min-[560px]/appbar:h-auto">
            {!sidebar && (
              <IconButton label={tr("Show sidebar")} tip={tr("Show sidebar ([)")} onClick={onShowSidebar} className="-ml-1.5 flex-none text-ink-2">
                <SidebarIcon size={16} />
              </IconButton>
            )}
            {left}
            {meter && <span className="ml-auto hidden flex-none pl-1 @min-[560px]/appbar:flex @min-[860px]/appbar:hidden">{meter}</span>}
          </div>
          <div className="order-first col-span-2 flex justify-center pt-2.5 @max-[560px]/appbar:*:w-full @min-[560px]/appbar:order-none @min-[560px]/appbar:col-span-1 @min-[560px]/appbar:pt-0">{center}</div>
          <div className="flex min-w-0 items-center justify-end gap-3">
            {!sidebar && <SyncStatus sync={sync} className="empty:hidden" />}
            {meter && <span className="flex flex-none @min-[560px]/appbar:hidden @min-[860px]/appbar:flex">{meter}</span>}
            {actions}
          </div>
        </div>
      </header>

      {/* Phones: the menu (top left) and the switch (right), as in the iPhone app, stay on top; the arrows, the date and
          the actions follow. The menu holds who is signed in, the pages, Settings and Sign out. */}
      <header className="contents md:hidden">
        <div
          className={`@container/appbar sticky top-0 z-30 box-content flex h-14 flex-none items-center gap-3 bg-surface px-4 pt-[env(safe-area-inset-top)] after:pointer-events-none after:absolute after:inset-x-0 after:top-full after:h-4 after:bg-linear-to-b after:from-surface after:to-transparent after:transition-opacity after:duration-(--duration-fast) after:content-[''] ${
            scrolled ? "" : "after:opacity-0"
          }`}
        >
          <span className={oneRow ? "flex flex-1 basis-0" : "contents"}>
            <button
              type="button"
              aria-haspopup="menu"
              aria-expanded={accountOpen}
              aria-label={tr("Menu")}
              onClick={(e) => onAccount(e.currentTarget)}
              className={barCircle}
            >
              {/* Two equal lines, in the icons' own line (the arrows under it). */}
              <svg aria-hidden="true" width="18" height="8" viewBox="0 0 18 8" className="h-2!" fill="none" stroke="currentColor" strokeWidth={ICON_STROKE} strokeLinecap="round">
                <path d="M1 1h16M1 7h16" />
              </svg>
            </button>
          </span>
          {oneRow ? (
            <>
              {/* (in the middle there is room for the name with a short date) */}
              <div className="flex min-w-0 flex-none justify-center">
                <PageName head={head} way={head.ways[Math.max(0, head.ways.length - 2)]} />
              </div>
              <div className="flex flex-1 basis-0 items-center justify-end gap-2.5">
                <SyncStatus sync={sync} className="empty:hidden" />
                {actions}
              </div>
            </>
          ) : (
            // The switch stands at the right edge, as in the iPhone app; pressed for room, it tightens.
            <div className="flex min-w-0 flex-auto justify-end">{center}</div>
          )}
        </div>
        {!oneRow && (
          // (no line under it, as in the iPhone app: the page begins right below)
          <div className="@container/appbar flex-none">
            <div className="flex h-14 items-center justify-between gap-2 px-4">
              {left}
              <div className="flex flex-none items-center gap-2.5">
                <SyncStatus sync={sync} className="empty:hidden" />
                {meter && <span className="flex flex-none @max-[340px]/appbar:hidden">{meter}</span>}
                {actions}
              </div>
            </div>
          </div>
        )}
      </header>
    </>
  );
}

/**
 * How much of the day on screen is done: a small ring and "2/7", quiet. A ring that fills throws a little confetti (it is
 * keyed by its day, so turning to a day that is already done throws none).
 */
export function DayCount({ done, total }: { done: number; total: number }) {
  if (!total) return null;
  const allDone = done === total;
  return (
    <span data-tip={allDone ? tr("All done") : doneOf(done, total)} className="flex flex-none items-center gap-[7px]">
      <Burst active={allDone}>
        <ProgressRing value={done / total} size={14} stroke={1.75} />
      </Burst>
      <Tally done={done} total={total} className="text-footnote max-md:text-body" />
    </span>
  );
}

/**
 * The account's menu, lying over the page: Settings (the keyboard shortcuts and Usage are in there) and Sign out, last
 * and set apart. On computers it opens from the name and sits above it, lined up with its left edge, so the row stays in
 * view (a second click closes it) and nothing lands under the pointer. Phones open it from the menu at the top left, and
 * as they have no sidebar (nor a keyboard for / and Ctrl K) it also holds who is signed in, the pages (with the agent's
 * mark, as in the sidebar) and Search. Who is signed in sits above the menu itself (and describes it), so the menu holds
 * only its items. The arrow keys move through it; Escape closes it and hands focus back.
 */
export function AccountPanel({
  user,
  anchor,
  phone,
  view,
  agent,
  onPage,
  onSearch,
  onSettings,
  onClose,
}: {
  user: AppUser;
  anchor: HTMLElement;
  phone: boolean;
  view: View;
  /** The agent's mark on its line; undefined where there is no agent. */
  agent?: AgentMark;
  onPage: (p: Page) => void;
  onSearch: () => void;
  onSettings: () => void;
  onClose: () => void;
}) {
  const [, startSignOut] = useTransition();
  // It lines up with the start of the row it opens from: above the name on computers, under the menu button on phones.
  const [rect] = useState(() => anchor.getBoundingClientRect());
  const { ref, style, ready } = useFloating(rect, "start");
  useDismiss(ref, onClose, true, anchor);
  useLeaveGently(ref);
  const byKeys = useFocusBack(anchor);
  const menu = useRef<HTMLDivElement>(null);
  const items = () => [...(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];
  const who = useId();

  // Opened from the keyboard, the first item takes focus, so the arrow keys and Enter work right away; opened with
  // the pointer, the menu itself does, with nothing lit.
  useEffect(() => {
    if (ready) (byKeys ? menu.current?.querySelector<HTMLElement>('[role="menuitem"]') : menu.current)?.focus();
  }, [ready, byKeys]);

  const onKeyDown = (e: React.KeyboardEvent) => {
    const list = items();
    const at = list.indexOf(document.activeElement as HTMLElement);
    const down = at < 0 ? 0 : (at + 1) % list.length;
    const up = at < 0 ? list.length - 1 : (at - 1 + list.length) % list.length;
    const to = { ArrowDown: down, ArrowUp: up, Home: 0, End: list.length - 1 }[e.key];
    if (to !== undefined) {
      e.preventDefault();
      list[to]?.focus();
    } else if (e.key === "Tab") onClose();
  };

  const go = (run: () => void) => () => {
    // (opened with the keys, it gives the focus back first, as ui.tsx's Menu does: a window opening now returns it there)
    if (byKeys) anchor.focus({ preventScroll: true });
    onClose();
    run();
  };
  const page = pageOf(view);
  return createPortal(
    <div
      ref={ref}
      data-floating=""
      style={style}
      className={`fixed z-[100] max-h-[calc(100dvh-16px)] max-w-[calc(100vw-16px)] animate-pop-in overflow-y-auto overscroll-contain bg-elevated p-1.5 shadow-float ${phone ? "w-[270px] rounded-[14px]" : "w-[240px] rounded-lg"}`}
    >
      {phone && (
        <>
          <div className="flex items-center gap-3 px-2.5 pt-2 pb-2.5">
            <Avatar name={user.name} image={user.image} size={36} />
            <div id={who} className="min-w-0 flex-1">
              <div className="truncate text-callout leading-5 font-semibold text-ink">{user.name}</div>
              <div className="truncate text-footnote text-ink-3">{user.email}</div>
            </div>
          </div>
          <Rule />
        </>
      )}
      <div
        ref={menu}
        role="menu"
        aria-label={tr("Account")}
        aria-describedby={phone ? who : undefined}
        tabIndex={-1}
        onKeyDown={onKeyDown}
        className="outline-none"
      >
        {phone && (
          <>
            {PAGES.filter((p) => p.page !== "agent" || agent).map((p) => (
              <Item
                key={p.page}
                phone
                current={page === p.page}
                trailing={p.page === "agent" && agent?.working ? <AgentBadge /> : undefined}
                onClick={go(() => onPage(p.page))}
              >
                {tr(p.label)}
              </Item>
            ))}
            <Item phone onClick={go(onSearch)}>
              {tr("Search")}
            </Item>
            <Rule />
          </>
        )}
        <Item phone={phone} onClick={go(onSettings)}>
          {tr("Settings")}
        </Item>
        <Rule />
        <Item phone={phone} onClick={() => startSignOut(() => signOutAction())}>
          {tr("Sign out")}
        </Item>
      </div>
    </div>,
    document.body,
  );
}

const Rule = () => <div role="separator" className="-mx-1.5 my-1.5 h-px bg-line" />;

/** One line of the account menu: the pointer resting on it gives it the focus, so the arrow keys go on from there. */
function Item({
  phone = false,
  trailing,
  current = false,
  onClick,
  children,
}: {
  phone?: boolean;
  /** A mark of what waits there, at the end of the line. */
  trailing?: React.ReactNode;
  current?: boolean;
  onClick: () => void;
  children: React.ReactNode;
}) {
  return (
    <button
      type="button"
      role="menuitem"
      tabIndex={-1}
      onClick={onClick}
      onPointerMove={(e) => e.pointerType === "mouse" && e.currentTarget.focus({ preventScroll: true })}
      onPointerLeave={(e) => e.pointerType === "mouse" && e.currentTarget.closest<HTMLElement>('[role="menu"]')?.focus({ preventScroll: true })}
      aria-current={current ? "page" : undefined}
      className={`flex w-full items-center gap-3 rounded-sm px-2.5 text-left text-body font-medium text-ink outline-none focus:bg-surface-3 active:bg-line ${phone ? "h-11" : "h-9 pointer-coarse:h-11"}`}
    >
      <span className="min-w-0 flex-1 truncate">{children}</span>
      {trailing}
      {current && <span aria-hidden="true" className="size-1.5 flex-none rounded-full bg-ink" />}
    </button>
  );
}
