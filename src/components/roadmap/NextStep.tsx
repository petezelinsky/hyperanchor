"use client";

/*
 * The next step, as a navigator says the next turn: one flat chip in ink (black in the light, white in the dark). A
 * step of today is ticked off right there; the chip itself opens the step in its goal. On a computer the step after it
 * shows underneath while the pointer (or the keyboard) is on the chip.
 */
import { tr } from "@/lib/i18n";
import type { Task } from "@/lib/types";
import { relDay } from "./words";
import type { World } from "./world";

export function NextStep({
  ref,
  W,
  hidden,
  onTick,
  onOpen,
}: {
  ref: React.Ref<HTMLDivElement>;
  W: World;
  /** A phone's sheet is open over it. */
  hidden: boolean;
  onTick: (task: Task) => void;
  onOpen: () => void;
}) {
  const q = W.queue[0];
  const then = W.queue[1];
  const task = q && q.step.n === W.NOW && !q.step.done ? q.step.task : null;
  const lead = W.goals[0];
  const title = q ? q.step.title || tr("Untitled") : lead ? tr("No step planned yet") : tr("No goal ahead yet");
  const sub = q ? [relDay(q.step.n, W.NOW), q.goal.goal.title] : lead ? [lead.goal.title] : [tr("Set a goal, and the way to it shows here")];
  return (
    <div ref={ref} className="rm-next" data-hide={hidden} inert={hidden}>
      <div className="rm-nx">
        {task ? (
          <button type="button" className="rm-do" aria-label={tr("Mark “{title}” as done", { title })} onClick={() => onTick(task)}>
            <span className="rm-box">
              <svg width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                <path d="m4.6 8.2 2.2 2.2 4.6-4.8" />
              </svg>
            </span>
          </button>
        ) : (
          <span className="rm-wait" aria-hidden="true">
            <svg width="18" height="18" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round">
              <path d="M3 8h9.5" />
              <path d="m8.5 4 4 4-4 4" />
            </svg>
          </span>
        )}
        <button type="button" className="rm-go" onClick={onOpen}>
          <span className="rm-n1">{title}</span>
          <span className="rm-n2">
            {sub.map((s, i) => (
              <span key={i} className="rm-n2-p">
                {i > 0 && <i aria-hidden="true" />}
                <span>{s}</span>
              </span>
            ))}
          </span>
        </button>
      </div>
      {then && (
        <div className="rm-then">
          <svg width="14" height="14" viewBox="0 0 14 14" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="M3.2 2.4v4.3a2.3 2.3 0 0 0 2.3 2.3h5.9" />
            <path d="m8.9 6.4 2.6 2.6-2.6 2.6" />
          </svg>
          <b>{tr("Then")}</b>
          <span>{then.step.title || tr("Untitled")}</span>
          <em>{relDay(then.step.n, W.NOW)}</em>
        </div>
      )}
    </div>
  );
}
