"use client";

/*
 * The panel for what is open on the map: a goal (how far along it is, what comes next, what got done) or a stretch of
 * days (a day, a week, a month: every task with what became of it, and its size). On a computer it lies over the map's
 * right side; on a phone it is a sheet.
 */
import { tr } from "@/lib/i18n";
import { ChevronLeft, ChevronRight, OpenIcon, XIcon } from "../icons";
import { SizeTag } from "../SizeTag";
import type { Panel } from "./words";

const Check = () => (
  <svg width="10" height="10" viewBox="0 0 10 10" aria-hidden="true">
    <path d="M2.2 5.3 4.2 7.2 7.9 3.2" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
);

export function PanelHead({
  p,
  onPrev,
  onNext,
  onClose,
  onLink,
  onBar,
  prevOff,
  nextOff,
}: {
  p: Panel;
  onPrev: () => void;
  onNext: () => void;
  onClose: () => void;
  onLink: () => void;
  onBar: (n: number) => void;
  prevOff: boolean;
  nextOff: boolean;
}) {
  return (
    <header className="rm-dr-head">
      <div className="rm-dr-top">
        <p className="rm-dr-over">{p.over}</p>
        <div className="rm-dr-nav">
          <button type="button" className="rm-ib" aria-label={tr("Earlier")} data-tip={tr("Earlier")} onClick={onPrev} disabled={prevOff}>
            <ChevronLeft />
          </button>
          <button type="button" className="rm-ib" aria-label={tr("Later")} data-tip={tr("Later")} onClick={onNext} disabled={nextOff}>
            <ChevronRight />
          </button>
          <button type="button" className="rm-ib" aria-label={tr("Close")} data-tip={tr("Close")} onClick={onClose}>
            <XIcon />
          </button>
        </div>
      </div>
      <h2 className="rm-dr-title">{p.title}</h2>
      {p.sum && <p className="rm-dr-sum">{p.sum}</p>}
      {p.why && <p className="rm-dr-why">{p.why}</p>}
      {p.bars.length > 0 && (
        <div className="rm-bars" data-kind={p.kind}>
          {p.bars.map((b) => (
            <button key={b.key} type="button" className="rm-bar" data-now={b.now} aria-label={b.tip} onClick={() => onBar(b.n)}>
              <span className="rm-bar-col">
                {(b.hO > 0 || b.empty) && <i className={b.empty ? "e" : "o"} data-top="true" style={{ height: b.hO }} />}
                {b.hD > 0 && <i className="d" data-top={b.dTop} style={{ height: b.hD }} />}
                <span className="rm-tip" data-edge={b.edge || undefined} style={{ bottom: b.tipY }} aria-hidden="true">
                  {b.tip}
                </span>
              </span>
              <span className="rm-bar-l" aria-hidden="true">
                {b.label}
              </span>
            </button>
          ))}
        </div>
      )}
      {p.meter && (
        <div className="rm-meter">
          {p.meter.pct !== null && (
            <span className="rm-meter-t">
              <i style={{ width: `${p.meter.pct.toFixed(1)}%` }} />
            </span>
          )}
          {(p.meter.m0 || p.meter.m1) && (
            <p className="rm-meter-l">
              <span>{p.meter.m0}</span>
              <span>{p.meter.m1}</span>
            </p>
          )}
        </div>
      )}
      {p.link && (
        <button type="button" className="rm-link" onClick={onLink}>
          {"goal" in p.link ? tr("Open in Goals") : tr("Open in Tasks")}
          <OpenIcon size={14} />
        </button>
      )}
    </header>
  );
}

export function PanelList({ p }: { p: Panel }) {
  if (!p.rows.length) return <p className="rm-dr-empty">{p.empty}</p>;
  return (
    <ul className="rm-dr-list">
      {p.rows.map((r) =>
        r.kind === "head" ? (
          <li key={r.key} className="rm-li" data-kind="head" data-now={r.now}>
            <span className="rm-hd-t">{r.t}</span>
            <span className="rm-hd-n">{r.n}</span>
          </li>
        ) : (
          <li key={r.key} className="rm-li" data-kind="task" data-st={r.st}>
            {/* what became of it: a disc with a check when done, an empty ring when not. It only says; tasks are ticked in Tasks */}
            <span className="rm-is" role="img" aria-label={r.st === "done" ? tr("Done") : r.st === "left" ? tr("Left open") : tr("Not done yet")}>
              <i>
                <Check />
              </i>
            </span>
            <span className="rm-li-main">
              <span className="rm-li-t">{r.t}</span>
              {(r.tag || r.note) && (
                <span className="rm-li-m">
                  {r.tag && <span className="rm-tag">{r.tag}</span>}
                  {r.tag && r.note && <i aria-hidden="true" />}
                  {r.note && <span className="rm-note">{r.note}</span>}
                </span>
              )}
            </span>
            <SizeTag size={r.item.size} done={r.st === "done"} className="ml-3" />
          </li>
        ),
      )}
    </ul>
  );
}
