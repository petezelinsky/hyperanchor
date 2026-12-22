"use client";

import { formatShort, formatTime, yearAfter } from "@/lib/dates";
import { m, tr } from "@/lib/i18n";
import type { SavedSummary, SummaryPeriod } from "@/lib/summaries";
import { ArrowRightIcon } from "../icons";
import { vars } from "./Pointed";

/** What the one thing to try is for. */
const NEXT: Record<SummaryPeriod, string> = { day: m("Next day:"), week: m("Next week:"), month: m("Next month:"), year: m("Next year:") };

/** "today at 10:42 AM", "Nov 3, 9:05 PM", "Dec 30, 2025, 6:12 PM". */
export function writtenAt(iso: string) {
  const d = new Date(iso);
  const now = new Date();
  const time = formatTime(d);
  if (now.toDateString() === d.toDateString()) return tr("today at {time}", { time });
  return `${formatShort(d)}${d.getFullYear() !== now.getFullYear() ? yearAfter(d.getFullYear()) : ""}, ${time}`;
}

/**
 * The summary itself, as plain text: the gist, large; what Claude saw, a line each; and the one thing to try next, after
 * an arrow. Freshly written, its lines come into focus one after another.
 */
export function SummaryBody({ of: { period, summary }, fresh = false }: { of: SavedSummary; fresh?: boolean }) {
  const { headline, points, next } = summary;
  return (
    <div data-fresh={fresh} className="an-told">
      <p className="an-gist">{headline}</p>
      {points.length > 0 && (
        <ul>
          {points.map((point, i) => (
            <li key={i} style={vars({ "--i": i + 1 })}>
              {point}
            </li>
          ))}
        </ul>
      )}
      {next && (
        <p style={vars({ "--i": points.length + 1 })} className="an-next">
          <ArrowRightIcon size={14} />
          <b>{tr(NEXT[period])}</b> {next}
        </p>
      )}
    </div>
  );
}
