"use client";

import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { ymd, type WeekStart } from "@/lib/dates";
import { m, num, tr, trn } from "@/lib/i18n";
import { periodBounds, type Period } from "@/lib/stats";
import { SUMMARY_ESTIMATE, toUnlock, UNLOCK } from "@/lib/summaries";
import type { Task } from "@/lib/types";
import { useAiGate } from "../AiConsent";
import { HistoryIcon, SidebarIcon, SparkIcon, XIcon } from "../icons";
import { motion, reducedMotion } from "../motion";
import { IconButton, Modal } from "../ui";
import { days } from "./numbers";
import { vars } from "./Pointed";
import { SummaryBody, writtenAt } from "./SummaryBody";
import { SummaryDock, type Place } from "./SummaryDock";
import { SummaryHistory } from "./SummaryHistory";
import { summaryInput } from "./summaryInput";
import { leaveSummary, readSummaries, summaryKey, useSummary, writeSummary } from "./summaryStore";
import { useSummaryLens } from "./useSummaryLens";
import { periodWords } from "./words";

const PROBLEMS: Record<string, string> = {
  not_configured: m("The summary isn’t set up on this server yet."),
  refused: m("This one couldn’t be summarized."),
  busy: m("Claude is busy right now. Try again in a moment."),
  failed: m("The summary didn’t come through. Try again."),
  offline: m("You’re offline. Try again when you’re back."),
  unread: m("The summary didn’t load. Check your connection."),
};

/**
 * The AI summary of the period on screen: a sidebar on the right of Analytics (a sheet on a phone), opened from the bar.
 * Once written, it is a few plain lines on how the period went, by Claude from the page's own numbers and task titles,
 * kept on the server so that it reads the same anywhere.
 *
 * It waits for the period to have something in it: UNLOCK tasks done (8 for a week, 32 for a month, 128 for a year), and
 * as many more after each summary before the next. Until then a line fills towards it; the button is there only when it
 * can be pressed. Its press sends a ring of liquid glass over the page (lens.ts), and behind the ring Claude is already
 * reading. Every summary written can be read again, or deleted, in the history.
 */
export function AiSummary({
  account,
  period,
  offset,
  todayKey,
  weekStart,
  firstDay,
  ready,
  byDate,
  left,
  onSpent,
  place,
  open,
  onClose,
}: {
  account: string;
  period: Period;
  offset: number;
  todayKey: string;
  weekStart: WeekStart;
  firstDay: string | null;
  /** The period's tasks have come from the server (until then nothing is offered, nor said to be missing). */
  ready: boolean;
  byDate: (key: string) => Task[];
  /** Today's AI tokens left; null: not known yet. */
  left: number | null;
  /** Some of them may have been spent. */
  onSpent: () => void;
  place: Place;
  open: boolean;
  onClose: () => void;
}) {
  // (weekStart: the date helpers read it.)
  const { start, end } = useMemo(() => periodBounds(period, offset, todayKey), [period, offset, todayKey, weekStart]);
  const key = summaryKey(account, period, ymd(start));
  const { state, writing, problem, fresh } = useSummary(key);
  const [history, setHistory] = useState(false);
  // Until the person allows the AI, the button asks first (AiConsent.tsx).
  const gate = useAiGate();
  const panel = useRef<HTMLElement>(null);
  const words = useRef<HTMLDivElement>(null);

  // The periods a step away are asked for along with this one, so each has its summary there when it comes on screen.
  // (Opened again: what couldn't be read is asked for again.)
  useEffect(() => {
    const at = (p: Period, o: number) => `${p}:${ymd(periodBounds(p, o, todayKey).start)}`;
    void readSummaries(account, [...new Set([at(period, offset), at(period, offset - 1), at("week", 0), at("month", 0), at("year", 0)])]);
  }, [account, period, offset, todayKey, weekStart, open]);
  // (Closed, another period on screen, or a new day: what was seen here is not news any more.)
  useEffect(() => (open ? () => leaveSummary(key) : undefined), [open, key, todayKey]);

  const done = useMemo(() => {
    let n = 0;
    for (const d of days(start, end)) for (const t of byDate(ymd(d))) if (t.done) n += 1;
    return n;
  }, [start, end, byDate]);

  const now = offset === 0;
  const current = state?.current ?? null;
  const toGo = state && ready ? toUnlock(period, done, state.since) : null;
  const spent = problem?.error === "limit" || (left !== null && left < SUMMARY_ESTIMATE);
  const can = toGo === 0 && !spent && !writing;
  const trouble =
    !problem || writing || problem.error === "limit"
      ? null
      : problem.error !== "locked"
        ? tr(PROBLEMS[problem.error] ?? PROBLEMS.failed)
        : // The server counts the tasks itself. Where the page knows it by now too, the page says it.
          toGo === 0 && problem.toGo
          ? trn(problem.toGo, "Unlocks after {n} more task done", "Unlocks after {n} more tasks done")
          : null;

  // A sheet stands still while Claude reads, as tall as it was, and rises to its new height with what was written.
  const [tall, setTall] = useState(0);
  const sheet = place === "sheet";
  useLayoutEffect(() => {
    if (!fresh || !sheet || reducedMotion()) return;
    const window = panel.current?.closest<HTMLElement>("[role='dialog']");
    const grown = (words.current?.offsetHeight ?? 0) - tall;
    if (tall && grown > 0) window?.animate([{ transform: `translateY(${grown}px)` }, { transform: "none" }], { duration: motion().move, easing: motion().out });
  }, [fresh, sheet, tall]);

  const lens = useSummaryLens(panel, { of: key, open, sheet: can && open && sheet });
  const write = () => {
    // (The button goes; whoever pressed it with a key goes on from the panel.)
    panel.current?.focus({ preventScroll: true });
    setTall(words.current?.offsetHeight ?? 0);
    void writeSummary(account, summaryInput(period, offset, todayKey, firstDay, byDate)).then(onSpent);
  };

  const button = (words: string) => (
    <button
      type="button"
      {...(gate.allowed ? lens.near : {})}
      onClick={(e) => (gate.allowed ? (lens.play(e), write()) : gate.ask(write))}
      className={current ? "an-again" : "an-write"}
    >
      <SparkIcon size={current ? 13 : 15} />
      {words}
    </button>
  );
  const tomorrow = <p className="an-fine">{tr("That’s all of today’s AI tokens. More tomorrow.")}</p>;

  const reading = (
    <div aria-hidden="true" className="an-reading">
      <p>{tr("Claude is reading your tasks…")}</p>
      {[94, 58, 90, 66, 92, 48].map((w, i) => (
        <i key={i} style={vars({ "--w": `${w}%`, "--i": i })} />
      ))}
    </div>
  );
  const written = current && (
    <>
      <SummaryBody of={current} fresh={fresh === current.id} />
      <footer>
        {trouble && <p className="an-trouble">{trouble}</p>}
        <div className="an-fine">
          <p>{tr("Written {when}", { when: writtenAt(current.createdAt) })}</p>
          {now && !!toGo && <p>{trn(toGo, "A new one after {n} more task done", "A new one after {n} more tasks done")}</p>}
        </div>
        {can ? button(tr("Write again")) : toGo === 0 && tomorrow}
      </footer>
    </>
  );
  const intro = toGo !== null && (
    <>
      <p className="an-lead">{now ? tr("How it’s going, in a few lines from Claude.") : tr("How it went, in a few lines from Claude.")}</p>
      {trouble && <p className="an-trouble">{trouble}</p>}
      {can ? (
        button(tr("Summarize"))
      ) : toGo === 0 ? (
        tomorrow
      ) : now ? (
        <>
          <p className="an-meter">
            <i aria-hidden="true" style={vars({ "--part": Math.max(0, 1 - toGo / UNLOCK[period]) })} />
            {num(Math.max(0, UNLOCK[period] - toGo))}/{num(UNLOCK[period])}
          </p>
          <p className="an-fine">{trn(toGo, "Unlocks after {n} more task done", "Unlocks after {n} more tasks done")}</p>
        </>
      ) : (
        <p className="an-fine">{state?.since == null ? tr("Too few tasks done for a summary.") : tr("Its summary was deleted.")}</p>
      )}
    </>
  );

  const body = (
    // (On a phone it is the sheet that has the name.)
    <section ref={panel} id="ai-summary-panel" tabIndex={-1} aria-labelledby={sheet ? undefined : "ai-summary"} aria-busy={writing} className="an-summary">
      <header>
        <SparkIcon size={16} className={current ? "an-lit" : undefined} />
        <h2 id="ai-summary">{tr("AI summary")}</h2>
        <span>{periodWords(period, offset, todayKey).name}</span>
        {!!state?.total && (
          <IconButton label={tr("Summary history")} size="sm" aria-haspopup="dialog" onClick={() => setHistory(true)}>
            <HistoryIcon size={15} />
          </IconButton>
        )}
        {sheet ? (
          <IconButton label={tr("Close")} size="sm" onClick={onClose}>
            <XIcon size={15} />
          </IconButton>
        ) : (
          <IconButton label={tr("Hide AI summary")} tip={tr("Hide AI summary (])")} size="sm" onClick={onClose}>
            <SidebarIcon size={16} className="-scale-x-100" />
          </IconButton>
        )}
      </header>
      {/* (Another period starts at the top, and each state comes in softly in the place of the last one.) */}
      <div key={key} ref={words} style={{ minHeight: writing && sheet ? tall : undefined }} className="an-summary-body">
        <div key={writing ? "reading" : (current?.id ?? "intro")}>{writing ? reading : (written ?? (state ? intro : trouble && <p className="an-trouble">{trouble}</p>))}</div>
      </div>
      <p role="status" className="sr-only">
        {writing ? tr("Claude is reading your tasks…") : fresh ? tr("The summary is ready.") : trouble}
      </p>
    </section>
  );

  return (
    <>
      {!sheet ? (
        <SummaryDock place={place} open={open} onClose={onClose}>
          {body}
        </SummaryDock>
      ) : (
        open && (
          <Modal label={tr("AI summary")} sheet onClose={onClose} className="an-sheet">
            {body}
          </Modal>
        )
      )}
      {history && <SummaryHistory onClose={() => setHistory(false)} />}
    </>
  );
}
