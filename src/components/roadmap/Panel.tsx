"use client";

/*
 * What is open, beside the map: a goal, a goal reached or a week behind you. On a computer it stands at the right of
 * the map behind a hairline, like the sidebar; on a phone it is a sheet from below, and the map stays above it.
 */
import { useEffect, useRef } from "react";
import { tr, trn } from "@/lib/i18n";
import type { Obstacle } from "@/lib/types";
import { SizeTag } from "../SizeTag";
import type { Bar, PanelWords, Row } from "./panel";
import type { Plan } from "./usePlans";
import type { Hurdle } from "./world";

type PanelProps = {
  /** The panel itself: the map reads its size to make room for it. */
  box: React.RefObject<HTMLElement | null>;
  words: PanelWords;
  /** A phone's sheet rather than a computer's panel. */
  sheet: boolean;
  /** The row to show (a step or an obstacle clicked on the map), and whether the keyboard comes into the panel. */
  row: string | null;
  focus: boolean;
  /** What Claude is doing for the goal's open stretch; whether it can be asked at all. */
  plan: Plan | undefined;
  ai: boolean;
  prevOff: boolean;
  nextOff: boolean;
  onPrev: () => void;
  onNext: () => void;
  onClose: () => void;
  onPlan: () => void;
  onTake: () => void;
  onSkip: () => void;
  onFix: (h: Hurdle) => void;
  onRemove: (o: Obstacle) => void;
};

/** The heights of a week's bars: a few px for a step, up to the strip's height (both bars of a week together). */
function heights(b: Bar, room: number) {
  const hd = b.d ? 5 + b.d * 8 : 0;
  const hp = b.p ? 5 + b.p * 8 : 0;
  const k = Math.min(1, room / (hd + hp + (hd && hp ? 1 : 0) || 1));
  return { d: Math.round(hd * k), p: Math.round(hp * k) };
}

/** The goal week by week: done in ink, planned in gray, the open stretch as dots, this week marked. */
function Strip({ strip, sheet }: { strip: NonNullable<PanelWords["strip"]>; sheet: boolean }) {
  const room = sheet ? 30 : 36;
  return (
    <>
      <div className="rm-wk" aria-hidden="true">
        {strip.bars.map((b) => {
          const h = heights(b, room);
          return (
            <span key={b.a} className="rm-wb" data-now={b.now} data-gap={b.gap} data-ob={b.ob}>
              {h.p > 0 && <i className="p" style={{ height: h.p }} />}
              {h.d > 0 && <i className="d" style={{ height: h.d }} />}
            </span>
          );
        })}
      </div>
      <p className="rm-wk-l">
        <span>{strip.from}</span>
        <span>{strip.mid}</span>
        <span>{strip.to}</span>
      </p>
    </>
  );
}

const Check = () => (
  <svg width="10" height="10" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="m4.6 8.2 2.2 2.2 4.6-4.8" />
  </svg>
);
const Spark = () => (
  <svg width="16" height="16" viewBox="0 0 18 18" fill="currentColor" aria-hidden="true">
    <path d="M9 3.25c.45 3.7 1.8 5.05 5.5 5.5-3.7.45-5.05 1.8-5.5 5.5-.45-3.7-1.8-5.05-5.5-5.5 3.7-.45 5.05-1.8 5.5-5.5Z" />
  </svg>
);
const Icon = ({ d }: { d: string }) => (
  <svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d={d} />
  </svg>
);

function TaskRow({ r, idea = false, on }: { r: Extract<Row, { kind: "task" }>; idea?: boolean; on: boolean }) {
  return (
    <li className="rm-li" data-kind={idea ? "idea" : "task"} data-done={r.done} data-on={on} data-row={r.key}>
      <span className="rm-is" role="img" aria-label={idea ? tr("Suggested") : r.done ? tr("Done") : tr("Planned")}>
        <i>{r.done && <Check />}</i>
      </span>
      <span className="rm-li-main">
        <span className="rm-li-t">{r.t}</span>
        {r.meta && <span className="rm-li-m">{r.meta}</span>}
      </span>
      <SizeTag size={r.size} done={r.done} className="ml-3" />
    </li>
  );
}

/** The panel for one thing (a new one is a new panel): its list from the top, or from the row it was opened for. */
export function Panel(p: PanelProps) {
  const { words: w, sheet, plan, box, row, focus } = p;
  const body = useRef<HTMLDivElement>(null);

  // The row it was opened for comes into sight (when it is further down); the keyboard comes into the panel when it
  // opened it.
  useEffect(() => {
    const list = body.current;
    const el = row ? list?.querySelector<HTMLElement>(`[data-row="${CSS.escape(row)}"]`) : null;
    if (list && el && el.offsetTop + el.offsetHeight > list.clientHeight) list.scrollTop = el.offsetTop - (sheet ? 44 : 120);
  }, [row, sheet]);
  useEffect(() => {
    if (focus) box.current?.focus({ preventScroll: true });
  }, [focus, box]);

  // A sheet follows a finger down from its top, and closes when let go far enough down.
  const pull = (e: React.PointerEvent) => {
    const el = box.current;
    if (!el || !e.isPrimary || e.button > 0) return;
    const y0 = e.clientY;
    let dy = 0;
    const move = (m: PointerEvent) => {
      dy = Math.max(0, m.clientY - y0);
      el.style.transform = dy > 4 ? `translateY(${dy}px)` : "";
    };
    const end = () => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", end);
      window.removeEventListener("pointercancel", end);
      el.style.transform = "";
      if (dy > 80) p.onClose();
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", end);
    window.addEventListener("pointercancel", end);
  };

  const head = (
    <header className="rm-dr-head" onPointerDown={sheet ? pull : undefined}>
      <div className="rm-dr-top">
        <p className="rm-dr-over">{w.over}</p>
        {sheet ? (
          <button type="button" className="rm-x" aria-label={tr("Close")} onClick={p.onClose}>
            <svg width="12" height="12" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" aria-hidden="true">
              <path d="m4 4 8 8M12 4l-8 8" />
            </svg>
          </button>
        ) : (
          <div className="rm-dr-nav">
            <button type="button" className="rm-ib" aria-label={w.prev} data-tip={w.prev} disabled={p.prevOff} onClick={p.onPrev}>
              <Icon d="m9.75 3.5-4.5 4.5 4.5 4.5" />
            </button>
            <button type="button" className="rm-ib" aria-label={w.next} data-tip={w.next} disabled={p.nextOff} onClick={p.onNext}>
              <Icon d="m6.25 3.5 4.5 4.5-4.5 4.5" />
            </button>
            <button type="button" className="rm-ib" aria-label={tr("Close")} data-tip={`${tr("Close")} (Esc)`} onClick={p.onClose}>
              <Icon d="m4 4 8 8M12 4l-8 8" />
            </button>
          </div>
        )}
      </div>
      <h2 className="rm-dr-title">{w.title}</h2>
      {w.sum && <p className="rm-dr-sum">{w.sum}</p>}
      {w.fore && (
        <p className="rm-dr-fc" data-late={w.fore.late}>
          <span>{tr("Forecast")}</span>
          <b>{w.fore.t}</b>
        </p>
      )}
      {w.why && <p className="rm-dr-why">{w.why}</p>}
      {w.strip && <Strip strip={w.strip} sheet={sheet} />}
    </header>
  );

  const gap = w.gap;
  const offer = plan?.phase === "offer" && gap?.ideas.length ? gap.ideas : null;
  return (
    <section
      ref={box}
      className={sheet ? "rm-sheet" : "rm-dr"}
      role={sheet ? "dialog" : "region"}
      aria-label={w.title}
      tabIndex={-1}
      onKeyDown={(e) => {
        if (e.key !== "Escape") return;
        e.preventDefault();
        e.stopPropagation();
        p.onClose();
      }}
    >
      {sheet && <span className="rm-grab" aria-hidden="true" onPointerDown={pull} />}
      {head}
      <div ref={body} className="rm-dr-body">
        <ul className="rm-dr-list">
          {gap && (
            <li className="rm-li" data-kind="gap">
              <span className="rm-gp" aria-hidden="true">
                <svg width="18" height="6" viewBox="0 0 18 6">
                  <path d="M2 3h14" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeDasharray="0.01 4.6" />
                </svg>
              </span>
              <div className="rm-gp-main">
                <p className="rm-gp-t">{gap.t}</p>
                <p className="rm-gp-s">{gap.sub}</p>
                {plan?.phase === "think" ? (
                  <p className="rm-think" role="status">
                    <Spark />
                    {tr("Looking at your weeks…")}
                  </p>
                ) : (
                  p.ai &&
                  !offer && (
                    <button type="button" className="rm-plan" onClick={p.onPlan}>
                      <Spark />
                      {plan?.phase === "error" ? tr("Try again") : tr("Plan next steps")}
                    </button>
                  )
                )}
              </div>
            </li>
          )}
          {offer?.map((r) => <TaskRow key={r.key} r={r} idea on={p.row === r.key} />)}
          {offer && (
            <li className="rm-li" data-kind="acts">
              <button type="button" className="rm-plan" onClick={p.onTake}>
                {trn(offer.length, "Add {n} step", "Add {n} steps")}
              </button>
              <button type="button" className="rm-plan" data-ghost="true" onClick={p.onSkip}>
                {tr("Not now")}
              </button>
            </li>
          )}
          {w.rows.map((r) =>
            r.kind === "head" ? (
              <li key={r.key} className="rm-li" data-kind="head">
                <span className="rm-hd-t">{r.t}</span>
                <span className="rm-hd-n">{r.n}</span>
              </li>
            ) : r.kind === "task" ? (
              <TaskRow key={r.key} r={r} on={p.row === r.key} />
            ) : r.kind === "obstacle" ? (
              <li key={r.key} className="rm-li" data-kind="obst" data-done={!!r.fix} data-on={p.row === r.key} data-row={r.key}>
                <span className="rm-ob" role="img" aria-label={tr("In the way")}>
                  <i />
                </span>
                <div className="rm-ob-main">
                  <p className="rm-ob-t">
                    <span>{r.h.o.title}</span>
                    <span>{r.when}</span>
                  </p>
                  {r.h.o.why && <p className="rm-ob-w">{r.h.o.why}</p>}
                  {(r.fix || r.h.o.step) && (
                    <div className="rm-ob-fix">
                      <p>
                        <b>{r.fix ? tr("Planned") : tr("Claude suggests")}</b>
                        {r.fix || r.h.o.step}
                      </p>
                      {!r.fix && (
                        <button type="button" className="rm-plan" data-ghost="true" onClick={() => p.onFix(r.h)}>
                          {tr("Add step")}
                        </button>
                      )}
                    </div>
                  )}
                  {!r.fix && (
                    <button type="button" className="rm-not" onClick={() => p.onRemove(r.h.o)}>
                      {tr("Not an obstacle")}
                    </button>
                  )}
                </div>
              </li>
            ) : (
              <li key={r.key} className="rm-li" data-kind="more">
                {r.t}
              </li>
            ),
          )}
        </ul>
        {w.empty && <p className="rm-dr-empty">{w.empty}</p>}
      </div>
    </section>
  );
}
