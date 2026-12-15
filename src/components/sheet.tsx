"use client";

import { useId } from "react";
import { tr } from "@/lib/i18n";
import { ChevronLeft, ChevronRight, XIcon } from "./icons";
import { IconButton } from "./ui";

// The plain rows of Settings and Usage: one margin all round (16px on phones, 24px on computers), and the cross, the
// arrows and every control end on the line the text keeps to.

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
        <IconButton ref={backRef} label={tr("Back to Settings")} onClick={onBack} className="-ml-3 text-ink-3">
          <ChevronLeft size={16} />
        </IconButton>
      )}
      <h2 className="min-w-0 flex-1 truncate font-display text-title-2 font-semibold tracking-[-0.02em]">{title}</h2>
      <IconButton label={tr("Close")} onClick={onClose} className="-mr-3 text-ink-3">
        <XIcon size={14} />
      </IconButton>
    </div>
  );
}

/** Rows that belong together, under a small name (`hidden`: a name for assistive tech only). The first sits closer. */
export function Group({ label, hidden = false, className = "mt-7", children }: { label: string; hidden?: boolean; className?: string; children: React.ReactNode }) {
  const id = useId();
  return (
    <section aria-labelledby={hidden ? undefined : id} aria-label={hidden ? label : undefined} className={className}>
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

/** One line of a group: its name, and what goes with it (a control, a value) at the end. `id` lets a switch be named after it. */
export function Row({ title, id, sep = false, children }: { title: string; id?: string; sep?: boolean; children: React.ReactNode }) {
  return (
    <div className={`relative flex min-h-[52px] items-center gap-4 py-1.5 md:min-h-12 ${sep ? SEP : ""}`}>
      <span id={id} className="min-w-0 flex-1 text-body font-medium text-pretty text-ink">
        {title}
      </span>
      {children}
    </div>
  );
}

/**
 * A line that goes somewhere (a page one level down, a link, an action): it lights up whole, a little wider than the
 * text, and the hairlines around it step aside while it does.
 */
export const goRow = (sep: boolean) =>
  `relative -mx-3 flex min-h-[52px] w-[calc(100%+24px)] items-center gap-4 rounded-[10px] px-3 py-1.5 text-left no-underline transition-colors duration-(--duration-fast) hover:bg-surface-3 md:min-h-12 [&:hover+*]:before:opacity-0 ${
    sep ? "before:absolute before:inset-x-3 before:top-0 before:h-px before:bg-line hover:before:opacity-0" : ""
  }`;

/** The arrow at the end of a line that opens a page one level down. */
export const Chevron = () => <ChevronRight size={14} className="-mr-1 flex-none text-ink-3" />;
