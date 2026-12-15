"use client";

import { useEffect, useId, useRef, useState } from "react";
import { MORNING_ABOUT, REQUEST_ABOUT } from "@/lib/agent";
import { allowanceResets, DAILY_TOKENS } from "@/lib/allowance";
import { formatShort, formatTime, parseYmd } from "@/lib/dates";
import type { Usage } from "@/lib/types";
import { num, tr, trn } from "@/lib/i18n";
import { Group, Row, SheetHead } from "./sheet";
import { SoonTag } from "./Soon";
import { Modal } from "./ui";
import { chartScale, PLOT, usageFigures, type UsageDay } from "./usage";

const DAYS = 14;

/** "Nov 14" for a UTC day key. */
const dayLabel = (key: string) => formatShort(parseYmd(key));

/** When the allowance starts over (midnight UTC), on the person's own clock: "1:00 AM". */
const resetsAt = () => formatTime(allowanceResets());

/**
 * Usage: a window of its own (from the account's menu), on what the AI has used. Today against the day's allowance,
 * the last two weeks day by day with a few figures drawn from them, what things cost, and the plan without a limit
 * that is on its way. Phones get the whole screen.
 */
export function UsageSheet({ onClose }: { onClose: () => void }) {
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
    <Modal label={tr("Usage")} onClose={onClose} fill className="flex flex-col overflow-hidden md:max-w-[560px]">
      <SheetHead title={tr("Usage")} onClose={onClose} />
      <div className="min-h-0 flex-initial overflow-y-auto overscroll-contain px-4 pb-6 md:px-6" aria-busy={!usage && !failed}>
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
                className="mt-3 h-1.5 overflow-hidden rounded-[3px] bg-groove"
              >
                <div
                  className="h-full origin-left rounded-[3px] bg-ink transition-transform duration-(--duration-data) ease-out"
                  style={{ transform: `scaleX(${t ? Math.min(1, t.used / t.limit) : 0})` }}
                />
              </div>
              <p className="mt-2 tabular text-caption text-ink-3">{t ? `${tr("{n} left", { n: num(t.left) })} · ${tr("starts over at {time}", { time: resetsAt() })}` : " "}</p>
            </Group>

            <LastDays days={usage?.history ?? null} limit={limit} />

            <section aria-label={tr("Unlimited")} className="mt-7">
              <p className="flex items-center gap-2 text-body font-semibold text-ink">
                {tr("Unlimited")}
                <SoonTag />
              </p>
              <p className="mt-1 text-footnote text-pretty text-ink-3">{tr("A subscription without the daily limit is on its way: speak and summarize as much as you like.")}</p>
            </section>
          </>
        )}
      </div>
    </Modal>
  );
}

/**
 * The last two weeks, a bar a day (today last, in ink) against the day's allowance (the dashed line), and a few figures.
 * Pointing at a day, tapping it or reaching it with the arrow keys says what it used in the heading's row, where the
 * average was: nothing floats over the chart. `days` is null while loading.
 */
function LastDays({ days, limit }: { days: UsageDay[] | null; limit: number }) {
  const [at, setAt] = useState<number | null>(null);
  // The day the Tab key lands on: today at first, then the last one reached.
  const [stop, setStop] = useState<number | null>(null);
  const bars = useRef<HTMLDivElement>(null);
  const heading = useId();
  const list = days ?? [];
  const last = list.length - 1;
  const scale = chartScale(list, limit);
  const figures = usageFigures(list);
  const dayName = (i: number) => (i === last ? tr("Today") : dayLabel(list[i].day));
  const reading = at !== null ? list[at] : undefined;

  const reach = (i: number) => {
    setStop(i);
    setAt(i);
    bars.current?.querySelectorAll<HTMLElement>("button")[i]?.focus();
  };
  const onKeyDown = (e: React.KeyboardEvent) => {
    const from = stop ?? last;
    const to = { ArrowLeft: from - 1, ArrowRight: from + 1, Home: 0, End: last }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    if (to >= 0 && to <= last) reach(to);
  };

  return (
    <section aria-labelledby={heading} className="mt-7">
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
        <div
          ref={bars}
          role="group"
          aria-labelledby={heading}
          onKeyDown={onKeyDown}
          onPointerLeave={(e) => e.pointerType === "mouse" && setAt(null)}
          className="-mx-[3px] grid h-full"
          style={{ gridTemplateColumns: `repeat(${DAYS}, minmax(0, 1fr))` }}
        >
          {(days ?? Array.from({ length: DAYS }, () => null)).map((d, i) => {
            const lit = at === i;
            return (
              <button
                key={d?.day ?? i}
                type="button"
                tabIndex={d && i === (stop ?? last) ? 0 : -1}
                disabled={!d}
                aria-label={
                  d
                    ? `${dayName(i)}: ${trn(d.tokens, "{n} token", "{n} tokens")}${d.requests > 0 ? `, ${trn(d.requests, "{n} request", "{n} requests")}` : ""}`
                    : undefined
                }
                onPointerEnter={(e) => d && e.pointerType === "mouse" && setAt(i)}
                onPointerDown={(e) => d && e.pointerType !== "mouse" && setAt(i)}
                onFocus={(e) => d && e.currentTarget.matches(":focus-visible") && reach(i)}
                onBlur={() => setAt(null)}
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
                      className={`w-[min(19px,70%)] origin-bottom rounded-t-[3px] transition-colors duration-(--duration-fast) ${i === last || lit ? "bg-ink" : "bg-ink-3"}`}
                      style={{ height: scale.bar(d.tokens), animation: `grow-y var(--duration-data) ${i * 18}ms var(--ease-out) both` }}
                    />
                  ) : (
                    <span className="h-[2px] w-[min(19px,70%)] rounded-[1px] bg-line-2" />
                  )}
                </span>
              </button>
            );
          })}
        </div>
        {/* The allowance, as the line the bars reach for; over the bars, so a day past it still shows where it is. */}
        <span aria-hidden="true" className="pointer-events-none absolute inset-x-0 border-t border-dashed border-ink-4" style={{ top: scale.line }} />
      </div>
      <div aria-hidden="true" className="mt-1.5 flex justify-between text-caption-2 text-ink-3">
        <span>{days?.length ? dayLabel(days[0].day) : " "}</span>
        <span>{days ? tr("Today") : ""}</span>
      </div>

      <div className="mt-4">
        <Row title={tr("Last 7 days")}>
          <span className="flex-none tabular text-body text-ink-3">{days ? trn(figures.week, "{n} token", "{n} tokens") : "–"}</span>
        </Row>
        <Row title={tr("Busiest day")} sep>
          <span className="flex-none tabular text-body text-ink-3">
            {figures.busiest ? `${dayLabel(figures.busiest.day)} · ${trn(figures.busiest.tokens, "{n} token", "{n} tokens")}` : days ? tr("nothing yet") : "–"}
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
          "Speaking tasks, sorting them, the AI summary, the steps planned for your goals and the agent all draw on the same {n} tokens a day. A minute of speech takes about {speech}, sorting it about {sorting}, a summary about {summary}, a week of steps for your goals about {steps}, the agent’s morning about {morning} and each answer or change about {change}.",
          {
            n: num(limit),
            speech: num(1000),
            sorting: num(2000),
            summary: num(3000),
            steps: num(1000),
            morning: num(MORNING_ABOUT),
            change: num(REQUEST_ABOUT),
          },
        )}
      </p>
    </section>
  );
}
