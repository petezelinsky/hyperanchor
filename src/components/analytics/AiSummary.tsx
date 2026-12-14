"use client";

import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import type { SummaryInput } from "@/lib/summary";
import { toUnlock, UNLOCK, type SavedSummary, type SummaryState } from "@/lib/summaries";
import type { Usage } from "@/lib/types";
import { getLang, m, num, tr, trn } from "@/lib/i18n";
import { ArrowRightIcon, HistoryIcon, SidebarIcon, SparkIcon, XIcon } from "../icons";
import { LiquidLens } from "../lens";
import { IconButton, Modal } from "../ui";
import { writtenAt } from "./SummaryBody";
import { SummaryHistory } from "./SummaryHistory";

/** About what a summary costs (the server sets this much aside, and counts what it really cost). */
const ABOUT = 3000;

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

/**
 * Where the summary is shown. On a computer it is a sidebar on the right of Analytics (TaskApp draws the sidebar and
 * hands over `slot`, the place inside it); on a phone it opens in a sheet. Open or not is the app's to say: the button
 * in the bar opens it, and so does ].
 */
export type Dock = {
  open: boolean;
  /** The place inside the sidebar on the right that the summary is drawn into (computers). */
  slot: HTMLElement | null;
  /** A phone: the summary opens in a sheet instead. */
  phone: boolean;
  onClose: () => void;
  /** Whether the period on screen has a summary written, or one being written (the button in the bar shows it). */
  onMark: (mark: SummaryMark) => void;
};

/** The period on screen: no summary yet, one written, or one being written. */
export type SummaryMark = "none" | "written" | "writing";

/**
 * The button in the bar that opens the summary: the sidebar's own header folded into the bar, its sign in a tile and
 * its name. The tile is filled once the period has a summary written (and its spark breathes while one is being
 * written), so a look says there's something to read; the sidebar's header does the same.
 */
export function SummaryToggle({ open, mark, onOpen }: { open: boolean; mark: SummaryMark; onOpen: () => void }) {
  return (
    <button
      type="button"
      data-summary-toggle=""
      data-mark={mark}
      onClick={onOpen}
      aria-expanded={open}
      aria-controls="ai-summary-panel"
      aria-label={mark === "written" ? tr("AI summary: one is written for this period") : mark === "writing" ? tr("AI summary: Claude is writing it") : tr("AI summary")}
      data-tip={tr("Show AI summary (])")}
      className="an-toggle tap @max-[380px]/appbar:w-8 @max-[380px]/appbar:justify-center @max-[380px]/appbar:px-0"
    >
      <span aria-hidden="true" className="an-sign">
        <SparkIcon size={13} />
      </span>
      <span className="@max-[380px]/appbar:hidden">{tr("AI summary")}</span>
    </button>
  );
}

/** While Claude reads: the shape of what it will write (the gist, three points, one thing to try), with light passing over it. */
function Skeleton() {
  return (
    <div aria-hidden="true" className="an-sum-skel">
      <span className="skeleton" style={{ width: "94%", height: 15 }} />
      <span className="skeleton" style={{ width: "58%", height: 15, marginTop: 10, animationDelay: "80ms" }} />
      <div className="an-sum-skel-pts">
        {[0, 1, 2].map((i) => (
          <div key={i}>
            <span className="skeleton" style={{ width: "92%", animationDelay: `${160 + i * 120}ms` }} />
            <span className="skeleton" style={{ width: "64%", animationDelay: `${220 + i * 120}ms` }} />
          </div>
        ))}
      </div>
      <span className="skeleton an-sum-skel-next" style={{ animationDelay: "560ms" }} />
    </div>
  );
}

/**
 * What Claude wrote: the gist, large; what it saw, numbered; the one thing to try, the one dark block. Freshly written,
 * each part comes into focus in turn.
 */
function Told({ s, noun, fresh }: { s: SavedSummary; noun: string; fresh: boolean }) {
  const at = (ms: number) => (fresh ? ({ animationDelay: `${ms}ms` } as React.CSSProperties) : undefined);
  const enter = fresh ? "summary-in" : "";
  const n = s.summary.points.length;
  return (
    <div className="an-sum-told">
      <p style={at(0)} className={`an-sum-gist ${enter}`}>
        {s.summary.headline}
      </p>
      {n > 0 && (
        // The card arrives with its first point, not before it.
        <ol style={at(140)} className={`an-sum-pts ${enter}`}>
          {s.summary.points.map((p, i) => (
            <li key={i} style={at(140 + i * 90)} className={enter}>
              <span aria-hidden="true">{i + 1}</span>
              <p>{p}</p>
            </li>
          ))}
        </ol>
      )}
      {s.summary.next && (
        <div style={at(200 + n * 90)} className={`an-sum-next ${enter}`}>
          <ArrowRightIcon size={15} />
          <p>
            <b>{tr(NEXT[noun] ?? NEXT.week)}</b> {s.summary.next}
          </p>
        </div>
      )}
    </div>
  );
}

/** A scroller inside the scene that isn't at its top: a picture of the scene would show it unscrolled, so none is taken. */
const scrolled = (scene: HTMLElement) => Array.from(scene.querySelectorAll<HTMLElement>("main, .an-sum-body")).some((el) => el.scrollTop > 1);

/**
 * The AI summary: a sidebar on the right of Analytics (a sheet on a phone), opened from the bar. It says which period it
 * is about; then, once written, a few plain lines on how the period went, written by Claude from the page's own numbers
 * and task titles, within the day's token allowance, and kept on the server so it reads the same anywhere: the gist,
 * what stood out, and one thing to try next.
 *
 * It waits for the period to have something in it: UNLOCK tasks done (8 for a week, 32 for a month, 128 for a year),
 * and after each summary as many more again before the next one. Until then a line fills towards it and the button is
 * off. Once there are two summaries, they gather in a history where each can be read again or deleted. The press that
 * asks for one sends a ring of liquid glass over the page and the sidebar (lens.ts); the sidebar shows the shape of the
 * summary while Claude reads, and the summary comes into focus in its place.
 */
export function AiSummary({
  input,
  done,
  noun,
  name,
  account,
  dock,
}: {
  input: SummaryInput & { start: string; end: string };
  /** Tasks done in the period: null until its tasks have come (until then nothing is offered, nor said to be missing). */
  done: number | null;
  noun: string;
  /** The period's name on the page ("This week", "Last month", "Nov 9 – 15"). */
  name: string;
  account: string;
  dock: Dock;
}) {
  const { period, start } = input;
  const key = `${account}:${period}:${start}`;
  const [state, setState] = useState<SummaryState | null>(() => known.get(key) ?? null);
  const [writing, setWriting] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [left, setLeft] = useState<number | null>(null);
  const [fresh, setFresh] = useState<string | null>(null);
  const [history, setHistory] = useState(false);
  // While the lens plays over the page (on a picture of it), the sidebar holds what it showed; what changed underneath
  // starts to show once the picture has faded, so the summary is seen arriving rather than appearing in a cut.
  const [held, setHeld] = useState(false);
  const alive = useRef(true);
  const panel = useRef<HTMLElement>(null);
  const lens = useRef<LiquidLens | null>(null);
  // Every redraw counts as a change: a picture taken before it is not played.
  const drawn = useRef(0);
  useEffect(() => {
    drawn.current += 1;
  });

  useEffect(() => {
    alive.current = true;
    try {
      // Summaries used to be kept in this browser, and could be hidden on the page; they live on the server and in the
      // sidebar now, so the old copies (and the old choice) go.
      for (const k of Object.keys(localStorage)) if (k.startsWith("hyperanchor:summary:") || k === "hyperanchor:summary-hidden") localStorage.removeItem(k);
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

  // The bar's button shows whether the period has a summary written (or one on its way); a period that's gone from the
  // page takes its mark along.
  const { onMark } = dock;
  const mark: SummaryMark = writing ? "writing" : state?.current ? "written" : "none";
  useEffect(() => onMark(mark), [onMark, mark]);
  useEffect(() => () => onMark("none"), [onMark]);

  const keep = (s: SummaryState) => {
    known.set(key, s);
    setState(s);
  };

  // The lens rolls over the work area and the sidebar together (the element marked data-lens; on a phone, the sheet).
  // Its picture is taken once the page has settled, and again when it changes or the pointer comes near the button;
  // never at the press itself.
  useEffect(() => {
    if (!LiquidLens.supported()) return;
    const scene = () => {
      const el = panel.current?.closest<HTMLElement>("[data-lens]") ?? null;
      return el && !scrolled(el) ? el : null;
    };
    const l = new LiquidLens(
      scene,
      scene,
      () => {
        // The page gets narrower while the sidebar slides in: a picture taken on the way is not played.
        const main = scene()?.querySelector("main");
        return `${drawn.current}:${main ? Math.round(main.getBoundingClientRect().width) : 0}`;
      },
      // In a sheet, the ring plays over the sheet (which is over the page).
      () => (panel.current?.closest("[role='dialog']") ? 115 : 70),
    );
    lens.current = l;
    return () => {
      l.destroy();
      lens.current = null;
    };
  }, []);
  useEffect(() => {
    const l = lens.current;
    if (!l || !dock.open) return;
    const w = window as Window & { requestIdleCallback?: (cb: () => void, o?: { timeout: number }) => number };
    const later = (ms: number) =>
      setTimeout(() => {
        if (w.requestIdleCallback) w.requestIdleCallback(() => void l.prepare(), { timeout: 2000 });
        else void l.prepare();
      }, ms);
    let timer = later(900);
    const moved = () => {
      clearTimeout(timer);
      timer = later(300);
    };
    window.addEventListener("scroll", moved, { capture: true, passive: true });
    window.addEventListener("resize", moved, { passive: true });
    return () => {
      clearTimeout(timer);
      window.removeEventListener("scroll", moved, { capture: true });
      window.removeEventListener("resize", moved);
    };
  }, [state, writing, problem, dock.open]);

  const current = state?.current ?? null;
  const since = state?.since ?? null;
  // Known: the period's summary state, and what got done in it.
  const settled = !!state && done !== null;
  const remaining = settled ? toUnlock(period, done, since) : 0;
  const short = left !== null && left < ABOUT;
  const when = period === "day" ? (input.current ? tr("today") : tr("that day")) : tr((input.current ? WORDS.when : WORDS.then)[period]);

  const why = !settled
    ? undefined
    : remaining > 0
      ? current || since != null
        ? trn(remaining, "Write again after {n} more task done {when}", "Write again after {n} more tasks done {when}", { when })
        : trn(remaining, "Finish {n} more task {when} to unlock the summary", "Finish {n} more tasks {when} to unlock the summary", { when })
      : short
        ? tr("Not enough AI tokens left today. More tomorrow.")
        : undefined;
  const can = settled && !writing && !why;

  const write = async () => {
    setWriting(true);
    setProblem(null);
    setFresh(null);
    try {
      const res = await fetch("/api/summary", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(getLang() === "en" ? input : { ...input, lang: getLang() }),
      });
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
      }
    } catch {
      if (alive.current) setProblem(tr(PROBLEMS.offline));
    }
    if (alive.current) setWriting(false);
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
      // Off: a tap (no hover on phones) says why, over the button.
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

  // What the sidebar shows: the shape of a summary while Claude reads, the summary, or what it will be; held still
  // under the lens.
  type View = { kind: "intro" } | { kind: "skeleton" } | { kind: "summary"; s: SavedSummary; fresh: boolean };
  const actual: View = writing ? { kind: "skeleton" } : current ? { kind: "summary", s: current, fresh: fresh === current.id } : { kind: "intro" };
  const frozen = useRef<View>(actual);
  if (!held) frozen.current = actual;
  const view = held ? frozen.current : actual;

  // The cost, under the button (or on it, once a summary is there).
  const cost = left === null ? tr("About {n} tokens.", { n: num(ABOUT) }) : tr("About {n} tokens of your {left} left today.", { n: num(ABOUT), left: num(left) });
  // How far the period has come towards its (next) summary.
  const toGo = settled && remaining > 0 ? { have: UNLOCK[period] - remaining, need: UNLOCK[period] } : null;
  const unlockLine = !settled
    ? ""
    : since != null
      ? trn(remaining, "The next summary unlocks after {n} more task done {when}.", "The next summary unlocks after {n} more tasks done {when}.", { when })
      : trn(UNLOCK[period], "Unlocks once {n} task is done {when}: {left} to go.", "Unlocks once {n} tasks are done {when}: {left} to go.", { when, left: remaining });
  // The period it is about: its name, and its dates when the name isn't them.
  const about = name === input.label ? name : `${name} · ${input.label}`;
  // Once written, the button only shows when another summary can be asked for (or while one is being written).
  const button = writing || (settled && (!current || can));
  // Under the first summary's button: what it costs, or why there are no tokens for it (the meter above says how many
  // tasks are still to go).
  const caption = current || writing ? null : can ? cost : remaining === 0 && why ? `${why}.` : null;

  const ui = (
    <section
      ref={panel}
      id="ai-summary-panel"
      tabIndex={-1}
      aria-labelledby="ai-summary"
      aria-busy={writing}
      data-lens={dock.phone ? "" : undefined}
      data-view={view.kind}
      className="an-sum"
    >
      <header className="an-sum-h">
        <span aria-hidden="true" data-mark={mark} className="an-sign">
          <SparkIcon size={15} />
        </span>
        <h2 id="ai-summary">{tr("AI summary")}</h2>
        <div className="an-sum-acts">
          {!!state && state.total >= 2 && (
            <IconButton label={tr("History")} tip={tr("Every summary written")} size="sm" aria-haspopup="dialog" onClick={() => setHistory(true)} className="text-ink-3 hover:bg-line! hover:text-ink">
              <HistoryIcon size={15} />
            </IconButton>
          )}
          {dock.phone ? (
            <IconButton label={tr("Close")} size="sm" onClick={dock.onClose} className="text-ink-3 hover:bg-line! hover:text-ink">
              <XIcon size={15} />
            </IconButton>
          ) : (
            <IconButton label={tr("Hide AI summary")} tip={tr("Hide AI summary (])")} size="sm" onClick={dock.onClose} className="text-ink-3 hover:bg-line! hover:text-ink">
              <SidebarIcon size={16} className="-scale-x-100" />
            </IconButton>
          )}
        </div>
      </header>

      <div className="an-sum-body">
        <p className="an-sum-k">{about}</p>
        <div key={view.kind === "summary" ? view.s.id : view.kind} className="an-sum-in">
          {view.kind === "skeleton" ? (
            <>
              <p className="an-sum-reading">{tr(WORDS.reading[period])}</p>
              <Skeleton />
            </>
          ) : view.kind === "summary" ? (
            <Told s={view.s} noun={noun} fresh={view.fresh} />
          ) : (
            <div className="an-sum-intro">
              <p className="an-sum-lead">{tr((input.current ? WORDS.going : WORDS.went)[period])}</p>
              {toGo && (
                <div className="an-sum-meter">
                  <span aria-hidden="true" className="an-sum-track">
                    <i style={{ width: `${(toGo.have / toGo.need) * 100}%` }} />
                  </span>
                  <span className="an-sum-frac">
                    {num(toGo.have)}/{num(toGo.need)}
                  </span>
                </div>
              )}
              {toGo && <p className="an-sum-sub">{unlockLine}</p>}
            </div>
          )}
        </div>

        <footer className="an-sum-f">
          {problem && !writing && (
            <p role="status" className="an-sum-note">
              {problem}
            </p>
          )}
          {current && !writing && (
            <p className="an-sum-meta">
              {tr("Written {when}", { when: writtenAt(current.createdAt) })} · {trn(current.tokens, "{n} token", "{n} tokens")}
            </p>
          )}
          {button ? (
            <button
              type="button"
              aria-disabled={!can}
              data-busy={writing}
              data-again={!!current}
              onPointerEnter={(e) => e.pointerType === "mouse" && can && void lens.current?.prepare()}
              onFocus={(e) => e.currentTarget.matches(":focus-visible") && can && void lens.current?.prepare()}
              onPointerDown={press}
              onClick={click}
              data-tip={current && can ? cost : undefined}
              className="an-sum-btn"
            >
              {writing ? <span aria-hidden="true" className="an-spin" /> : <SparkIcon size={15} />}
              {writing ? tr("Writing…") : current ? tr("Write again") : tr("Summarize")}
            </button>
          ) : (
            why && <p className="an-sum-why">{why}.</p>
          )}
          {caption && <p className="an-sum-cost">{caption}</p>}
        </footer>
      </div>
    </section>
  );

  return (
    <>
      {dock.phone
        ? dock.open && (
            <Modal label={tr("AI summary")} sheet onClose={dock.onClose} className="an-sheet">
              {ui}
            </Modal>
          )
        : dock.slot && createPortal(ui, dock.slot)}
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
    </>
  );
}
