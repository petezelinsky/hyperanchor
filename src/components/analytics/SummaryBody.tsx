"use client";

import type { SavedSummary } from "@/lib/summaries";
import { formatShort, formatTime, yearAfter } from "@/lib/dates";
import { m, tr } from "@/lib/i18n";
import { ArrowRightIcon } from "../icons";

/** What the one thing to try is for. */
const NEXT: Record<string, string> = { day: m("Next day:"), week: m("Next week:"), month: m("Next month:"), year: m("Next year:") };

/** "today at 10:42", "Nov 3, 9:05 PM", "Dec 30, 2025, 6:12 PM". */
export function writtenAt(iso: string) {
  const d = new Date(iso);
  const time = formatTime(d);
  if (new Date().toDateString() === d.toDateString()) return tr("today at {time}", { time });
  return `${formatShort(d)}${d.getFullYear() !== new Date().getFullYear() ? yearAfter(d.getFullYear()) : ""}, ${time}`;
}

/**
 * The summary itself, as plain text: the gist, large; what Claude saw, a line each with a small star before it; and the
 * one thing to try next, after an arrow. Freshly written, each part comes into focus in turn.
 */
export function SummaryBody({
  s,
  noun,
  fresh = false,
  headline = true,
}: {
  s: SavedSummary;
  /** The period it is about: "day", "week", "month" or "year". */
  noun: string;
  fresh?: boolean;
  /** Off where the headline is already on show (the history's list). */
  headline?: boolean;
}) {
  const at = (ms: number) => (fresh ? ({ animationDelay: `${ms}ms` } as React.CSSProperties) : undefined);
  const enter = fresh ? "summary-in" : "";
  const n = s.summary.points.length;
  return (
    <div className="an-sum-told">
      {headline && (
        <p style={at(0)} className={`an-sum-gist ${enter}`}>
          {s.summary.headline}
        </p>
      )}
      {n > 0 && (
        <ul role="list" className="an-sum-pts">
          {s.summary.points.map((p, i) => (
            <li key={i} style={at(140 + i * 90)} className={enter}>
              {p}
            </li>
          ))}
        </ul>
      )}
      {s.summary.next && (
        <p style={at(200 + n * 90)} className={`an-sum-next ${enter}`}>
          <ArrowRightIcon size={14} />
          <b>{tr(NEXT[noun] ?? NEXT.week)}</b> {s.summary.next}
        </p>
      )}
    </div>
  );
}
