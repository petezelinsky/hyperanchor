/*
 * The map's moving parts: the canvas at the page's size and sharpness, the view (how much time to a screen, and where),
 * the pointer, the wheel, two fingers and the keys. Nothing on the map moves by itself: a view changes at once, and the
 * map is painted again only when something changed, at most once a frame. It tells the page only what the page shows:
 * the card beside what is pointed at, what to open, the days in view and the scale.
 */
import { draw, hit, sameMark, type Mark, type Palette, type Rect, type Seen } from "./draw";
import { fitFor, frameOf, geoFor, hold, put, type Frame, type Geo, type Scale, type Sel, type View } from "./geometry";
import type { World } from "./world";

/** A card beside what is pointed at: its top, and the side of `x` it stands on. */
export type Card = { mark: Mark; x: number; y: number; side: "left" | "right" };
/** The days in view (`a` to `b`), and whether the map can go further back or on. */
export type Span = { a: number; b: number; start: boolean; end: boolean };

/** What lies over the map, read as it is painted: the next step, the zoom, and the panel or the sheet (while open). */
export type Parts = { chip: HTMLElement | null; zoom: HTMLElement | null; panel: HTMLElement | null };

export type Callbacks = {
  card: (c: Card | null) => void;
  /** A click (or a tap) on a goal, a step, an obstacle or a week: what opens, and the row of it to show. */
  open: (sel: Sel, row: string | null) => void;
  /** A click on the map off everything: what is open closes. */
  close: () => void;
  span: (s: Span) => void;
  /** The person zoomed away from the scale the map was at (null), or the map went back to one. */
  scale: (s: Scale | null) => void;
  /** The map has the keyboard, and the person is using it: it shows its focus ring. */
  kb: (on: boolean) => void;
  /** ← and →: from goal to goal (or week to week). */
  step: (dir: -1 | 1) => void;
  escape: () => void;
};

const CARD_W = 290;
/** On a phone the map's foot is under the next step: today's line stands this far over its top. */
const OVER_CHIP = 42;

export class MapEngine {
  private W: World;
  private cv: HTMLCanvasElement;
  private youEl: HTMLElement | null;
  private parts: () => Parts;
  private cb: Callbacks;
  private phone: boolean;
  private scale: Scale | null;
  private view: View | null = null;
  /** The view before something opened: closing goes back to it, unless the person moved the map since. */
  private back: View | null = null;
  /** The person moved or zoomed the map themselves: a new size or new data keeps what they look at. */
  private touched = false;
  private vw = 0;
  private vh = 0;
  private dpr = 2;
  private pal: Palette | null = null;
  private font = "system-ui, sans-serif";
  private seen: Seen | null = null;
  private hover: Mark | null = null;
  /** A goal the keyboard is on (its button in the list for screen readers): shown as if pointed at. */
  private pointed: Mark | null = null;
  private sel: Sel | null = null;
  private raf = 0;
  private drag: { x: number; y: number; t0: number; moved: boolean } | null = null;
  private pts = new Map<number, { x: number; y: number }>();
  private pinch: { d0: number; z0: number; t: number } | null = null;
  private quietFocus = false;
  private said = "";
  private cur = "";
  private alive = true;
  private off: (() => void)[] = [];

  constructor(els: { canvas: HTMLCanvasElement; you: HTMLElement | null; parts: () => Parts }, W: World, scale: Scale | null, phone: boolean, cb: Callbacks) {
    this.cv = els.canvas;
    this.youEl = els.you;
    this.parts = els.parts;
    this.W = W;
    this.scale = scale;
    this.phone = phone;
    this.cb = cb;
    const cv = this.cv;
    const on = <K extends keyof HTMLElementEventMap>(k: K, f: (e: HTMLElementEventMap[K]) => void, o?: AddEventListenerOptions) => {
      cv.addEventListener(k, f, o);
      this.off.push(() => cv.removeEventListener(k, f, o));
    };
    on("pointerdown", (e) => this.down(e));
    on("pointermove", (e) => this.move(e));
    on("pointerup", (e) => this.up(e, false));
    on("pointercancel", (e) => this.up(e, true));
    on("pointerleave", (e) => {
      if (e.pointerType !== "touch" && !this.drag && !this.pinch) this.setHover(null);
    });
    on("wheel", (e) => this.wheel(e), { passive: false });
    on("dblclick", (e) => this.twice(e));
    on("keydown", (e) => this.key(e));
    on("focus", () => this.cb.kb(!this.quietFocus && !this.pts.size));
    on("blur", () => this.cb.kb(false));

    const repaint = () => {
      this.readLook();
      this.paint();
    };
    // The theme is the page's: a new one (or the system's, when the page follows it) paints the map again.
    const mo = new MutationObserver(repaint);
    mo.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "data-accent", "class", "style"] });
    const scheme = window.matchMedia("(prefers-color-scheme: dark)");
    scheme.addEventListener("change", repaint);
    const ro = new ResizeObserver(() => this.sync());
    ro.observe(cv);
    const shown = () => {
      if (!document.hidden) this.paint();
    };
    document.addEventListener("visibilitychange", shown);
    this.off.push(
      () => mo.disconnect(),
      () => scheme.removeEventListener("change", repaint),
      () => ro.disconnect(),
      () => document.removeEventListener("visibilitychange", shown),
    );
    void document.fonts?.ready.then(() => {
      if (this.alive) repaint();
    });
    this.readLook();
    this.sync();
  }

  destroy() {
    this.alive = false;
    for (const f of this.off) f();
    this.off = [];
    cancelAnimationFrame(this.raf);
  }

  // ── what the page tells the map

  /** The words on the map changed language: the same map, said again. */
  repaint() {
    this.paint();
  }

  setWorld(W: World) {
    if (W === this.W) return;
    this.W = W;
    if (this.view) this.view = !this.touched && !this.sel && this.scale ? frameOf(W, this.frame(), this.scale) : hold(W, this.frame(), this.view);
    this.drawNow();
    this.recard();
  }

  /** A phone's map or a computer's: the window got narrower or wider. */
  setPhone(phone: boolean) {
    if (phone === this.phone) return;
    this.phone = phone;
    this.hover = null;
    this.pointed = null;
    this.cb.card(null);
    this.reframe();
  }

  /**
   * Something opened (or closed). The map makes room for it, so a goal's whole lane is in sight beside the panel (on
   * a phone, over the sheet); closing goes back to where the map was.
   */
  setSel(sel: Sel | null) {
    const was = this.sel;
    this.sel = sel;
    if (sel) this.setHover(null);
    if (!this.view) return;
    if (sel) {
      if (!was) this.back = this.view;
      const fit = fitFor(this.W, this.frame(), this.view, sel);
      if (fit) this.view = fit;
    } else if (was && this.back) {
      this.view = hold(this.W, this.frame(), this.back);
      this.back = null;
    }
    // Painted at once: the panel comes (or goes) in this same frame.
    this.drawNow();
  }

  /** A scale picked (or picked again): its own view, around today. */
  setScale(s: Scale) {
    this.scale = s;
    this.reframe();
  }

  /** Back to today, at the scale the map is at (the year, after a zoom of the person's own). */
  today() {
    if (!this.scale) {
      this.scale = "year";
      this.cb.scale("year");
    }
    this.reframe();
  }

  /** Earlier or later, most of a screen (the bar's arrows). */
  shift(dir: -1 | 1) {
    const v = this.view;
    if (!v) return;
    const f = this.frame();
    this.moved(hold(this.W, f, { z: v.z, t0: v.t0 + (dir * 0.7 * (f.span - f.lo)) / v.z }));
  }

  /**
   * A goal the keyboard is on (in the list for screen readers): it shows as if the pointer were on it, its card
   * included, and the map moves to it when it is out of sight. Null: the keyboard left it.
   */
  point(id: string | null) {
    const v = this.view;
    const line = id ? this.W.by.get(id) : undefined;
    this.pointed = null;
    if (v && line) {
      const f = this.frame();
      const t = line.kind === "goal" ? line.end : line.n + 0.5;
      const u = (t - v.t0) * v.z;
      if (u < f.lo + 40 || u > f.span - 60) this.view = hold(this.W, f, { z: v.z, t0: t - (f.lo + (f.span - f.lo) * 0.55) / v.z });
      this.drawNow();
      const r = this.seen?.rings.find((x) => x.g === id);
      if (r) this.pointed = { kind: r.reached ? "reached" : "goal", g: r.g, at: "ring", u: r.u, w: r.w };
    }
    this.paint();
    this.recard();
  }

  // ── views

  /** The part of the canvas the map is seen in: on a phone, over the next step or the sheet. */
  private frame(): Frame {
    if (!this.phone) return { lo: 0, span: this.vh, phone: false };
    const { chip, panel } = this.parts();
    const lo = this.sel && panel ? this.vh - panel.offsetTop : chip ? this.vh - chip.offsetTop + OVER_CHIP : 0;
    return { lo: Math.max(0, Math.min(lo, this.vh - 120)), span: this.vh - 10, phone: true };
  }
  /** The width the map has: on a computer, the panel takes the right of it. */
  private free() {
    const { panel } = this.parts();
    return this.vw - (!this.phone && this.sel && panel ? panel.offsetWidth : 0);
  }
  private geo(): Geo {
    return geoFor(this.vw, this.vh, this.free(), this.phone);
  }
  private reframe() {
    if (!this.vw) return;
    this.touched = false;
    this.back = null;
    this.setHover(null);
    this.view = frameOf(this.W, this.frame(), this.scale ?? "year");
    if (this.sel) this.view = fitFor(this.W, this.frame(), this.view, this.sel) ?? this.view;
    this.paint();
  }
  /** The person moved the map: it stays where they put it. */
  private moved(v: View) {
    this.view = v;
    this.touched = true;
    this.back = null;
    this.setHover(null);
    this.paint();
  }
  /** A zoom of the person's own: the map is at no scale of the three now. */
  private zoomed(v: View) {
    this.moved(v);
    if (this.scale) {
      this.scale = null;
      this.cb.scale(null);
    }
  }

  // ── painting

  private readLook() {
    const cs = getComputedStyle(this.cv);
    const ink = (name: string) => cs.getPropertyValue(name).trim();
    this.pal = {
      bg: ink("--surface"),
      ink: ink("--ink"),
      ink2: ink("--ink-2"),
      ink3: ink("--ink-3"),
      faint: ink("--map-faint"),
      rail: ink("--map-rail"),
      railDots: ink("--map-rail-dots"),
      past: ink("--map-past"),
      dot: ink("--map-dot"),
      ring: ink("--map-ring"),
      tick: ink("--map-tick"),
      band: ink("--map-band"),
      bandOn: ink("--map-band-on"),
    };
    this.font = cs.fontFamily || this.font;
  }

  /** The canvas at its size on the page, as sharp as the screen. A new size frames the map again, unless the person moved it. */
  private sync() {
    const cv = this.cv;
    const w = cv.clientWidth;
    const h = cv.clientHeight;
    if (!w || !h) return;
    const dpr = Math.min(3, Math.max(2, window.devicePixelRatio || 1));
    if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(h * dpr)) {
      cv.width = Math.round(w * dpr);
      cv.height = Math.round(h * dpr);
    }
    const resized = this.vw !== w || this.vh !== h;
    this.vw = w;
    this.vh = h;
    this.dpr = dpr;
    if (!this.view || (resized && !this.touched)) {
      this.view = frameOf(this.W, this.frame(), this.scale ?? "year");
      if (this.sel) this.view = fitFor(this.W, this.frame(), this.view, this.sel) ?? this.view;
    } else if (resized) this.view = hold(this.W, this.frame(), this.view);
    // A canvas given a new size is blank: it is painted again before the screen shows it.
    this.drawNow();
  }

  private paint() {
    if (this.raf || !this.alive) return;
    this.raf = requestAnimationFrame(() => this.drawNow());
  }

  /** What lies over the map, where its words must not go. */
  private blocks(): Rect[] {
    const r0 = this.cv.getBoundingClientRect();
    const out: Rect[] = [];
    const { chip, zoom, panel } = this.parts();
    for (const el of [chip, zoom]) {
      if (!el || el.dataset.hide === "true") continue;
      const r = el.getBoundingClientRect();
      if (r.width) out.push({ x: r.left - r0.left - 6, y: r.top - r0.top - 6, w: r.width + 12, h: r.height + 12 });
    }
    if (this.sel && panel) {
      if (this.phone) out.push({ x: 0, y: panel.offsetTop - 6, w: this.vw, h: this.vh });
      else out.push({ x: this.vw - panel.offsetWidth - 6, y: 0, w: panel.offsetWidth + 6, h: this.vh });
    }
    return out;
  }

  private drawNow() {
    cancelAnimationFrame(this.raf);
    this.raf = 0;
    const v = this.view;
    const ctx = this.cv.getContext("2d");
    if (!v || !this.vw || !this.pal || !ctx) return;
    ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    const sel = this.sel;
    this.seen = draw(ctx, this.W, this.geo(), v, this.pal, {
      hover: this.hover ?? this.pointed,
      sel: sel?.kind === "goal" ? sel.id : null,
      week: sel?.kind === "week" ? sel.a : null,
      blocks: this.blocks(),
      font: this.font,
    });
    this.placeYou();
    this.report();
  }

  /** You: the arrow on today's line, on the way you are on, while today is in sight. */
  private placeYou() {
    const el = this.youEl;
    const s = this.seen;
    if (!el || !s) return;
    const f = this.frame();
    const show = s.lo.uYou > f.lo - 20 && s.lo.uYou < f.span + 20 && s.you.x < this.free();
    el.style.transform = `translate(${s.you.x.toFixed(1)}px,${s.you.y.toFixed(1)}px)`;
    el.style.visibility = show ? "visible" : "hidden";
  }

  /** The days in view, to the page, when they change. */
  private report() {
    const v = this.view;
    if (!v) return;
    const W = this.W;
    const f = this.frame();
    const a = Math.max(v.t0 + f.lo / v.z, W.T0 - 30);
    const b = v.t0 + f.span / v.z;
    const start = hold(W, f, { z: v.z, t0: v.t0 - 1 }).t0 >= v.t0 - 1e-6;
    const end = hold(W, f, { z: v.z, t0: v.t0 + 1 }).t0 <= v.t0 + 1e-6;
    const key = `${Math.floor(a)}|${Math.ceil(b)}|${start}|${end}`;
    if (key === this.said) return;
    this.said = key;
    this.cb.span({ a, b, start, end });
  }

  // ── pointing

  /** Where the card for a mark stands: beside a goal's name, else beside the thing itself (not under the pointer). */
  private place(m: Mark, p?: { x: number; y: number }): Card {
    const G = this.geo();
    let x = p?.x ?? 0;
    let y = p?.y ?? 0;
    if (m.kind === "step" || m.kind === "obstacle" || ((m.kind === "goal" || m.kind === "reached") && (m.at === "ring" || !p))) {
      x = G.cross + m.w;
      y = G.VH - m.u;
    }
    const box = m.kind === "goal" || m.kind === "reached" ? this.seen?.boxes.find((b) => b.g === m.g) : undefined;
    if (box && box.x + box.w + 10 + CARD_W < G.FW - 8) return { mark: m, x: Math.round(box.x + box.w + 10), y: Math.round(box.y - 8), side: "right" };
    const right = x + 16 + CARD_W < G.FW - 8;
    return { mark: m, x: Math.round(right ? x + 16 : x - 16), y: Math.round(y + 14), side: right ? "right" : "left" };
  }
  private setHover(m: Mark | null, p?: { x: number; y: number }) {
    if (!this.drag) this.setCursor(m ? "pointer" : "grab");
    if (sameMark(m, this.hover)) return;
    this.hover = m;
    this.cb.card(m ? this.place(m, p) : this.pointed ? this.place(this.pointed) : null);
    this.paint();
  }
  /** The card again, after the map was painted anew. */
  private recard() {
    const m = this.hover ?? this.pointed;
    this.cb.card(m ? this.place(m) : null);
  }
  private setCursor(c: string) {
    if (c === this.cur) return;
    this.cur = c;
    this.cv.dataset.cur = c;
  }
  private at(e: { clientX: number; clientY: number }) {
    const r = this.cv.getBoundingClientRect();
    return { x: ((e.clientX - r.left) * this.vw) / (r.width || 1), y: ((e.clientY - r.top) * this.vh) / (r.height || 1) };
  }
  /** What is under a point of the map (the panel covers the right of it). */
  private pick(p: { x: number; y: number }) {
    return p.x > this.free() ? null : hit(this.seen, this.geo(), p.x, p.y);
  }

  private down(e: PointerEvent) {
    if (e.button > 0 || !this.view) return;
    this.cb.kb(false);
    const p = this.at(e);
    this.pts.set(e.pointerId, p);
    try {
      this.cv.setPointerCapture(e.pointerId);
    } catch {
      // a pointer that is gone already
    }
    if (this.pts.size === 2) {
      // Two fingers: closer or further, around the point between them.
      const [a, b] = [...this.pts.values()];
      this.pinch = { d0: Math.max(10, Math.hypot(a.x - b.x, a.y - b.y)), z0: this.view.z, t: this.view.t0 + (this.vh - (a.y + b.y) / 2) / this.view.z };
      this.drag = null;
      this.setHover(null);
      return;
    }
    if (this.pts.size > 2) return;
    this.drag = { x: p.x, y: p.y, t0: this.view.t0, moved: false };
    // The keys go to the map, without the ring that is for a person on the keyboard.
    if (document.activeElement !== this.cv) {
      this.quietFocus = true;
      this.cv.focus({ preventScroll: true });
      this.quietFocus = false;
    }
  }
  private move(e: PointerEvent) {
    const v = this.view;
    if (!v) return;
    const p = this.at(e);
    if (this.pts.has(e.pointerId)) this.pts.set(e.pointerId, p);
    if (this.pinch) {
      if (this.pts.size < 2) return;
      const [a, b] = [...this.pts.values()];
      const d = Math.max(10, Math.hypot(a.x - b.x, a.y - b.y));
      this.zoomed(put(this.W, this.frame(), this.pinch.t, this.vh - (a.y + b.y) / 2, (this.pinch.z0 * d) / this.pinch.d0));
      return;
    }
    const d = this.drag;
    if (!d) {
      // A phone has no pointer to hover with.
      if (e.pointerType !== "touch" && !this.phone) this.setHover(this.pick(p), p);
      return;
    }
    if (!d.moved && Math.hypot(p.x - d.x, p.y - d.y) < 4) return;
    if (!d.moved) {
      d.moved = true;
      this.setCursor("grabbing");
    }
    this.moved(hold(this.W, this.frame(), { z: v.z, t0: d.t0 + (p.y - d.y) / v.z }));
  }
  private up(e: PointerEvent, cancelled: boolean) {
    this.pts.delete(e.pointerId);
    try {
      this.cv.releasePointerCapture(e.pointerId);
    } catch {
      // not captured
    }
    if (this.pinch) {
      if (this.pts.size < 2) {
        this.pinch = null;
        this.drag = null;
      }
      return;
    }
    const d = this.drag;
    this.drag = null;
    if (!d) return;
    const p = this.at(e);
    const m = this.pick(p);
    if (!d.moved && !cancelled) this.click(m);
    else if (e.pointerType !== "touch" && !this.phone) this.setHover(m, p);
    this.setCursor(m && e.pointerType !== "touch" ? "pointer" : "grab");
  }
  /** A click opens what is under it; off everything, it closes what is open. */
  private click(m: Mark | null) {
    if (!m) {
      if (this.sel) this.cb.close();
      return;
    }
    this.setHover(null);
    if (m.kind === "week") this.cb.open({ kind: "week", a: m.a }, null);
    else this.cb.open({ kind: "goal", id: m.g }, m.kind === "step" ? `s:${m.s.key}` : m.kind === "obstacle" ? `o:${m.h.id}` : null);
  }
  private wheel(e: WheelEvent) {
    const v = this.view;
    if (!v) return;
    e.preventDefault(); // the map moves, not the page around it
    const f = this.frame();
    const unit = e.deltaMode === 1 ? 32 : e.deltaMode === 2 ? this.vh : 1;
    if (e.ctrlKey || e.metaKey) {
      // Two fingers apart on a trackpad, or Ctrl and the wheel: closer or further, around the pointer.
      const u = this.vh - this.at(e).y;
      this.zoomed(put(this.W, f, v.t0 + u / v.z, u, v.z * Math.exp(-e.deltaY * unit * 0.0035)));
    } else if (Math.abs(e.deltaY) >= Math.abs(e.deltaX)) this.moved(hold(this.W, f, { z: v.z, t0: v.t0 - (e.deltaY * unit) / v.z }));
  }
  /** A double click off everything: closer, around the pointer. */
  private twice(e: MouseEvent) {
    const v = this.view;
    if (!v) return;
    const p = this.at(e);
    if (this.pick(p)) return;
    e.preventDefault();
    const u = this.vh - p.y;
    this.zoomed(put(this.W, this.frame(), v.t0 + u / v.z, u, v.z * 2.4));
  }
  private key(e: KeyboardEvent) {
    const v = this.view;
    if (!v || e.metaKey || e.ctrlKey || e.altKey) return;
    const k = e.key;
    const f = this.frame();
    if (k === "ArrowUp" || k === "ArrowDown") this.moved(hold(this.W, f, { z: v.z, t0: v.t0 + ((k === "ArrowUp" ? 1 : -1) * (f.span - f.lo)) / v.z / 6 }));
    else if (k === "ArrowLeft" || k === "ArrowRight") this.cb.step(k === "ArrowRight" ? 1 : -1);
    else if (k === "+" || k === "=" || k === "-" || k === "_") {
      const u = (f.lo + f.span) / 2;
      this.zoomed(put(this.W, f, v.t0 + u / v.z, u, v.z * (k === "-" || k === "_" ? 1 / 1.8 : 1.8)));
    } else if (k === "t" || k === "T") this.today();
    else if (k === "Escape" && this.sel) this.cb.escape();
    else return;
    // Handled here: the page's own keys (its arrows, T) leave it alone.
    e.preventDefault();
    this.cb.kb(true);
  }
}
