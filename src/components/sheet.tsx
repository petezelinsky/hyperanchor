"use client";

import { useId, useLayoutEffect, useRef } from "react";
import { tr } from "@/lib/i18n";
import { ChevronLeft, ChevronRight, XIcon } from "./icons";
import { motion, reducedMotion } from "./motion";
import { IconButton } from "./ui";

// The plain rows of Settings and Usage: one margin all round (16px on phones, 24px on computers), and the cross, the
// arrows and every control end on the line the text keeps to. On computers a line is --row tall (SettingsSheet.tsx says how
// much that is), and the groups are 20px less apart.

/** How tall a line is. */
export const LINE = "min-h-[52px] md:min-h-(--row)";

/** How far a group is from the one above it. */
export const GAP = "mt-7 md:mt-[calc(var(--row)-1.25rem)]";

/** A sheet's title on one line: Back before it (one level down), the cross after it, both on the margin. */
export function SheetHead({
  title,
  onBack,
  backRef,
  onClose,
}: {
  title: string;
  onBack?: (() => void) | null;
  backRef?: React.Ref<HTMLButtonElement>;
  onClose: () => void;
}) {
  return (
    <div className="flex h-14 flex-none items-center gap-1 px-4 md:h-[68px] md:px-6 md:pt-1">
      {onBack && (
        <IconButton ref={backRef} label={tr("Back to Settings")} onClick={onBack} className="-ml-3.5 text-ink-3">
          <ChevronLeft size={16} />
        </IconButton>
      )}
      <h2 className="min-w-0 flex-1 truncate font-display text-title-2 font-semibold tracking-[-0.02em]">{title}</h2>
      <IconButton label={tr("Close")} onClick={onClose} className="-mr-3.5 text-ink-3">
        <XIcon size={14} />
      </IconButton>
    </div>
  );
}

/**
 * A sheet hugs its page. When another page comes that is taller or shorter, or something on the page comes or goes, the
 * sheet's lower edge moves there instead of jumping. `body` is the part that scrolls, with one element in it around the
 * whole page (that one has the page's own height, however tall the sheet is on its way); `page` names the page.
 */
export function useHuggingSheet(body: React.RefObject<HTMLElement | null>, page: string) {
  // How tall the sheet stands, and its way to a new height while it's on it.
  const height = useRef(0);
  const run = useRef<Animation | null>(null);
  useLayoutEffect(() => {
    const el = body.current;
    const sheet = el?.closest<HTMLElement>('[role="dialog"]');
    const inner = el?.firstElementChild as HTMLElement | null | undefined;
    if (!el || !sheet || !inner) return;
    let resized = -Infinity;
    let content = 0;
    const free = () => {
      el.style.overflowY = "";
      el.style.flexGrow = "";
    };
    const settle = () => {
      content = inner.offsetHeight;
      const from = run.current ? sheet.offsetHeight : height.current;
      run.current?.cancel();
      run.current = null;
      free();
      const to = (height.current = sheet.offsetHeight);
      if (!from || Math.abs(from - to) < 1 || reducedMotion() || performance.now() - resized < 100) return;
      // On the way no scroll bar comes and goes, and the foot stays on the edge.
      if (el.scrollHeight <= el.clientHeight) el.style.overflowY = "hidden";
      el.style.flexGrow = "1";
      const m = motion();
      const way = (run.current = sheet.animate([{ height: `${from}px` }, { height: `${to}px` }], { duration: m.base, easing: m.out }));
      way.onfinish = () => {
        if (run.current !== way) return;
        run.current = null;
        free();
      };
    };
    settle();
    const seen = new ResizeObserver(() => {
      if (inner.offsetHeight !== content) settle();
    });
    seen.observe(inner);
    // The window itself changing size is not something to show: the sheet is where it is.
    const onResize = () => {
      resized = performance.now();
      if (!run.current) height.current = sheet.offsetHeight;
    };
    window.addEventListener("resize", onResize);
    return () => {
      seen.disconnect();
      window.removeEventListener("resize", onResize);
    };
  }, [body, page]);
}

/**
 * Rows that belong together, under a small name (`hidden`: a name for assistive tech only). The first sits closer. With a
 * `ref` the group can take the focus (when the control that had it is gone).
 */
export function Group({
  label,
  hidden = false,
  className = GAP,
  ref,
  children,
}: {
  label: string;
  hidden?: boolean;
  className?: string;
  ref?: React.Ref<HTMLElement>;
  children: React.ReactNode;
}) {
  const id = useId();
  return (
    <section ref={ref} tabIndex={ref ? -1 : undefined} aria-labelledby={hidden ? undefined : id} aria-label={hidden ? label : undefined} className={`outline-none ${className}`}>
      {!hidden && (
        <h3 id={id} className="mb-1 text-caption font-semibold text-ink-3">
          {label}
        </h3>
      )}
      {children}
    </section>
  );
}

/** The hairline between two rows of a group, drawn by the lower one. */
export const SEP = "before:absolute before:inset-x-0 before:top-0 before:h-px before:bg-line";

/**
 * One line of a group: its name, and what goes with it (a control, a value) at the end. `control` is the id of a switch
 * or a list there: the name is its label then (its own id is `${control}-name`), as wide as its words, and a click on it
 * works the control. The empty middle of the line does nothing.
 */
export function Row({
  title,
  control,
  sep = false,
  stacks = false,
  children,
}: {
  title: string;
  control?: string;
  sep?: boolean;
  /** Its answer is long: on the narrowest phones it goes under the words, across the sheet (as in the iPhone app). */
  stacks?: boolean;
  children: React.ReactNode;
}) {
  return (
    <div className={`relative flex ${LINE} items-center gap-4 py-1.5 ${stacks ? "max-[359px]:flex-col max-[359px]:items-stretch max-[359px]:gap-2 max-[359px]:py-3" : ""} ${sep ? SEP : ""}`}>
      {control ? (
        <label id={`${control}-name`} htmlFor={control} className="mr-auto flex min-w-0 flex-initial items-center self-stretch text-body font-medium text-pretty text-ink select-none">
          {title}
        </label>
      ) : (
        <span className="min-w-0 flex-1 text-body font-medium text-pretty text-ink">{title}</span>
      )}
      {children}
    </div>
  );
}

/**
 * A line that goes somewhere (a page one level down, a link, an action): it lights up whole, a little wider than the
 * text, and the hairlines around it step aside while it does (or while it has the keyboard's ring). A finger leaves no
 * light behind (its hover stays on after the tap), so on touch screens the hairlines stay.
 */
export const goRow = (sep: boolean) =>
  `group relative -mx-3 flex ${LINE} w-[calc(100%+24px)] items-center gap-4 rounded-[10px] px-3 py-1.5 text-left no-underline transition-colors duration-(--duration-fast) hover:bg-surface-3 active:bg-line [@media(hover:hover)]:[&:hover+*]:before:opacity-0 [&:focus-visible+*]:before:opacity-0 ${
    sep ? "before:absolute before:inset-x-3 before:top-0 before:h-px before:bg-line hover:before:opacity-0 focus-visible:before:opacity-0" : ""
  }`;

/** The end of a line that opens a page one level down: what the page would say first, if anything, and the arrow. */
export const Trail = ({ children }: { children?: React.ReactNode }) => (
  <span className="flex min-w-0 flex-initial items-center gap-1.5 text-body text-ink-3 transition-colors duration-(--duration-fast) group-hover:text-ink-2">
    {children}
    <ChevronRight size={14} className="-mr-1 flex-none text-ink-3" />
  </span>
);
