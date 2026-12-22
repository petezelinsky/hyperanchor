"use client";

import { memo } from "react";
import { SIZE_WORDS, SIZES } from "@/lib/sizes";
import { PlusIcon } from "../icons";
import { SIZE_TAG, sizeTagInk } from "../sizeTagStyle";
import { SkyMark } from "../sky/SkyMark";
import { Checkbox, ProgressRing } from "../ui";
import { GUESS, LIST, TICKED, tasksAt } from "./scenes";

const keep = () => {};

/**
 * 2 · A size on every task, on the day's page: a new task is written at the top, Claude guesses its size as it is, and on
 * Enter the line itself becomes the task and takes its place on the list (Today counts it). Then one more task gets done.
 */
export function TasksScene({ t }: { t: number }) {
  return <Tasks {...tasksAt(t)} />;
}

const Tasks = memo(function Tasks({ line, typed, guess, lit, ticked, done, total }: ReturnType<typeof tasksAt>) {
  const writing = line === "writing";
  return (
    <div className="wl-card wl-tasks">
      <div className="wl-tasks-head">
        <b className="font-display text-headline font-semibold">Today</b>
        <span className="wl-tasks-count">
          <ProgressRing value={done / total} />
          <span>
            <Figure of={[2, 3]} n={done} /> of <Figure of={[7, 8]} n={total} />
          </span>
        </span>
      </div>

      <div className="wl-list">
        {/* Where a new task starts, as in the app: New task, and Speak beside it. */}
        <div className="wl-new" data-on={!writing}>
          <span className="wl-box">
            <span className="flex size-[18px] items-center justify-center rounded-[6px] bg-surface-2 text-ink-2 shadow-ring-line">
              <PlusIcon size={12} />
            </span>
          </span>
          <span className="wl-new-text">New task</span>
          <span className="flex h-7 flex-none items-center gap-1.5 rounded-full bg-surface pr-3 pl-2.5 text-footnote font-medium text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)]">
            <SkyMark />
            Speak
          </span>
        </div>

        <div className="wl-tasks-window">
          <div className="wl-tasks-rows" data-on={line === "added"}>
            {LIST.map((task, i) => (
              <Row key={task.title} {...task} done={i === TICKED && ticked} />
            ))}
          </div>
        </div>

        {/* The line it is written in: one line all along, first the field, then the task on the list. */}
        <div className="wl-task wl-line" data-line={line} data-lit={lit}>
          <span className="wl-box">
            <i className="wl-line-box" />
          </span>
          <span className="wl-line-text">
            <span>
              {typed}
              {/* a caret stands still while its letters come (each starts its blink again), and blinks when they stop */}
              {writing && <i key={typed.length} data-motion="" className="wl-caret" />}
              {!typed && <span className="wl-new-text">New task</span>}
            </span>
          </span>
          <span className="wl-guess" data-st={guess}>
            <span className="wl-guess-slide">
              <span data-motion="" className={`wl-guess-tag ${SIZE_TAG}`}>
                {guess === "on" ? SIZES[GUESS] : "–"}
              </span>
              <span className="wl-guess-words">
                <span className="wl-guess-word">{SIZE_WORDS[GUESS]}</span>
                <span className="wl-guess-by">{"Claude's guess"}</span>
              </span>
            </span>
          </span>
        </div>
      </div>
    </div>
  );
});

/** A task on the list: its check, its title, the goal it is a step to, its size. */
function Row({ title, goal, size, done }: { title: string; goal: string; size: number; done: boolean }) {
  return (
    <div className="wl-task" data-done={done}>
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

/** A number that rolls over when it changes, as the app's clock does: the new one comes up from below as the old one leaves. */
function Figure({ of, n }: { of: number[]; n: number }) {
  return (
    <span className="wl-figure">
      {of.map((v) => (
        <span key={v} data-at={v < n ? "past" : v > n ? "next" : "now"}>
          {v}
        </span>
      ))}
    </span>
  );
}
