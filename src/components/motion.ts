"use client";

/**
 * How things move, from the motion tokens (design/tokens.json, as CSS variables on :root). Only transform and opacity
 * animate, with the Web Animations API, and only for what's on screen; the two exceptions are the height of a list
 * opening or closing and a deleted row folding away. With reduced motion a move becomes a short fade.
 */

type Tokens = { press: number; fast: number; base: number; move: number; data: number; reduced: number; out: string; in: string; spring: string; fold: string };

let tokens: Tokens | null = null;
export function motion(): Tokens {
  if (tokens) return tokens;
  const css = getComputedStyle(document.documentElement);
  // The built CSS may write a duration either way ("240ms" or ".24s").
  const ms = (name: string, fallback: number) => {
    const v = css.getPropertyValue(`--duration-${name}`).trim();
    const n = parseFloat(v);
    return Number.isNaN(n) ? fallback : v.endsWith("ms") ? n : n * 1000;
  };
  const ease = (name: string) => css.getPropertyValue(`--ease-${name}`).trim() || "ease";
  return (tokens = {
    press: ms("press", 100),
    fast: ms("fast", 160),
    base: ms("base", 240),
    move: ms("move", 360),
    data: ms("data", 600),
    reduced: ms("reduced", 120),
    out: ease("out"),
    in: ease("in"),
    spring: ease("spring"),
    fold: ease("fold"),
  });
}

export const reducedMotion = () => typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

/** An exit takes about 70% of the entrance, easing in. */
export const exitMs = () => Math.round(motion().fast * 0.7);

const onScreen = (r: DOMRect) => r.bottom > 0 && r.top < window.innerHeight && r.width > 0;
/** Whether anyone would see it move: it is on screen, in a tab in front (in one behind, an animation doesn't end). */
const inSight = (el: HTMLElement) => !document.hidden && onScreen(el.getBoundingClientRect());

// ── Rows that change place (FLIP) ────────────────────────────────────────────

/** What moves as one on the page: a task's row or card, a part of it, a line of what's suggested, a group that folds. */
const ROW = "[data-task-row], [data-flip]";
const rowsOnPage = () => document.querySelectorAll<HTMLElement>(ROW);
/** What a row stands in that moves as one itself (a part in its task, a task in a group): the row goes along with it. */
const boxOf = (el: HTMLElement) => el.parentElement?.closest<HTMLElement>(ROW) ?? null;
const idOf = (el: HTMLElement) => el.dataset.taskRow ?? el.dataset.flip ?? "";
const rowOf = (id: string) => document.querySelector<HTMLElement>(`[data-task-row="${id}"], [data-flip="${id}"]`);

/** Across and down, in px. */
type XY = readonly [x: number, y: number];
const ZERO: XY = [0, 0];
const plus = (a: XY, b: XY): XY => [a[0] + b[0], a[1] + b[1]];
const minus = (a: XY, b: XY): XY => [a[0] - b[0], a[1] - b[1]];

/**
 * Where a row was when `prepareFlip` looked: its place on the page; how far from there it still was by itself (`own`),
 * and with what it stood in (`all`); and that. `held`: it was in the person's hand there.
 */
type Place = { at: XY; own: XY; all: XY; box: Place | null; held?: boolean };

// What waits for the next render, with when it was asked for: anything that doesn't get its render within a second is
// dropped, so it can't play later, out of place.
let before: Map<string, Place> | null = null;
let beforeAt = 0;
let leads = new Set<string>();
let slowly = false;
let followed: string | null = null;
const unfold = new Map<string, number>();
const appear = new Map<string, number>();
const pulses = new Map<string, number>();
const arrive = new Map<string, { at: number; play: (row: HTMLElement) => void }>();
const STALE = 1000;
const fresh = (at: number) => performance.now() - at < STALE;

/**
 * A row on its way to its place: what takes it there and, when it goes calmly, the spring it is on (how far it had to go
 * and how fast it moved, in px and px a second, `at` that time). A row that has to go elsewhere meanwhile sets off from
 * where it is, at the speed it has.
 */
type Way = { anim: Animation; spring: { far: XY; speed: XY; at: number } | null };
const ways = new WeakMap<HTMLElement, Way>();
const onTheWay = (el: HTMLElement) => {
  const way = ways.get(el);
  return way?.anim.playState === "running" ? way : null;
};
/** How far a row is from its place just now. */
function away(el: HTMLElement): XY {
  const { transform } = getComputedStyle(el);
  if (transform === "none") return ZERO;
  const { m41, m42 } = new DOMMatrix(transform);
  return [m41, m42];
}

/** How quickly rows make room for something nobody asked for this very moment (1/s), and by when they have (ms). */
const PULL = 9;
const CALM_MS = 800;
const CALM_STEPS = 40;
/** On a spring that never overshoots: `t` seconds after it was `far` away and moved at `speed`, how far it is and how fast. */
function spring(far: XY, speed: XY, t: number): { far: XY; speed: XY } {
  const k = Math.exp(-PULL * t);
  const along = (d: number, v: number) => {
    const a = v + PULL * d;
    return [(d + a * t) * k, (v - PULL * a * t) * k];
  };
  const [x, vx] = along(far[0], speed[0]);
  const [y, vy] = along(far[1], speed[1]);
  return { far: [x, y], speed: [vx, vy] };
}

/**
 * Call right before a change that moves rows: remembers where every row in sight is. `lead`: the rows that travel (they
 * land with a little spring); the others make room. `calm`: the change comes by itself, not from the person's hand
 * (Speak: a task that comes late), so the rows set off and stop softly.
 */
export function prepareFlip(lead: string | readonly string[] = [], calm = false) {
  before = new Map();
  beforeAt = performance.now();
  for (const el of rowsOnPage()) {
    const r = el.getBoundingClientRect();
    // (a row close to the edge of the screen may come into sight, or go out of it)
    if (!r.width || r.bottom < -window.innerHeight || r.top > 2 * window.innerHeight) continue;
    const around = boxOf(el);
    const box = (around && before.get(idOf(around))) ?? null;
    const own = onTheWay(el) ? away(el) : ZERO;
    const all = plus(own, box?.all ?? ZERO);
    before.set(idOf(el), { at: minus([r.left, r.top], all), own, all, box });
  }
  leads = new Set([lead].flat());
  slowly = calm;
}

/**
 * After `prepareFlip`: the row `to`, which the change is about to make, starts where the row `from` is now (a thing
 * offered for the day becomes a task of the day, and travels there). It is among those that lead.
 */
export function carryFlip(from: string, to: string) {
  const place = before?.get(from);
  if (!place) return;
  before!.set(to, place);
  leads.add(to);
}

/**
 * A task let go of after a drag: its row starts from where the hand held it (`rect`), with all that is in it, and lands
 * in its place with a little spring, whether the drop changed something or it only goes back.
 */
export function leaveHand(id: string, rect: DOMRect) {
  if (!before || !fresh(beforeAt)) {
    before = new Map();
    beforeAt = performance.now();
  }
  for (const el of rowOf(id)?.querySelectorAll<HTMLElement>(ROW) ?? []) before.delete(idOf(el));
  before.set(id, { at: [rect.left, rect.top], own: ZERO, all: ZERO, box: null, held: true });
  leads = new Set([id]);
  slowly = false;
}

/** A row moved up or down with the keys: the page goes along, so it stays in view (before the rows start to move). */
export const followOnRender = (id: string) => void (followed = id);

/** A row that comes back (Undo after a delete) opens up in its place on the next render. */
export const unfoldOnRender = (id: string) => unfold.set(id, performance.now());

/** A row that arrives from off screen (Undo after a move to another day) fades in on the next render. */
export const appearOnRender = (id: string) => appear.set(id, performance.now());

/** A row that comes in a way of its own (Speak: voice/arrival.ts): `play` runs with it on the next render that has it. */
export const arriveOnRender = (id: string, play: (row: HTMLElement) => void) => arrive.set(id, { at: performance.now(), play });

/** A day in the calendar answers with its dot on the next render: a task just moved there. */
export const pulseDayOnRender = (date: string) => pulses.set(date, performance.now());

/** After React has changed the page (a layout effect): moves each row from where it was to where it is. */
export function playFlip() {
  const m = motion();
  const still = reducedMotion();
  if (before && !fresh(beforeAt)) before = null;
  if (before) {
    const was = before;
    before = null;
    const now = performance.now();
    // How far from its place each row is by now, and how fast it moves; then all of them stand in their new places, and
    // are measured there before any sets off.
    const rows = [...rowsOnPage()].map((el) => {
      const way = onTheWay(el);
      const s = way?.spring;
      return { el, way, own: way && away(el), speed: s ? spring(s.far, s.speed, (now - s.at) / 1000).speed : ZERO };
    });
    for (const { el, way } of rows) {
      if (!way) continue;
      way.anim.cancel();
      el.style.zIndex = "";
    }
    if (followed) rowOf(followed)?.scrollIntoView({ block: "nearest" });
    followed = null;
    const places = rows.map(({ el }) => el.getBoundingClientRect());
    // How far each row was from its place in all, and how far from the new one it sets off: what stands in it goes along,
    // and makes only the rest of the way itself.
    const offs = new Map<HTMLElement, { was: XY; now: XY }>();
    rows.forEach(({ el, own, speed }, i) => {
      const id = idOf(el);
      const around = boxOf(el);
      const its = around && offs.get(around);
      const a = was.get(id);
      if (!a) return void (its && offs.set(el, its));
      const { left, top, bottom, width } = places[i];
      const carried = its && a.box === was.get(idOf(around)) ? its.was : (a.box?.all ?? ZERO);
      const off = a.held ? ZERO : plus(own ?? a.own, carried);
      const from = minus(plus(a.at, off), [left, top]);
      offs.set(el, { was: off, now: from });
      const far = minus(from, its?.now ?? ZERO);
      if (!width || (Math.abs(far[0]) < 0.5 && Math.abs(far[1]) < 0.5)) return;
      // (out of sight, before and after)
      if (Math.max(bottom, bottom + from[1]) < 0 || Math.min(top, top + from[1]) > window.innerHeight) return;
      const isLead = leads.has(id);
      if (still) {
        if (isLead) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: m.reduced });
        return;
      }
      if (isLead) el.style.zIndex = "2";
      const calm = slowly && !isLead;
      const at = ([x, y]: XY) => ({ transform: `translate(${x.toFixed(2)}px, ${y.toFixed(2)}px)` });
      const steps = calm ? Array.from({ length: CALM_STEPS }, (_, n) => at(spring(far, speed, ((n / CALM_STEPS) * CALM_MS) / 1000).far)) : [at(far)];
      const anim = el.animate([...steps, { transform: "none" }], calm ? { duration: CALM_MS } : { duration: isLead ? m.move : m.base, easing: isLead ? m.spring : m.out });
      ways.set(el, { anim, spring: calm ? { far, speed, at: now } : null });
      if (isLead) anim.finished.then(() => (el.style.zIndex = "")).catch(() => {});
    });
  }
  for (const [id, at] of unfold) {
    const el = rowOf(id);
    if (!el || !fresh(at)) {
      if (!fresh(at)) unfold.delete(id);
      continue;
    }
    unfold.delete(id);
    if (still) {
      el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: m.reduced });
      continue;
    }
    const { shut, full } = foldFrames(el);
    el.style.overflow = "hidden";
    el.animate([shut, full], { duration: m.base, easing: m.out })
      .finished.catch(() => {})
      .then(() => (el.style.overflow = ""));
  }
  for (const [id, at] of appear) {
    const el = rowOf(id);
    if (!el && fresh(at)) continue;
    appear.delete(id);
    if (el) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: still ? m.reduced : m.fast, easing: m.out });
  }
  for (const [id, { at, play }] of arrive) {
    const el = rowOf(id);
    if (!el && fresh(at)) continue;
    arrive.delete(id);
    if (!el) continue;
    if (still) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: m.reduced });
    else if (onScreen(el.getBoundingClientRect())) play(el);
  }
  for (const [date, at] of pulses) {
    pulses.delete(date);
    if (fresh(at)) pulseDay(date);
  }
}

/** The day's dot in the calendar (and in the phone's week strip) answers: something just arrived there. */
export function pulseDay(date: string) {
  if (reducedMotion()) return;
  const m = motion();
  for (const dot of document.querySelectorAll<HTMLElement>(`[data-day-dot="${date}"]`)) {
    if (!onScreen(dot.getBoundingClientRect())) continue;
    // A dot doubles; a day's number (the calendar has no dots) swells a little.
    const peak = dot.offsetWidth > 12 ? "scale(1.16)" : "scale(2)";
    dot.animate([{ transform: "scale(1)" }, { transform: peak }, { transform: "scale(1)" }], { duration: m.move, easing: m.out });
  }
}

/** A picture of an element, to move about or to leave with: nothing in it plays its entrance again. */
function copyOf(node: HTMLElement) {
  const copy = node.cloneNode(true) as HTMLElement;
  copy.setAttribute("aria-hidden", "true");
  for (const el of [copy, ...copy.querySelectorAll<HTMLElement>("*")]) el.style.animation = "none";
  return copy;
}

/**
 * A task dropped on a day in the calendar: the card that followed the pointer shrinks into a dot and flies into that
 * day, which answers when it lands.
 */
export function flyIntoDay(card: HTMLElement | null, date: string) {
  const day = document.querySelector<HTMLElement>(`[data-drop-zone="calendar"][data-drop-date="${date}"]`);
  if (!card || !day || reducedMotion()) return;
  const m = motion();
  const from = card.getBoundingClientRect();
  const to = day.getBoundingClientRect();
  const copy = copyOf(card);
  copy.style.transformOrigin = "center";
  document.body.appendChild(copy);
  const at = (x: number, y: number, s: number) => `translate(${x}px, ${y}px) scale(${s})`;
  copy
    .animate(
      [
        { transform: at(from.left, from.top, 1), opacity: 1 },
        { transform: at(to.left + to.width / 2 - from.width / 2, to.top + to.height / 2 - from.height / 2, 0.08), opacity: 0.3 },
      ],
      { duration: m.fast + m.move, easing: m.in, fill: "forwards" },
    )
    .finished.catch(() => {})
    .then(() => {
      copy.remove();
      pulseDay(date);
    });
}

/** A row folded to nothing and at its full size: its height, its own padding, and the gap its list keeps beside it. */
function foldFrames(el: HTMLElement): { shut: Keyframe; full: Keyframe } {
  const { paddingTop, paddingBottom, marginBottom } = getComputedStyle(el);
  const list = el.parentElement;
  const gap = list && list.childElementCount > 1 ? parseFloat(getComputedStyle(list).rowGap) || 0 : 0;
  return {
    shut: { height: "0px", paddingTop: "0px", paddingBottom: "0px", marginBottom: `${-gap}px`, opacity: 0 },
    full: { height: `${el.offsetHeight}px`, paddingTop, paddingBottom, marginBottom, opacity: 1 },
  };
}

/**
 * A row leaves its list (deleted): it folds away (its height closes, so the rows below rise with it), then `done` runs.
 * Out of sight `done` runs at once; without motion, after a short fade.
 */
export function foldAway(id: string, done: () => void) {
  const el = rowOf(id);
  const m = motion();
  if (!el || !inSight(el)) return done();
  el.style.pointerEvents = "none";
  if (reducedMotion()) {
    el.animate([{ opacity: 1 }, { opacity: 0 }], { duration: m.reduced, fill: "forwards" }).finished.catch(() => {}).then(done);
    return;
  }
  const { shut, full } = foldFrames(el);
  el.style.overflow = "hidden";
  el.animate([full, shut], { duration: m.base, easing: m.in, fill: "forwards" })
    .finished.catch(() => {})
    .then(done);
}

/**
 * A row leaves for another day that isn't on screen: it slides 24px toward that day and fades, then `done` runs (and
 * the day answers in the calendar). Without motion, or out of sight, `done` runs at once.
 */
export function slideAway(id: string, later: boolean, done: () => void) {
  const el = rowOf(id);
  if (!el || reducedMotion() || !inSight(el)) return done();
  const m = motion();
  el.style.pointerEvents = "none";
  el.animate([{ transform: "none", opacity: 1 }, { transform: `translateX(${later ? 24 : -24}px)`, opacity: 0 }], { duration: m.base, easing: m.in, fill: "forwards" })
    .finished.catch(() => {})
    .then(done);
}

/** Whether a row is folding or sliding away: it is out of reach already, for the pointer and for the keys. */
export const isLeaving = (el: HTMLElement) => el.style.pointerEvents === "none";

/** Calls off a row's fold or slide (Undo arrived while it was leaving): it's back as it was. */
export function cancelLeaving(id: string) {
  const el = rowOf(id);
  if (!el) return;
  for (const a of el.getAnimations()) a.cancel();
  el.style.overflow = "";
  el.style.pointerEvents = "";
}

// ── Exits ────────────────────────────────────────────────────────────────────

/**
 * Lets an element that React is about to remove leave gently: a copy stays in its place for the length of an exit,
 * fading (and settling a little), and is then removed. The copy is scrolled where the element was. `sheet`: the element
 * is the shade over the page, and the sheet on it goes down off the screen, from wherever a finger has pulled it. Call
 * from a layout effect's cleanup.
 */
export function exitCopy(node: HTMLElement | null, settle: "down" | "shrink" | "fade" | "sheet" = "shrink") {
  if (!node || !node.isConnected || reducedMotion()) return;
  const parent = node.parentElement;
  if (!parent) return;
  const copy = copyOf(node);
  copy.inert = true;
  copy.style.pointerEvents = "none";
  // Only a picture of it: nothing on the page takes it for the panel itself, and the page's keys work already.
  for (const name of ["id", "role"]) copy.removeAttribute(name);
  for (const el of [copy, ...copy.querySelectorAll("[data-floating]")]) for (const name of ["data-floating", "aria-modal"]) el.removeAttribute(name);
  parent.appendChild(copy);
  const inner = copy.querySelectorAll("*");
  node.querySelectorAll("*").forEach((el, i) => {
    if (el.scrollTop) inner[i].scrollTop = el.scrollTop;
  });
  if (settle === "sheet") {
    const [was, panel] = [node.firstElementChild, copy.firstElementChild];
    const how = { duration: motion().base, easing: motion().fold, fill: "forwards" } as const;
    if (was && panel) panel.animate([{ transform: getComputedStyle(was).transform }, { transform: "translateY(calc(100% + 48px))" }], how);
    copy
      .animate([{ backgroundColor: getComputedStyle(node).backgroundColor }, { backgroundColor: "transparent" }], how)
      .finished.catch(() => {})
      .then(() => copy.remove());
    return;
  }
  copy
    .animate(settle === "fade" ? [{ opacity: 1 }, { opacity: 0 }] : [{ opacity: 1, transform: "none" }, { opacity: 0, transform: settle === "down" ? "translateY(6px)" : "scale(0.98)" }], {
      duration: exitMs(),
      easing: motion().in,
      fill: "forwards",
    })
    .finished.catch(() => {})
    .then(() => copy.remove());
}
