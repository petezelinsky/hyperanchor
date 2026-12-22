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

// ── Rows that change place (FLIP) ────────────────────────────────────────────

/**
 * A task's row anywhere on the page: a list row or card, or a line in the earlier-days and left-open lists; and what
 * stands under the list and moves with it (the head of a group, a group as a whole: `data-flip` with a name of its own).
 */
const rowsOnPage = () => document.querySelectorAll<HTMLElement>("[data-task-row], [data-flip]");
/** The group a row is in, when that moves as a whole: the row goes along with it. */
const groupOf = (el: HTMLElement) => el.parentElement?.closest<HTMLElement>("[data-flip]") ?? null;
const idOf = (el: HTMLElement) => el.dataset.taskRow ?? el.dataset.flip ?? "";
const rowOf = (id: string) => document.querySelector<HTMLElement>(`[data-task-row="${id}"], [data-flip="${id}"]`);

/** When `prepareFlip` looked: where a row belongs, how far from there it still was (px), and the group it is in. */
type Place = { x: number; y: number; ox: number; oy: number; group: Place | null };

// What waits for the next render, with when it was asked for: anything that doesn't get its render within a second is
// dropped, so it can't play later, out of place.
let before: Map<string, Place> | null = null;
let beforeAt = 0;
let lead: string | null = null;
let slowly = false;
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
type Way = { anim: Animation; spring: { dx: number; dy: number; vx: number; vy: number; at: number } | null };
const ways = new WeakMap<HTMLElement, Way>();
const onTheWay = (el: HTMLElement) => {
  const way = ways.get(el);
  return way?.anim.playState === "running" ? way : null;
};
/** How far a row is from its place just now. */
function away(el: HTMLElement): [number, number] {
  const { transform } = getComputedStyle(el);
  if (transform === "none") return [0, 0];
  const { m41, m42 } = new DOMMatrix(transform);
  return [m41, m42];
}

/** How quickly rows make room for something nobody asked for this very moment (1/s), and by when they have (ms). */
const PULL = 9;
const CALM_MS = 800;
const CALM_STEPS = 40;
/** On a spring that never overshoots: `t` seconds after it was `d` away and moved at `v`, how far it is and how fast. */
function spring(d: number, v: number, t: number): [number, number] {
  const a = v + PULL * d;
  const k = Math.exp(-PULL * t);
  return [(d + a * t) * k, (v - PULL * a * t) * k];
}

/**
 * Call right before a change that moves rows: remembers where every row on screen is. `leadId` is the row that travels
 * (it lands with a little spring); the others make room. `calm`: the change comes by itself, not from the person's hand
 * (Speak: a task that comes late), so the rows set off and stop softly.
 */
export function prepareFlip(leadId?: string, calm = false) {
  before = new Map();
  beforeAt = performance.now();
  for (const el of rowsOnPage()) {
    const r = el.getBoundingClientRect();
    // (a row close to the edge of the screen may come into sight, or go out of it)
    if (!r.width || r.bottom < -window.innerHeight || r.top > 2 * window.innerHeight) continue;
    const [ox, oy] = onTheWay(el) ? away(el) : [0, 0];
    const box = groupOf(el);
    const group = (box && before.get(idOf(box))) ?? null;
    before.set(idOf(el), { x: r.left - ox - (group?.ox ?? 0), y: r.top - oy - (group?.oy ?? 0), ox, oy, group });
  }
  lead = leadId ?? null;
  slowly = calm;
}

/**
 * After `prepareFlip`: the row `to`, which the change is about to make, starts where the row `from` is now (a thing
 * offered for the day becomes a task of the day, and travels there). It is the one that leads.
 */
export function carryFlip(from: string, to: string) {
  const r = before?.get(from);
  if (!r) return;
  before!.set(to, r);
  lead = to;
}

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
    // Where each row was seen last, and how fast it moves; then where it belongs from now on.
    const rows = [...rowsOnPage()].flatMap((el) => {
      const a = was.get(idOf(el));
      if (!a) return [];
      const way = onTheWay(el);
      const [ox, oy] = way ? away(el) : [a.ox, a.oy];
      const s = way?.spring;
      const since = s ? (now - s.at) / 1000 : 0;
      return { el, a, way, ox, oy, vx: s ? spring(s.dx, s.vx, since)[1] : 0, vy: s ? spring(s.dy, s.vy, since)[1] : 0 };
    });
    for (const { el, way } of rows) {
      if (!way) continue;
      way.anim.cancel();
      el.style.zIndex = "";
    }
    const places = rows.map(({ el }) => el.getBoundingClientRect());
    // How far each group is from its place: before the change (`ox`, `oy`) and as it sets off from here (`dx`, `dy`).
    const groups = new Map<HTMLElement, { ox: number; oy: number; dx: number; dy: number }>();
    rows.forEach(({ el, a, ox, oy, vx, vy }, i) => {
      const { left, top, bottom, width } = places[i];
      const box = groupOf(el);
      const its = box ? groups.get(box) : undefined;
      const then = box && its && a.group === was.get(idOf(box)) ? its : a.group;
      const dx = a.x + ox + (then?.ox ?? 0) - left - (its?.dx ?? 0);
      const dy = a.y + oy + (then?.oy ?? 0) - top - (its?.dy ?? 0);
      groups.set(el, { ox, oy, dx, dy });
      if (!width || (Math.abs(dx) < 0.5 && Math.abs(dy) < 0.5)) return;
      // (out of sight, before and after)
      const off = dy + (its?.dy ?? 0);
      if (Math.max(bottom, bottom + off) < 0 || Math.min(top, top + off) > window.innerHeight) return;
      const isLead = idOf(el) === lead;
      if (still) {
        if (isLead) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: m.reduced });
        return;
      }
      if (isLead) el.style.zIndex = "1";
      const calm = slowly && !isLead;
      const at = (t: number) => ({ transform: `translate(${spring(dx, vx, t)[0].toFixed(2)}px, ${spring(dy, vy, t)[0].toFixed(2)}px)` });
      const anim = calm
        ? el.animate([...Array.from({ length: CALM_STEPS }, (_, i) => at(((i / CALM_STEPS) * CALM_MS) / 1000)), { transform: "none" }], { duration: CALM_MS })
        : el.animate([{ transform: `translate(${dx}px, ${dy}px)` }, { transform: "none" }], { duration: isLead ? m.move : m.base, easing: isLead ? m.spring : m.out });
      ways.set(el, { anim, spring: calm ? { dx, dy, vx, vy, at: now } : null });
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
    const h = el.offsetHeight;
    el.style.overflow = "hidden";
    el.animate([{ height: "0px", opacity: 0 }, { height: `${h}px`, opacity: 1 }], { duration: m.base, easing: m.out })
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

/**
 * A row leaves its list (deleted): it folds away (its height closes, so the rows below rise with it), then `done` runs.
 * Off screen, or without motion, `done` runs at once (after a short fade without motion).
 */
export function foldAway(id: string, done: () => void) {
  const el = rowOf(id);
  const m = motion();
  if (!el || !onScreen(el.getBoundingClientRect())) return done();
  if (reducedMotion()) {
    el.animate([{ opacity: 1 }, { opacity: 0 }], { duration: m.reduced, fill: "forwards" }).finished.catch(() => {}).then(done);
    return;
  }
  el.style.overflow = "hidden";
  el.style.pointerEvents = "none";
  el.animate([{ height: `${el.offsetHeight}px`, opacity: 1 }, { height: "0px", opacity: 0 }], { duration: m.base, easing: m.in, fill: "forwards" })
    .finished.catch(() => {})
    .then(done);
}

/**
 * A row leaves for another day that isn't on screen: it slides 24px toward that day and fades, then `done` runs (and
 * the day answers in the calendar). Without motion, or off screen, `done` runs at once.
 */
export function slideAway(id: string, later: boolean, done: () => void) {
  const el = rowOf(id);
  if (!el || reducedMotion() || !onScreen(el.getBoundingClientRect())) return done();
  const m = motion();
  el.style.pointerEvents = "none";
  el.animate([{ transform: "none", opacity: 1 }, { transform: `translateX(${later ? 24 : -24}px)`, opacity: 0 }], { duration: m.base, easing: m.in, fill: "forwards" })
    .finished.catch(() => {})
    .then(done);
}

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
 * fading (and settling a little), and is then removed. The copy is scrolled where the element was. Call from a layout
 * effect's cleanup.
 */
export function exitCopy(node: HTMLElement | null, settle: "down" | "shrink" | "fade" = "shrink") {
  if (!node || !node.isConnected || reducedMotion()) return;
  const parent = node.parentElement;
  if (!parent) return;
  const copy = copyOf(node);
  copy.inert = true;
  copy.style.pointerEvents = "none";
  copy.removeAttribute("id");
  // It isn't open any more: the page's keys work already.
  for (const el of [copy, ...copy.querySelectorAll("[data-floating]")]) el.removeAttribute("data-floating");
  parent.appendChild(copy);
  const inner = copy.querySelectorAll("*");
  node.querySelectorAll("*").forEach((el, i) => {
    if (el.scrollTop) inner[i].scrollTop = el.scrollTop;
  });
  copy
    .animate(settle === "fade" ? [{ opacity: 1 }, { opacity: 0 }] : [{ opacity: 1, transform: "none" }, { opacity: 0, transform: settle === "down" ? "translateY(6px)" : "scale(0.98)" }], {
      duration: exitMs(),
      easing: motion().in,
      fill: "forwards",
    })
    .finished.catch(() => {})
    .then(() => copy.remove());
}
