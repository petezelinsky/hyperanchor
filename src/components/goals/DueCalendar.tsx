"use client";

import { useState } from "react";
import { addDays, formatLong, monthGrid, MONTHS, parseYmd, weekdayNames, ymd } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { ChevronLeft, ChevronRight } from "../icons";
import { IconButton } from "../ui";
import { dueLong } from "./words";

/**
 * The month to pick a goal's day from: the app's own month, with days gone by out of reach. The day picked is the
 * black tile; today has an outline.
 */
export function DueCalendar({
  value,
  todayKey,
  around,
  large = false,
  plain = false,
  onPick,
  onClear,
}: {
  /** The day picked, if one is. */
  value: string | null;
  todayKey: string;
  /** A day in the month to open on. */
  around: string;
  /** Phones: bigger days to tap. */
  large?: boolean;
  /** Only the month, without the line about the deadline under it (the Roadmap picks a step's day here). */
  plain?: boolean;
  onPick: (day: string) => void;
  onClear?: () => void;
}) {
  const [at, setAt] = useState(() => {
    const d = parseYmd(value ?? around);
    return { y: d.getFullYear(), m: d.getMonth() };
  });
  const { start, rows } = monthGrid(at.y, at.m);
  const shift = (n: number) => setAt(({ y, m }) => ({ y: new Date(y, m + n, 1).getFullYear(), m: new Date(y, m + n, 1).getMonth() }));
  const first = parseYmd(todayKey);
  const earliest = at.y === first.getFullYear() && at.m === first.getMonth();
  return (
    <div>
      <div className="flex h-8 items-center justify-between pl-2">
        <span className={`font-semibold ${large ? "text-body" : "text-footnote"}`}>
          {MONTHS[at.m]} <span className="font-normal text-ink-3">{at.y}</span>
        </span>
        <span className="flex h-8 items-center rounded-sm bg-surface shadow-[inset_0_0_0_1px_var(--line-2)]">
          <IconButton label={tr("Previous month")} onClick={() => shift(-1)} disabled={earliest} className="rounded-r-none!">
            <ChevronLeft size={14} />
          </IconButton>
          <IconButton label={tr("Next month")} onClick={() => shift(1)} className="rounded-l-none! border-l border-line-2">
            <ChevronRight size={14} />
          </IconButton>
        </span>
      </div>
      <div className="mt-1.5 grid grid-cols-7 text-center text-caption-2 font-medium tracking-[0.02em] text-ink-3">
        {weekdayNames("letter").map((d, i) => (
          <span key={i} className="flex h-6 items-center justify-center">
            {d}
          </span>
        ))}
      </div>
      <div className="grid grid-cols-7">
        {Array.from({ length: rows * 7 }, (_, i) => {
          const d = addDays(start, i);
          const key = ymd(d);
          const past = key < todayKey;
          const sel = key === value;
          const out = d.getMonth() !== at.m;
          return (
            <button
              key={key}
              type="button"
              disabled={past}
              onClick={() => onPick(key)}
              aria-label={formatLong(d)}
              aria-pressed={sel}
              data-autofocus={plain && key === (value ?? todayKey) ? "" : undefined}
              className={`group relative flex items-center justify-center disabled:pointer-events-none ${large ? "h-11" : "h-[34px]"}`}
            >
              <span
                className={`tabular flex items-center justify-center rounded-sm transition-colors duration-(--duration-fast) ${large ? "size-10 text-callout" : "size-[30px] text-footnote"} ${
                  sel
                    ? "bg-primary font-semibold text-on-primary"
                    : past
                      ? "text-ink-4"
                      : `group-hover:bg-surface-3 ${out ? "text-ink-3" : "font-medium text-ink"} ${key === todayKey ? "shadow-[inset_0_0_0_1px_var(--ink-3)]" : ""}`
                }`}
              >
                {d.getDate()}
              </span>
            </button>
          );
        })}
      </div>
      {!plain && (
        <div className="mt-1 flex min-h-8 items-center justify-between gap-3 border-t border-line px-2 pt-1 text-caption text-ink-2">
          <span>{value ? dueLong({ due: value, dueKind: "day" }, todayKey) : tr("Pick a day, or keep it rough")}</span>
          {value && (
            <button type="button" onClick={onClear} className="tap relative font-medium text-ink underline decoration-ink-4 underline-offset-[3px] hover:decoration-current">
              {tr("Clear date")}
            </button>
          )}
        </div>
      )}
    </div>
  );
}
