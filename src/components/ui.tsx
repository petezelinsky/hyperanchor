"use client";

import { forwardRef, useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { num, tr } from "@/lib/i18n";
import { CheckIcon, ChevronLeft, ChevronRight } from "./icons";
import { exitCopy, motion as motionTokens, reducedMotion as reduced } from "./motion";

// ── Buttons ──────────────────────────────────────────────────────────────────

type Variant = "primary" | "secondary" | "plain" | "danger" | "danger-quiet";
type Size = "sm" | "md" | "lg";

const variants: Record<Variant, string> = {
  primary: "bg-primary text-on-primary hover:bg-primary-hover active:scale-[0.98]",
  secondary: "bg-surface text-ink shadow-[inset_0_0_0_1px_var(--line-2)] hover:bg-surface-3 active:scale-[0.98]",
  plain: "text-ink-2 hover:bg-surface-3 hover:text-ink active:bg-line",
  // Red only for what can't be undone.
  danger: "bg-red-ink text-surface hover:opacity-90 active:scale-[0.98]",
  "danger-quiet": "bg-surface text-red-ink shadow-[inset_0_0_0_1px_var(--line-2)] hover:bg-red-soft active:scale-[0.98]",
};
// Every button is round: a pill with words in it, a circle with only an icon. Rows, fields, menus and cards keep corners.
const sizes: Record<Size, string> = {
  sm: "h-7 rounded-full px-3 text-footnote",
  md: "h-8 rounded-full px-3.5 text-footnote",
  lg: "h-11 rounded-full px-5 text-callout",
};
const iconSizes: Record<Size, string> = { sm: "size-7 rounded-full", md: "size-8 rounded-full", lg: "size-11 rounded-full" };
const base = "tap relative transition-[background-color,color,box-shadow,scale,opacity] duration-(--duration-fast) ease-out select-none disabled:pointer-events-none";

type ButtonProps = React.ButtonHTMLAttributes<HTMLButtonElement> & { variant?: Variant; size?: Size };

/** A button's look, for the odd link that should read as a button (a download, say). */
export const buttonClass = (variant: Variant = "secondary", size: Size = "md") =>
  `inline-flex items-center justify-center gap-1.5 font-medium whitespace-nowrap disabled:opacity-40 ${base} ${variants[variant]} ${sizes[size]}`;

export const Button = forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  { variant = "secondary", size = "md", className = "", type = "button", ...props },
  ref,
) {
  return <button ref={ref} type={type} className={`${buttonClass(variant, size)} ${className}`} {...props} />;
});

export const IconButton = forwardRef<HTMLButtonElement, ButtonProps & { label: string; tip?: string }>(function IconButton(
  { variant = "plain", size = "md", className = "", label, tip, type = "button", ...props },
  ref,
) {
  return (
    <button
      ref={ref}
      type={type}
      aria-label={label}
      data-tip={tip ?? label}
      className={`inline-flex flex-none items-center justify-center disabled:opacity-35 ${base} ${variants[variant]} ${iconSizes[size]} ${className}`}
      {...props}
    />
  );
});

/** A button's words that change for a moment (Copy, then Copied): both keep their place, so it stays as wide as the longer. */
export function Swap({ on, was, now }: { on: boolean; was: React.ReactNode; now: React.ReactNode }) {
  const face = "col-start-1 row-start-1 inline-flex items-center justify-center gap-1.5";
  return (
    <span className="inline-grid">
      <span className={`${face} ${on ? "invisible" : ""}`}>{was}</span>
      <span className={`${face} ${on ? "" : "invisible"}`}>{now}</span>
    </span>
  );
}

// ── Segmented control: a raised thumb slides over a recessed track, both round like the buttons ──

/** Arrow keys move through a radio group and select (WAI-ARIA radio pattern); only the checked radio is tabbable. */
export function radioKeys<T>(e: React.KeyboardEvent<HTMLElement>, values: T[], value: T, onChange: (v: T) => void) {
  const step = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 0;
  if (!step) return;
  e.preventDefault();
  const i = (Math.max(0, values.indexOf(value)) + step + values.length) % values.length;
  onChange(values[i]);
  e.currentTarget.querySelectorAll<HTMLElement>('[role="radio"]')[i]?.focus();
}

export function SegmentedControl<T extends string>({
  value,
  options,
  onChange,
  label,
  size = "md",
  quiet = false,
  alike,
  className = "",
}: {
  /** null: none of them (the view switch while Analytics is on screen). */
  value: T | null;
  /** With `iconOnly`, the label becomes the radio's accessible name and tooltip. */
  options: { value: T; label: string; icon?: React.ReactNode; iconOnly?: boolean; tip?: string }[];
  onChange: (v: T) => void;
  label: string;
  size?: "md" | "lg";
  /** Settings' plain choice: a groove with no edge, and the chosen word as heavy as the other. */
  quiet?: boolean;
  /** The words of this control and of the ones it stands under: counted in, all of them come out as wide, in any language. */
  alike?: string[];
  className?: string;
}) {
  const found = options.findIndex((o) => o.value === value);
  const index = Math.max(0, found);
  return (
    <div
      role="radiogroup"
      aria-label={label}
      onKeyDown={(e) =>
        radioKeys(
          e,
          options.map((o) => o.value),
          value ?? options[0].value,
          onChange,
        )
      }
      className={`relative grid rounded-full p-0.5 ${quiet ? "bg-groove" : "bg-surface-2 shadow-[inset_0_0_0_1px_var(--line)]"} ${className}`}
      style={{ gridTemplateColumns: `repeat(${options.length}, minmax(0, 1fr))` }}
    >
      <span
        aria-hidden="true"
        className={`absolute inset-y-0.5 left-0.5 rounded-full bg-thumb shadow-lift transition-[transform,opacity] duration-(--duration-base) ease-out ${found < 0 ? "opacity-0" : ""}`}
        style={{ width: `calc((100% - 4px) / ${options.length})`, transform: `translateX(${index * 100}%)` }}
      />
      {options.map((o, i) => {
        const on = o.value === value;
        return (
          <button
            key={o.value}
            type="button"
            role="radio"
            aria-checked={on}
            aria-label={o.iconOnly ? o.label : undefined}
            data-tip={o.iconOnly ? o.label : o.tip}
            tabIndex={on || (found < 0 && i === 0) ? 0 : -1}
            onClick={(e) => {
              onChange(o.value);
              // Chosen with the pointer: the arrow keys stay the page's (in a window they aren't its anyway).
              if (e.detail && !isLayered()) e.currentTarget.blur();
            }}
            className={`tap relative flex items-center justify-center gap-1.5 rounded-full whitespace-nowrap transition-colors duration-(--duration-fast) ${
              size === "lg" ? "h-8 px-3 text-footnote" : "h-7 px-3 text-footnote"
            } ${on ? `${quiet ? "font-medium" : "font-semibold"} text-ink` : "font-medium text-ink-3 hover:text-ink"}`}
          >
            {o.icon}
            {!o.iconOnly &&
              (quiet ? (
                o.label
              ) : (
                // As wide as its words in the chosen one's weight, so the control keeps its width whichever is chosen.
                <span data-label={o.label} className="flex flex-col items-center after:invisible after:h-0 after:overflow-hidden after:font-semibold after:content-[attr(data-label)]">
                  {o.label}
                </span>
              ))}
          </button>
        );
      })}
      {alike?.map((word) => (
        <span key={word} aria-hidden="true" className="invisible col-start-1 row-start-2 h-0 px-3 text-footnote font-medium whitespace-nowrap">
          {word}
        </span>
      ))}
    </div>
  );
}

// ── Switch: on or off, a knob that slides across ─────────────────────────────

/**
 * On or off (WAI-ARIA switch), named by its row's words (`labelledBy`) or by `label`; `id` lets those words be its label,
 * so a click on them works it too. Held, the knob stretches a little towards where it will go.
 */
export function Switch({ id, on, onChange, label, labelledBy }: { id?: string; on: boolean; onChange: (on: boolean) => void; label?: string; labelledBy?: string }) {
  return (
    <button
      id={id}
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={label}
      aria-labelledby={labelledBy}
      onClick={() => onChange(!on)}
      className={`group/switch tap relative h-6 w-10 flex-none rounded-full transition-colors duration-(--duration-base) ease-out ${on ? "bg-ink" : "bg-track-off"}`}
    >
      <span
        aria-hidden="true"
        className={`absolute top-[3px] left-[3px] h-[18px] w-[18px] rounded-full shadow-(--shadow-knob) transition-[translate,width,background-color] duration-(--duration-base) ease-(--ease-spring) group-active/switch:w-[21px] ${
          on ? "translate-x-4 bg-elevated group-active/switch:translate-x-[13px]" : "bg-knob"
        }`}
      />
    </button>
  );
}

// ── Checkbox: a circle with a firm edge; completing it pops, fills and draws the tick ──

export function Checkbox({
  checked,
  onToggle,
  label,
  size = 20,
  progress,
  className = "",
}: {
  checked: boolean;
  onToggle: (e: React.MouseEvent) => void;
  label: string;
  size?: number;
  /** A task in parts: how far along it is (0 to 1), a line drawn round the box from the top. */
  progress?: number;
  className?: string;
}) {
  // The tick keeps the same weight on screen (about 1.6px) in a box of any size.
  const tick = (1.6 * 12) / (size * 0.72);
  // Animate only a change the user just made, not tasks that were already done when they rendered.
  const [celebrate, setCelebrate] = useState(false);
  const prev = useRef(checked);
  useEffect(() => {
    if (prev.current === checked) return;
    prev.current = checked;
    setCelebrate(checked);
  }, [checked]);

  return (
    <button
      type="button"
      role="checkbox"
      aria-checked={checked}
      aria-label={label}
      onClick={(e) => {
        e.stopPropagation();
        onToggle(e);
      }}
      style={{
        width: size,
        height: size,
        animation: celebrate ? "check-pop var(--duration-move) var(--ease-out)" : undefined,
      }}
      className={`group/check relative flex flex-none items-center justify-center rounded-full border-[1.5px] transition-[background-color,border-color] duration-(--duration-fast) before:absolute before:-inset-1.5 before:content-[''] pointer-coarse:before:inset-auto pointer-coarse:before:top-1/2 pointer-coarse:before:left-1/2 pointer-coarse:before:size-11 pointer-coarse:before:-translate-1/2 ${
        checked
          ? `border-accent bg-accent text-on-accent ${celebrate ? "" : "pointer-fine:hover:border-ink-2 pointer-fine:hover:bg-ink-2"}`
          : "border-check-ring bg-surface text-ink-4 active:bg-surface-3 pointer-fine:hover:border-ink"
      } ${className}`}
    >
      {celebrate && (
        <span aria-hidden="true" className="pointer-events-none absolute -inset-[1.5px] rounded-[inherit] bg-accent" style={{ animation: "ripple var(--duration-data) var(--ease-out) both" }} />
      )}
      {!checked && progress !== undefined && (
        <svg aria-hidden="true" width={size} height={size} fill="none" className="pointer-events-none absolute -top-[1.5px] -left-[1.5px] -rotate-90">
          <circle
            cx={size / 2}
            cy={size / 2}
            r={(size - 1.5) / 2}
            pathLength={100}
            strokeDasharray="100 120"
            strokeDashoffset={100 - Math.min(1, Math.max(0, progress)) * 100}
            stroke="var(--accent)"
            strokeWidth={1.5}
            className="transition-[stroke-dashoffset] duration-(--duration-data) ease-out"
          />
        </svg>
      )}
      {/* Under the pointer an open box shows the tick it would get. */}
      {!checked && (
        <svg width={size * 0.72} height={size * 0.72} viewBox="0 0 12 12" fill="none" aria-hidden="true" className="text-transparent transition-colors duration-(--duration-fast) pointer-fine:group-hover/check:text-ink-4">
          <path d="M2.6 6.3 5 8.6 9.4 3.7" stroke="currentColor" strokeWidth={tick} strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      )}
      {checked && (
        <svg width={size * 0.72} height={size * 0.72} viewBox="0 0 12 12" fill="none" aria-hidden="true" className="relative">
          <path
            d="M2.6 6.3 5 8.6 9.4 3.7"
            stroke="currentColor"
            strokeWidth={tick}
            strokeLinecap="round"
            strokeLinejoin="round"
            strokeDasharray="16"
            style={{ animation: celebrate ? "check-draw var(--duration-base) 60ms var(--ease-out) both" : undefined }}
          />
        </svg>
      )}
    </button>
  );
}

// ── Progress ring ────────────────────────────────────────────────────────────

/** A small ring that fills with the accent (0…1). */
export function ProgressRing({ value, size = 16, stroke = 2.5, className = "" }: { value: number | null; size?: number; stroke?: number; className?: string }) {
  const r = (size - stroke) / 2;
  const c = 2 * Math.PI * r;
  const v = Math.max(0, Math.min(1, value ?? 0));
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} aria-hidden="true" className={`flex-none -rotate-90 ${className}`}>
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke="var(--accent-track)" strokeWidth={stroke} />
      <circle
        cx={size / 2}
        cy={size / 2}
        r={r}
        fill="none"
        stroke="var(--accent)"
        strokeWidth={stroke}
        strokeLinecap="round"
        strokeDasharray={c}
        strokeDashoffset={c * (1 - v)}
        style={{ opacity: v > 0 ? 1 : 0 }}
        className="transition-[stroke-dashoffset] duration-(--duration-data) ease-out"
      />
    </svg>
  );
}

/** How much of a day is done, in words. */
export const doneOf = (done: number, total: number) => tr("{done} of {total} done", { done: num(done), total: num(total) });

/** The same in short: "2/7" for the eye, the words read aloud; nothing for a day without tasks. */
export function Tally({ done, total, className = "text-caption" }: { done: number; total: number; className?: string }) {
  return (
    <span role={total ? "img" : undefined} aria-label={total ? doneOf(done, total) : undefined} className={`tabular text-ink-3 ${className}`}>
      {total ? `${num(done)}/${num(total)}` : ""}
    </span>
  );
}

// ── Celebration ──────────────────────────────────────────────────────────────

const BURST = ["var(--accent)", "var(--ink-3)", "var(--accent-track)", "var(--accent)", "var(--ink-4)", "var(--accent)", "var(--accent-track)", "var(--ink-3)"];

/** Wraps a small mark; when `active` turns on (not on first render), a ring of confetti bursts from it. */
export function Burst({ active, children }: { active: boolean; children: React.ReactNode }) {
  const [key, setKey] = useState(0);
  const prev = useRef(active);
  useEffect(() => {
    if (active && !prev.current) setKey((k) => k + 1);
    prev.current = active;
  }, [active]);
  return (
    <span className="relative inline-flex">
      {children}
      {key > 0 && (
        <span key={key} aria-hidden="true" className="pointer-events-none absolute top-1/2 left-1/2">
          {BURST.map((c, i) => (
            <span
              key={i}
              className="absolute top-0 left-0 size-[5px] rounded-full"
              style={{ background: c, "--a": `${i * 45 + 20}deg`, "--r": `${16 + (i % 3) * 5}px`, animation: `burst var(--duration-data) ${i * 15}ms var(--ease-out) both` } as React.CSSProperties}
            />
          ))}
        </span>
      )}
    </span>
  );
}

// ── Floating surfaces (menus, popovers) ──────────────────────────────────────

export type Anchor = DOMRect | HTMLElement | { x: number; y: number };

/**
 * How a panel stands by its anchor: under it (or over it), by its left edge ("start") or its right one ("end"); or next to
 * it, level with its middle ("side"), so that what it tells of stays in sight.
 */
type Align = "start" | "end" | "side";
/** `below` its anchor or over it; `right`: by its right edge, or by its left one. `from`: the height it grows from, at its side. */
type Place = { left: number; top: number; below: boolean; right: boolean; from?: number };

/**
 * Positions a floating panel next to an anchor (or at a point), flipped and clamped into the viewport. Beside an element
 * it stays with it as the window changes size (a tablet's keyboard coming up, say). `page`: which of its pages a panel
 * shows; another one may be of another size, so it is placed again, on the side it opened on.
 */
export function useFloating(anchorAt: Anchor, align: Align, page?: number | null) {
  const ref = useRef<HTMLDivElement>(null);
  const [pos, setPos] = useState<Place | null>(null);

  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const place = () => setPos((was) => beside(el, anchorAt instanceof HTMLElement ? anchorAt.getBoundingClientRect() : anchorAt, align, was));
    place();
    if (!(anchorAt instanceof HTMLElement)) return;
    window.addEventListener("resize", place);
    return () => window.removeEventListener("resize", place);
  }, [anchorAt, align, page]);

  return {
    ref,
    /** Positioned and visible: only now can it take focus. */
    ready: !!pos,
    // (it grows out of the corner it stands by)
    style: {
      left: pos?.left ?? 0,
      top: pos?.top ?? 0,
      transformOrigin: pos ? `${pos.right ? "right" : "left"} ${pos.from !== undefined ? `${pos.from}px` : pos.below ? "top" : "bottom"}` : undefined,
      visibility: pos ? "visible" : "hidden",
    } as const,
  };
}

/**
 * Where a panel goes beside its anchor: under it, or over it where there's no room under, and never off the screen. One
 * that already stands there (`was`) keeps its side.
 */
function beside(el: HTMLElement, anchor: DOMRect | { x: number; y: number }, align: Align, was: Place | null): Place {
  // Layout size, not getBoundingClientRect: the panel is mid scale-in animation here.
  const w = el.offsetWidth;
  const h = el.offsetHeight;
  const vw = window.innerWidth;
  const vh = window.innerHeight;
  const m = 8;
  let left: number;
  let top: number;
  let below = was?.below;
  let right = was?.right;
  if ("width" in anchor && align === "side") {
    // (to its right; to its left where there is no room there)
    right ??= anchor.right + 8 + w > vw - m && anchor.left - 8 - w >= m;
    const middle = anchor.top + anchor.height / 2;
    top = Math.max(m, Math.min(middle - h / 2, vh - h - m));
    left = right ? anchor.left - 8 - w : anchor.right + 8;
    return { left: Math.max(m, Math.min(left, vw - w - m)), top, below: true, right, from: Math.round(Math.max(0, Math.min(h, middle - top))) };
  }
  if ("width" in anchor) {
    below ??= anchor.bottom + 6 + h <= vh - m || anchor.top - h - 6 <= m;
    top = below ? anchor.bottom + 6 : anchor.top - h - 6;
    right ??= align === "end";
    left = right ? anchor.right - w : anchor.left;
  } else {
    below ??= anchor.y + h <= vh - m;
    top = below ? anchor.y : anchor.y - h;
    right ??= anchor.x + w > vw - m;
    left = right ? anchor.x - w : anchor.x;
  }
  // (one taller than the screen starts at its top and scrolls)
  return {
    left: Math.max(m, Math.min(left, vw - w - m)),
    top: Math.max(m, Math.min(top, vh - h - m)),
    below,
    right,
  };
}

/** Whether a menu or a window is over the page: then the keys and the focus are its own. */
export const isLayered = () => !!document.querySelector("[data-floating]");

/** Something open that can be dismissed. `keys`: it answers Escape only, and a click outside goes to what is under it. */
type Layer = { keys?: boolean };
/** Everything that's open and can be dismissed, in the order it opened: only the last one answers Escape and clicks. */
const layers: Layer[] = [];
/** The keys and presses a layer has answered: as it goes, the one under it becomes the last, and it mustn't answer the same. */
const answered = new WeakSet<Event>();

/** Whether this key or press is `layer`'s to answer; it is taken then. */
function takes(layer: Layer, e: Event) {
  const open = e.type === "keydown" ? layers : layers.filter((l) => !l.keys);
  if (answered.has(e) || open[open.length - 1] !== layer) return false;
  answered.add(e);
  return true;
}

/**
 * The tap that closes a layer does only that. On a touch screen its click comes after the layer has gone, and would press
 * whatever lay under it: that one click goes nowhere. (With a mouse there is none: what was pressed is gone.)
 */
function swallowTap() {
  let timer = 0;
  const done = () => {
    clearTimeout(timer);
    window.removeEventListener("click", stop, true);
    window.removeEventListener("pointerup", soon, true);
    window.removeEventListener("pointercancel", done, true);
  };
  const stop = (e: Event) => {
    e.preventDefault();
    e.stopPropagation();
    done();
  };
  const soon = () => void (timer = window.setTimeout(done, 350));
  window.addEventListener("click", stop, true);
  window.addEventListener("pointerup", soon, true);
  window.addEventListener("pointercancel", done, true);
}

/**
 * Closes on Escape and on pointer down outside `ref` (and outside `ignore`, usually the trigger that toggles it, and the
 * words that are its label). `onClose` is given the event that asks for it.
 * Layers close one at a time, the top one first: a menu opened from a window takes the Escape (or the click outside)
 * and the window stays. Anchored panels (menus, popovers) also close when the page scrolls under them and, unless they
 * follow what they stand by ("scroll"), when the window changes size; modals don't. What the app says in passing, with
 * its Undo, lies over them all: pressed, it answers at once, and a window under it stays. `onEscape`: what Escape does
 * instead (a menu on its second page goes back to the first).
 */
export function useDismiss(
  ref: React.RefObject<HTMLElement | null>,
  onClose: (e?: Event) => void,
  enabled = true,
  ignore?: HTMLElement | null,
  anchored: boolean | "scroll" = true,
  onEscape = onClose,
) {
  // Its place among the layers is taken once, when it opens (not again whenever a handler changes).
  const self = useRef<Layer>({});
  useEffect(() => {
    if (!enabled) return;
    const layer = self.current;
    layers.push(layer);
    return () => void layers.splice(layers.indexOf(layer), 1);
  }, [enabled]);
  useEffect(() => {
    if (!enabled) return;
    const opened = performance.now();
    const itsOwn = (t: Node) => ignore?.contains(t) || [...((ignore as HTMLButtonElement | null | undefined)?.labels ?? [])].some((l) => l.contains(t));
    // (Speak and focus lie over the whole app, which is inert meanwhile: a layer left open there answers nothing.)
    const mine = (e: Event) => !ref.current?.closest("[inert]") && takes(self.current, e);
    const onDown = (e: PointerEvent) => {
      const t = e.target as Element;
      if (!ref.current || ref.current.contains(t) || itsOwn(t)) return;
      const toast = !!t.closest?.("[data-toast]");
      if ((toast && !anchored) || !mine(e)) return;
      if (e.pointerType === "touch" && !toast) swallowTap();
      onClose(e);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape" && !e.isComposing && mine(e)) {
        e.stopPropagation();
        onEscape(e);
      }
    };
    // Ignore the scroll that opening may cause (keeping a selected row in view) and scrolling inside the panel.
    const onScroll = (e: Event) => {
      if (performance.now() - opened < 400 || ref.current?.contains(e.target as Node)) return;
      onClose(e);
    };
    window.addEventListener("pointerdown", onDown, true);
    window.addEventListener("keydown", onKey, true);
    if (anchored === true) window.addEventListener("resize", onClose);
    if (anchored) window.addEventListener("scroll", onScroll, true);
    return () => {
      window.removeEventListener("pointerdown", onDown, true);
      window.removeEventListener("keydown", onKey, true);
      window.removeEventListener("resize", onClose);
      window.removeEventListener("scroll", onScroll, true);
    };
  }, [ref, onClose, onEscape, enabled, ignore, anchored]);
}

/** A question open inside a window: Escape answers it (`onEscape`) and the window stays; a click outside is the window's. */
export function useEscape(onEscape: () => void, enabled: boolean) {
  const run = useRef(onEscape);
  useEffect(() => {
    run.current = onEscape;
  });
  useEffect(() => {
    if (!enabled) return;
    const layer: Layer = { keys: true };
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape" || !takes(layer, e)) return;
      e.stopPropagation();
      run.current();
    };
    layers.push(layer);
    window.addEventListener("keydown", onKey, true);
    return () => {
      layers.splice(layers.indexOf(layer), 1);
      window.removeEventListener("keydown", onKey, true);
    };
  }, [enabled]);
}

/** A menu, popover or window leaving: a copy of it goes softly in its place (motion.ts) as React removes it. */
export function useLeaveGently(ref: React.RefObject<HTMLElement | null>, settle?: "shrink" | "fade") {
  useLayoutEffect(() => {
    const el = ref.current;
    return () => exitCopy(el, settle);
  }, [ref, settle]);
}

/**
 * Gives the focus back to the button a panel was opened from, once the panel has gone and nothing else (an editor, a
 * dialog) has taken it: if the keyboard opened the panel, or the button is in a window, where Tab goes on from it. Opened
 * with the pointer from the page itself, the keys stay the page's. Says whether the keyboard opened it.
 */
export function useFocusBack(trigger?: HTMLElement | null) {
  const [byKeys] = useState(() => !!trigger?.matches(":focus-visible"));
  useEffect(
    () => () => {
      if (!trigger?.isConnected || document.activeElement !== document.body) return;
      if (byKeys || trigger.closest("[data-floating]")) trigger.focus({ preventScroll: true });
    },
    [byKeys, trigger],
  );
  return byKeys;
}

export function Popover({
  anchor,
  onClose,
  align = "start",
  className = "",
  label,
  trigger,
  children,
}: {
  anchor: Anchor;
  /** Given the event that asks for it (a press beside it, Esc, a scroll). */
  onClose: (e?: Event) => void;
  align?: Align;
  className?: string;
  label: string;
  trigger?: HTMLElement | null;
  children: React.ReactNode;
}) {
  const { ref, style, ready } = useFloating(anchor, align);
  useDismiss(ref, onClose, true, trigger, anchor instanceof HTMLElement ? "scroll" : true);
  useLeaveGently(ref);
  useFocusBack(trigger);
  // The keys go to the panel once it is visible (focus() does nothing while it's hidden): to what is marked
  // data-autofocus in it, or else to the panel itself, so Tab goes on through its controls.
  useEffect(() => {
    const el = ref.current;
    if (ready && el && !el.contains(document.activeElement)) (el.querySelector<HTMLElement>("[data-autofocus]") ?? el).focus({ preventScroll: true });
  }, [ready, ref]);
  return createPortal(
    <div
      ref={ref}
      role="dialog"
      aria-label={label}
      tabIndex={-1}
      data-floating=""
      style={style}
      className={`fixed z-[100] animate-pop-in rounded-lg bg-elevated shadow-float outline-none ${className}`}
    >
      {children}
    </div>,
    document.body,
  );
}

export type MenuEntry =
  /** `checked` makes the item one of a set of choices; a tick marks the current one (or its icon does, where it has one). */
  | { label: string; onSelect: () => void; destructive?: boolean; disabled?: boolean; shortcut?: string; hint?: string; icon?: React.ReactNode; checked?: boolean }
  /** Turns the menu to a second page: a set of choices under a title of its own, which leads back. `hint`: the one it has now. */
  | { label: string; hint?: string; opens: { title: string; entries: MenuEntry[] } }
  | { separator: true }
  /** Names the items under it, up to the next separator: a screen reader meets them as a group of that name. */
  | { heading: string };

type MenuItem = Extract<MenuEntry, { label: string }>;
/** An item and its place among the entries. */
type ItemAt = { at: number; item: MenuItem };
/** What a menu holds, in order: items, separators, and groups (a heading and the items under it). */
type MenuPart = ItemAt | { at: number; separator: true } | { at: number; heading: string; items: ItemAt[] };

function menuParts(entries: MenuEntry[]): MenuPart[] {
  const parts: MenuPart[] = [];
  let group: ItemAt[] | null = null;
  for (const [at, e] of entries.entries()) {
    if ("heading" in e) {
      group = [];
      parts.push({ at, heading: e.heading, items: group });
    } else if ("separator" in e) {
      group = null;
      parts.push({ at, separator: true });
    } else if (group) group.push({ at, item: e });
    else parts.push({ at, item: e });
  }
  return parts;
}

/** The place of the way back on a second page (its choices count from 0; -1: no item). */
const BACK = -2;

const alone = (e: React.SyntheticEvent) => e.stopPropagation();

/** The items the keys go through: the ones that can be picked, in order. */
const menuItems = (menu: HTMLElement | null) => [...(menu?.querySelectorAll<HTMLElement>('[role^="menuitem"]:not(:disabled)') ?? [])];
/** Among choices, the one it has now. */
const chosen = (menu: HTMLElement | null) => menu?.querySelector<HTMLElement>('[aria-checked="true"]') ?? undefined;

/**
 * Gives an item the focus (and with it the light); a long menu scrolls a line at a time to keep it in view. Says whether
 * it scrolled.
 */
function reach(menu: HTMLElement | null, item: HTMLElement | undefined) {
  const top = menu?.scrollTop;
  item?.focus({ preventScroll: true });
  item?.scrollIntoView({ block: "nearest" });
  return menu?.scrollTop !== top;
}

/**
 * A menu of actions or choices (the WAI-ARIA menu pattern). The focus moves with the light, so a screen reader names the
 * item the keys are on: ↑ ↓ go round the items that can be picked, Home and End go to the first and the last, Enter or
 * Space picks one, a letter goes to the next item that begins with it. Escape closes the menu and gives the focus back to
 * the button that opened it; Tab closes it and moves on from that button. Opened from the keyboard it starts on its first
 * item (a list of choices, on the one that is on); opened with a pointer, on itself, with nothing lit. A long list of
 * choices opens with the one that is on in view. An item under the pointer is lit and takes the focus, so the keys go on
 * from there. The menu holds only its items, groups and separators: a heading names the group under it, and `note` is
 * read as the menu's description.
 *
 * An item that `opens` a second page turns the menu to it, in the same place (→ does it too); ← and Escape come back,
 * with the light on the item it was opened from. There the choices may take two lines (a goal's name can be long).
 */
export function Menu({
  anchor,
  entries,
  onClose,
  align = "start",
  label = tr("Menu"),
  trigger,
  note,
  className = "min-w-[220px]",
}: {
  anchor: Anchor;
  entries: MenuEntry[];
  onClose: () => void;
  align?: "start" | "end";
  label?: string;
  trigger?: HTMLElement | null;
  /** A quiet line under the items, set apart, about the menu as a whole (how the order it sets works, say). */
  note?: string;
  className?: string;
}) {
  // The second page the menu is on, by the entry that opened it (null: the first page).
  const [page, setPage] = useState<number | null>(null);
  const opener = page === null ? undefined : entries[page];
  const second = opener && "opens" in opener ? opener.opens : null;
  const { ref, style, ready } = useFloating(anchor, align, page);
  const [active, setActive] = useState(-1);
  // The keys lead until the pointer really moves. A menu the keyboard opens, or the keys scroll, can come or slide under
  // a pointer resting there, and the browser then reports the pointer as coming onto that row: that mustn't take the
  // light from the keys.
  const keysLead = useRef(false);
  const id = useId();
  const turned = useRef<{ from: number | null; byKeys: boolean } | null>(null);
  const turn = (to: number | null, byKeys: boolean) => {
    turned.current = { from: page, byKeys };
    setActive(-1);
    setPage(to);
  };
  useDismiss(ref, onClose, true, trigger, true, second ? () => turn(null, true) : onClose);
  useLeaveGently(ref);
  const byKeys = useFocusBack(trigger);

  // Take the focus once visible, so the keys work right away: the first item (or the choice that is on) when the keyboard
  // opened the menu, else the menu itself.
  useEffect(() => {
    if (!ready) return;
    const menu = ref.current;
    const items = menuItems(menu);
    const on = items.every((el) => el.hasAttribute("aria-checked")) ? chosen(menu) : undefined;
    if (menu && on) menu.scrollTop = on.offsetTop - (menu.clientHeight - on.offsetHeight) / 2;
    const first = byKeys ? (on ?? items[0]) : undefined;
    if (first) {
      reach(menu, first);
      keysLead.current = true;
    } else menu?.focus();
  }, [ready, ref, byKeys]);
  // The page has turned: turned with the keys, the light goes to the choice it has now or, back, to the item it was opened
  // from; with the pointer, to whatever is under it once it moves.
  useLayoutEffect(() => {
    const menu = ref.current;
    const t = turned.current;
    if (!t || !menu) return;
    turned.current = null;
    menu.scrollTop = 0;
    if (!t.byKeys) return menu.focus({ preventScroll: true });
    keysLead.current = true;
    reach(menu, page === null ? (menu.querySelector<HTMLElement>(`[data-at="${t.from}"]`) ?? undefined) : (chosen(menu) ?? menuItems(menu)[1]));
  }, [page, ref]);

  const onKeyDown = (ev: React.KeyboardEvent) => {
    if (ev.key === "Tab") return onClose();
    const list = menuItems(ref.current);
    const at = list.indexOf(document.activeElement as HTMLElement);
    const down = (at + 1) % list.length;
    const up = at < 0 ? list.length - 1 : (at - 1 + list.length) % list.length;
    const to = { ArrowDown: down, ArrowUp: up, Home: 0, End: list.length - 1 }[ev.key];
    if (to !== undefined) {
      ev.preventDefault();
      if (reach(ref.current, list[to])) keysLead.current = true;
    } else if (ev.key === "Enter" || ev.key === " ") {
      // The focused item answers them itself (a button: one click). With nothing lit there's nothing to pick.
      if (at < 0) ev.preventDefault();
    } else if (ev.key === "ArrowRight" || ev.key === "ArrowLeft") {
      ev.preventDefault();
      if (ev.key === "ArrowRight") list[at]?.matches("[aria-haspopup]") && list[at].click();
      else if (second) turn(null, true);
    } else if (ev.metaKey || ev.ctrlKey) return;
    else if (ev.key.length === 1 && !ev.altKey) {
      const letter = ev.key.toLowerCase();
      const next = [...list.slice(at + 1), ...list.slice(0, at + 1)].find((el) => el.textContent?.trim().toLowerCase().startsWith(letter));
      ev.preventDefault();
      if (next && reach(ref.current, next)) keysLead.current = true;
    }
    // While the menu is open the keys are its own: neither the page nor what it was opened from acts on them too (⌫
    // would take a task's part out).
    ev.stopPropagation();
  };

  /** The light follows the focus, and the focus the pointer. */
  const lit = (at: number) => ({
    "data-at": at,
    tabIndex: -1,
    onFocus: () => setActive(at),
    onMouseEnter: (ev: React.MouseEvent<HTMLElement>) => {
      if (!keysLead.current) ev.currentTarget.focus({ preventScroll: true });
    },
    onMouseLeave: () => {
      if (keysLead.current) return;
      setActive(-1);
      ref.current?.focus({ preventScroll: true });
    },
  });
  const line = `flex w-full items-center gap-2.5 rounded-sm px-2.5 text-left outline-none disabled:opacity-35 pointer-coarse:min-h-11 ${second ? "min-h-8 py-1.5" : "h-8 whitespace-nowrap"}`;
  const shade = (at: number) => `active:bg-line ${at === active ? "bg-surface-3" : ""}`;

  const item = ({ at, item: e }: ItemAt) => {
    if ("opens" in e)
      return (
        // (e.detail: how many clicks; none, when a key pressed it)
        <button key={at} type="button" role="menuitem" aria-haspopup="menu" {...lit(at)} onClick={(ev) => turn(at, !ev.detail)} className={`${line} ${shade(at)}`}>
          <span className="flex-1">{e.label}</span>
          {e.hint && (
            <span dir="auto" className="max-w-[160px] min-w-0 truncate pl-6 text-caption text-ink-3">
              {e.hint}
            </span>
          )}
          <ChevronRight size={12} className={`flex-none text-ink-3 ${e.hint ? "-ml-1" : ""}`} />
        </button>
      );
    return (
      <button
        key={at}
        type="button"
        role={e.checked === undefined ? "menuitem" : "menuitemradio"}
        aria-checked={e.checked}
        disabled={e.disabled}
        {...lit(at)}
        onClick={() => {
          // (opened with the keys, it gives the focus back first: a window that opens now knows where to return it)
          if (byKeys) trigger?.focus({ preventScroll: true });
          onClose();
          e.onSelect();
        }}
        className={`${line} ${e.destructive ? `text-red-ink active:bg-red-soft ${at === active ? "bg-red-soft active:opacity-80" : ""}` : `text-ink ${shade(at)}`}`}
      >
        {e.icon && <span className={`flex-none ${e.destructive ? "text-red-ink" : "text-ink-3"}`}>{e.icon}</span>}
        <span dir={second ? "auto" : undefined} className={`min-w-0 flex-1 ${second ? "line-clamp-2 break-words" : "truncate"} ${e.checked ? "font-semibold" : ""}`}>
          {e.label}
        </span>
        {e.hint ? (
          <span className="flex-none pl-6 text-caption text-ink-3">{e.hint}</span>
        ) : e.checked ? (
          <CheckIcon size={12} className="ml-6 flex-none text-ink-2" />
        ) : (
          // (for the eye: the item's name is its words; the keys are listed in Settings → Shortcuts)
          e.shortcut && (
            <span aria-hidden="true" className="pl-6 text-caption text-ink-3 pointer-coarse:hidden">
              {e.shortcut}
            </span>
          )
        )}
      </button>
    );
  };

  // Headings and the note stay on screen but out of the menu's own content: each is read as the name of its group or as
  // the menu's description.
  const quiet = "px-2.5 pt-1.5 pb-1 text-caption font-medium text-ink-3";
  return createPortal(
    <div
      ref={ref}
      role="menu"
      aria-label={second?.title ?? label}
      aria-describedby={note ? `${id}-note` : undefined}
      tabIndex={-1}
      data-floating=""
      onKeyDown={onKeyDown}
      // (React sends its events on to what it was opened from: a press here isn't one on a task's row)
      onPointerDown={alone}
      onClick={alone}
      onDoubleClick={alone}
      onContextMenu={(ev) => {
        ev.preventDefault();
        alone(ev);
      }}
      onMouseMove={(ev) => {
        // The pointer really moved: the light is its again, on the row under it.
        if (!keysLead.current || !(ev.movementX || ev.movementY)) return;
        keysLead.current = false;
        (ev.target as Element).closest<HTMLElement>('[role^="menuitem"]:not(:disabled)')?.focus({ preventScroll: true });
      }}
      style={style}
      className={`fixed z-[140] max-w-[min(340px,calc(100vw-16px))] animate-pop-in scroll-py-1 overflow-y-auto overscroll-contain rounded-lg bg-elevated p-1 text-footnote shadow-float outline-none pointer-coarse:text-body pointer-coarse:font-medium ${
        second ? "max-h-[min(70dvh,440px)] w-[300px]" : `max-h-[calc(100dvh-16px)] ${className}`
      }`}
    >
      {second && (
        <>
          <button
            type="button"
            role="menuitem"
            aria-label={`${tr("Back")}: ${second.title}`}
            {...lit(BACK)}
            onClick={(ev) => turn(null, !ev.detail)}
            className={`${line} font-semibold ${shade(BACK)} ${active === BACK ? "text-ink" : "text-ink-2"}`}
          >
            <ChevronLeft size={12} className="-ml-0.5 flex-none" />
            {second.title}
          </button>
          <div role="separator" className="mx-2 my-1 h-px bg-line" />
        </>
      )}
      {menuParts(second?.entries ?? entries).map((p) =>
        "item" in p ? (
          item(p)
        ) : "separator" in p ? (
          <div key={p.at} role="separator" className="mx-2 my-1 h-px bg-line" />
        ) : (
          <div key={p.at} role="group" aria-labelledby={`${id}-${p.at}`}>
            <div id={`${id}-${p.at}`} aria-hidden="true" className={quiet}>
              {p.heading}
            </div>
            {p.items.map(item)}
          </div>
        ),
      )}
      {note && (
        <>
          <div aria-hidden="true" className="mx-2 my-1 h-px bg-line" />
          <p id={`${id}-note`} aria-hidden="true" className={quiet}>
            {note}
          </p>
        </>
      )}
    </div>,
    document.body,
  );
}

/** What Tab reaches inside `root` now, in order: its controls that are switched on, on the screen and not inert. */
function tabbable(root: HTMLElement) {
  return [...root.querySelectorAll<HTMLElement>('a[href], button, input, select, textarea, summary, [tabindex], [contenteditable="true"]')].filter(
    (el) => el.tabIndex >= 0 && !el.matches(":disabled") && !el.closest("[inert]") && el.getClientRects().length > 0,
  );
}

/**
 * A sheet over a dimmed page; closes on Escape or a click outside, never because something scrolled. The page
 * behind holds still while it's open, and a sheet taller than the screen scrolls inside. `top` pins it near the
 * top of the screen, so a sheet that changes height (Settings' pages) grows downward instead of jumping. The keyboard
 * goes into it as it opens and stays in it; as it closes, it fades, and the focus goes back to what opened it.
 */
export function Modal({
  label,
  onClose,
  top = false,
  sheet = false,
  fill = false,
  className = "",
  children,
}: {
  label: string;
  onClose: (e?: Event) => void;
  top?: boolean;
  /** Phones: at the bottom of the screen, where the thumb is. */
  sheet?: boolean;
  /** Phones: the whole screen (Settings); computers: near the top, as with `top`, but higher up in a low window, so that
   *  Settings (796px) stands in its middle, down to 16px from its edges. */
  fill?: boolean;
  className?: string;
  children: React.ReactNode;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const cover = useRef<HTMLDivElement>(null);
  useDismiss(ref, onClose, true, null, false);
  useLeaveGently(cover, "fade");
  // The focus comes into the window, and goes back where it was as the window closes, unless something else has taken it
  // by then. (A menu that opened the window has handed it to its own button by now.) A field doesn't get it back: on a
  // phone the keyboard would come up.
  const [before] = useState(() => (typeof document === "undefined" ? null : document.activeElement));
  const opener = useRef<Element | null>(null);
  useEffect(() => {
    const at = document.activeElement;
    const inside = !!ref.current?.contains(at);
    opener.current ??= inside || at === document.body ? before : at;
    if (!inside) ref.current?.focus();
    return () => {
      const back = opener.current;
      if (document.activeElement !== document.body || !(back instanceof HTMLElement) || !back.isConnected) return;
      if (back !== document.body && !back.matches("input, textarea, [contenteditable]")) back.focus({ preventScroll: true });
    };
  }, [before]);
  useEffect(() => {
    // The page under it is out of reach (it is modal): Tab and Shift+Tab go round the window's own controls, and come back
    // in when the control that had the focus is gone. A menu over the window has the keys to itself.
    const onKey = (e: KeyboardEvent) => {
      const root = ref.current;
      if (e.key !== "Tab" || e.defaultPrevented || !root || Array.from(document.querySelectorAll('[aria-modal="true"]')).at(-1) !== root) return;
      const at = document.activeElement;
      const lost = at === document.body;
      if (!lost && !root.contains(at)) return;
      const all = tabbable(root);
      if (lost || !all.length || (e.shiftKey ? at === all[0] || at === root : at === all[all.length - 1])) {
        e.preventDefault();
        (e.shiftKey ? all[all.length - 1] : all[0])?.focus();
      }
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, []);
  useEffect(() => {
    // The gutter stays, so locking the page doesn't shift it sideways where scrollbars take space.
    const root = document.documentElement;
    const s = root.style;
    const { overflow, scrollbarGutter } = s;
    const scrolls = root.scrollHeight > root.clientHeight;
    s.overflow = "hidden";
    if (scrolls) s.scrollbarGutter = "stable";
    return () => {
      s.overflow = overflow;
      s.scrollbarGutter = scrollbarGutter;
    };
  }, []);
  return createPortal(
    <div
      ref={cover}
      className={`fixed inset-0 z-[110] flex animate-[fade_var(--duration-fast)_var(--ease-out)_both] justify-center bg-[var(--scrim)] ${
        fill
          ? "items-stretch md:items-start md:px-4 md:pt-[clamp(1rem,50vh-398px,10vh)] md:pb-4"
          : sheet
            ? `items-end p-2 pb-[max(0.5rem,env(safe-area-inset-bottom))] md:p-4 ${top ? "md:items-start md:pt-[max(1rem,10vh)]" : "md:items-center"}`
            : top
              ? "items-start p-4 pt-[max(1rem,10vh)]"
              : "items-center p-4"
      }`}
    >
      <div
        ref={ref}
        role="dialog"
        aria-modal="true"
        aria-label={label}
        tabIndex={-1}
        data-floating=""
        className={`max-h-full w-full animate-pop-in overflow-y-auto overscroll-contain bg-elevated shadow-float outline-none ${
          fill ? "pt-[env(safe-area-inset-top)] pb-[env(safe-area-inset-bottom)] md:rounded-card md:p-0" : "rounded-card"
        } ${className}`}
      >
        {children}
      </div>
    </div>,
    document.body,
  );
}

/** Small key hint, e.g. ⏎ or N. */
export function Kbd({ children }: { children: React.ReactNode }) {
  return (
    <kbd className="inline-flex h-5 min-w-5 items-center justify-center rounded-[5px] bg-surface-2 px-1.5 font-sans text-caption-2 font-medium text-ink-3 shadow-ring-line">
      {children}
    </kbd>
  );
}

/** How tall the soft lower edge of an opening (or closing) list is, at most. */
const EDGE = 56;
/** Whether this browser can fade an edge with a mask (else the edge is cut straight). */
const softEdges = () => typeof CSS !== "undefined" && CSS.supports("mask-size", "1px 1px, 1px 1px");

type Unfold = { anims: Animation[]; from: number; to: number };

/**
 * A list that opens and closes in place: the space it needs opens while everything under it slides down (and back up as
 * it closes), and the list fades in from the top as it is uncovered, its lower edge soft rather than cut. It is laid out
 * once, at its full size, and nothing is laid out again frame by frame, so a long list opens as smoothly as a short one.
 * Its content exists only while open or closing.
 *
 * With `resize`, the space itself opens and closes frame by frame instead. That is for a list inside a frame of its own (a
 * task's card, another such list): the frame shrinks and grows with it in real time, rather than jumping to its new size
 * at the start of an opening or the end of a closing.
 */
export function Accordion({ open, resize = false, children }: { open: boolean; resize?: boolean; children: React.ReactNode }) {
  const [mounted, setMounted] = useState(open);
  // Opening mounts the content in the same render, so the first frame already has it in place (hidden).
  if (open && !mounted) setMounted(true);
  const box = useRef<HTMLDivElement>(null);
  const first = useRef(true);
  const running = useRef<Unfold | null>(null);

  const stop = () => {
    for (const a of running.current?.anims ?? []) a.cancel();
    running.current = null;
    const el = box.current;
    if (el) {
      el.style.maskImage = "";
      el.style.maskRepeat = "";
      el.style.overflow = "";
    }
  };

  useLayoutEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    const el = box.current;
    if (!el) return;
    // How much of it shows (0 to 1); a toggle mid-way turns around from where things are now.
    const was = running.current;
    const t = was?.anims[0]?.effect?.getComputedTiming().progress;
    const now = was ? (typeof t === "number" ? was.from + (was.to - was.from) * t : was.to) : open ? 0 : 1;
    stop();
    const h = el.offsetHeight;
    if (!h) {
      if (!open) setMounted(false);
      return;
    }
    const m = motionTokens();
    if (reduced()) {
      if (open) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: m.reduced });
      else setMounted(false);
      return;
    }
    const to = open ? 1 : 0;
    if (resize) {
      // The space itself, frame by frame: what's under it moves with it, and what fills the rest of the screen resizes.
      const span = Math.max(140, m.move * Math.abs(to - now));
      el.style.overflow = "hidden";
      const anims = [el.animate([{ height: `${h * now}px` }, { height: `${h * to}px` }], { duration: span, easing: open ? m.out : m.fold, fill: "both" })];
      const inner = el.firstElementChild;
      if (inner)
        anims.push(
          inner.animate(open ? [{ opacity: now, transform: `translateY(${-6 * (1 - now)}px)` }, { opacity: 1, transform: "none" }] : [{ opacity: now }, { opacity: 0 }], {
            duration: open ? span : span * 0.6,
            easing: open ? m.out : m.in,
            fill: "both",
          }),
        );
      const run: Unfold = { anims, from: now, to };
      running.current = run;
      void anims[0].finished.then(
        () => {
          if (running.current !== run) return;
          if (open) stop();
          else setMounted(false);
        },
        () => {},
      );
      return;
    }
    const duration = Math.max(120, m.base * 1.15 * Math.abs(to - now));
    const timing: KeyframeAnimationOptions = { duration, easing: open ? m.out : m.in, fill: "both" };
    // The edge: solid down to a soft band that ends where the rows below begin. The band narrows away as the last rows
    // arrive, so nothing changes when the animation lets go.
    const soft = softEdges() && h <= 640;
    const edge = Math.min(EDGE, h * 0.5);
    const frames: Keyframe[] = Array.from({ length: 17 }, (_, i) => {
      const p = now + (to - now) * (i / 16);
      const band = edge * Math.min(1, (1 - p) / 0.35);
      const end = h * p;
      return soft
        ? { offset: i / 16, maskSize: `100% ${Math.max(0, end - band)}px, 100% ${band}px`, maskPosition: `0 0, 0 ${end - band}px` }
        : { offset: i / 16, clipPath: `inset(0 0 ${h - end}px 0)` };
    });
    if (soft) {
      el.style.maskImage = "linear-gradient(#000, #000), linear-gradient(#000, transparent)";
      el.style.maskRepeat = "no-repeat";
    }
    const followers = below(el, h);
    const anims = [
      el.animate(frames, timing),
      ...followers.map((f) => f.animate([{ transform: `translateY(${-h * (1 - now)}px)` }, { transform: `translateY(${-h * (1 - to)}px)` }], timing)),
    ];
    // The rows fade as they come and go: in, settling down a little; out, a touch sooner than the space closes.
    const inner = el.firstElementChild;
    if (inner)
      anims.push(
        inner.animate(
          open
            ? [{ opacity: soft ? now : now * now, transform: `translateY(${-6 * (1 - now)}px)` }, ...(soft ? [] : [{ opacity: 0.35, offset: 0.55 }]), { opacity: 1, transform: "none" }]
            : [{ opacity: now }, { opacity: 0 }],
          { duration: open ? duration : duration * (soft ? 0.75 : 0.6), easing: open ? m.out : m.in, fill: "both" },
        ),
      );
    const run: Unfold = { anims, from: now, to };
    running.current = run;
    void anims[0].finished.then(
      () => {
        if (running.current !== run) return;
        if (open) stop();
        else setMounted(false); // the space closes in the same frame as the slid-up rows let go (below)
      },
      () => {},
    );
  }, [open]);

  // Closed: the content is gone and the rows under it are where they slid to, so they let go of the slide.
  useLayoutEffect(() => {
    if (mounted || !running.current) return;
    stop();
  }, [mounted]);

  return (
    // One column that never grows past the space it has (long single lines inside truncate instead of widening the page).
    <div ref={box} className="grid grid-cols-[minmax(0,1fr)]" inert={!open}>
      {(open || mounted) && <div className="min-w-0">{children}</div>}
    </div>
  );
}

/**
 * What sits under `el` on the page and moves when it changes height: its later siblings, then its parents' later
 * siblings, up to the scrolling container. Only what can be seen while it moves (`reach` px beyond the screen).
 */
function below(el: HTMLElement, reach: number): HTMLElement[] {
  const out: HTMLElement[] = [];
  const top = el.getBoundingClientRect().top;
  const limit = window.innerHeight + reach;
  for (let node: HTMLElement | null = el; node && node !== document.body; node = node.parentElement) {
    for (let s = node.nextElementSibling; s; s = s.nextElementSibling) {
      if (!(s instanceof HTMLElement)) continue;
      const st = getComputedStyle(s);
      if (st.position === "fixed" || st.position === "absolute" || st.position === "sticky" || st.display === "none") continue;
      const r = s.getBoundingClientRect();
      if (r.top < top || r.top > limit) continue;
      out.push(s);
    }
    const parent: HTMLElement | null = node.parentElement;
    if (!parent || /(auto|scroll)/.test(getComputedStyle(parent).overflowY)) break;
  }
  return out;
}
