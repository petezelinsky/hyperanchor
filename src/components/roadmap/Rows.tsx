"use client";

/*
 * The lines of the panel beside the map: a step with its ring, its words and its day; and the list they stand in, where
 * they come, go and change places softly.
 */
import { Component, createRef, useEffect, useRef } from "react";
import { tr } from "@/lib/i18n";
import { SIZE_TIMES, sizeOf } from "@/lib/sizes";
import type { Task } from "@/lib/types";
import { ArrowRightIcon, CalendarIcon } from "../icons";
import { reducedMotion } from "../motion";
import type { RingKind } from "./bits";
import { fullDay, lineDay } from "./words";
import { dayKey, type Step } from "./world";

/** Opens the month to pick a day in, beside what was clicked. */
export type OnDay = (el: HTMLElement, value: string | null, onPick: (day: string) => void) => void;

/** What every line needs to know. */
export type RowContext = {
  NOW: number;
  /** The one pointed at on the map; and the one open here (it says what can be done with it). */
  lit: string | null;
  open: string | null;
  onOpen: (key: string | null) => void;
  /** Pointed at here: the same thing on the map. */
  onPoint: (key: string | null) => void;
  onDay: OnDay;
  onTick: (t: Task) => void;
  onMove: (list: Task[], date: string) => void;
  onTask: (t: Task) => void;
};

/** A line opened near the list's foot comes up as far as it takes to be read (one that was open from the start stays). */
export function useInSight<T extends HTMLElement>(open: boolean) {
  const line = useRef<T>(null);
  const was = useRef(open);
  useEffect(() => {
    if (was.current === open) return;
    was.current = open;
    const [el, list] = [line.current, line.current?.closest<HTMLElement>(".rd-list")];
    if (!open || !el || !list) return;
    // (By its place in the list: on the screen it may still be gliding there.)
    let foot = el.offsetHeight + 12;
    for (let x: HTMLElement | null = el; x && x !== list; x = x.offsetParent as HTMLElement | null) foot += x.offsetTop;
    const under = foot - (list.scrollTop + list.clientHeight);
    if (under > 0) list.scrollBy({ top: under, behavior: reducedMotion() ? "auto" : "smooth" });
  }, [open]);
  return line;
}

/** A ring to tick. */
export function Tick({ kind, label, onClick }: { kind: RingKind; label: string; onClick: () => void }) {
  return (
    <button type="button" role="checkbox" aria-checked={kind === "done"} aria-label={label} className="rd-tick" data-kind={kind} onClick={onClick}>
      <i>
        <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M3.4 8.4 6.6 11.5 12.6 5" />
        </svg>
      </i>
    </button>
  );
}

/** A step: its ring ticks it, its day changes it, and a click on its words opens what else there is to do with it, right
 *  here. `next`: the one to do now. */
export function StepRow({ s, c, next = false }: { s: Step; c: RowContext; next?: boolean }) {
  const { NOW } = c;
  const t = s.task!;
  const kind = s.done ? "done" : s.n < NOW ? "late" : "tick";
  const open = c.open === s.key;
  const line = useInSight<HTMLLIElement>(open);
  const title = s.title || tr("Untitled");
  const size = sizeOf(t);
  const pick = (e: React.MouseEvent<HTMLElement>) => c.onDay(e.currentTarget, t.date, (day) => day !== t.date && c.onMove([t], day));
  return (
    <li ref={line} className={next ? "rd-li rd-li-next" : "rd-li"} data-g={s.key} data-row={s.key} data-kind={kind} data-open={open || undefined} data-lit={c.lit === s.key || undefined} onPointerEnter={(e) => e.pointerType !== "touch" && c.onPoint(s.key)}>
      <Tick kind={kind} label={title} onClick={() => c.onTick(t)} />
      <button type="button" className="rd-li-t" aria-expanded={open} onClick={() => c.onOpen(open ? null : s.key)}>
        {title}
      </button>
      {s.done ? (
        <span className="rd-li-d">{lineDay(s.n, NOW)}</span>
      ) : (
        <button type="button" className="rd-li-d" data-tip={tr("Change the day")} aria-label={tr("Change the day: {day}", { day: fullDay(s.n, NOW) })} onClick={pick}>
          <span>{lineDay(s.n, NOW)}</span>
        </button>
      )}
      {open && (
        <div className="rd-li-x">
          {size !== null && <p>{tr(SIZE_TIMES[size])}</p>}
          <div className="rd-chips">
            {!s.done && s.n !== NOW && (
              <button type="button" className="rd-chip" onClick={() => c.onMove([t], dayKey(NOW))}>
                {tr("Today")}
              </button>
            )}
            {!s.done && s.n !== NOW + 1 && (
              <button type="button" className="rd-chip" onClick={() => c.onMove([t], dayKey(NOW + 1))}>
                {tr("Tomorrow")}
              </button>
            )}
            {!s.done && (
              <button type="button" className="rd-chip" onClick={pick}>
                <CalendarIcon size={14} />
                {tr("Pick a day")}
              </button>
            )}
            <button type="button" className="rd-chip" onClick={() => c.onTask(t)}>
              {tr("Open in Tasks")}
              <ArrowRightIcon size={13} />
            </button>
          </div>
        </div>
      )}
    </li>
  );
}

/** A part of the list: its name, and what stands across from it. */
export const Head = ({ id, children, more }: { id: string; children: React.ReactNode; more?: React.ReactNode }) => (
  <h3 className="rd-part" data-g={`head:${id}`}>
    <span>{children}</span>
    {more}
  </h3>
);

const GLIDE = "rd-glide";
/** A step just ticked stays that long to be seen ticked, before the others close up. */
const TICKED = 200;
/** As far as a line glides, in px: about three lines. */
const FLIGHT = 140;

type Was = Map<string, { node: HTMLElement; top: number; left: number; width: number }>;

/**
 * A list whose lines (each with a name of its own, `data-g`) come, go and change places softly: what stays goes from where
 * it was to where it is, what is new fades in, and what has left fades away where it stood (`ticked`: with its ring
 * filled first). It looks only when `print` changes.
 */
export class Lines extends Component<{ print: string; ticked: (key: string) => boolean; children: React.ReactNode }> {
  box = createRef<HTMLDivElement>();

  lines() {
    return [...(this.box.current?.querySelectorAll<HTMLElement>("[data-g]") ?? [])].filter((el) => !el.dataset.ghost);
  }

  override getSnapshotBeforeUpdate(prev: Readonly<{ print: string }>): Was | null {
    if (prev.print === this.props.print || reducedMotion()) return null;
    return new Map(
      this.lines().map((node) => {
        const { top, left, width } = node.getBoundingClientRect();
        return [node.dataset.g!, { node, top, left, width }];
      }),
    );
  }

  override componentDidUpdate(_: unknown, __: unknown, was: Was | null) {
    const box = this.box.current;
    if (!was || !box) return;
    const now = this.lines();
    for (const el of now) for (const a of el.getAnimations()) if (a.id === GLIDE) a.cancel();
    // How far each one has gone; one that went past the others (the step after the one done is the next now) doesn't fly
    // over them: it goes from where it was and comes up where it is.
    const by = new Map(now.map((el) => [el.dataset.g!, (was.get(el.dataset.g!)?.top ?? NaN) - el.getBoundingClientRect().top]));
    const stays = (key: string) => Math.abs(by.get(key) ?? NaN) <= FLIGHT;
    const gone = [...was].filter(([key]) => !stays(key));
    const wait = gone.some(([key]) => this.props.ticked(key)) ? TICKED : 0;
    // The next step may come under the pointer that has just ticked this one: it doesn't look ticked too.
    if (wait) {
      box.dataset.still = "true";
      const from = performance.now();
      const wake = () => {
        if (performance.now() - from < 500) return;
        delete box.dataset.still;
        box.removeEventListener("pointermove", wake);
      };
      box.addEventListener("pointermove", wake);
    }
    const [base, ease] = [box.getBoundingClientRect(), "cubic-bezier(0.2, 0.8, 0.2, 1)"];
    for (const [key, { node, top, left, width }] of gone) {
      const ghost = node.cloneNode(true) as HTMLElement;
      const ticked = this.props.ticked(key);
      ghost.dataset.ghost = "true";
      ghost.setAttribute("aria-hidden", "true");
      ghost.inert = true;
      Object.assign(ghost.style, { top: `${top - base.top}px`, left: `${left - base.left}px`, width: `${width}px` });
      if (ticked) ghost.querySelector<HTMLElement>(".rd-tick")?.setAttribute("data-kind", "ticked");
      box.append(ghost);
      ghost
        .animate([{ opacity: 1 }, { opacity: 0 }], { duration: ticked ? 180 : 130, delay: ticked ? TICKED : 0, easing: "ease-in", fill: "both" })
        .finished.catch(() => {})
        .then(() => ghost.remove());
    }
    for (const el of now) {
      const went = by.get(el.dataset.g!)!;
      if (!stays(el.dataset.g!)) el.animate([{ opacity: 0 }, { opacity: 1 }], { id: GLIDE, duration: 220, delay: wait + 60, easing: "ease-out", fill: "backwards" });
      else if (Math.abs(went) > 0.5) el.animate([{ transform: `translateY(${went}px)` }, { transform: "none" }], { id: GLIDE, duration: 320, delay: wait, easing: ease, fill: "backwards" });
    }
  }

  override render() {
    return (
      <div ref={this.box} className="rd-lines">
        {this.props.children}
      </div>
    );
  }
}
