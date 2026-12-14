"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode, type RefObject } from "react";
import { parseYmd, startOfWeek, ymd } from "@/lib/dates";
import { byPriority, goalProgress, type GoalProgress } from "@/lib/goals";
import { num, tr } from "@/lib/i18n";
import type { Goal, GoalStep, Task } from "@/lib/types";
import { ChevronDown } from "../icons";
import { reducedMotion } from "../motion";
import { Button } from "../ui";
import { Face } from "./Face";
import { DetailsPage, GoalFoot, GoalTools, HistoryPage, NextPage } from "./pages";
import type { GoalChange, GoalDraft, LoadError, Planning } from "./useGoals";

const CARD_W = 300;
const CARD_H = 424;
/** The open sheet is scaled to fit the window, but never smaller than this: past it the page scrolls instead. */
const MIN_SCALE = 0.85;
/** Narrower than this (and on phones), a goal opens as a page of its own instead of unfolding. */
const WIDE = 560;
const NEW = "new";

/*
 * The arc: the goals in progress, a card each, on one circle. The most pressing goal is in front, in the middle, at the
 * top of the arc; the next ones sit to its left and its right in turn, as on a podium, so the farther out a card is, the
 * less its goal presses. The empty card for the next goal is always the last one on the right. The cards lie at even
 * steps along the circle, the arc as a whole in the middle of the page, each card turned to the circle and lying on the
 * one to its left, as cards held in a hand do, so every card shows where its words begin. The card in front stands
 * straight, a little larger, on top of the rest, and its two neighbours make room for it.
 */
/** The radius of the circle the cards' centers lie on: one curve, larger only so the cards at the ends never lean too far. */
const ARC_RADIUS = 2800;
/** The most the cards at the ends lean (degrees). */
const ARC_TILT = 10;
/** From one card's center to the next along the arc, at most (closer when there are more of them). */
const ARC_STEP = 232;
/** From the card in front to each of its neighbours: they slip under it no farther than its margin, so their words are clear. */
const ARC_NEAR = 276;
/** The closest two cards come at full size: with more cards than that leaves room for, the whole arc is drawn smaller… */
const ARC_MIN = 72;
/** …down to this… */
const ARC_SCALE = 0.8;
/** …and then the cards come closer still, down to this; only past it do the neighbours of the card in front give up room. */
const ARC_FLOOR = 28;
/** Room kept free on either side of the arc. */
const ARC_SIDE = 32;
/** Cards that aren't in front are a little smaller. */
const BACK = 0.92;
/** Goals reached: a row of smaller cards under the arc (on phones a row that scrolls, smaller still)… */
const SHELF = 0.72;
const SHELF_PHONE = 0.62;
/** …this far apart, and no more of them in a row than this. */
const SHELF_GAP = 24;
const SHELF_COLS = 5;

type Item = { key: string; goal: Goal | null };

/** Where a card (or the sheet) lies, in the deck's own coordinates: its center, how far it is turned (degrees), its size. */
type Place = { x: number; y: number; r: number; s: number };

const px = (n: number) => `${Math.round(n * 100) / 100}px`;
/**
 * The transform that lays a card-sized box at `p`, for a box whose transform-origin is `o`: the sheet's is its corner, a
 * card's its own center (so a press or a lift happens where the card is). Always the same four steps, so one place
 * turns into another smoothly.
 */
const placed = (p: Place, o: { x: number; y: number } = { x: 0, y: 0 }) =>
  `translate(${px(p.x - o.x)}, ${px(p.y - o.y)}) rotate(${Math.round(p.r * 1000) / 1000}deg) scale(${Math.round(p.s * 10000) / 10000}) translate(${px(o.x - CARD_W / 2)}, ${px(o.y - CARD_H / 2)})`;

/** A goal's place along the arc, by how pressing it is (0: the most): the middle, then left and right of it in turn. */
const slotOf = (rank: number) => (rank % 2 ? -(rank + 1) / 2 : rank / 2);
/** Every card's place along the arc: the goals by how pressing they are, then the empty card, last on the right. */
const slotsOf = (count: number) => Array.from({ length: count }, (_, i) => (i < count - 1 ? slotOf(i) : count > 1 ? Math.floor((count - 2) / 2) + 1 : 0));

const DEG = Math.PI / 180;
/**
 * How the cards lie: in what order from left to right, how far apart (the card in front and its neighbours `near`, any
 * other two `step`), on how large a circle, and how large the whole arc is drawn (`k`). Worked out once for the arc at
 * rest, with the most pressing goal in front, so the cards keep their spacing whichever one is in front.
 */
type Fan = { order: number[]; near: number; step: number; radius: number; k: number };

/** The arc for cards at `slots` on a stage `width` wide: as wide as there is room for, closer together with more cards. */
function fanOf(slots: number[], width: number): Fan {
  const order = slots.map((_, i) => i).sort((a, b) => slots[a] - slots[b]);
  const gaps = order.length - 1;
  if (gaps < 1) return { order, near: 0, step: 0, radius: ARC_RADIUS, k: 1 };
  const f = order.findIndex((i) => slots[i] === 0);
  const near = (f > 0 ? 1 : 0) + (f < gaps ? 1 : 0);
  const far = gaps - near;
  const radiusFor = (reach: number) => Math.max(ARC_RADIUS, reach / (ARC_TILT * DEG));
  // The cards at the ends lean out, and take a little more room than their width (the one in front stands straight).
  const ends = (span: number) => {
    const t = span / 2 / radiusFor(span / 2);
    const half = (i: number) => (slots[i] === 0 ? CARD_W / 2 : BACK * ((CARD_W / 2) * Math.cos(t) + (CARD_H / 2) * Math.sin(t)));
    return half(order[0]) + half(order[gaps]);
  };
  const spaced = (room: number) => {
    if (!far) return { d: Math.min(ARC_NEAR, room / near), u: ARC_STEP };
    const u = Math.min(ARC_STEP, (room - near * ARC_NEAR) / far);
    if (u >= ARC_FLOOR) return { d: ARC_NEAR, u };
    const even = Math.max(0, room / gaps);
    return even <= ARC_FLOOR ? { d: even, u: even } : { d: (room - far * ARC_FLOOR) / near, u: ARC_FLOOR };
  };
  // Room for the gaps, in the cards' own units, with the arc drawn at `k`.
  const fit = (k: number) => {
    let at = spaced((width - 2 * ARC_SIDE) / k - CARD_W);
    for (let i = 0; i < 3; i++) at = spaced((width - 2 * ARC_SIDE) / k - ends(near * at.d + far * at.u));
    return at;
  };
  let k = 1;
  let { d, u } = fit(k);
  if (far && u < ARC_MIN) {
    const need = near * ARC_NEAR + far * ARC_MIN;
    k = Math.max(ARC_SCALE, Math.min(1, (width - 2 * ARC_SIDE) / (need + ends(need))));
    ({ d, u } = fit(k));
  }
  return { order, near: d, step: u, radius: radiusFor((near * d + far * u) / 2), k };
}

/** Each card's distance along the circle from its top, with the card `front` in front: the arc centered as a whole. */
function alongOf(fan: Fan, front: number): number[] {
  const f = fan.order.indexOf(front);
  const along: number[] = [];
  let x = 0;
  fan.order.forEach((i, j) => {
    if (j) x += j === f || j - 1 === f ? fan.near : fan.step;
    along[i] = x;
  });
  return along.map((a) => a - x / 2);
}

/**
 * Where card `i` lies: on the circle, turned to it; the one in front straight and full size (`s` another size, 1 being
 * full size). The top of the arc is the top of the deck.
 */
function fanPlace(fan: Fan, along: number[], i: number, front: number, s?: number): Place {
  const t = (along[i] ?? 0) / fan.radius;
  const lead = i === front;
  const { k, radius: R } = fan;
  return { x: CARD_W / 2 + k * R * Math.sin(t), y: k * (CARD_H / 2 + R * (1 - Math.cos(t))), r: lead ? 0 : t / DEG, s: k * (s ?? (lead ? 1 : BACK)) };
}

/** How far a card at `p` reaches above and below its center. */
const halfHeight = (p: Place) => ((CARD_H / 2) * Math.cos(p.r * DEG) + (CARD_W / 2) * Math.abs(Math.sin(p.r * DEG))) * p.s;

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
 * The open sheet. `key`: the goal it shows (null: a new one). `R`, `D`: which halves are unfolded. It first lies on
 * its card (`lie`), then moves to the middle of the screen and unfolds (`open`), and folds back onto the card (`back`).
 * The corner page hangs on the bottom edge (`hx`) or the right one (`hy`): whichever was unfolded last. `still`: one
 * frame without motion, in which the sheet is laid on its card or the corner page changes edges.
 */
type Sheet = {
  key: string | null;
  R: boolean;
  D: boolean;
  phase: "lie" | "open" | "back";
  hinge: "hx" | "hy";
  still: boolean;
  /** Folding back from fully open: the right page waits for the bottom row. */
  late: boolean;
  /** Where the eye is, for the turning pages. */
  persp: string;
  /** Where its card lies: in the arc, or among the goals reached under it. */
  home: "arc" | "shelf";
  /** The card it lay on when it opened (for a reached goal, also where it folds back to). */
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

/**
 * Goals: as many as a person needs, each a card. On top, the goals in progress, on one even arc, the most pressing one
 * in the middle; after them an empty card to write the next one on. Under them, a little smaller, every goal reached,
 * the latest first. A click opens a goal as a sheet that unfolds to the right (its details), downward (what was done)
 * or both ways (with what is next in the corner). On a phone the cards of each row sit side by side and a goal opens as
 * a page.
 */
export function GoalsView({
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
  scroller,
  onCreate,
  onUpdate,
  onRemove,
  onAddStep,
  onNewStep,
  onOpenTasks,
  onReload,
}: {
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
  /** A goal to bring to the front (its name was clicked on a task). */
  focus: string | null;
  onFocused: () => void;
  /** What scrolls the page on a computer. */
  scroller: RefObject<HTMLElement | null>;
  onCreate: (draft: GoalDraft) => string;
  onUpdate: (id: string, change: GoalChange) => void;
  onRemove: (id: string) => void;
  onAddStep: (step: GoalStep) => void;
  onNewStep: (goal: Goal, title: string) => void;
  onOpenTasks: () => void;
  onReload: () => void;
}) {
  const stage = useRef<HTMLDivElement>(null);
  const deckEl = useRef<HTMLDivElement>(null);
  const sheetEl = useRef<HTMLDivElement>(null);
  const titleEl = useRef<HTMLTextAreaElement>(null);
  const notesEl = useRef<HTMLTextAreaElement>(null);
  const cardEls = useRef(new Map<string, HTMLElement>());
  const shelfEls = useRef(new Map<string, HTMLElement>());
  const timers = useRef<ReturnType<typeof setTimeout>[]>([]);
  const busy = useRef(false);

  const [size, setSize] = useState({ w: 0, h: 0, desk: true });
  // The card in front, by its goal (null: the most pressing one).
  const [frontKey, setFrontKey] = useState<string | null>(null);
  const [sheet, setSheet] = useState<Sheet | null>(null);
  const queued = useRef<Sheet | null>(null);
  const [draft, setDraft] = useState<GoalDraft>(blank);
  const [foot, setFoot] = useState<"save" | "delete">("save");
  // A goal being marked reached (ink rises through its card) or opened again (it drains). `was`: when it had been
  // reached, so its card keeps its place in the row while the ink drains.
  const [wash, setWash] = useState<{ id: string; on: boolean; was: string | null } | null>(null);
  // A deleted goal's card, dropping out of its row.
  const [leaving, setLeaving] = useState<{ goal: Goal; place: Place; mini: boolean } | null>(null);
  // A card about to change rows (reached, or opened again): where it was on screen, to fly from there.
  const fly = useRef<{ id: string; from: Place } | null>(null);
  // Where each reached card was (in the stage), so the row can glide when one comes or goes.
  const shelfAt = useRef(new Map<string, { x: number; y: number }>());
  const shelfSig = useRef("");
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
  // While ink rises (or drains), a goal stays in its row as it was; it changes rows when the card is done.
  const isReached = (g: Goal) => (wash?.id === g.id ? !wash.on : !!g.reachedAt);
  const reachedAt = (g: Goal) => (wash?.id === g.id && !wash.on ? wash.was : g.reachedAt) ?? "";
  const active = goals.filter((g) => !isReached(g)).sort(byPriority);
  const reached = goals.filter(isReached).sort((a, b) => (reachedAt(a) < reachedAt(b) ? 1 : reachedAt(a) > reachedAt(b) ? -1 : byPriority(a, b)));
  const items: Item[] = [
    ...active.map((g) => ({ key: g.id, goal: g })),
    // After the last goal, always, an empty card for the next one: a fresh one after each goal made or deleted (it
    // appears in its place, it doesn't slide there).
    { key: `${NEW}-${goals.length}`, goal: null },
  ];
  const n = items.length;
  const found = frontKey ? items.findIndex((it) => it.key === frontKey) : -1;
  const at = found < 0 ? 0 : found;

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
      // Computers: the work area scrolls, and its height is the room there is. Phones: the page itself scrolls.
      const desk = !!host && getComputedStyle(host).overflowY !== "visible";
      const h = desk ? host.clientHeight : Math.max(0, window.innerHeight - el.getBoundingClientRect().top - window.scrollY);
      setSize((s) => (s.w === el.clientWidth && s.h === h && s.desk === desk ? s : { w: el.clientWidth, h, desk }));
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
  // The goals reached under the arc: one row of the latest; the rest a click away.
  const cols = Math.max(1, Math.min(SHELF_COLS, reached.length, Math.floor((size.w - 64 + SHELF_GAP) / (CARD_W * SHELF + SHELF_GAP))));
  const onShelf = wide && !allReached ? reached.slice(0, cols) : reached;

  // ── The arc ────────────────────────────────────────────────────────────────────
  const slots = useMemo(() => slotsOf(n), [n]);
  const fan = useMemo(() => fanOf(slots, size.w), [slots, size.w]);
  const along = useMemo(() => alongOf(fan, at), [fan, at]);
  const placeOf = (i: number, s?: number) => fanPlace(fan, along, i, at, s);
  // How tall the arc is: as it lies with the most pressing goal in front, every card full size (so the row under it
  // doesn't move with the card in front).
  const arcH = useMemo(() => {
    const rest = alongOf(fan, 0);
    let low = 0;
    for (let i = 0; i < slots.length; i++) {
      const p = fanPlace(fan, rest, i, 0, 1);
      low = Math.max(low, p.y + halfHeight(p));
    }
    return Math.ceil(low);
  }, [fan, slots]);
  const shelfOn = reached.length > 0;
  // With goals reached the arc sits near the top, and the row of them shows below it; without, the arc is in the middle.
  const deckTop = shelfOn ? Math.max(36, Math.min(88, Math.round((size.h - arcH - 280) / 2))) : Math.max(24, Math.round((size.h - arcH) / 2 - 10));
  const shelfTop = deckTop + arcH + 52;

  /** Where the card of a reached goal is, in the deck's coordinates (it is laid out with the page, not placed). */
  const shelfPlace = (id: string): Place | null => {
    const el = shelfEls.current.get(id);
    const deck = deckEl.current;
    if (!el || !deck) return null;
    const r = el.getBoundingClientRect();
    const d = deck.getBoundingClientRect();
    return { x: r.left + r.width / 2 - d.left, y: r.top + r.height / 2 - d.top, r: 0, s: r.width / CARD_W };
  };
  /** Where a goal's card is on screen now, in either row. */
  const screenPlace = (id: string): Place | null => {
    const deck = deckEl.current;
    if (!deck) return null;
    const d = deck.getBoundingClientRect();
    const i = items.findIndex((it) => it.key === id);
    const p = i >= 0 ? placeOf(i) : shelfPlace(id);
    return p && { ...p, x: p.x + d.left, y: p.y + d.top };
  };

  /** Where the open sheet lies (from the deck's corner), how large, and how much room it needs. */
  const fitOf = (R: boolean, D: boolean, view: number) => {
    const w = R ? CARD_W * 2 : CARD_W;
    const h = D ? CARD_H * 2 : CARD_H;
    const s = Math.max(MIN_SCALE, Math.min(1, (size.w - 32) / w, (size.h - 32) / h));
    const top = Math.max(16, Math.round((size.h - h * s) / 2));
    return { s, x: Math.round(CARD_W / 2 - (w * s) / 2), y: top - deckTop + view, need: Math.round(top + h * s + 16 + view) };
  };

  // ── The sheet ──────────────────────────────────────────────────────────────────
  const emptyKey = items.find((it) => !it.goal)?.key ?? null;
  const heldKey = sheet ? (sheet.key ?? emptyKey) : null;
  const sheetGoal = sheet?.key ? (goals.find((g) => g.id === sheet.key) ?? null) : null;

  // A change that needs one still frame first (the sheet laid on its card; the corner page on its other edge): the
  // still state is drawn, the browser takes it in, and only then does the change itself follow.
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

  /** The sheet lies on a card (`lie`), then moves to the middle of what is on screen and unfolds. */
  const start = (g: Goal | null, way: "r" | "d", lie: Place, home: Sheet["home"]) => {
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
      home,
      lie,
      view: scroller.current?.scrollTop ?? 0,
      need: 0,
    };
    stageTo(lying, { ...lying, phase: "open", still: false, R: way === "r", D: way === "d" });
    if (way === "r") focusLater(g ? "notes" : "title");
  };
  const open = (dir: "r" | "d", index = at) => {
    if (sheet || busy.current || !wide) return;
    const it = items[index];
    if (!it) return;
    // It lies exactly on the card (pressed a little, as the card is under the pointer), then moves and unfolds.
    const el = cardEls.current.get(it.key);
    const pressed = el ? parseFloat(getComputedStyle(el).scale) || 1 : 1;
    const p = placeOf(index);
    start(it.goal, dir === "d" && !it.goal ? "r" : dir, { ...p, s: p.s * pressed }, "arc");
  };
  /** A reached goal opens from its card under the arc. */
  const openShelf = (g: Goal, dir: "r" | "d") => {
    if (sheet || busy.current || !wide) return;
    const p = shelfPlace(g.id);
    if (p) start(g, dir, p, "shelf");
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

  /** The sheet folds back onto its card. `save` keeps what was written; `after` runs once the card is back. */
  const close = (save: boolean, after?: (id: string | null) => void) => {
    if (!sheet || sheet.phase !== "open") return;
    let key = sheet.key;
    if (save && sheet.R) key = keep(sheetGoal);
    const f = document.activeElement;
    if (f instanceof HTMLElement && sheetEl.current?.contains(f)) f.blur();
    const both = sheet.R && sheet.D;
    busy.current = true;
    // A reached goal's card is where the page lays it out: it is looked up again, in case the page moved.
    const lie = sheet.home === "shelf" && key ? (shelfPlace(key) ?? sheet.lie) : sheet.lie;
    const folding: Sheet = { ...sheet, key, lie, R: false, D: false, phase: "back", late: both, hinge: both ? "hx" : sheet.hinge, still: false, need: fitOf(sheet.R, sheet.D, sheet.view).need };
    if (both && sheet.hinge !== "hx") stageTo({ ...sheet, key, hinge: "hx", still: true }, folding);
    else setSheet(folding);
    if (both) later(120, () => setSheet((s) => (s && s.phase === "back" ? { ...s, persp: PERSP.r } : s)));
    scroller.current?.scrollTo({ top: sheet.view, behavior: reducedMotion() ? "auto" : "smooth" });
    const home = sheet.home;
    later(both ? 660 : 540, () => {
      setSheet(null);
      busy.current = false;
      // Focus goes back to the card, for whoever came by keyboard.
      const card = home === "shelf" && key ? shelfEls.current.get(key) : cardEls.current.get(key ?? emptyKey ?? "");
      if (document.activeElement === document.body) card?.querySelector<HTMLElement>(".gl-hit")?.focus({ preventScroll: true });
      after?.(key);
    });
  };
  const save = () => {
    if (!draft.title.trim()) return titleEl.current?.focus({ preventScroll: true });
    close(true);
  };

  // What the latest render knows, for what runs later (once a sheet is home, once the ink is done).
  const now = useRef({ items, placeOf, shelfPlace, screenPlace });
  now.current = { items, placeOf, shelfPlace, screenPlace };

  /**
   * Reached: once the sheet is back, ink rises through the card; then the card flies down to the goals reached, the
   * first of them. Opened again: the ink drains, and the card flies up into its place in the arc, in front.
   */
  const reach = (g: Goal) => {
    const on = !g.reachedAt;
    const run = () => {
      setWash({ id: g.id, on, was: g.reachedAt });
      onUpdate(g.id, { reached: on });
      later(on ? 1080 : 820, () => {
        const from = wide ? now.current.screenPlace(g.id) : null;
        fly.current = from && { id: g.id, from };
        if (!on) {
          setFrontKey(g.id);
          // It flies up into the arc: the arc comes into view, if the page was scrolled down to the goals reached.
          const host = scroller.current;
          if (from && host && host.scrollTop > 0) host.scrollTo({ top: 0, behavior: reducedMotion() ? "auto" : "smooth" });
        }
        setWash(null);
      });
    };
    if (sheet) close(true, run);
    else run();
  };
  /** Deleted: the sheet folds back, the card drops out, its row closes up behind it. */
  const drop = (g: Goal) => {
    const run = () => {
      const { items: list, placeOf: arcAt, shelfPlace: shelfAt_ } = now.current;
      const i = list.findIndex((it) => it.key === g.id);
      const place = i >= 0 ? arcAt(i, 1) : shelfAt_(g.id);
      if (place) setLeaving({ goal: g, place, mini: i < 0 });
      onRemove(g.id);
      later(360, () => setLeaving(null));
    };
    if (sheet) close(false, run);
    else run();
  };
  const bring = (i: number) => {
    if (sheet || busy.current || i === at || i < 0 || i >= n) return;
    setFrontKey(items[i].key);
    // Whoever goes by keyboard: the focus goes with the card in front, so Enter opens the goal that is in front.
    const f = document.activeElement;
    if (f instanceof HTMLElement && f.matches(".gl-deck .gl-hit")) cardEls.current.get(items[i].key)?.querySelector<HTMLElement>(".gl-hit")?.focus({ preventScroll: true });
  };

  // The card of the goal on the sheet is the one in front (a new goal's card too, once it exists).
  useEffect(() => {
    if (!heldKey || items[at]?.key === heldKey || !items.some((it) => it.key === heldKey)) return;
    setFrontKey(heldKey);
  });
  // Asked for from Tasks: that goal comes to the front; a reached one, under the arc, comes into view.
  useEffect(() => {
    if (!focus || !ready || !size.w) return;
    if (items.some((it) => it.key === focus)) {
      if (!sheet && !busy.current) setFrontKey(focus);
    } else if (goals.some((g) => g.id === focus)) {
      // One that isn't in view under the arc: every goal reached comes into view first.
      if (!onShelf.some((g) => g.id === focus)) return setAllReached(true);
      const el = document.getElementById(`gl-r-${focus}`);
      el?.scrollIntoView({ block: "center", inline: "center", behavior: reducedMotion() ? "auto" : "smooth" });
      el?.querySelector<HTMLElement>(".gl-hit")?.focus({ preventScroll: true });
    }
    onFocused();
  });

  // The goals reached glide when one comes or goes; a card that changes rows flies from where it was.
  const sig = `${onShelf.map((g) => g.id).join()}|${size.w}|${shelfTop}|${wide}`;
  useLayoutEffect(() => {
    const f = fly.current;
    if (sig === shelfSig.current && !f) return;
    shelfSig.current = sig;
    fly.current = null;
    const st = stage.current;
    if (!st) return;
    const base = st.getBoundingClientRect();
    const go = !reducedMotion();
    const m = go ? cardMotion() : null;
    const next = new Map<string, { x: number; y: number }>();
    for (const [id, el] of shelfEls.current) {
      const r = el.getBoundingClientRect();
      const c = { x: r.left + r.width / 2, y: r.top + r.height / 2 };
      next.set(id, { x: c.x - base.left, y: c.y - base.top });
      if (!m) continue;
      if (f?.id === id) {
        // Reached: from its place in the arc, turned and full size, down to its place in the row.
        const card = el.firstElementChild as HTMLElement | null;
        if (card) card.style.animation = "none";
        el.style.zIndex = "600";
        const k = f.from.s / (r.width / CARD_W);
        const a = el.animate(
          [{ transform: `translate(${px(f.from.x - c.x)}, ${px(f.from.y - c.y)}) rotate(${f.from.r}deg) scale(${k})` }, { transform: "translate(0px, 0px) rotate(0deg) scale(1)" }],
          { duration: m.fly, easing: m.turn },
        );
        a.onfinish = a.oncancel = () => (el.style.zIndex = "");
        continue;
      }
      const was = shelfAt.current.get(id);
      const dx = was ? was.x - (c.x - base.left) : 0;
      const dy = was ? was.y - (c.y - base.top) : 0;
      if (Math.abs(dx) > 0.5 || Math.abs(dy) > 0.5) el.animate([{ transform: `translate(${px(dx)}, ${px(dy)})` }, { transform: "translate(0px, 0px)" }], { duration: m.place, easing: m.out });
    }
    shelfAt.current = next;
    // Opened again: from its card in the row up into its place in the arc.
    const el = f && m ? cardEls.current.get(f.id) : null;
    const deck = deckEl.current;
    const i = f ? items.findIndex((it) => it.key === f.id) : -1;
    if (f && m && el && deck && i >= 0) {
      const d = deck.getBoundingClientRect();
      const to = placeOf(i);
      el.style.animation = "none";
      el.animate([{ transform: placed({ ...f.from, x: f.from.x - d.left, y: f.from.y - d.top }, to) }, { transform: placed(to, to) }], { duration: m.fly, easing: m.turn });
    }
  });
  // The cards dealt with the arc fade in with it, as one picture (one by one, the ones beneath would show through); a
  // card that comes later fades in on its own.
  const dealt = useRef<HTMLElement | null>(null);
  useLayoutEffect(() => {
    const deck = deckEl.current;
    if (!deck || dealt.current === deck) return;
    dealt.current = deck;
    for (const el of cardEls.current.values()) for (const a of el.getAnimations()) a.finish();
  });

  // ── Keys ───────────────────────────────────────────────────────────────────────
  const live = useRef({ open, close, save, unfoldD, unfoldR, foldD, bring, setFoot });
  live.current = { open, close, save, unfoldD, unfoldR, foldD, bring, setFoot };
  const state = useRef({ sheet, at, slots, items, foot, wide, emptyKey });
  state.current = { sheet, at, slots, items, foot, wide, emptyKey };
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      // A menu or a popover (the calendar, the sheet's menu) handles its own keys.
      if (e.defaultPrevented || document.querySelector("[data-floating]:not([data-goal-sheet])")) return;
      const s = state.current;
      const do_ = live.current;
      const typing = isTyping(e.target);
      const plain = !e.metaKey && !e.ctrlKey && !e.altKey;
      if (!s.wide) return;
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
      if (typing || !plain) return;
      // A focused button answers Enter and Space itself.
      const onButton = e.target instanceof HTMLElement && !!e.target.closest("button, a");
      // The arrows go along the arc, as the cards lie.
      const beside = (dir: number) => s.slots.indexOf(s.slots[s.at] + dir);
      if (e.key === "ArrowRight" && beside(1) >= 0) do_.bring(beside(1));
      else if (e.key === "ArrowLeft" && beside(-1) >= 0) do_.bring(beside(-1));
      else if (e.key === "ArrowDown" && s.items[s.at]?.goal) do_.open("d");
      else if ((e.key === "Enter" || e.key === " ") && !onButton) do_.open("r");
      else if (e.key.toLowerCase() === "n" && s.emptyKey) do_.open("r", s.items.findIndex((it) => it.key === s.emptyKey));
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
  const faceOf = (it: Item, extra?: { won?: boolean }) => {
    const g = it.goal;
    const p = progressOf(g);
    const won = extra?.won ?? (!!g && !!g.reachedAt && wash?.id !== g.id);
    return { id: g?.id ?? NEW, title: g?.title ?? "", description: g?.description ?? "", due: { due: g?.due ?? null, dueKind: g?.dueKind ?? null }, ai: ai && !!g?.ai, reachedAt: g?.reachedAt ?? null, weeks: p.weeks, inWeeks: p.inWeeks, todayKey, won, empty: !g };
  };
  const hint = !goals.length && <p className="mx-auto max-w-[340px] text-center text-footnote text-balance text-ink-3">{tr("As many goals as you need. Each one moves by small steps you tick off in Tasks.")}</p>;
  const shelfHead = (more?: ReactNode) => (
    <div className="gl-shelf-head">
      <h2 className="text-callout font-semibold text-ink">
        {tr("Reached|goals")}
        <span className="tabular ml-1.5 font-normal text-ink-3">{num(reached.length)}</span>
      </h2>
      {more}
    </div>
  );
  /** A reached goal's card, smaller, in the row under the arc. */
  const shelved = (g: Goal, scale: number, onOpen: (to: "r" | "d") => void) => {
    const it = { key: g.id, goal: g };
    const f = faceOf(it);
    return (
      <div
        key={g.id}
        id={`gl-r-${g.id}`}
        ref={(el) => {
          if (el && wide) shelfEls.current.set(g.id, el);
          else shelfEls.current.delete(g.id);
        }}
        className="gl-slot gl-shelved"
        style={{ width: CARD_W * scale, height: CARD_H * scale }}
      >
        <div className={`gl-card gl-mini${f.won ? " gl-won" : ""}${g.id === heldKey ? " hold" : ""}`} style={{ transform: `scale(${scale})` }}>
          <Face {...f} onWeeks={() => onOpen("d")} weeksLabel={tr("What was done")} weeksOpen={false} />
          <button type="button" className="gl-hit" aria-label={openTitle(g)} onClick={() => onOpen("r")} />
          {wash?.id === g.id && (
            <Wash on={wash.on}>
              <Face {...faceOf(it, { won: true })} reachedAt={g.reachedAt ?? wash.was ?? new Date().toISOString()} />
            </Wash>
          )}
        </div>
      </div>
    );
  };

  // ── Phones: the cards side by side, a row for each; a goal opens as a page ─────
  if (!wide) {
    const k = size.w ? Math.min(1, (size.w - 56) / CARD_W) : 1;
    const side = Math.max(16, Math.round((size.w - CARD_W * k) / 2));
    const pageGoal = page?.key ? (goals.find((g) => g.id === page.key) ?? null) : null;
    const openPage = (it: Item, to?: "done") => {
      setDraft(draftOf(it.goal));
      setFoot("save");
      setPage({ key: it.goal?.id ?? null, to });
    };
    return (
      <div ref={stage} className="gl pb-6">
        {size.w > 0 && (
          <Rail side={side} start={at} count={n}>
            {items.map((it) => {
              const f = faceOf(it);
              return (
                <div key={it.key} className="gl-slot" style={{ width: Math.round(CARD_W * k), height: Math.round(CARD_H * k) }}>
                  <div className={`gl-card${f.won ? " gl-won" : ""}`} style={{ transform: `scale(${k})` }}>
                    <Face {...f} onWeeks={it.goal ? () => openPage(it, "done") : undefined} weeksLabel={tr("What was done")} />
                    <button type="button" className="gl-hit" aria-label={openTitle(it.goal)} onClick={() => openPage(it)} />
                    {it.goal && wash?.id === it.goal.id && (
                      <Wash on={wash.on}>
                        <Face {...faceOf(it, { won: true })} reachedAt={it.goal.reachedAt ?? new Date().toISOString()} />
                      </Wash>
                    )}
                  </div>
                </div>
              );
            })}
          </Rail>
        )}
        {hint && <div className="px-6">{hint}</div>}
        {shelfOn && size.w > 0 && (
          <section className="gl-shelf phone" aria-label={tr("Reached|goals")}>
            {shelfHead()}
            <div className="gl-rail gl-shelf-rail">{reached.map((g) => shelved(g, SHELF_PHONE, (to) => openPage({ key: g.id, goal: g }, to === "d" ? "done" : undefined)))}</div>
          </section>
        )}
        {page && (
          <PhonePage
            title={pageGoal ? tr("Goal") : tr("New goal")}
            to={page.to}
            onClose={() => setPage(null)}
            tools={
              <GoalTools
                existing={!!pageGoal}
                reached={!!pageGoal?.reachedAt}
                onReach={() => {
                  if (!pageGoal) return;
                  keep(pageGoal);
                  setPage(null);
                  later(260, () => reach(pageGoal));
                }}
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
                  keep(pageGoal);
                  setPage(null);
                }}
                onDelete={() => {
                  if (!pageGoal) return;
                  setPage(null);
                  later(260, () => drop(pageGoal));
                }}
              />
            }
          >
            <div className={`gl-top relative px-5 pt-5 pb-3${pageGoal?.reachedAt ? " gl-won" : ""}`}>
              <Face
                {...faceOf({ key: page.key ?? NEW, goal: pageGoal })}
                title={draft.title}
                description=""
                due={{ due: draft.due, dueKind: draft.dueKind }}
                ai={ai && draft.ai}
                empty={false}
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

  // ── Computers: the arc, the goals reached under it, and the sheet ──────────────
  const fit = sheet ? fitOf(sheet.R, sheet.D, sheet.view) : null;
  const heldAt = heldKey ? Math.max(0, items.findIndex((it) => it.key === heldKey)) : 0;
  const home = sheet?.home === "shelf" ? sheet.lie : placeOf(heldAt, 1);
  const transform = !sheet
    ? undefined
    : sheet.phase === "lie"
      ? placed(sheet.lie)
      : sheet.phase === "open" && fit
        ? placed({ x: fit.x + (CARD_W / 2) * fit.s, y: fit.y + (CARD_H / 2) * fit.s, r: 0, s: fit.s })
        : placed(home);
  const minHeight = Math.max(size.h, deckTop + arcH + 56, sheet?.phase === "open" && fit ? fit.need : 0, sheet?.phase === "back" ? sheet.need : 0);
  const patch = (c: Partial<GoalDraft>) => setDraft((d) => ({ ...d, ...c }));
  const coverWon = !!sheetGoal?.reachedAt && wash?.id !== sheetGoal.id;
  const lowest = Math.min(...slots);
  const away = sheet?.home === "shelf" && sheet.phase !== "back";
  // Lying on (or folding back to) a reached goal's card: its small words are the card's size, and grow as it opens.
  const mini = sheet?.home === "shelf" && sheet.phase !== "open";

  return (
    <div
      ref={stage}
      className={`gl${sheet?.phase === "open" || sheet?.phase === "lie" ? " gl-open" : ""}${sheet?.phase === "back" ? " gl-closing" : ""}${away ? " gl-away" : ""}`}
      style={{ minHeight: size.h ? minHeight : "100%", "--gl-top": `${deckTop}px` } as CSSProperties}
      onClick={(e) => {
        // A click beside the open sheet folds it back, unless something was written and not saved. (A click in a menu
        // or the calendar reaches here too, though they are drawn elsewhere on the page: those aren't beside it.)
        const t = e.target as Node;
        if (sheet?.phase !== "open" || !stage.current?.contains(t) || sheetEl.current?.contains(t)) return;
        if (!dirty()) close(false);
      }}
    >
      {size.w > 0 && (
        <div ref={deckEl} className="gl-deck">
          <div className="gl-fan">
            {items.map((it, i) => {
              const off = slots[i] - slots[at];
              const p = placeOf(i);
              const f = faceOf(it);
              return (
                <div
                  key={it.key}
                  ref={(el) => {
                    if (el) cardEls.current.set(it.key, el);
                    else cardEls.current.delete(it.key);
                  }}
                  inert={!!sheet}
                  className={`gl-card${off === 0 ? " front" : off < 0 ? " l" : " r"}${it.key === heldKey ? " hold" : ""}${f.won ? " gl-won" : ""}`}
                  // Each card lies on the one to its left, as cards held in a hand do: every one shows its left side, where
                  // its words begin. The one in front lies on all of them.
                  style={{ transformOrigin: `${px(p.x)} ${px(p.y)}`, transform: placed(p, p), zIndex: off === 0 ? 500 : 10 + slots[i] - lowest }}
                >
                  <Face {...f} onWeeks={it.goal ? () => (off === 0 ? open("d") : bring(i)) : undefined} weeksLabel={tr("What was done")} weeksOpen={false} />
                  <button type="button" className="gl-hit" aria-label={openTitle(it.goal)} onClick={() => (off === 0 ? open("r") : bring(i))} />
                  {it.goal && wash?.id === it.goal.id && (
                    <Wash on={wash.on}>
                      <Face {...faceOf(it, { won: true })} reachedAt={it.goal.reachedAt ?? new Date().toISOString()} />
                    </Wash>
                  )}
                </div>
              );
            })}
          </div>
          {leaving && (
            <div
              key={leaving.goal.id}
              aria-hidden="true"
              className={`gl-card front leaving${leaving.goal.reachedAt ? " gl-won" : ""}${leaving.mini ? " gl-mini" : ""}`}
              style={{ transformOrigin: `${px(leaving.place.x)} ${px(leaving.place.y)}`, transform: placed(leaving.place, leaving.place), zIndex: 600 }}
            >
              <Face {...faceOf({ key: leaving.goal.id, goal: leaving.goal })} />
            </div>
          )}

          <div
            ref={sheetEl}
            role={sheet ? "dialog" : undefined}
            aria-label={sheet ? (sheetGoal?.title ?? tr("New goal")) : undefined}
            data-goal-sheet=""
            data-floating={sheet?.phase === "open" ? "" : undefined}
            className={`gl-sheet${sheet ? " live" : ""}${sheet?.phase === "open" ? " open move" : ""}${sheet?.phase === "back" ? ` back${sheet.late ? " late" : ""}` : ""}${sheet?.R ? " R" : ""}${sheet?.D ? " D" : ""}${
              sheet && !sheet.key ? " nog" : ""
            }${sheet?.still ? " still" : ""}${mini ? " mini" : ""}`}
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
                  {...faceOf({ key: sheet.key ?? NEW, goal: sheetGoal })}
                  title={draft.title}
                  description={draft.description}
                  due={{ due: draft.due, dueKind: draft.dueKind }}
                  ai={ai && draft.ai}
                  empty={false}
                  won={coverWon}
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
                        reached={!!sheetGoal?.reachedAt}
                        onReach={() => sheetGoal && reach(sheetGoal)}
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
        </div>
      )}
      {hint && !sheet && (
        <div className="absolute inset-x-6 animate-rise" style={{ top: deckTop + arcH + 36 }}>
          {hint}
        </div>
      )}
      {shelfOn && size.w > 0 && (
        <section className="gl-shelf" aria-label={tr("Reached|goals")} inert={!!sheet} style={{ paddingTop: shelfTop }}>
          <div className="gl-shelf-in" style={{ width: cols * CARD_W * SHELF + (cols - 1) * SHELF_GAP }}>
            {shelfHead(
              reached.length > cols && (
                <Button variant="plain" size="sm" className="-mr-2.5" aria-expanded={allReached} onClick={() => setAllReached((a) => !a)}>
                  {allReached ? tr("Show less") : tr("Show {n} more", { n: num(reached.length - cols) })}
                </Button>
              ),
            )}
            <div className="gl-shelf-row" style={{ gridTemplateColumns: `repeat(${cols}, ${CARD_W * SHELF}px)`, gap: `32px ${SHELF_GAP}px` }}>
              {onShelf.map((g) => shelved(g, SHELF, (to) => openShelf(g, to)))}
            </div>
          </div>
        </section>
      )}
    </div>
  );
}

/** Ink rising through a card (or draining from it): a second, reached face uncovered from the bottom up. */
function Wash({ on, children }: { on: boolean; children: ReactNode }) {
  const ref = useRef<HTMLDivElement>(null);
  const [go, setGo] = useState(false);
  useLayoutEffect(() => {
    void ref.current?.offsetWidth;
    setGo(true);
  }, []);
  return (
    <div ref={ref} aria-hidden="true" className={`gl-wash gl-won${on ? (go ? " rise" : "") : go ? " drain" : " full"}`}>
      {children}
    </div>
  );
}

/** Phones: the cards in a row that snaps, one to a screen, starting on the first (the most pressing goal). */
function Rail({ side, start, count, children }: { side: number; start: number; count: number; children: ReactNode }) {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    const slot = el?.children[start] as HTMLElement | undefined;
    if (el && slot) el.scrollLeft = slot.offsetLeft - (el.clientWidth - slot.offsetWidth) / 2;
    // Only when the row is first laid out (or a card comes or goes), not on every draw.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [count]);
  return (
    <div ref={ref} className="gl-rail" style={{ padding: `24px ${side}px 28px` }}>
      {children}
    </div>
  );
}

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
