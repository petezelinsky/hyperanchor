"use client";

import { useCallback, useEffect, useImperativeHandle, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode, type Ref, type RefObject } from "react";
import { parseYmd, startOfWeek, ymd } from "@/lib/dates";
import { goalProgress, latestReached, type GoalProgress } from "@/lib/goals";
import { num, tr } from "@/lib/i18n";
import type { Goal, GoalStep, Task } from "@/lib/types";
import { ChevronDown } from "../icons";
import { reducedMotion } from "../motion";
import { Button } from "../ui";
import { Face, Tile } from "./Face";
import { CARD_H, CARD_W, gridOf, PHONE_TILES, railScale, SIDE, slotOf, step, type Arrow } from "./grid";
import { Moment } from "./Moment";
import { DetailsPage, GoalFoot, GoalTools, HistoryPage, NextPage } from "./pages";
import type { GoalChange, GoalDraft, LoadError, Planning } from "./useGoals";

/** The open sheet is scaled to fit the window, but never smaller than this: past it the page scrolls instead. */
const MIN_SCALE = 0.85;
/** Narrower than this (and on phones), a goal opens as a page of its own instead of unfolding. */
const WIDE = 560;
/** The empty card, for a goal not written yet. */
export const NEW = "new";
/** What moves when goals change places: the cards and the tiles (not a picture of one on its way out). */
const MOVERS = ".gl-grid [data-goal], .gl-rail [data-goal], .gl-tiles [data-goal]";

type Item = { key: string; goal: Goal | null };

/** Where the sheet lies, in the page's own coordinates: its top left corner, and its size (1: a card at full size). */
type Place = { x: number; y: number; s: number };
/** A box on the page, in its own coordinates. */
type Box = { x: number; y: number; w: number; h: number };

const px = (n: number) => `${Math.round(n * 100) / 100}px`;
/** The transform that lays the sheet (a card-sized box, turned about its top left corner) at `p`. */
const placed = (p: Place) => `translate(${px(p.x)}, ${px(p.y)}) scale(${Math.round(p.s * 10000) / 10000})`;
/** The scroll position nearest `now` at which `top`…`top + height` is in view, with a little room around it. */
const viewFor = (top: number, height: number, now: number, room: number) => Math.max(0, Math.min(Math.max(now, top + height + 24 - room), top - 24));

/** How long a card takes to find its place, and to fly to the other row, and how. */
function cardMotion() {
  const css = getComputedStyle(document.documentElement);
  const ms = (name: string, fallback: number) => {
    const v = css.getPropertyValue(name).trim();
    const n = parseFloat(v);
    return Number.isNaN(n) ? fallback : v.endsWith("ms") ? n : n * 1000;
  };
  return { place: ms("--duration-fold", 500), fly: ms("--duration-turn", 620), out: css.getPropertyValue("--ease-out").trim() || "ease", turn: css.getPropertyValue("--ease-turn").trim() || "ease" };
}

/**
 * The open sheet. `key`: the goal it shows (null: a new one). `R`, `D`: which halves are unfolded. It first lies where
 * it opened from (`lie`), then moves to the middle of the screen and unfolds (`open`), and folds back (`back`) onto its
 * card; or, its goal being reached, it folds where it is (`turn`), and its card turns over from there. The corner page hangs on the bottom edge (`hx`) or the right one (`hy`): whichever was unfolded last. `still`:
 * one frame without motion, in which the sheet is laid down or the corner page changes edges.
 */
type Sheet = {
  key: string | null;
  R: boolean;
  D: boolean;
  phase: "lie" | "open" | "back" | "turn";
  hinge: "hx" | "hy";
  still: boolean;
  /** Folding back from fully open: the right page waits for the bottom row. */
  late: boolean;
  /** Where the eye is, for the turning pages. */
  persp: string;
  /**
   * What it opened from: a card on the grid; a goal reached, from its tile on the shelf (it folds back there); or a new
   * goal, from the place on the grid its card will take (no empty card stands there while goals are in progress).
   */
  from: "card" | "tile" | "slot";
  /** Where it lay when it opened. */
  lie: Place;
  /** How far the page was scrolled when it opened: it opens in the middle of what is on screen, and the page comes back there. */
  view: number;
  /** The room the sheet needed when it began to fold back (the page keeps it until the sheet is home). */
  need: number;
};

const PERSP = { r: "300px 212px", d: "150px 424px", both: "300px 424px" };
const blank: GoalDraft = { title: "", description: "", due: null, dueKind: null, ai: false };
const draftOf = (g: Goal | null): GoalDraft => (g ? { title: g.title, description: g.description, due: g.due, dueKind: g.dueKind, ai: g.ai } : blank);
const isTyping = (t: EventTarget | null) => t instanceof HTMLElement && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.isContentEditable);

/** What the page bar asks of Goals: New goal (as N does); and what Undo does: a goal just reached is open again. */
export type GoalsHandle = { newGoal: () => void; reopen: (id: string) => void };

/**
 * Goals: as many as a person needs, each a card. The goals in progress stand on one grid, upright and whole, in the
 * order they were written down, lined up with the page's title and with New goal in the bar; under them, on a shelf,
 * the goals reached, the latest first, a tile each (one row of them; Show all for the rest). New goal (or N) opens an
 * empty sheet; with nothing in progress an empty card stands first on the grid. A click opens a goal as a sheet that
 * unfolds to the right (its details), downward (what was done) or both ways (with what is next in the corner). The ring
 * at the head of a card marks its goal as reached, and that is a moment of its own (Moment.tsx). On a phone the cards are a row to swipe, the tiles lie one above another, and a goal opens as a page.
 */
export function GoalsView({
  ref,
  goals,
  steps,
  tasks,
  todayKey,
  ready,
  loadError,
  planning,
  ai,
  focus,
  onFocused,
  onNewDone,
  scroller,
  onCreate,
  onUpdate,
  onRemove,
  onReached,
  onAddStep,
  onNewStep,
  onOpenTasks,
  onReload,
}: {
  ref?: Ref<GoalsHandle>;
  goals: Goal[];
  /** The steps the AI suggests this week, still on offer. */
  steps: GoalStep[];
  tasks: Record<string, Task>;
  todayKey: string;
  ready: boolean;
  loadError: LoadError;
  planning: Planning;
  /** Whether this server can plan steps. */
  ai: boolean;
  /** A goal to bring into view (its name was clicked on a task, or on the Roadmap); `open`: its sheet opens as well. */
  focus: { id: string; open: boolean } | null;
  onFocused: () => void;
  /** A new goal asked for from another page is written down, or put away: its sheet is closed. */
  onNewDone: () => void;
  /** What scrolls the page on a computer. */
  scroller: RefObject<HTMLElement | null>;
  onCreate: (draft: GoalDraft) => string;
  onUpdate: (id: string, change: GoalChange) => void;
  onRemove: (id: string) => void;
  /** A goal was marked as reached, and has its place on the shelf now. */
  onReached: (goal: Goal) => void;
  onAddStep: (step: GoalStep) => void;
  onNewStep: (goal: Goal, title: string) => void;
  onOpenTasks: () => void;
  onReload: () => void;
}) {
  const stage = useRef<HTMLDivElement>(null);
  const gridEl = useRef<HTMLElement>(null);
  const railEl = useRef<HTMLDivElement>(null);
  const tilesEl = useRef<HTMLDivElement>(null);
  const sheetEl = useRef<HTMLDivElement>(null);
  const titleEl = useRef<HTMLTextAreaElement>(null);
  const notesEl = useRef<HTMLTextAreaElement>(null);
  const cardEls = useRef(new Map<string, HTMLElement>());
  const tileEls = useRef(new Map<string, HTMLElement>());
  const timers = useRef<ReturnType<typeof setTimeout>[]>([]);
  const busy = useRef(false);

  // `full`: the page's width with its scroll bar; `pad`: phones, the room the page keeps free at its foot.
  const [size, setSize] = useState({ w: 0, h: 0, full: 0, pad: 0, desk: true });
  const [sheet, setSheet] = useState<Sheet | null>(null);
  const queued = useRef<Sheet | null>(null);
  const [draft, setDraft] = useState<GoalDraft>(blank);
  const [foot, setFoot] = useState<"save" | "delete">("save");
  // A goal opened again: its card comes back to the grid inked, and the ink drains. (With reduced motion a goal being
  // reached has its card inked for a while, before it is a tile.) `was`: when it had been reached, for the inked face.
  const [wash, setWash] = useState<{ id: string; ink: "full" | "drain"; was: string | null } | null>(null);
  // A goal just reached, while its moment lasts (Moment.tsx): its card, out of sight, was at `from`, with the words of the
  // grid's sizes or the sheet's (`even`). `home`: it has its place on the shelf now, and the card is on its way there.
  // Then the light runs over its tile once (`lit`).
  const [moment, setMoment] = useState<{ goal: Goal; from: DOMRect | null; even: boolean; home: boolean } | null>(null);
  const [lit, setLit] = useState<string | null>(null);
  // A goal just deleted, dropping out of its place.
  const [gone, setGone] = useState<{ goal: Goal; at: Box; tile: boolean } | null>(null);
  // Where every goal was on screen just before a change, and the one that changes rows: each goes from there to its place.
  const flip = useRef<{ at: Map<string, DOMRect>; mover: string | null } | null>(null);
  // Every goal reached in view, not only the latest row of them.
  const [allReached, setAllReached] = useState(false);
  // Phones: the goal open as a page (null key: a new one).
  const [page, setPage] = useState<{ key: string | null; to?: "done" } | null>(null);

  const later = useCallback((ms: number, run: () => void) => {
    const t = setTimeout(run, reducedMotion() ? Math.min(ms, 30) : ms);
    timers.current.push(t);
    return t;
  }, []);
  useEffect(() => {
    const all = timers.current;
    return () => all.forEach(clearTimeout);
  }, []);

  // ── What there is ──────────────────────────────────────────────────────────────
  // A goal just reached keeps its place on the grid until its card has turned over; then it moves to the shelf.
  const isReached = (g: Goal) => !!g.reachedAt && wash?.id !== g.id && (moment?.goal.id !== g.id || moment.home);
  const active = goals.filter((g) => !isReached(g));
  const reached = goals.filter(isReached).sort(latestReached);
  // A new goal's sheet opened from its place on the grid: the place is kept for it (an empty card, out of sight).
  const pending = !!sheet && sheet.from === "slot" && !sheet.key;
  const items: Item[] = [...active.map((g) => ({ key: g.id, goal: g })), ...(!active.length || pending ? [{ key: NEW, goal: null }] : [])];

  const linked = useMemo(() => {
    const map = new Map<string, Task[]>();
    for (const t of Object.values(tasks)) {
      if (!t.goalId) continue;
      const list = map.get(t.goalId);
      if (list) list.push(t);
      else map.set(t.goalId, [t]);
    }
    return map;
  }, [tasks]);
  const progress = useMemo(() => new Map(goals.map((g) => [g.id, goalProgress(g, linked.get(g.id) ?? [], todayKey)])), [goals, linked, todayKey]);
  const none = useMemo((): GoalProgress => ({ weeks: [{ start: ymd(startOfWeek(parseYmd(todayKey))), done: 0 }], inWeeks: 0, total: 0, done: [], open: [] }), [todayKey]);
  const progressOf = (g: Goal | null) => (g && progress.get(g.id)) || none;
  const suggestedFor = (g: Goal) => steps.filter((s) => s.goalId === g.id);

  // ── Room ───────────────────────────────────────────────────────────────────────
  useLayoutEffect(() => {
    const el = stage.current;
    if (!el) return;
    const host = scroller.current;
    const measure = () => {
      // Computers: the work area scrolls, and its height is the room there is. Phones: the page itself scrolls, and
      // keeps some room free at its foot (the shelf's paper runs on under it).
      const desk = !!host && getComputedStyle(host).overflowY !== "visible";
      const pad = !desk && host ? parseFloat(getComputedStyle(host).paddingBottom) || 0 : 0;
      const h = desk ? host.clientHeight : Math.max(0, window.innerHeight - el.getBoundingClientRect().top - window.scrollY - pad);
      const w = el.clientWidth;
      const full = host?.offsetWidth ?? w;
      setSize((s) => (s.w === w && s.h === h && s.full === full && s.pad === pad && s.desk === desk ? s : { w, h, full, pad, desk }));
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    if (host) ro.observe(host);
    window.addEventListener("resize", measure);
    return () => {
      ro.disconnect();
      window.removeEventListener("resize", measure);
    };
  }, [scroller, ready]);
  const wide = size.desk && size.w >= WIDE;
  // The grid spans the page from edge to edge whether or not a scroll bar takes some of it, so the cards end under New
  // goal either way and nothing moves when the bar comes or goes; the room it takes comes off the page's own margin.
  const span = Math.min(size.full || size.w, size.w + SIDE);
  const grid = useMemo(() => gridOf(span), [span]);
  const right = SIDE + size.w - span;
  const columns = { gridTemplateColumns: `repeat(${grid.cols}, ${px(grid.w)})`, paddingRight: right };

  /** Where an element is on the page, in its own coordinates. */
  const boxOf = (el: Element): Box | null => {
    const st = stage.current;
    if (!st) return null;
    const r = el.getBoundingClientRect();
    const b = st.getBoundingClientRect();
    return { x: r.left - b.left, y: r.top - b.top, w: r.width, h: r.height };
  };
  const placeOf = (b: Box): Place => ({ x: b.x, y: b.y, s: b.w / CARD_W });

  /** Where the open sheet lies (on the page), how large, and how much room it needs. */
  const fitOf = (R: boolean, D: boolean, view: number) => {
    const w = R ? CARD_W * 2 : CARD_W;
    const h = D ? CARD_H * 2 : CARD_H;
    const s = Math.max(MIN_SCALE, Math.min(1, (size.w - 32) / w, (size.h - 32) / h));
    const top = Math.max(16, Math.round((size.h - h * s) / 2));
    return { s, x: Math.round((size.w - w * s) / 2), y: top + view, need: Math.round(top + h * s + 16 + view) };
  };

  // ── The sheet ──────────────────────────────────────────────────────────────────
  // The card under the sheet (a new goal's: the empty one, or the place kept for it) is out of sight until it is back.
  const heldKey = sheet && sheet.from !== "tile" ? (sheet.key ?? NEW) : null;
  const heldAt = heldKey ? items.findIndex((it) => it.key === heldKey) : -1;
  const sheetGoal = sheet?.key ? (goals.find((g) => g.id === sheet.key) ?? null) : null;

  // A change that needs one still frame first (the sheet laid down; the corner page on its other edge): the still
  // state is drawn, the browser takes it in, and only then does the change itself follow.
  const stageTo = (pre: Sheet, next: Sheet) => {
    queued.current = next;
    setSheet(pre);
  };
  useLayoutEffect(() => {
    if (!queued.current) return;
    void sheetEl.current?.offsetWidth;
    const next = queued.current;
    queued.current = null;
    setSheet(next);
  });

  const focusLater = (which: "title" | "notes") =>
    later(460, () => {
      const el = which === "title" ? titleEl.current : notesEl.current;
      if (!el) return;
      el.focus({ preventScroll: true });
      el.setSelectionRange(el.value.length, el.value.length);
    });

  /** The sheet lies where it opens from (`lie`), then moves to the middle of what is on screen and unfolds. */
  const start = (g: Goal | null, way: "r" | "d", lie: Place, from: Sheet["from"]) => {
    setDraft(draftOf(g));
    setFoot("save");
    const lying: Sheet = {
      key: g?.id ?? null,
      R: false,
      D: false,
      phase: "lie",
      hinge: way === "r" ? "hx" : "hy",
      still: true,
      late: false,
      persp: way === "r" ? PERSP.r : PERSP.d,
      from,
      lie,
      view: scroller.current?.scrollTop ?? 0,
      need: 0,
    };
    stageTo(lying, { ...lying, phase: "open", still: false, R: way === "r", D: way === "d" });
    if (way === "r") focusLater(g ? "notes" : "title");
  };
  /** Phones: a goal opens as a page of its own (at what was done, from the weeks). */
  const openPage = (g: Goal | null, to?: "done") => {
    setDraft(draftOf(g));
    setFoot("save");
    setPage({ key: g?.id ?? null, to });
  };
  /** A card opens its goal: the sheet lies exactly on it (lifted, or pressed a little, as it is under the pointer). */
  const openCard = (it: Item, dir: "r" | "d") => {
    if (!wide) return openPage(it.goal, it.goal && dir === "d" ? "done" : undefined);
    if (sheet || busy.current) return;
    const el = cardEls.current.get(it.key);
    const at = el && boxOf(el);
    if (at) start(it.goal, it.goal ? dir : "r", placeOf(at), "card");
  };
  /** A reached goal opens from its tile, as wide as it. */
  const openTile = (g: Goal) => {
    if (!wide) return openPage(g);
    if (sheet || busy.current) return;
    const el = tileEls.current.get(g.id);
    const at = el && boxOf(el);
    if (at) start(g, "r", placeOf(at), "tile");
  };
  /** New goal: from the empty card, or from the place on the grid the new card will take. */
  const newGoal = () => {
    if (!wide) return page ? undefined : openPage(null);
    if (busy.current) return;
    if (sheet) {
      // A goal is open: it folds back first, unless something in it was written and not saved.
      if (sheet.phase === "open" && sheet.key && !dirty()) close(false, () => live.current.newGoal());
      else if (sheet.phase === "open" && !sheet.key) titleEl.current?.focus({ preventScroll: true });
      return;
    }
    const empty = items.find((it) => !it.goal);
    if (empty) openCard(empty, "r");
    else start(null, "r", slotOf(grid, active.length), "slot");
  };
  /** With the details open: the lower half unfolds — what was done, and what is next. */
  const unfoldD = () => {
    if (!sheet || sheet.phase !== "open" || !sheet.R || sheet.D || !sheetGoal || busy.current) return;
    const next: Sheet = { ...sheet, D: true, hinge: "hx", still: false, persp: PERSP.both };
    if (sheet.hinge === "hx") setSheet(next);
    else stageTo({ ...sheet, hinge: "hx", still: true }, next);
  };
  /** With what was done open: the right half unfolds — the details, and what is next. */
  const unfoldR = () => {
    if (!sheet || sheet.phase !== "open" || !sheet.D || sheet.R || busy.current) return;
    const next: Sheet = { ...sheet, R: true, hinge: "hy", still: false, persp: PERSP.both };
    if (sheet.hinge === "hy") setSheet(next);
    else stageTo({ ...sheet, hinge: "hy", still: true }, next);
    focusLater("notes");
  };
  /** The lower half folds back up; the details stay open. */
  const foldD = () => {
    if (!sheet || sheet.phase !== "open" || !sheet.R || !sheet.D || busy.current) return;
    const next: Sheet = { ...sheet, D: false, hinge: "hx", still: false };
    if (sheet.hinge === "hx") setSheet(next);
    else stageTo({ ...sheet, hinge: "hx", still: true }, next);
    later(520, () => setSheet((s) => (s && s.phase === "open" && s.R && !s.D ? { ...s, persp: PERSP.r } : s)));
  };

  /** What the draft changes about the goal on the sheet (everything, for a new one). */
  const changes = (): GoalChange => {
    const title = draft.title.replace(/\s+/g, " ").trim();
    const description = draft.description.trim();
    const g = sheetGoal ?? (page?.key ? goals.find((x) => x.id === page.key) : null) ?? null;
    if (!g) return { title, description, due: draft.due, dueKind: draft.dueKind, ai: draft.ai };
    const change: GoalChange = {};
    if (title && title !== g.title) change.title = title;
    if (description !== g.description) change.description = description;
    if (draft.due !== g.due || draft.dueKind !== g.dueKind) {
      change.due = draft.due;
      change.dueKind = draft.dueKind;
    }
    if (draft.ai !== g.ai) change.ai = draft.ai;
    return change;
  };
  /** Whether something was written and not saved (a click beside the sheet then leaves it open). */
  const dirty = () => (sheetGoal ? Object.keys(changes()).length > 0 : !!(draft.title.trim() || draft.description.trim() || draft.due || draft.ai));
  /** Keeps what was written. Returns the goal's id. */
  const keep = (g: Goal | null): string | null => {
    const change = changes();
    if (g) {
      if (Object.keys(change).length) onUpdate(g.id, change);
      return g.id;
    }
    return change.title ? onCreate({ title: change.title, description: change.description ?? "", due: change.due ?? null, dueKind: change.dueKind ?? null, ai: !!change.ai }) : null;
  };

  /**
   * The sheet folds back onto its card (a new goal's: the place it opened from, where its card now stands), or onto its
   * tile. `save` keeps what was written; `after` runs once it is back.
   */
  const close = (save: boolean, after?: (id: string | null) => void) => {
    if (!sheet || sheet.phase !== "open") return;
    let key = sheet.key;
    if (save && sheet.R) key = keep(sheetGoal);
    const f = document.activeElement;
    if (f instanceof HTMLElement && sheetEl.current?.contains(f)) f.blur();
    const both = sheet.R && sheet.D;
    busy.current = true;
    // A tile is where the page lays it out: it is looked up again, in case the page moved.
    const tile = sheet.from === "tile" && key ? tileEls.current.get(key) : null;
    const at = tile ? boxOf(tile) : null;
    const lie = at ? placeOf(at) : sheet.lie;
    const home = sheet.from === "tile" || heldAt < 0 ? lie : slotOf(grid, heldAt);
    const folding: Sheet = { ...sheet, key, lie, R: false, D: false, phase: "back", late: both, hinge: both ? "hx" : sheet.hinge, still: false, need: fitOf(sheet.R, sheet.D, sheet.view).need };
    if (both && sheet.hinge !== "hx") stageTo({ ...sheet, key, hinge: "hx", still: true }, folding);
    else setSheet(folding);
    if (both) later(120, () => setSheet((s) => (s && s.phase === "back" ? { ...s, persp: PERSP.r } : s)));
    // The page comes back to where it was, or as near to it as shows the place the sheet lands on.
    const host = scroller.current;
    if (host) host.scrollTo({ top: viewFor(home.y, at ? at.h : CARD_H * home.s, sheet.view, size.h), behavior: reducedMotion() ? "auto" : "smooth" });
    const from = sheet.from;
    later(both ? 660 : 540, () => {
      setSheet(null);
      busy.current = false;
      refocus.current = (from === "tile" ? tile : cardEls.current.get(key ?? NEW)?.querySelector<HTMLElement>(".gl-hit")) ?? null;
      after?.(key);
    });
  };
  const save = () => {
    if (!draft.title.trim()) return titleEl.current?.focus({ preventScroll: true });
    close(true);
  };
  // Focus goes back to the card (or the tile) the sheet folded onto, for whoever came by keyboard, once the page is in
  // reach again.
  const refocus = useRef<HTMLElement | null>(null);
  useLayoutEffect(() => {
    const el = refocus.current;
    if (!el || sheet) return;
    refocus.current = null;
    if (document.activeElement === document.body) el.focus({ preventScroll: true });
  });

  // ── Goals changing places ──────────────────────────────────────────────────────
  /** Takes note of where every goal is on screen, just before a change moves them (`mover`: the one changing rows). */
  const snap = (mover: string | null) => {
    const at = new Map<string, DOMRect>();
    stage.current?.querySelectorAll<HTMLElement>(MOVERS).forEach((el) => at.set(el.dataset.goal ?? "", el.getBoundingClientRect()));
    flip.current = { at, mover };
  };
  /** A goal leaves its place: a picture of it stays a moment, dropping out. */
  const leave = (g: Goal) => {
    const tile = tileEls.current.get(g.id);
    const el = tile ?? cardEls.current.get(g.id);
    const at = el && boxOf(el);
    if (at) setGone({ goal: g, at, tile: !!tile });
    later(360, () => setGone((x) => (x?.goal.id === g.id ? null : x)));
  };

  /**
   * Reached: it is kept as such at once, and its moment begins, its card setting off from `from`. With reduced motion the
   * card only turns black, and after a while it is a tile on the shelf.
   */
  const begin = (g: Goal, from: DOMRect | null, even: boolean) => {
    onUpdate(g.id, { reached: true });
    if (!reducedMotion()) return setMoment({ goal: { ...g, reachedAt: new Date().toISOString() }, from, even, home: false });
    setWash({ id: g.id, ink: "full", was: null });
    timers.current.push(
      setTimeout(() => {
        setWash(null);
        onReached(g);
      }, 1200),
    );
  };
  /** Its ring was pressed: on its card, on the open sheet (which folds up first), or on its page on a phone. */
  const reach = (g: Goal) => {
    if (moment || wash || busy.current) return;
    if (!sheet && !page) return begin(g, cardEls.current.get(g.id)?.getBoundingClientRect() ?? null, true);
    // What was written in it and not saved yet is kept.
    const now = { ...g, ...changes() };
    if (page) {
      keep(g);
      // (its page is put away once it is dark)
      later(700, () => setPage(null));
      return begin(now, null, true);
    }
    if (sheet?.phase !== "open") return;
    keep(g);
    const both = sheet.R && sheet.D;
    busy.current = true;
    const folding: Sheet = { ...sheet, R: false, D: false, phase: "turn", late: both, hinge: both ? "hx" : sheet.hinge, still: false };
    if (both && sheet.hinge !== "hx") stageTo({ ...sheet, hinge: "hx", still: true }, folding);
    else setSheet(folding);
    later(both ? 600 : 470, () => {
      const at = sheetEl.current?.querySelector(".gl-cover")?.getBoundingClientRect() ?? null;
      busy.current = false;
      setSheet(null);
      begin(now, at, false);
    });
  };
  /** The card has turned over and stood there: its goal takes the first place on the shelf, and the rest close up. */
  const home = () => {
    if (!moment) return;
    snap(null);
    flip.current?.at.delete(moment.goal.id);
    setMoment({ ...moment, home: true });
  };
  /** Where it lands: its tile, which the page shows first. */
  const landing = () => {
    const tile = moment ? tileEls.current.get(moment.goal.id) : null;
    const at = tile && boxOf(tile);
    const host = scroller.current;
    if (!tile || !at) return null;
    if (size.desk && host) host.scrollTop = viewFor(at.y, at.h, host.scrollTop, host.clientHeight);
    else tile.scrollIntoView({ block: "nearest" });
    return tile;
  };
  const landed = () => {
    if (!moment) return;
    const { goal } = moment;
    refocus.current = tileEls.current.get(goal.id) ?? null;
    setMoment(null);
    setLit(goal.id);
    // (if it could not be kept, it is back on the grid by now, and that has been said)
    if (goals.some((g) => g.id === goal.id && g.reachedAt)) onReached(goal);
  };
  /** Opened again: from its tile the card comes back to its place on the grid, inked, and the ink drains. */
  const reopen = (g: Goal) => {
    const run = () => {
      snap(g.id);
      setWash({ id: g.id, ink: "full", was: g.reachedAt });
      onUpdate(g.id, { reached: false });
      later(cardMotion().fly, () => setWash((w) => (w?.id === g.id ? { ...w, ink: "drain" } : w)));
      later(cardMotion().fly + 820, () => setWash((w) => (w?.id === g.id ? null : w)));
    };
    if (sheet) close(true, run);
    else run();
  };
  const undo = (id: string) => {
    const g = goals.find((x) => x.id === id);
    if (g?.reachedAt) reopen(g);
  };
  /** Deleted: the sheet folds back, the goal drops out, and the rest close up behind it. */
  const drop = (g: Goal) => {
    const run = () => {
      snap(null);
      leave(g);
      onRemove(g.id);
    };
    if (sheet) close(false, run);
    else run();
  };
  // Each goal goes from where it was to its new place: the one that changes rows flies there over the rest (a card
  // coming back from its tile unfolding from the tile's height as it goes), the others glide.
  useLayoutEffect(() => {
    const f = flip.current;
    if (!f) return;
    flip.current = null;
    const st = stage.current;
    if (!st) return;
    const els = [...st.querySelectorAll<HTMLElement>(MOVERS)];
    const mover = els.find((el) => el.dataset.goal === f.mover);
    const card = mover && !mover.matches(".gl-tile") ? mover : null;
    // A phone's row scrolls on its own: a card coming back to it comes into the row's view first.
    const rail = card ? railEl.current : null;
    if (rail && card) rail.scrollLeft += card.getBoundingClientRect().left - rail.getBoundingClientRect().left - SIDE;
    const still = reducedMotion();
    const m = cardMotion();
    const radius = parseFloat(getComputedStyle(st).getPropertyValue("--radius-card")) || 16;
    for (const el of still ? [] : els) {
      const was = f.at.get(el.dataset.goal ?? "");
      if (!was) continue;
      const now = el.getBoundingClientRect();
      const k = was.width / now.width;
      const dx = was.left - now.left;
      const dy = was.top - now.top;
      if (Math.abs(dx) < 0.5 && Math.abs(dy) < 0.5 && Math.abs(k - 1) < 0.005) continue;
      const from = { transform: `translate(${px(dx)}, ${px(dy)}) scale(${k})`, transformOrigin: "0 0" };
      if (el !== mover) {
        el.animate([from, { transform: "none", transformOrigin: "0 0" }], { duration: m.place, easing: m.out });
        continue;
      }
      const cut = now.height - was.height / k;
      const round = `round ${px((radius * now.width) / CARD_W)}`;
      const clip = cut > 0.5 ? [`inset(0 0 ${px(cut)} 0 ${round})`, `inset(0 0 0 0 ${round})`] : null;
      el.style.zIndex = "2";
      const a = el.animate(
        [
          { ...from, ...(clip && { clipPath: clip[0] }) },
          { transform: "none", transformOrigin: "0 0", ...(clip && { clipPath: clip[1] }) },
        ],
        { duration: m.fly, easing: m.turn },
      );
      a.onfinish = a.oncancel = () => (el.style.zIndex = "");
    }
    // A card coming back to the grid is seen landing: the page scrolls as little as it takes.
    if (!card) return;
    const host = scroller.current;
    const behavior = still ? "auto" : "smooth";
    if (rail) window.scrollTo({ top: 0, behavior });
    else if (host) host.scrollTo({ top: viewFor(card.offsetTop, card.offsetHeight, host.scrollTop, host.clientHeight), behavior });
  });

  // Asked for from Tasks or the Roadmap: that goal comes into view, and the focus goes to it.
  const limit = wide ? grid.cols : PHONE_TILES;
  const shelfAll = allReached && reached.length > limit;
  const onShelf = shelfAll ? reached : reached.slice(0, limit);
  // Sent here to write a new goal down: once its sheet is away, on to where it was asked for.
  const sent = useRef<"asked" | "open" | null>(null);
  useEffect(() => {
    if (!focus || !ready || !size.w) return;
    // A new one asked for from there: it opens as New goal opens it.
    if (focus.id === NEW) {
      sent.current = "asked";
      live.current.newGoal();
      return onFocused();
    }
    const g = goals.find((x) => x.id === focus.id);
    // One under Show all: every goal reached comes into view first.
    if (g && isReached(g) && !onShelf.includes(g)) return setAllReached(true);
    const el = g ? (isReached(g) ? tileEls.current.get(g.id) : cardEls.current.get(g.id)) : null;
    if (g && el) {
      el.scrollIntoView({ block: "center", inline: "start", behavior: focus.open || reducedMotion() ? "auto" : "smooth" });
      (el.matches(".gl-tile") ? el : el.querySelector<HTMLElement>(".gl-hit"))?.focus({ preventScroll: true });
      if (focus.open) isReached(g) ? openTile(g) : openCard({ key: g.id, goal: g }, "r");
    }
    onFocused();
  });
  const isUp = !!sheet || !!page;
  useEffect(() => {
    if (isUp && sent.current === "asked") sent.current = "open";
    else if (!isUp && sent.current === "open") {
      sent.current = null;
      onNewDone();
    }
  });

  // ── Keys ───────────────────────────────────────────────────────────────────────
  /** The arrows go through the cards and on to the tiles, as they stand in rows; the first press finds the first card. */
  const go = (key: Arrow) => {
    const cards = [...(gridEl.current?.querySelectorAll<HTMLElement>(".gl-hit") ?? [])];
    const tiles = [...(tilesEl.current?.querySelectorAll<HTMLElement>(".gl-tile") ?? [])];
    const all = [...cards, ...tiles];
    if (!all.length) return;
    const f = document.activeElement;
    const on = f instanceof HTMLElement ? (f.closest(".gl-slot")?.querySelector<HTMLElement>(".gl-hit") ?? f) : null;
    const i = on ? all.indexOf(on) : -1;
    const next = all[i < 0 ? 0 : step(i, key, cards.length, tiles.length, grid.cols)];
    next.focus({ preventScroll: true });
    (next.closest(".gl-slot") ?? next).scrollIntoView({ block: "nearest", behavior: reducedMotion() ? "auto" : "smooth" });
  };
  const live = useRef({ close, save, unfoldD, unfoldR, foldD, setFoot, newGoal, go, undo });
  live.current = { close, save, unfoldD, unfoldR, foldD, setFoot, newGoal, go, undo };
  const state = useRef({ sheet, foot, wide, page });
  state.current = { sheet, foot, wide, page };
  useImperativeHandle(ref, () => ({ newGoal: () => live.current.newGoal(), reopen: (id) => live.current.undo(id) }), []);
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      // A menu or a popover (the calendar, the sheet's menu) handles its own keys.
      if (e.defaultPrevented || document.querySelector("[data-floating]:not([data-goal-sheet])")) return;
      const s = state.current;
      const do_ = live.current;
      const typing = isTyping(e.target);
      const plain = !e.metaKey && !e.ctrlKey && !e.altKey;
      if (s.sheet) {
        if (s.sheet.phase !== "open") return;
        if (e.key === "Escape") {
          e.preventDefault();
          if (s.foot === "delete") do_.setFoot("save");
          else do_.close(false);
        } else if (e.key === "Enter" && (e.metaKey || e.ctrlKey) && s.sheet.R) {
          e.preventDefault();
          do_.save();
        } else if (!typing && plain && e.key === "ArrowDown" && s.sheet.R && !s.sheet.D) {
          e.preventDefault();
          do_.unfoldD();
        } else if (!typing && plain && e.key === "ArrowUp" && s.sheet.R && s.sheet.D) {
          e.preventDefault();
          do_.foldD();
        } else if (!typing && plain && e.key === "ArrowRight" && s.sheet.D && !s.sheet.R) {
          e.preventDefault();
          do_.unfoldR();
        }
        return;
      }
      // (A focused card or tile answers Enter and Space itself: it is a button.)
      if (typing || !plain || s.page) return;
      if (e.key.toLowerCase() === "n") do_.newGoal();
      else if (s.wide && (e.key === "ArrowLeft" || e.key === "ArrowRight" || e.key === "ArrowUp" || e.key === "ArrowDown")) do_.go(e.key);
      else return;
      e.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  // ── Not there yet ──────────────────────────────────────────────────────────────
  if (!ready)
    return (
      <div ref={stage} className="gl flex min-h-[calc(100dvh-124px)] flex-col items-center justify-center px-6 text-center md:h-full md:min-h-[320px]">
        {loadError && (
          <div className="flex max-w-[360px] animate-rise flex-col items-center pb-[10dvh]">
            <h2 className="text-headline font-semibold text-ink">{loadError === "offline" ? tr("You’re offline.") : tr("Couldn’t load your goals.")}</h2>
            <p className="mt-1 text-footnote text-ink-3">{loadError === "offline" ? tr("Your goals will show up when you’re back.") : tr("Something went wrong on our side. Try again in a moment.")}</p>
            <Button onClick={onReload} className="mt-5">
              {tr("Try again")}
            </Button>
          </div>
        )}
      </div>
    );

  const openTitle = (g: Goal | null) => (g ? tr("Open “{title}”", { title: g.title }) : tr("New goal"));
  const faceOf = (g: Goal | null) => {
    const p = progressOf(g);
    return { id: g?.id ?? NEW, title: g?.title ?? "", description: g?.description ?? "", due: { due: g?.due ?? null, dueKind: g?.dueKind ?? null }, ai: ai && !!g?.ai, reachedAt: g?.reachedAt ?? null, weeks: p.weeks, inWeeks: p.inWeeks, todayKey, empty: !g };
  };
  /** A card at `k` of its full size: on the grid, or in a phone's row. */
  const card = (it: Item, k: number) => {
    const g = it.goal;
    return (
      <div key={it.key} data-goal={g?.id} className="gl-slot" style={{ width: Math.round(CARD_W * k * 100) / 100, height: Math.round(CARD_H * k * 100) / 100 }}>
        <div
          ref={(el) => {
            if (el) cardEls.current.set(it.key, el);
            else cardEls.current.delete(it.key);
          }}
          className={`gl-card${it.key === heldKey || (moment && !moment.home && it.key === moment.goal.id) ? " hold" : ""}`}
          style={{ transform: `scale(${Math.round(k * 10000) / 10000})` }}
        >
          <Face {...faceOf(g)} even onReach={g ? () => reach(g) : undefined} onWeeks={g ? () => openCard(it, "d") : undefined} weeksLabel={tr("What was done")} weeksOpen={false} />
          <button type="button" className="gl-hit" aria-label={openTitle(g)} onClick={() => openCard(it, "r")} />
          {g && wash?.id === g.id && (
            <Wash ink={wash.ink}>
              <Face {...faceOf(g)} won even reachedAt={g.reachedAt ?? wash.was ?? new Date().toISOString()} />
            </Wash>
          )}
        </div>
      </div>
    );
  };
  const hint = !goals.length && <p className="col-start-1 mt-2 text-center text-footnote text-balance text-ink-3">{tr("As many goals as you need. Each one moves by small steps you tick off in Tasks.")}</p>;
  /** The goals reached: one row of the latest (three on a phone), Show all for the rest; on the grid's columns. */
  const shelf = (cols?: typeof columns) => (
    <section className="gl-shelf" aria-label={tr("Reached|goals")} inert={!!sheet} style={cols && { paddingRight: cols.paddingRight }}>
      <div className="gl-shelf-head">
        <h2 className="text-footnote font-semibold text-ink">{tr("Reached|goals")}</h2>
        <span className="tabular text-footnote text-ink-3">{num(reached.length)}</span>
        {reached.length > limit && (
          <Button variant="plain" size="sm" className="-mr-1.5 ml-auto pr-1.5" aria-expanded={shelfAll} onClick={() => setAllReached(!shelfAll)}>
            {shelfAll ? tr("Show less") : tr("Show all")}
            <span className={`gl-more${shelfAll ? " up" : ""}`}>
              <ChevronDown size={13} />
            </span>
          </Button>
        )}
      </div>
      <div ref={tilesEl} className="gl-tiles" style={cols && { gridTemplateColumns: cols.gridTemplateColumns }}>
        {onShelf.map((g) => (
          <Tile
            key={g.id}
            ref={(el) => {
              if (el) tileEls.current.set(g.id, el);
              else tileEls.current.delete(g.id);
            }}
            goal={g}
            weeks={progressOf(g).weeks.length}
            inWeeks={progressOf(g).inWeeks}
            todayKey={todayKey}
            onOpen={() => openTile(g)}
            held={moment?.goal.id === g.id}
            lit={lit === g.id}
          />
        ))}
      </div>
    </section>
  );
  /** A goal on its way out: a picture of its card or its tile, where it was. */
  const leaving = gone && (
    <div key={gone.goal.id} aria-hidden="true" inert className="gl-gone" style={{ left: gone.at.x, top: gone.at.y, width: gone.at.w, height: gone.at.h }}>
      {gone.tile ? (
        <Tile goal={gone.goal} weeks={progressOf(gone.goal).weeks.length} inWeeks={progressOf(gone.goal).inWeeks} todayKey={todayKey} />
      ) : (
        <div className={`gl-card${gone.goal.reachedAt ? " gl-won" : ""}`} style={{ transform: `scale(${gone.at.w / CARD_W})` }}>
          <Face {...faceOf(gone.goal)} won={!!gone.goal.reachedAt} even />
        </div>
      )}
    </div>
  );

  const reaching = moment && (
    <Moment
      key={moment.goal.id}
      goal={moment.goal}
      progress={progressOf(moment.goal)}
      todayKey={todayKey}
      ai={ai}
      from={moment.from}
      even={moment.even}
      home={moment.home}
      landing={landing}
      onHome={home}
      onDone={landed}
    />
  );

  // ── Phones: the cards a row to swipe, the goals reached one above another; a goal opens as a page ──
  if (!wide) {
    const k = railScale(size.w);
    const pageGoal = page?.key ? (goals.find((g) => g.id === page.key) ?? null) : null;
    // (the page of a goal just reached stays as it is until it is put away)
    const pageWon = !!pageGoal?.reachedAt && !moment && !wash;
    return (
      <div ref={stage} className="gl gl-phone" style={{ minHeight: size.h || undefined, "--gl-k": k, "--gl-pad": `${size.pad}px` } as CSSProperties}>
        {size.w > 0 && (
          <>
            <div ref={railEl} className="gl-rail" role="group" aria-label={tr("In progress")}>
              {items.map((it) => card(it, k))}
            </div>
            {hint && (
              <div className="mb-6 px-4" style={{ width: CARD_W * k + 2 * SIDE }}>
                {hint}
              </div>
            )}
            {reached.length > 0 && shelf()}
            {leaving}
          </>
        )}
        {reaching}
        {page && (
          <PhonePage
            title={pageGoal ? tr("Goal") : tr("New goal")}
            to={page.to}
            onClose={() => setPage(null)}
            tools={
              <GoalTools
                existing={!!pageGoal}
                onReopen={
                  pageGoal?.reachedAt
                    ? () => {
                        keep(pageGoal);
                        setPage(null);
                        later(260, () => reopen(pageGoal));
                      }
                    : undefined
                }
                onAskDelete={() => setFoot("delete")}
                onClose={() => setPage(null)}
              />
            }
            foot={
              <GoalFoot
                phone
                draft={draft}
                onDraft={(c) => setDraft((d) => ({ ...d, ...c }))}
                aiOffered={ai}
                foot={foot}
                onFoot={setFoot}
                onSave={() => {
                  if (!draft.title.trim()) return titleEl.current?.focus();
                  const id = keep(pageGoal);
                  setPage(null);
                  // A new goal's card is the last in the row: the row shows it.
                  if (id && !pageGoal) later(60, () => cardEls.current.get(id)?.parentElement?.scrollIntoView({ inline: "start", block: "nearest", behavior: reducedMotion() ? "auto" : "smooth" }));
                }}
                onDelete={() => {
                  if (!pageGoal) return;
                  setPage(null);
                  later(260, () => drop(pageGoal));
                }}
              />
            }
          >
            <div className={`gl-top relative px-5 pt-5 pb-3${pageWon ? " gl-won" : ""}`}>
              <Face
                {...faceOf(pageGoal)}
                title={draft.title}
                description=""
                due={{ due: draft.due, dueKind: draft.dueKind }}
                ai={ai && draft.ai}
                empty={false}
                won={pageWon}
                onReach={pageGoal ? () => reach(pageGoal) : undefined}
                ticked={!!moment}
                flow
                titleRef={titleEl}
                edit={{ onChange: (title) => setDraft((d) => ({ ...d, title })), onEnter: () => notesEl.current?.focus() }}
              />
            </div>
            <div className="flex flex-col px-5 pt-2 pb-6">
              <DetailsPage phone draft={draft} onDraft={(c) => setDraft((d) => ({ ...d, ...c }))} todayKey={todayKey} aiOffered={ai} foot={foot} onFoot={setFoot} onSave={() => {}} onDelete={() => {}} notesRef={notesEl} />
            </div>
            {pageGoal && (
              <>
                <section id="gl-done" className="flex scroll-mt-2 flex-col border-t border-line bg-canvas px-5 py-5">
                  <HistoryPage progress={progressOf(pageGoal)} todayKey={todayKey} flow />
                </section>
                <section className="flex flex-col border-t border-line bg-canvas px-5 py-5">
                  <NextPage
                    flow
                    ai={draft.ai}
                    aiOffered={ai}
                    planning={planning}
                    progress={progressOf(pageGoal)}
                    suggested={suggestedFor(pageGoal)}
                    todayKey={todayKey}
                    onAdd={onAddStep}
                    onTurnOn={() => {
                      setDraft((d) => ({ ...d, ai: true }));
                      onUpdate(pageGoal.id, { ai: true });
                    }}
                    onNewStep={(title) => onNewStep(pageGoal, title)}
                    onOpenTasks={onOpenTasks}
                  />
                </section>
              </>
            )}
          </PhonePage>
        )}
      </div>
    );
  }

  // ── Computers: the grid, the shelf under it, and the sheet ─────────────────────
  const fit = sheet ? fitOf(sheet.R, sheet.D, sheet.view) : null;
  const back = !sheet ? null : sheet.from === "tile" || heldAt < 0 ? sheet.lie : slotOf(grid, heldAt);
  const up = sheet?.phase === "open" || sheet?.phase === "turn";
  const transform = !sheet || !back ? undefined : sheet.phase === "lie" ? placed(sheet.lie) : up && fit ? placed(fit) : placed(back);
  const minHeight = Math.max(size.h, up && fit ? fit.need : 0, sheet?.phase === "back" ? sheet.need : 0);
  const patch = (c: Partial<GoalDraft>) => setDraft((d) => ({ ...d, ...c }));
  const coverWon = !!sheetGoal?.reachedAt && wash?.id !== sheetGoal.id;
  // Rising from a tile, or from the place a new card will take: neither is a card to lie on, so the sheet fades in as
  // it rises (and out as it lands, unless a new goal's card now stands there).
  const fade = sheet && (sheet.from === "tile" || (sheet.from === "slot" && !sheet.key));

  return (
    <div
      ref={stage}
      // (a goal reached on its open sheet: the page has stepped back already, and comes back when the lights do)
      className={`gl gl-desk${up || sheet?.phase === "lie" || (moment && !moment.even && !moment.home) ? " gl-open" : ""}`}
      style={{ minHeight: size.h ? minHeight : "100%", "--gl-k": grid.k } as CSSProperties}
      onClick={(e) => {
        // A click beside the open sheet folds it back, unless something was written and not saved. (A click in a menu
        // or the calendar reaches here too, though they are drawn elsewhere on the page: those aren't beside it.)
        const t = e.target as Node;
        if (sheet?.phase !== "open" || !stage.current?.contains(t) || sheetEl.current?.contains(t)) return;
        if (!dirty()) close(false);
      }}
    >
      {size.w > 0 && (
        <>
          <section ref={gridEl} className="gl-grid" aria-label={tr("In progress")} inert={!!sheet} style={columns}>
            {items.map((it) => card(it, grid.k))}
            {hint}
          </section>
          {reached.length > 0 && shelf(columns)}
          {leaving}
          {reaching}

          <div
            ref={sheetEl}
            role={sheet ? "dialog" : undefined}
            aria-label={sheet ? (sheetGoal?.title ?? tr("New goal")) : undefined}
            data-goal-sheet=""
            data-floating={up ? "" : undefined}
            className={`gl-sheet${sheet ? " live" : ""}${up ? " open move" : ""}${sheet?.phase === "turn" ? " turn" : ""}${sheet?.phase === "back" ? ` back${sheet.late ? " late" : ""}` : ""}${sheet?.R ? " R" : ""}${sheet?.D ? " D" : ""}${
              sheet && !sheet.key ? " nog" : ""
            }${sheet?.still ? " still" : ""}${fade ? " fade" : ""}`}
            style={{ transform, perspectiveOrigin: sheet?.persp, "--gl-rdelay": sheet?.late ? "120ms" : undefined } as CSSProperties}
          >
            <div className="gl-tw tc" />
            <div className="gl-tw tr" />
            <div className="gl-tw td" />
            <div className={`gl-tw tn ${sheet?.hinge ?? "hx"}`} />
            <div
              className={`gl-cover${coverWon ? " gl-won" : ""}`}
              onClick={(e) => {
                // With only the lower half open, the cover opens the details.
                if (sheet?.D && !sheet.R && !(e.target as Element).closest(".gl-weeks")) unfoldR();
              }}
            >
              {sheet && (
                <Face
                  {...faceOf(sheetGoal)}
                  title={draft.title}
                  description={draft.description}
                  due={{ due: draft.due, dueKind: draft.dueKind }}
                  ai={ai && draft.ai}
                  empty={false}
                  won={coverWon}
                  onReach={sheetGoal ? () => reach(sheetGoal) : undefined}
                  ticked={sheet.phase === "turn"}
                  // Lying on a card, it has the card's sizes; open, its own.
                  even={sheet.from !== "tile" && !up}
                  titleRef={titleEl}
                  edit={{ onChange: (title) => patch({ title }), onEnter: () => notesEl.current?.focus({ preventScroll: true }), locked: !(sheet.phase === "open" && sheet.R) }}
                  onWeeks={sheetGoal ? () => (sheet.D ? (sheet.R ? foldD() : close(false)) : unfoldD()) : undefined}
                  weeksLabel={tr("What was done")}
                  weeksOpen={sheet.D}
                />
              )}
            </div>
            {/* A page that isn't unfolded is out of reach: of the pointer (CSS) and of the keyboard. */}
            <div className="gl-page gl-right" inert={!(sheet?.phase === "open" && sheet.R)}>
              <div className="gl-pin">
                {sheet && (
                  <DetailsPage
                    draft={draft}
                    onDraft={patch}
                    todayKey={todayKey}
                    aiOffered={ai}
                    foot={foot}
                    onFoot={setFoot}
                    onSave={save}
                    onDelete={() => sheetGoal && drop(sheetGoal)}
                    notesRef={notesEl}
                    tools={
                      <GoalTools
                        existing={!!sheetGoal}
                        onReopen={sheetGoal?.reachedAt ? () => reopen(sheetGoal) : undefined}
                        onAskDelete={() => setFoot("delete")}
                        onClose={() => close(false)}
                      />
                    }
                  />
                )}
              </div>
            </div>
            <div className="gl-page gl-down" inert={!(sheet?.phase === "open" && sheet.D)}>
              <div className="gl-pin">{sheet && sheetGoal && <HistoryPage progress={progressOf(sheetGoal)} todayKey={todayKey} />}</div>
            </div>
            <div className={`gl-page gl-next ${sheet?.hinge ?? "hx"}`} inert={!(sheet?.phase === "open" && sheet.R && sheet.D)}>
              <div className="gl-pin">
                {sheet && sheetGoal && (
                  <NextPage
                    ai={draft.ai}
                    aiOffered={ai}
                    planning={planning}
                    progress={progressOf(sheetGoal)}
                    suggested={suggestedFor(sheetGoal)}
                    todayKey={todayKey}
                    onAdd={onAddStep}
                    onTurnOn={() => {
                      patch({ ai: true });
                      onUpdate(sheetGoal.id, { ai: true });
                    }}
                    onNewStep={(title) => onNewStep(sheetGoal, title)}
                    onOpenTasks={onOpenTasks}
                  />
                )}
              </div>
            </div>
            <button type="button" className="gl-tab" tabIndex={sheet?.phase === "open" && sheet.R !== sheet.D ? 0 : -1} aria-label={sheet?.R ? tr("What was done") : tr("Details")} data-tip={sheet?.R ? tr("What was done") : tr("Details")} onClick={() => (sheet?.R ? unfoldD() : unfoldR())}>
              <ChevronDown size={14} />
            </button>
          </div>
        </>
      )}
    </div>
  );
}

/**
 * Ink in the card of a goal opened again: full while the card comes back to the grid, then draining. A second, reached
 * face, covered from the top down.
 */
const Wash = ({ ink, children }: { ink: "full" | "drain"; children: ReactNode }) => (
  <div aria-hidden="true" className={`gl-wash gl-won ${ink}`}>
    {children}
  </div>
);

/** Phones: a goal as a page of its own, over the app: its bar on top, everything about it below, Save at the foot. */
function PhonePage({ title, to, tools, foot, onClose, children }: { title: string; to?: "done"; tools: ReactNode; foot: ReactNode; onClose: () => void; children: ReactNode }) {
  const body = useRef<HTMLDivElement>(null);
  useEffect(() => {
    // The page behind holds still.
    const s = document.documentElement.style;
    const { overflow } = s;
    s.overflow = "hidden";
    if (to === "done") body.current?.querySelector("#gl-done")?.scrollIntoView({ block: "start" });
    return () => {
      s.overflow = overflow;
    };
  }, [to]);
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape" || e.defaultPrevented || document.querySelector("[data-floating]:not([data-goal-sheet])")) return;
      e.preventDefault();
      onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);
  return (
    <div role="dialog" aria-modal="true" aria-label={title} data-floating="" data-goal-sheet="" className="gl-flow fixed inset-0 z-[90] flex animate-[sheet-up_var(--duration-move)_var(--ease-out)_both] flex-col bg-surface">
      <header className="flex h-[52px] flex-none items-center justify-between border-b border-line pr-3 pl-5">
        <span className="text-footnote font-semibold text-ink">{title}</span>
        <span className="flex items-center gap-1.5">{tools}</span>
      </header>
      <div ref={body} className="min-h-0 flex-1 overflow-y-auto overscroll-contain">
        {children}
      </div>
      {foot}
    </div>
  );
}
