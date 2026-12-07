"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode, type RefObject } from "react";
import { parseYmd, startOfWeek, ymd } from "@/lib/dates";
import { goalProgress, type GoalProgress } from "@/lib/goals";
import { tr, trn } from "@/lib/i18n";
import type { Goal, GoalStep, Task } from "@/lib/types";
import { ChevronDown } from "../icons";
import { reducedMotion } from "../motion";
import { Button, Menu } from "../ui";
import { Face } from "./Face";
import { DetailsPage, GoalFoot, GoalTools, HistoryPage, NextPage } from "./pages";
import type { GoalChange, GoalDraft, LoadError, Planning } from "./useGoals";

const CARD_W = 300;
const CARD_H = 424;
/** The open sheet is scaled to fit the window, but never smaller than this: past it the page scrolls instead. */
const MIN_SCALE = 0.85;
/** Narrower than this (and on phones), a goal opens as a page of its own instead of unfolding. */
const WIDE = 560;
/** How many reached goals stay in the deck (the latest); earlier ones are a click away. */
const REACHED_SHOWN = 3;
const NEW = "new";

type Item = { key: string; goal: Goal | null };

/**
 * The open sheet. `key`: the goal it shows (null: a new one). `R`, `D`: which halves are unfolded. It first lies on
 * its card (`lie`), then moves to the middle and unfolds (`open`), and folds back onto the card (`back`). The corner
 * page hangs on the bottom edge (`hx`) or the right one (`hy`): whichever was unfolded last. `still`: one frame without
 * motion, in which the sheet is laid on its card or the corner page changes edges.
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
  lieX: number;
  lieS: number;
  /** The room the sheet needed when it began to fold back (the page keeps it until the sheet is home). */
  need: number;
};

const PERSP = { r: "300px 212px", d: "150px 424px", both: "300px 424px" };
const blank: GoalDraft = { title: "", description: "", due: null, dueKind: null, ai: false };
const draftOf = (g: Goal | null): GoalDraft => (g ? { title: g.title, description: g.description, due: g.due, dueKind: g.dueKind, ai: g.ai } : blank);
const isTyping = (t: EventTarget | null) => t instanceof HTMLElement && (t.tagName === "INPUT" || t.tagName === "TEXTAREA" || t.isContentEditable);

/**
 * Goals: as many as a person needs, each a card, and after the last one an empty card to write the next one on. The
 * cards lie spread out, the chosen one in front; a click opens it as a sheet that unfolds to the right (its details),
 * downward (what was done) or both ways (with what is next in the corner). On a phone the cards sit side by side and a
 * goal opens as a page.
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
  const sheetEl = useRef<HTMLDivElement>(null);
  const titleEl = useRef<HTMLTextAreaElement>(null);
  const notesEl = useRef<HTMLTextAreaElement>(null);
  const cardEls = useRef(new Map<string, HTMLElement>());
  const timers = useRef<ReturnType<typeof setTimeout>[]>([]);
  const busy = useRef(false);

  const [size, setSize] = useState({ w: 0, h: 0, desk: true });
  const [front, setFront] = useState(-1);
  const [sheet, setSheet] = useState<Sheet | null>(null);
  const queued = useRef<Sheet | null>(null);
  const [draft, setDraft] = useState<GoalDraft>(blank);
  const [foot, setFoot] = useState<"save" | "delete">("save");
  // A goal being marked reached (ink rises through its card) or opened again (it drains).
  const [wash, setWash] = useState<{ id: string; on: boolean } | null>(null);
  // A deleted goal's card, dropping out of the deck.
  const [leaving, setLeaving] = useState<{ goal: Goal; x: number } | null>(null);
  // An earlier reached goal asked back into the deck.
  const [pinned, setPinned] = useState<string | null>(null);
  const [older, setOlder] = useState<{ rect: DOMRect; trigger: HTMLElement } | null>(null);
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
  // While ink rises (or drains), the deck stays as it was; it makes room when the card is done.
  const isReached = (g: Goal) => (wash?.id === g.id ? !wash.on : !!g.reachedAt);
  const active = goals.filter((g) => !isReached(g));
  const reached = goals.filter(isReached).sort((a, b) => ((a.reachedAt ?? "") < (b.reachedAt ?? "") ? -1 : 1));
  const latest = reached.slice(-REACHED_SHOWN);
  const pin = pinned && !latest.some((g) => g.id === pinned) ? reached.find((g) => g.id === pinned) : undefined;
  const kept = pin ? [pin, ...latest.slice(1)] : latest;
  const earlier = reached.filter((g) => !kept.includes(g));
  const items: Item[] = [
    ...goals.filter((g) => active.includes(g) || kept.includes(g)).map((g) => ({ key: g.id, goal: g })),
    // After the last goal, always, an empty card for the next one: a fresh one after each goal made or deleted (it
    // appears in its place, it doesn't slide there).
    { key: `${NEW}-${goals.length}`, goal: null },
  ];
  const n = items.length;
  const at = front < 0 ? Math.floor((n - 1) / 2) : Math.min(front, n - 1);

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

  /**
   * Where a card lies when n are spread out: evenly around the middle, the outer ones tilted and a little lower. With
   * many cards they lie closer together, and the tilt and the drop stop growing past the third card out, so the deck
   * stays a fan and doesn't curl.
   */
  const spread = (count: number, i: number) => {
    const step = count > 1 ? Math.min(184, (size.w - 360) / (count - 1)) : 0;
    const k = i - (count - 1) / 2;
    const out = Math.sign(k) * Math.min(Math.abs(k), 3);
    return { x: Math.round(k * step), y: Math.round(18 + Math.abs(out) * 8), r: out * 3 };
  };
  const deckTop = Math.max(24, Math.round((size.h - CARD_H) / 2 - 10));
  /** Where the open sheet lies (from the deck's corner), how large, and how much room it needs. */
  const fitOf = (R: boolean, D: boolean) => {
    const w = R ? CARD_W * 2 : CARD_W;
    const h = D ? CARD_H * 2 : CARD_H;
    const s = Math.max(MIN_SCALE, Math.min(1, (size.w - 32) / w, (size.h - 32) / h));
    const top = Math.max(16, Math.round((size.h - h * s) / 2));
    return { s, x: Math.round(CARD_W / 2 - (w * s) / 2), y: top - deckTop, need: Math.round(top + h * s + 16) };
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

  const open = (dir: "r" | "d", index = at) => {
    if (sheet || busy.current || !wide) return;
    const it = items[index];
    if (!it) return;
    const way = dir === "d" && !it.goal ? "r" : dir;
    setDraft(draftOf(it.goal));
    setFoot("save");
    // It lies exactly on the card (pressed a little, as the card is under the pointer), then moves and unfolds.
    const el = cardEls.current.get(it.key);
    const pressed = el ? parseFloat(getComputedStyle(el).scale) || 1 : 1;
    const p = spread(n, index);
    const lying: Sheet = {
      key: it.goal?.id ?? null,
      R: false,
      D: false,
      phase: "lie",
      hinge: way === "r" ? "hx" : "hy",
      still: true,
      late: false,
      persp: way === "r" ? PERSP.r : PERSP.d,
      lieX: p.x + (CARD_W / 2) * (1 - pressed),
      lieS: pressed,
      need: 0,
    };
    stageTo(lying, { ...lying, phase: "open", still: false, R: way === "r", D: way === "d" });
    if (way === "r") focusLater(it.goal ? "notes" : "title");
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
    const folding: Sheet = { ...sheet, key, R: false, D: false, phase: "back", late: both, hinge: both ? "hx" : sheet.hinge, still: false, need: fitOf(sheet.R, sheet.D).need };
    if (both && sheet.hinge !== "hx") stageTo({ ...sheet, key, hinge: "hx", still: true }, folding);
    else setSheet(folding);
    if (both) later(120, () => setSheet((s) => (s && s.phase === "back" ? { ...s, persp: PERSP.r } : s)));
    scroller.current?.scrollTo({ top: 0, behavior: reducedMotion() ? "auto" : "smooth" });
    later(both ? 660 : 540, () => {
      setSheet(null);
      busy.current = false;
      // Focus goes back to the card, for whoever came by keyboard.
      if (document.activeElement === document.body) cardEls.current.get(key ?? emptyKey ?? "")?.querySelector<HTMLElement>(".gl-hit")?.focus({ preventScroll: true });
      after?.(key);
    });
  };
  const save = () => {
    if (!draft.title.trim()) return titleEl.current?.focus({ preventScroll: true });
    close(true);
  };
  /** Reached: once the sheet is back, ink rises through the card; then the deck makes room for an empty one. */
  const reach = (g: Goal) => {
    const on = !g.reachedAt;
    const run = () => {
      setWash({ id: g.id, on });
      onUpdate(g.id, { reached: on });
      later(on ? 1080 : 820, () => setWash(null));
    };
    if (sheet) close(true, run);
    else run();
  };
  /** Deleted: the sheet folds back, the card drops out, the deck closes up behind it. */
  const drop = (g: Goal) => {
    const run = () => {
      const i = items.findIndex((it) => it.key === g.id);
      setLeaving({ goal: g, x: spread(n, Math.max(0, i)).x });
      onRemove(g.id);
      setFront((f) => Math.max(0, Math.min(f < 0 ? at : f, n - 2)));
      later(360, () => setLeaving(null));
    };
    if (sheet) close(false, run);
    else run();
  };
  const bring = (i: number) => {
    if (sheet || busy.current || i === at || i < 0 || i >= n) return;
    setFront(i);
  };

  // The card of the goal on the sheet is the one in front (a new goal's card too, once it exists).
  useEffect(() => {
    if (!heldKey) return;
    const i = items.findIndex((it) => it.key === heldKey);
    if (i >= 0 && i !== at) setFront(i);
  });
  // Asked for from Tasks: that goal comes to the front (an earlier reached one comes back into the deck for it).
  useEffect(() => {
    if (!focus || !ready) return;
    const i = items.findIndex((it) => it.key === focus);
    if (i >= 0) {
      if (!sheet && !busy.current) setFront(i);
      onFocused();
    } else if (goals.some((g) => g.id === focus)) setPinned(focus);
    else onFocused();
  });

  // ── Keys ───────────────────────────────────────────────────────────────────────
  const live = useRef({ open, close, save, unfoldD, unfoldR, foldD, bring, setFoot });
  live.current = { open, close, save, unfoldD, unfoldR, foldD, bring, setFoot };
  const state = useRef({ sheet, at, n, items, foot, wide, emptyKey });
  state.current = { sheet, at, n, items, foot, wide, emptyKey };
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
      if (e.key === "ArrowRight" && s.at < s.n - 1) do_.bring(s.at + 1);
      else if (e.key === "ArrowLeft" && s.at > 0) do_.bring(s.at - 1);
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
  const olderLink = earlier.length > 0 && (
    <button
      type="button"
      onClick={(e) => {
        const el = e.currentTarget;
        setOlder((o) => (o ? null : { rect: el.getBoundingClientRect(), trigger: el }));
      }}
      aria-haspopup="menu"
      aria-expanded={!!older}
      className="tap relative mx-auto flex items-center gap-1 text-caption font-medium text-ink-2 transition-colors duration-(--duration-fast) hover:text-ink"
    >
      {trn(earlier.length, "{n} more reached", "{n} more reached")}
      <ChevronDown size={12} />
    </button>
  );
  const olderMenu = older && (
    <Menu
      anchor={older.rect}
      trigger={older.trigger}
      label={tr("Reached")}
      className="max-w-[280px] min-w-[200px]"
      onClose={() => setOlder(null)}
      entries={[...earlier].reverse().map((g) => ({ label: g.title.length > 34 ? `${g.title.slice(0, 33)}…` : g.title, onSelect: () => setPinned(g.id) }))}
    />
  );

  // ── Phones: the cards side by side; a goal opens as a page ─────────────────────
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
        <div className="flex flex-col gap-3 px-6">
          {hint}
          {olderLink}
        </div>
        {olderMenu}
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

  // ── Computers: the deck and the sheet ──────────────────────────────────────────
  const fit = sheet ? fitOf(sheet.R, sheet.D) : null;
  const heldAt = heldKey ? Math.max(0, items.findIndex((it) => it.key === heldKey)) : 0;
  const transform = !sheet
    ? undefined
    : sheet.phase === "lie"
      ? `translate(${sheet.lieX.toFixed(2)}px, 0px) scale(${sheet.lieS})`
      : sheet.phase === "open" && fit
        ? `translate(${fit.x}px, ${fit.y}px) scale(${fit.s})`
        : `translate(${spread(n, heldAt).x}px, 0px)`;
  const minHeight = Math.max(size.h, deckTop + CARD_H + 56, sheet?.phase === "open" && fit ? fit.need : 0, sheet?.phase === "back" ? sheet.need : 0);
  const patch = (c: Partial<GoalDraft>) => setDraft((d) => ({ ...d, ...c }));
  const coverWon = !!sheetGoal?.reachedAt && wash?.id !== sheetGoal.id;

  return (
    <div
      ref={stage}
      className={`gl${sheet?.phase === "open" || sheet?.phase === "lie" ? " gl-open" : ""}${sheet?.phase === "back" ? " gl-closing" : ""}`}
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
        <div className="gl-deck">
          {items.map((it, i) => {
            const off = i - at;
            const p = spread(n, i);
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
                style={{
                  transform: off === 0 ? `translate(${p.x}px, 0px) rotate(0deg) scale(1)` : `translate(${p.x}px, ${p.y}px) rotate(${p.r}deg) scale(0.9)`,
                  zIndex: off === 0 ? 50 : 40 - Math.abs(off) * 2 - (off > 0 ? 1 : 0),
                }}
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
          {leaving && (
            <div key={leaving.goal.id} aria-hidden="true" className={`gl-card front leaving${leaving.goal.reachedAt ? " gl-won" : ""}`} style={{ transform: `translate(${leaving.x}px, 0px) rotate(0deg) scale(1)`, zIndex: 60 }}>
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
            }${sheet?.still ? " still" : ""}`}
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
      {(hint || olderLink) && !sheet && (
        <div className="absolute inset-x-6 flex animate-rise flex-col gap-3" style={{ top: deckTop + CARD_H + 44 }}>
          {hint}
          {olderLink}
        </div>
      )}
      {olderMenu}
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

/** Phones: the cards in a row that snaps, one to a screen, starting on the middle one. */
function Rail({ side, start, count, children }: { side: number; start: number; count: number; children: ReactNode }) {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    const slot = el?.children[start] as HTMLElement | undefined;
    if (el && slot) el.scrollLeft = slot.offsetLeft - (el.clientWidth - slot.offsetWidth) / 2;
    // Only when the deck is first laid out (or a card comes or goes), not on every draw.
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
