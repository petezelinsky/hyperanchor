"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import type { SummaryInput } from "@/lib/summary";
import { toUnlock, UNLOCK, type SavedSummary, type SummaryState } from "@/lib/summaries";
import type { Usage } from "@/lib/types";
import { getLang, m, num, tr, trn } from "@/lib/i18n";
import { ChevronDown, HistoryIcon, SparkIcon } from "../icons";
import { LiquidLens } from "../lens";
import { motion, reducedMotion } from "../motion";
import { Accordion } from "../ui";
import { writtenAt } from "./SummaryBody";
import { SummaryHistory } from "./SummaryHistory";

/** About what a summary costs (the server sets this much aside, and counts what it really cost). */
const ABOUT = 3000;

const HIDDEN = "hyperanchor:summary-hidden";

/** Each period's state, kept while the page is open: coming back to a period shows its summary at once. */
const known = new Map<string, SummaryState>();

/**
 * Asks for several periods' states at once (the week, month and year on screen), so switching between them finds each
 * summary already there instead of opening a moment later.
 */
export function preloadSummaries(account: string, keys: string[]) {
  const missing = keys.filter((k) => !known.has(`${account}:${k}`));
  if (!missing.length) return;
  fetch(`/api/summaries?keys=${missing.join(",")}`)
    .then((r) => (r.ok ? (r.json() as Promise<{ states: Record<string, SummaryState> }>) : null))
    .then((b) => {
      if (b) for (const [k, s] of Object.entries(b.states)) if (!known.has(`${account}:${k}`)) known.set(`${account}:${k}`, s);
    })
    .catch(() => {});
}

const PROBLEMS: Record<string, string> = {
  limit: m("That’s all of today’s AI tokens. More tomorrow."),
  not_configured: m("The summary isn’t set up on this server yet."),
  refused: m("This one couldn’t be summarized."),
  busy: m("Claude is busy right now. Try again in a moment."),
  failed: m("The summary didn’t come through. Try again."),
  offline: m("You’re offline. Try again when you’re back."),
};

/** A period in a sentence about itself, whole (each language builds "this week" its own way). */
const WORDS = {
  when: { week: m("this week|when"), month: m("this month|when"), year: m("this year|when") },
  then: { week: m("that week|when"), month: m("that month|when"), year: m("that year|when") },
  reading: { day: m("Claude is reading your day…"), week: m("Claude is reading your week…"), month: m("Claude is reading your month…"), year: m("Claude is reading your year…") },
  going: {
    day: m("How this day went, in a few lines, written by Claude."),
    week: m("How this week is going, in a few lines, written by Claude."),
    month: m("How this month is going, in a few lines, written by Claude."),
    year: m("How this year is going, in a few lines, written by Claude."),
  },
  went: {
    day: m("How this day went, in a few lines, written by Claude."),
    week: m("How that week went, in a few lines, written by Claude."),
    month: m("How that month went, in a few lines, written by Claude."),
    year: m("How that year went, in a few lines, written by Claude."),
  },
} as const;

/** What the one thing to try is for. */
const NEXT: Record<string, string> = { day: m("Next day:"), week: m("Next week:"), month: m("Next month:"), year: m("Next year:") };

/** Height follows the content: when what's inside changes (a skeleton becomes a summary), the box grows to it smoothly. */
function Morph({ k, children }: { k: string; children: React.ReactNode }) {
  const ref = useRef<HTMLDivElement>(null);
  const last = useRef<number | null>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const h = el.offsetHeight;
    const from = last.current;
    last.current = h;
    if (from == null || from === h || reducedMotion()) return;
    const a = el.animate([{ height: `${from}px`, overflow: "hidden" }, { height: `${h}px`, overflow: "hidden" }], { duration: 460, easing: motion().out });
    return () => a.cancel();
  }, [k]);
  return <div ref={ref}>{children}</div>;
}

/** While Claude reads: the shape of a few lines, with a soft band of light passing over them. */
function Skeleton() {
  return (
    <div aria-hidden="true" className="an-ai-skel">
      {[92, 84, 58].map((w, i) => (
        <span key={i} className="skeleton" style={{ width: `${w}%`, animationDelay: `${i * 120}ms` }} />
      ))}
    </div>
  );
}

/**
 * What Claude wrote, across the card under its name: the gist, then what it saw, as one paragraph; then the one thing
 * to try. Freshly written, each part comes into focus in turn.
 */
function Told({ s, noun, fresh }: { s: SavedSummary; noun: string; fresh: boolean }) {
  const at = (ms: number) => (fresh ? ({ animationDelay: `${ms}ms` } as React.CSSProperties) : undefined);
  const enter = fresh ? "summary-in" : "";
  const n = s.summary.points.length;
  return (
    <div className="an-ai-body">
      <p className="an-ai-text">
        <b style={at(0)} className={enter}>
          {s.summary.headline}
        </b>
        {s.summary.points.map((p, i) => (
          <span key={i} style={at(140 + i * 90)} className={enter}>
            {" "}
            {p}
          </span>
        ))}
      </p>
      {s.summary.next && (
        <p style={at(200 + n * 90)} className={`an-ai-next ${enter}`}>
          <b>{tr(NEXT[noun] ?? NEXT.week)}</b> {s.summary.next}
        </p>
      )}
    </div>
  );
}

/**
 * The AI summary, first on Analytics: one slim row (what it is, and Summarize) until it is written; then a few plain
 * lines on how the period went, written by Claude from the page's own numbers and task titles, within the day's token
 * allowance, and kept on the server so it reads the same anywhere.
 *
 * It waits for the period to have something in it: UNLOCK tasks done (8 for a week, 32 for a month, 128 for a year),
 * and after each summary as many more again before the next one. Until then the button is off and says, on hover (or
 * on a tap), how many are still to go. A summary can be hidden; once there are two, they gather in a history where each
 * can be read again or deleted. The press that asks for one sends a ring of liquid glass over the page (lens.ts) while
 * the card opens on a skeleton, which grows into the summary as it comes into focus.
 */
export function AiSummary({ input, done, noun, account }: { input: SummaryInput & { start: string; end: string }; done: number; noun: string; account: string }) {
  const { period, start } = input;
  const key = `${account}:${period}:${start}`;
  const [state, setState] = useState<SummaryState | null>(() => known.get(key) ?? null);
  const [writing, setWriting] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [left, setLeft] = useState<number | null>(null);
  const [hidden, setHidden] = useState(false);
  const [fresh, setFresh] = useState<string | null>(null);
  const [history, setHistory] = useState(false);
  // While the lens plays over the page (on a picture of it), the card holds what it showed; what changed underneath
  // starts to show once the picture has faded, so the summary is seen arriving rather than appearing in a cut.
  const [held, setHeld] = useState(false);
  const alive = useRef(true);
  const panel = useRef<HTMLElement>(null);
  const lens = useRef<LiquidLens | null>(null);
  // Every redraw of the page counts as a change: a picture taken before it is not played.
  const drawn = useRef(0);
  useEffect(() => {
    drawn.current += 1;
  });

  useEffect(() => {
    alive.current = true;
    try {
      setHidden(localStorage.getItem(HIDDEN) === "1");
      // Summaries used to be kept in this browser; they live on the server now, so the old copies go.
      for (const k of Object.keys(localStorage)) if (k.startsWith("hyperanchor:summary:")) localStorage.removeItem(k);
    } catch {}
    fetch("/api/usage")
      .then((r) => (r.ok ? (r.json() as Promise<Usage>) : null))
      .then((u) => alive.current && u && setLeft(u.today.left))
      .catch(() => {});
    return () => {
      alive.current = false;
    };
  }, []);

  // The period's summary: what's known at once, then what the server says.
  useEffect(() => {
    setState(known.get(key) ?? null);
    setProblem(null);
    setFresh(null);
    let live = true;
    fetch(`/api/summaries?period=${period}&start=${start}`)
      .then((r) => (r.ok ? (r.json() as Promise<SummaryState>) : null))
      .then((s) => {
        if (!live || !s) return;
        known.set(key, s);
        setState(s);
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [key, period, start]);

  const keep = (s: SummaryState) => {
    known.set(key, s);
    setState(s);
  };

  // The lens: its picture of the page is taken once the page has settled, and again when it changes or the pointer comes
  // near the button; never at the press itself.
  useEffect(() => {
    if (!LiquidLens.supported()) return;
    const l = new LiquidLens(
      () => panel.current?.closest("main") ?? null,
      () => panel.current?.closest<HTMLElement>("[data-lens]") ?? null,
      () => String(drawn.current),
    );
    lens.current = l;
    return () => {
      l.destroy();
      lens.current = null;
    };
  }, []);
  useEffect(() => {
    const l = lens.current;
    if (!l) return;
    const w = window as Window & { requestIdleCallback?: (cb: () => void, o?: { timeout: number }) => number };
    const later = (ms: number) =>
      setTimeout(() => {
        if (w.requestIdleCallback) w.requestIdleCallback(() => void l.prepare(), { timeout: 2000 });
        else void l.prepare();
      }, ms);
    let timer = later(900);
    const scrolled = () => {
      clearTimeout(timer);
      timer = later(300);
    };
    window.addEventListener("scroll", scrolled, { capture: true, passive: true });
    window.addEventListener("resize", scrolled, { passive: true });
    return () => {
      clearTimeout(timer);
      window.removeEventListener("scroll", scrolled, { capture: true });
      window.removeEventListener("resize", scrolled);
    };
  }, [state, writing, problem, hidden]);

  const current = state?.current ?? null;
  const since = state?.since ?? null;
  const remaining = state ? toUnlock(period, done, since) : 0;
  const short = left !== null && left < ABOUT;
  const when = period === "day" ? (input.current ? tr("today") : tr("that day")) : tr((input.current ? WORDS.when : WORDS.then)[period]);

  const why = !state
    ? undefined
    : remaining > 0
      ? current || since != null
        ? trn(remaining, "Write again after {n} more task done {when}", "Write again after {n} more tasks done {when}", { when })
        : trn(remaining, "Finish {n} more task {when} to unlock the summary", "Finish {n} more tasks {when} to unlock the summary", { when })
      : short
        ? tr("Not enough AI tokens left today. More tomorrow.")
        : undefined;
  const can = !!state && !writing && !why;

  const write = async () => {
    setWriting(true);
    setProblem(null);
    setFresh(null);
    try {
      const res = await fetch("/api/summary", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(getLang() === "en" ? input : { ...input, lang: getLang() }) });
      if (!alive.current) return;
      if (res.status === 401) return window.location.reload();
      const body = (await res.json().catch(() => null)) as { saved?: SavedSummary | null; left?: number; error?: string; done?: number; need?: number } | null;
      if (!res.ok || !body?.saved) {
        if (body?.error === "locked" && typeof body.done === "number" && typeof body.need === "number") {
          // The server counts the period's tasks itself: its numbers stand.
          const n = body.need - body.done;
          setProblem(
            current
              ? trn(n, "{n} more task to finish {when} before the next summary.", "{n} more tasks to finish {when} before the next summary.", { when })
              : trn(n, "{n} more task to finish {when} before the summary.", "{n} more tasks to finish {when} before the summary.", { when }),
          );
        } else {
          setProblem(tr(PROBLEMS[body?.error ?? "failed"] ?? PROBLEMS.failed));
          if (body?.error === "limit") setLeft(0);
        }
      } else {
        const saved = body.saved;
        keep({ current: saved, since: saved.done, total: (state?.total ?? 0) + 1 });
        setFresh(saved.id);
        if (typeof body.left === "number") setLeft(body.left);
        if (hidden) toggleHidden(false);
      }
    } catch {
      if (alive.current) setProblem(tr(PROBLEMS.offline));
    }
    if (alive.current) setWriting(false);
  };

  const toggleHidden = (next = !hidden) => {
    setHidden(next);
    try {
      localStorage.setItem(HIDDEN, next ? "1" : "0");
    } catch {}
  };

  // The ring starts where the button is pressed (held: deeper); a key press sends a light one from the button's middle.
  const press = (e: React.PointerEvent<HTMLButtonElement>) => {
    if (e.button > 0 || !can || !lens.current) return;
    if (!lens.current.press(e.clientX, e.clientY)) return;
    const up = () => {
      lens.current?.release();
      window.removeEventListener("pointerup", up);
      window.removeEventListener("pointercancel", up);
    };
    window.addEventListener("pointerup", up);
    window.addEventListener("pointercancel", up);
  };
  const click = (e: React.MouseEvent<HTMLButtonElement>) => {
    if (!can) {
      // Off: a tap (no hover on phones) says why, under the row.
      if (why) setProblem(`${why}.`);
      return;
    }
    const l = lens.current;
    if (e.detail === 0 && l) {
      const r = e.currentTarget.getBoundingClientRect();
      l.tap(r.left + r.width / 2, r.top + r.height / 2);
    }
    if (l?.playing()) {
      setHeld(true);
      void l.ended().then(() => alive.current && setHeld(false));
    }
    void write();
  };

  // What the card's body shows: the skeleton while Claude reads, the summary, or nothing; held still under the lens.
  type View = { kind: "none" } | { kind: "skeleton" } | { kind: "summary"; s: SavedSummary; fresh: boolean };
  const actual: View = writing ? { kind: "skeleton" } : current && !hidden ? { kind: "summary", s: current, fresh: fresh === current.id } : { kind: "none" };
  const frozen = useRef<View>(actual);
  if (!held) frozen.current = actual;
  const view = held ? frozen.current : actual;
  // What it last showed stays in place while the body folds away (an empty box can't fold smoothly).
  const body = useRef<View>(view);
  if (view.kind !== "none") body.current = view;
  const shown = body.current;
  // The note's last words stay while it folds away.
  const said = useRef(problem);
  if (problem) said.current = problem;
  const note = said.current;

  const line = writing
    ? tr(WORDS.reading[period])
    : current
      ? [tr("Written {when}", { when: writtenAt(current.createdAt) }), trn(current.tokens, "{n} token", "{n} tokens"), hidden ? tr("hidden") : ""].filter(Boolean).join(" · ")
      : state && remaining > 0
        ? since != null
          ? trn(remaining, "The next summary unlocks after {n} more task done {when}.", "The next summary unlocks after {n} more tasks done {when}.", { when })
          : trn(UNLOCK[period], "Unlocks once {n} task is done {when}: {left} to go.", "Unlocks once {n} tasks are done {when}: {left} to go.", { when, left: remaining })
        : tr((input.current ? WORDS.going : WORDS.went)[period]);
  // The cost, on the button (the line stays one plain sentence).
  const cost = left === null ? tr("About {n} tokens.", { n: num(ABOUT) }) : tr("About {n} tokens of your {left} left today.", { n: num(ABOUT), left: num(left) });
  // Once written, the button only shows when another summary can be asked for.
  const button = writing || !current || can;

  return (
    <section ref={panel} aria-labelledby="ai-summary" aria-busy={writing} data-told={view.kind !== "none"} className="an-card an-ai">
      <div className="an-ai-row">
        <span aria-hidden="true" className="an-ai-i">
          <SparkIcon size={15} />
        </span>
        <div className="an-ai-t">
          <b id="ai-summary">{tr("AI summary")}</b>
          <p>{line}</p>
        </div>
        <div className="an-ai-acts">
          {!!state && state.total >= 2 && (
            <button type="button" onClick={() => setHistory(true)} aria-haspopup="dialog" data-tip={tr("Every summary written")} className="an-quiet">
              <HistoryIcon size={14} />
              {tr("History")}
            </button>
          )}
          {current && !writing && (
            <button type="button" onClick={() => toggleHidden()} aria-expanded={!hidden} className="an-quiet">
              {hidden ? tr("Show") : tr("Hide")}
              <ChevronDown size={13} className={`transition-transform duration-(--duration-base) ${hidden ? "" : "rotate-180"}`} />
            </button>
          )}
          {button && (
            <button
              type="button"
              aria-disabled={!can}
              data-busy={writing}
              onPointerEnter={(e) => e.pointerType === "mouse" && can && void lens.current?.prepare()}
              onFocus={(e) => e.currentTarget.matches(":focus-visible") && can && void lens.current?.prepare()}
              onPointerDown={press}
              onClick={click}
              data-tip={why ?? (can ? cost : undefined)}
              className="an-btn"
            >
              {writing ? <span aria-hidden="true" className="an-spin" /> : <SparkIcon size={15} />}
              {writing ? tr("Writing…") : current ? tr("Write again") : tr("Summarize")}
            </button>
          )}
        </div>
      </div>

      {/* A note under the row (why it's off, what went wrong) opens and closes the same way, so the chart never jumps. */}
      <Accordion open={!!problem && !writing} resize>
        <p role="status" className="an-ai-note">
          {note}
        </p>
      </Accordion>

      {/* The chart below takes the rest of the screen: it shrinks and grows with the summary, frame by frame. */}
      <Accordion open={view.kind !== "none"} resize>
        <Morph k={shown.kind === "summary" ? shown.s.id : shown.kind}>
          {shown.kind === "skeleton" ? <Skeleton /> : shown.kind === "summary" ? <Told s={shown.s} noun={noun} fresh={shown.fresh} /> : null}
        </Morph>
      </Accordion>

      {history && (
        <SummaryHistory
          onClose={() => setHistory(false)}
          onDeleted={(id) => {
            // Deleted here: the period shows no summary, and the next still waits (the count it was written at stays).
            known.forEach((s, k) => {
              const gone = s.current?.id === id;
              known.set(k, { ...s, current: gone ? null : s.current, total: Math.max(0, s.total - 1) });
            });
            const s = known.get(key);
            if (s) setState(s);
          }}
        />
      )}
    </section>
  );
}
