"use client";

import { dayShort, formatTime } from "@/lib/dates";
import { m, tr } from "@/lib/i18n";
import { NavAgentIcon } from "./icons";

/** The parts of the app that aren't open yet. They have no pages: the sidebar shows them, quiet, and says what's coming. */
export type Soon = "agent";

export const SOON: Record<Soon, { title: string; line: string }> = {
  agent: {
    title: m("Agent"),
    line: m("Claude takes on the tasks it can do for you: it drafts the reply, books the time, follows up. It asks you before anything goes out."),
  },
};

/** "Soon": something that isn't open yet. */
export const SoonTag = () => (
  <span className="inline-flex h-[18px] flex-none items-center rounded-full px-2 text-caption-2 font-medium text-ink-3 shadow-[inset_0_0_0_1px_var(--line-2)]">{tr("Soon")}</span>
);

/** A Tuesday at ten, in the person's language: when the agent booked the dentist, in the example. */
const tuesdayAtTen = () => {
  const d = new Date(2026, 0, 6, 10, 0);
  return `${dayShort(d)}, ${formatTime(d)}`;
};

/**
 * What's coming, in a small card: its sign, its name with "Soon", a few lines on what it will do, and two examples of
 * it at work. Shown beside its row in the sidebar when the pointer rests on it (or the keyboard reaches it), and under
 * it in the account panel on phones.
 */
export function SoonCard({ soon, className = "" }: { soon: Soon; className?: string }) {
  const s = SOON[soon];
  return (
    <div className={className}>
      <div className="flex items-center gap-2">
        <NavAgentIcon size={18} className="flex-none text-ink" />
        <span className="text-callout font-semibold text-ink">{tr(s.title)}</span>
        <SoonTag />
      </div>
      <p className="mt-1.5 text-footnote text-pretty text-ink-2">{tr(s.line)}</p>
      <ul aria-label={tr("For example")} className="mt-2.5 border-t border-line text-footnote">
        {[
          [tr("Reply to Marta"), tr("Draft ready")],
          [tr("Book the dentist"), tuesdayAtTen()],
        ].map(([what, state]) => (
          <li key={what} className="flex h-[30px] items-center justify-between gap-3 border-b border-line last:border-b-0">
            <span className="truncate text-ink">{what}</span>
            <span className="flex-none text-ink-3">{state}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}
