"use client";

import { SIZE_WORDS, SIZES } from "@/lib/sizes";
import { PlusIcon } from "../icons";
import { SIZE_TAG, sizeTagInk } from "../sizeTagStyle";
import { SkyMark } from "../sky/SkyMark";
import { Checkbox, ProgressRing } from "../ui";
import { GUESS, LIST, TICKED, TYPED, tasksAt } from "./scenes";

const keep = () => {};

/**
 * 2 · A size on every task, on the day's page: a new task is typed, Claude guesses its size as it is written, Enter
 * puts it at the top of the list (Today counts it), and one more task gets done.
 */
export function TasksScene({ t }: { t: number }) {
  const s = tasksAt(t);
  return (
    <div className="wl-card wl-tasks">
      <div className="wl-tasks-head">
        <b className="font-display text-headline font-semibold">Today</b>
        <span className="wl-tasks-count">
          <ProgressRing value={s.done / s.total} />
          {s.done} of {s.total}
        </span>
      </div>

      {/* The new task's line, as in the app: New task and Speak, then the composer with Claude's guess at its end. */}
      <div className="wl-new" data-on={s.typing}>
        <span className="wl-box">
          {s.typing ? (
            <span className="size-[18px] rounded-[6px] border-[1.5px] border-check-ring bg-surface" />
          ) : (
            <span className="flex size-[18px] items-center justify-center rounded-[6px] bg-surface-2 text-ink-2 shadow-ring-line">
              <PlusIcon size={12} />
            </span>
          )}
        </span>
        <span className="wl-new-text">
          {s.typing ? (
            <span>
              {s.typed}
              <i data-motion="" className="wl-caret" />
            </span>
          ) : (
            <span className="text-ink-3">New task</span>
          )}
        </span>
        {!s.typing && (
          <span className="flex h-7 flex-none items-center gap-1.5 rounded-full bg-surface pr-3 pl-2.5 text-footnote font-medium text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)]">
            <SkyMark />
            Speak
          </span>
        )}
        {s.guess !== "off" && (
          <span className="wl-guess" data-st={s.guess}>
            <span data-motion="" className={`wl-tag ${SIZE_TAG} text-ink shadow-[inset_0_0_0_1px_var(--ink-3)]`}>
              {SIZES[GUESS]}
            </span>
            <span className="wl-guess-word">{SIZE_WORDS[GUESS]}</span>
            <span className="wl-guess-by">{"Claude's guess"}</span>
          </span>
        )}
      </div>

      <div className="wl-tasks-window">
        <div className="wl-tasks-rows" data-on={s.added}>
          <Row title={TYPED} goal="" size={GUESS} done={false} fresh={{ on: s.added, lit: s.lit }} />
          {LIST.map((task, i) => (
            <Row key={task.title} {...task} done={i === TICKED && s.ticked} />
          ))}
        </div>
      </div>
    </div>
  );
}

/** A task on the list: its check, its title, the goal it is a step to, its size. */
function Row({ title, goal, size, done, fresh }: { title: string; goal: string; size: number; done: boolean; fresh?: { on: boolean; lit: boolean } }) {
  return (
    <div className="wl-task" data-done={done} data-new={!!fresh} data-on={fresh?.on} data-lit={fresh?.lit}>
      <span className="wl-box">
        <Checkbox checked={done} onToggle={keep} label={title} size={18} />
      </span>
      <span className="wl-task-title">{title}</span>
      <span className="wl-task-meta">
        {goal && <span className="wl-task-goal">{goal}</span>}
        <span className={`${SIZE_TAG} ${sizeTagInk(size, done)}`}>{SIZES[size]}</span>
      </span>
    </div>
  );
}
