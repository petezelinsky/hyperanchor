"use client";

import { useEffect, useRef, useState } from "react";
import { dayName } from "@/lib/dates";
import { num, tr } from "@/lib/i18n";
import { ChevronRight, PlusIcon } from "../icons";
import { BoxMark, BoxShape } from "../marks";
import { motion } from "../motion";
import { isLeft } from "../press";
import { SpeakChip } from "../Toolbar";
import { Accordion, Kbd } from "../ui";
import { ComposerSize } from "./ComposerSize";
import type { Composer, TableActions } from "./types";

/*
 * The lines of a day's list that aren't its tasks: "New task", a task being written, and the groups that fold. All of
 * them keep to the tasks' columns: a mark where the box is (12px in), words where the title starts (42px in), and what
 * they end with 12px from the right edge.
 */

/**
 * What a new task being written does the same way wherever it is written (a line of the list, a card on the week
 * board): its words live here while they're typed, Enter adds it and starts the next, Esc closes it, and leaving it
 * keeps it: for something else on the page, or with a phone's keyboard put away.
 */
export function useComposer<T extends HTMLInputElement | HTMLTextAreaElement>(composer: Composer, actions: TableActions) {
  const box = useRef<HTMLDivElement>(null);
  const field = useRef<T>(null);
  // From the draft: the same words go on when the page is laid out anew (a window turned from the board to the list).
  const [title, setTitle] = useState(composer.draft.title);
  useEffect(() => {
    field.current?.focus();
    // The field that was here just became the task; a new one appears in its place.
    box.current?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: motion().fast, easing: motion().out });
  }, [composer.nonce]);
  return {
    title,
    box: {
      ref: box,
      "data-editing": "true",
      onKeyDown: (e: React.KeyboardEvent) => {
        if (e.nativeEvent.isComposing || e.key !== "Escape") return;
        e.preventDefault();
        e.stopPropagation();
        actions.composerCancel();
      },
      onBlur: (e: React.FocusEvent) => {
        if (isLeft(e)) actions.composerSubmit(false);
      },
    },
    field: {
      ref: field,
      "data-composer": "",
      value: title,
      placeholder: tr("New task"),
      "aria-label": tr("New task title"),
      maxLength: 500,
      dir: "auto",
      // Enter goes on to the next task, and a phone's keyboard says so.
      enterKeyHint: "next",
      onChange: (e: React.ChangeEvent<T>) => {
        const next = e.target.value.replace(/\n/g, " ");
        setTitle(next);
        actions.composerChange({ title: next });
      },
      onKeyDown: (e: React.KeyboardEvent) => {
        if (e.nativeEvent.isComposing || e.key !== "Enter") return;
        e.preventDefault();
        actions.composerSubmit(true);
        // (at once, not on the next render's effect: someone typing fast is already on the next task's first letter)
        setTitle("");
      },
    },
    fieldRef: field,
  } as const;
}

/**
 * A new task being written, in the very place of the "New task" line it was opened from, so nothing moves around it. The
 * card is lifted a little off the page; at its end, how big the task is (Claude's guess, or the pick).
 */
export function ComposerRow({ composer, actions, sizing, className = "" }: { composer: Composer; actions: TableActions; sizing: boolean; className?: string }) {
  const { title, box, field, fieldRef } = useComposer<HTMLInputElement>(composer, actions);
  return (
    <div {...box} className={`@container/composer relative z-[2] rounded-[10px] bg-surface shadow-[0_0_0_1px_var(--ink-4),var(--shadow-write)] ${className}`}>
      <div className="grid h-[50px] grid-cols-[30px_minmax(0,1fr)_auto] items-center pr-1.5 pl-3 md:h-12 md:pr-2">
        <BoxShape />
        <input {...field} className="m-0 block h-full w-full min-w-0 bg-transparent p-0 pr-2 text-task outline-none" />
        <ComposerSize
          key={composer.nonce}
          title={title}
          sizing={sizing}
          onSize={actions.composerChange}
          field={fieldRef}
          fallback={
            <span className="pr-0.5 pointer-coarse:hidden" data-tip={tr("Enter to add")}>
              <Kbd>↵</Kbd>
            </span>
          }
        />
      </div>
    </div>
  );
}

/**
 * The first line of the list: a new task starts here, at the top (under the pointer the line takes the shape of the card
 * it becomes); speaking them is the small button at its other end. `card`: on an empty day it is a card already.
 */
export function NewTaskRow({ onClick, onSpeak, card = false }: { onClick: () => void; onSpeak?: () => void; card?: boolean }) {
  return (
    <div
      className={`relative flex h-[50px] items-center rounded-[10px] transition-[background-color,box-shadow] duration-(--duration-fast) md:h-12 ${
        card
          ? "bg-surface pr-2.5 shadow-[0_0_0_1px_var(--line)] hover:shadow-[0_0_0_1px_var(--ink-4)] has-[[data-new]:active]:bg-surface-2"
          : "pr-3 pointer-fine:has-[[data-new]:hover]:bg-surface-2 has-[[data-new]:active]:bg-surface-3!"
      }`}
    >
      <button type="button" data-new="" onClick={onClick} className="group/new flex h-full min-w-0 flex-1 items-center rounded-[inherit] pl-3 text-left focus-visible:-outline-offset-2">
        <span className="flex w-[30px] flex-none">
          <BoxMark className="group-hover/new:bg-surface group-hover/new:text-ink">
            <PlusIcon size={12} />
          </BoxMark>
        </span>
        <span data-tip={tr("New task (N)")} className="truncate text-task text-ink-2 transition-colors duration-(--duration-fast) group-hover/new:text-ink">
          {tr("New task")}
        </span>
      </button>
      {onSpeak && <SpeakChip onClick={onSpeak} />}
    </div>
  );
}

/** The + of a day's head (Week): a new task on that day. `on`: phones, the day the bar at the foot writes for. */
export function AddToDay({ day, on, onClick }: { day: Date; on?: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      aria-label={tr("New task on {day}", { day: dayName(day) })}
      aria-pressed={on}
      data-tip={tr("New task")}
      onClick={onClick}
      className={`tap press relative flex size-6 flex-none items-center justify-center rounded-full [--give:0.88] ${
        on ? "bg-primary text-on-primary" : "text-ink-3 hover:bg-surface-3 hover:text-ink active:bg-line"
      }`}
    >
      <PlusIcon size={13} />
    </button>
  );
}

/**
 * Phones: the place the next task written in the bar will land in, right after the day's open ones, one card high. It is
 * there while the field has the keys, and the bar keeps it in sight above itself (PhoneBar).
 */
export const Landing = () => <div aria-hidden="true" data-landing="" className="h-14" />;

/**
 * A group under the day's tasks that folds (what the day could also hold, earlier days, what's done): a circle with a
 * chevron, the group's name, and at its end how many it holds or, while it is open, what can be done with all of them
 * (`action`). What it holds folds out under it. `name` tells it from the others as things move on the page (motion.ts).
 */
export function Fold({
  name,
  label,
  count,
  open,
  onToggle,
  action,
  children,
}: {
  name: "suggested" | "earlier" | "done";
  label: string;
  count: number;
  open: boolean;
  onToggle: () => void;
  action?: React.ReactNode;
  children: React.ReactNode;
}) {
  const doing = open && action;
  return (
    <div data-flip={`fold:${name}`} className="pt-2">
      <div className="flex h-11 items-center md:h-10 pointer-coarse:h-11">
        <h2 className="h-full min-w-0 flex-1">
          <button
            type="button"
            aria-expanded={open}
            onClick={onToggle}
            className={`group/fold flex h-full w-full items-center rounded-[10px] pl-3 text-left focus-visible:-outline-offset-2 ${doing ? "" : "pr-3"}`}
          >
            <span className="flex w-[30px] flex-none">
              <BoxMark className="group-hover/fold:bg-surface-3 group-hover/fold:text-ink group-active/fold:bg-line">
                <ChevronRight size={12} className={`transition-transform duration-(--duration-fast) ${open ? "rotate-90" : ""}`} />
              </BoxMark>
            </span>
            <span className="min-w-0 flex-1 truncate text-footnote font-medium text-ink-2 transition-colors duration-(--duration-fast) group-hover/fold:text-ink">{label}</span>
            {!doing && <span className="tabular pl-3 text-caption text-ink-3">{num(count)}</span>}
          </button>
        </h2>
        {doing}
      </div>
      <Accordion open={open}>
        <div className="pt-1 pb-2">{children}</div>
      </Accordion>
    </div>
  );
}
