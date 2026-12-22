"use client";

import { useEffect, useId, useRef, useState } from "react";
import { AGENT_TOKENS, allowanceResets, DAILY_TOKENS } from "@/lib/allowance";
import { formatShort, formatTime, parseYmd } from "@/lib/dates";
import type { Usage } from "@/lib/types";
import { num, tr, trn } from "@/lib/i18n";
import { GAP, Group, Row } from "./sheet";
import { SoonTag } from "./Soon";
import { chartScale, PLOT, usageFigures, type UsageDay } from "./usage";

const DAYS = 14;

/** "Nov 14" for a UTC day key. */
const dayLabel = (key: string) => formatShort(parseYmd(key));

/** When the allowance starts over (midnight UTC), on the person's own clock: "1:00 AM". */
const resetsAt = () => formatTime(allowanceResets());

/**
 * Usage: a page of Settings (since 2026-12-17; it was in the account's menu), on what the AI has used. Today against the day's allowance,
 * the last two weeks day by day with a few figures drawn from them, what things cost, and the plan without a limit
 * that is on its way. Settings' page gives it its margins and scrolls it.
 */
export function UsagePage() {
  const [usage, setUsage] = useState<Usage | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let live = true;
    fetch(`/api/usage?history=${DAYS}`)
      .then((r) => (r.ok ? (r.json() as Promise<Usage>) : Promise.reject()))
      .then((u) => live && setUsage(u))
      .catch(() => live && setFailed(true));
    return () => {
      live = false;
    };
  }, []);

  const t = usage?.today;
  const limit = t?.limit ?? DAILY_TOKENS;
  return (
    <div aria-busy={!usage && !failed}>
        {failed ? (
          <p className="py-10 text-center text-footnote text-ink-2">{tr("Usage didn’t load. Check your connection and try again.")}</p>
        ) : (
          <>
            {/* Today, against the day's allowance: the bar is full at the allowance and stays full past it. */}
            <Group label={tr("Today")} className="mt-1">
              <p className="mt-0.5 flex items-baseline gap-2">
                <span className="-ml-px tabular font-display text-[34px] leading-10 font-semibold tracking-[-0.025em] text-ink">{t ? num(t.used) : "–"}</span>
                <span className="text-footnote text-ink-3">{tr("of {n} tokens", { n: num(limit) })}</span>
              </p>
              <div
                role="img"
                aria-label={t ? tr("{used} of {limit} tokens used today", { used: num(t.used), limit: num(t.limit) }) : tr("Loading")}
                className="mt-3 h-1.5 overflow-hidden rounded-[3px] bg-line-2"
              >
                <div
                  className="h-full origin-left rounded-[3px] bg-ink transition-transform duration-(--duration-data) ease-out"
                  style={{ transform: `scaleX(${t ? Math.min(1, t.used / t.limit) : 0})` }}
                />
              </div>
              <p className="mt-2 tabular text-caption text-ink-3">{t ? `${tr("{n} left", { n: num(t.left) })} · ${tr("starts over at {time}", { time: resetsAt() })}` : "\u00a0"}</p>
            </Group>

            <LastDays days={usage?.history ?? null} limit={limit} />

            <section aria-label={tr("Unlimited")} className={GAP}>
              <p className="flex items-center gap-2 text-body font-semibold text-ink">
                {tr("Unlimited")}
                <SoonTag />
              </p>
              <p className="mt-1 text-footnote text-pretty text-ink-3">{tr("A subscription without the daily limit is on its way: speak and summarize as much as you like.")}</p>
            </section>
          </>
        )}
    </div>
  );
}

/**
 * The last two weeks, a bar a day (today last) against the day's allowance (the dashed line, which the bars stand in front
 * of: a day past it rises above it whole), and a few figures. The mouse moving to a day, a finger sliding to it or the
 * arrow keys reaching it says what it used in the heading's row, where the average was: nothing floats over the chart. A
 * click or a tap keeps the day there, the next one lets it go. The darkest bar is the day the heading speaks of: today,
 * until another one is read. `days` is null while loading.
 */
function LastDays({ days, limit }: { days: UsageDay[] | null; limit: number }) {
  // The day that was pressed, and the one being looked at now.
  const [kept, setKept] = useState<number | null>(null);
  const [over, setOver] = useState<number | null>(null);
  const at = over ?? kept;
  // The bar the mouse is on, so that it reads a day as it comes to it, and not a day it only happens to rest on (Usage
  // opened under it, or the day was just let go).
  const column = useRef<number | null>(null);
  // A finger on the bars: where it came down, whether it slides, and the day that was kept before.
  const finger = useRef<{ from: number; slides: boolean; before: number | null } | null>(null);
  const bars = useRef<HTMLDivElement>(null);
  const heading = useId();
  const list = days ?? [];
  const last = list.length - 1;
  const scale = chartScale(list, limit);
  const figures = usageFigures(list);
  const dayName = (i: number) => (i === last ? tr("Today") : dayLabel(list[i].day));
  const reading = at !== null ? list[at] : undefined;

  const onKeyDown = (e: React.KeyboardEvent) => {
    const all = [...(bars.current?.querySelectorAll<HTMLElement>("button") ?? [])];
    const from = all.indexOf(e.target as HTMLElement);
    const to = { ArrowLeft: from - 1, ArrowRight: from + 1, Home: 0, End: last }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    all[to]?.focus();
  };
  const press = (i: number, e: React.MouseEvent) => {
    // The second click of a double click, and the lift of a finger that slid to another day, press nothing.
    if (e.detail > 1 || (e.detail && finger.current?.slides)) return;
    column.current = i;
    setKept(kept === i ? null : i);
    setOver(kept === i ? null : i);
  };
  const dayUnder = (e: React.PointerEvent) => {
    const box = e.currentTarget.getBoundingClientRect();
    return Math.min(last, Math.max(0, Math.floor(((e.clientX - box.left) / box.width) * DAYS)));
  };
  const onPointerMove = (e: React.PointerEvent) => {
    const i = dayUnder(e);
    if (e.pointerType === "mouse" || !e.buttons) {
      if (i !== column.current) setOver(i);
      column.current = i;
    } else if (finger.current && e.isPrimary && (finger.current.slides || i !== finger.current.from)) {
      finger.current.slides = true;
      setOver(null);
      setKept(i);
    }
  };

  return (
    <section aria-labelledby={heading} className={GAP}>
      <div className="flex items-baseline justify-between gap-3">
        <h3 id={heading} className="flex-none text-caption font-semibold text-ink-3">
          {tr("Last {n} days", { n: num(DAYS) })}
        </h3>
        {/* The day's own button says the same to assistive tech. */}
        <span aria-hidden={reading ? true : undefined} className="min-w-0 truncate tabular text-caption text-ink-3">
          {reading && at !== null ? (
            <>
              {dayName(at)} · <b className="font-semibold text-ink">{trn(reading.tokens, "{n} token", "{n} tokens")}</b>
              {reading.requests > 0 && ` · ${trn(reading.requests, "{n} request", "{n} requests")}`}
            </>
          ) : days ? (
            tr("{n} a day on average", { n: num(figures.average) })
          ) : (
            ""
          )}
        </span>
      </div>
      <p className="mt-3 flex items-center gap-1.5 tabular text-caption-2 text-ink-3">
        <span aria-hidden="true" className="w-3.5 border-t border-dashed border-ink-3" />
        {tr("The day’s {n}", { n: num(limit) })}
      </p>

      <div className="relative mt-2 border-b border-line-2" style={{ height: PLOT }}>
        {/* The allowance, in the dashes of its key. */}
        <span aria-hidden="true" className="pointer-events-none absolute inset-x-0 z-1 border-t border-dashed border-ink-3" style={{ top: scale.line }} />
        <div
          ref={bars}
          role="group"
          aria-labelledby={heading}
          onKeyDown={onKeyDown}
          onPointerDown={(e) => {
            if (!days || !e.isPrimary) return;
            finger.current = e.pointerType === "mouse" ? null : { from: dayUnder(e), slides: false, before: kept };
          }}
          onPointerMove={days ? onPointerMove : undefined}
          onPointerCancel={() => {
            // The browser took the finger for a scroll or a pinch: the day that was there before comes back.
            if (finger.current?.slides) setKept(finger.current.before);
            finger.current = null;
          }}
          onPointerLeave={(e) => {
            if (e.pointerType !== "mouse" && e.buttons) return;
            column.current = null;
            setOver(null);
          }}
          className="-mx-[3px] grid h-full touch-pan-y touch-pinch-zoom"
          style={{ gridTemplateColumns: `repeat(${DAYS}, minmax(0, 1fr))` }}
        >
          {(days ?? Array.from({ length: DAYS }, () => null)).map((d, i) => {
            const lit = at === i;
            const dark = at === null ? i === last : lit;
            return (
              <button
                key={d?.day ?? i}
                type="button"
                tabIndex={d && i === (at ?? last) ? 0 : -1}
                disabled={!d}
                aria-pressed={d ? kept === i : undefined}
                aria-label={
                  d
                    ? `${dayName(i)}: ${trn(d.tokens, "{n} token", "{n} tokens")}${d.requests > 0 ? `, ${trn(d.requests, "{n} request", "{n} requests")}` : ""}`
                    : undefined
                }
                onClick={(e) => press(i, e)}
                onFocus={(e) => e.currentTarget.matches(":focus-visible") && setOver(i)}
                onBlur={() => setOver(null)}
                className="group flex h-full min-w-0 cursor-default justify-center outline-none"
              >
                <span
                  className={`flex h-full w-[calc(100%-6px)] items-end justify-center rounded-t-[5px] transition-colors duration-(--duration-fast) group-focus-visible:outline-2 group-focus-visible:outline-offset-1 group-focus-visible:outline-ink ${
                    lit ? "bg-surface-3" : ""
                  }`}
                >
                  {!d ? (
                    <span className="skeleton w-[min(19px,70%)] rounded-t-[3px]" style={{ height: `${18 + ((i * 37) % 46)}%`, animationDelay: `${i * 40}ms` }} />
                  ) : d.tokens > 0 ? (
                    <span
                      className={`relative z-2 w-[min(19px,70%)] origin-bottom rounded-t-[3px] transition-colors duration-(--duration-fast) ${dark ? "bg-ink" : "bg-ink-3"}`}
                      style={{ height: scale.bar(d.tokens), animation: `grow-y var(--duration-data) ${i * 18}ms var(--ease-out) both` }}
                    />
                  ) : (
                    <span className={`h-[2px] w-[min(19px,70%)] rounded-[1px] transition-colors duration-(--duration-fast) ${lit ? "bg-ink" : "bg-line-2"}`} />
                  )}
                </span>
              </button>
            );
          })}
        </div>
      </div>
      <div aria-hidden="true" className="mt-1.5 flex justify-between text-caption-2 text-ink-3">
        <span>{days?.length ? dayLabel(days[0].day) : "\u00a0"}</span>
        <span>{days ? tr("Today") : ""}</span>
      </div>

      <div className="mt-4">
        <Row title={tr("Last 7 days")}>
          <span className="flex-none tabular text-body text-ink-3">{days ? trn(figures.week, "{n} token", "{n} tokens") : "–"}</span>
        </Row>
        <Row title={tr("Busiest day")} sep>
          <span className="flex-none tabular text-body text-ink-3">
            {figures.busiest ? `${dayLabel(figures.busiest.day)} · ${trn(figures.busiest.tokens, "{n} token", "{n} tokens")}` : days ? tr("Nothing yet") : "–"}
          </span>
        </Row>
        <Row title={tr("Days with AI")} sep>
          <span className="flex-none tabular text-body text-ink-3">
            {days ? `${tr("{done} of {total}", { done: num(figures.active), total: num(DAYS) })} · ${trn(figures.requests, "{n} request", "{n} requests")}` : "–"}
          </span>
        </Row>
      </div>
      <p className="mt-1.5 text-footnote text-pretty text-ink-3">
        {tr(
          "Speaking tasks, sorting them, the AI summary and the steps planned for your goals all draw on the same {n} tokens a day. A minute of speech takes about {speech}, sorting it about {sorting}, a summary about {summary} and a week of steps for your goals about {steps}. The agent has {agent} tokens a day of its own, enough for about ten plans.",
          {
            n: num(limit),
            speech: num(1000),
            sorting: num(2000),
            summary: num(3000),
            steps: num(1000),
            agent: num(AGENT_TOKENS),
          },
        )}
      </p>
    </section>
  );
}
