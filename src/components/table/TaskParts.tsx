"use client";

import { useEffect, useRef, useState } from "react";
import { offerOf, partId, PARTS_MAX, PART_TITLE_MAX, tally } from "@/lib/parts";
import { num, tr, trn } from "@/lib/i18n";
import type { Part, SplitPart, Task } from "@/lib/types";
import { ChevronDown, SparkIcon, XIcon } from "../icons";
import { SizeButton, SizeTag } from "../SizeTag";
import { Accordion, Button, Checkbox, IconButton } from "../ui";
import type { TableActions } from "./types";

/*
 * A big task's parts, inside its card. Claude's offer first: "Split into 4" beside the task's words, dashed like every
 * suggestion, with the spark that marks what Claude did. A click shows the parts inside the task, each with its size;
 * Split makes them the task's parts, Not now takes the offer away for good. Once split, each part has its own box and
 * size, the task's box is drawn round as they get done, and the count beside the words folds them away and back.
 * On the week's narrow cards the parts fold out under the card's words, one short line each (the offer waits for the
 * day's list, where there is room for it).
 */

// The parts keep to their task's columns: a part's box a little in from the task's words, its size under the task's size,
// and × where the task's ⋯ is (the list has 4px of its own on each side).
const PART_COLS = "grid grid-cols-[30px_minmax(0,1fr)_28px] px-2 pointer-coarse:pr-0";
// On a card: under the card's words, a line or two each, without sizes or the room for × (the day's list has those).
const CARD_PART = "flex min-w-0 items-start gap-2 py-[5px] pl-6";

/** What a task shows of its parts (Claude's offer, or its own parts) and whether they are out. */
export function useParts(task: Task, writing: boolean, card: boolean) {
  const offer = card ? null : offerOf(task);
  const parts = task.parts?.length ? task.parts : null;
  // In the day's list a task under way shows its parts and a finished one folds them away; on the week's cards they wait
  // to be unfolded. An offer waits to be opened.
  const [open, setOpen] = useState(() => !card && !!parts && !task.done);
  // A part being written by hand shows the list it goes in.
  if (writing && !open) setOpen(true);
  return { offer, parts, open: open && (!!offer || !!parts || writing), toggle: () => setOpen((o) => !o) };
}

/** Beside a task's words: Claude's offer to split it, or how many of its parts are done (it folds them away and back). */
export function PartsChip({
  task,
  offer,
  parts,
  open,
  card = false,
  onToggle,
}: {
  task: Task;
  offer: SplitPart[] | null;
  parts: Part[] | null;
  open: boolean;
  card?: boolean;
  onToggle: () => void;
}) {
  const click = (e: React.MouseEvent) => {
    e.stopPropagation();
    onToggle();
  };
  if (parts) {
    const { got, of } = tally(parts);
    return (
      <button
        type="button"
        aria-expanded={open}
        aria-label={trn(of, "{done} of {n} part done", "{done} of {n} parts done", { done: num(got) })}
        data-tip={open ? tr("Hide the parts") : tr("Show the parts")}
        onClick={click}
        className={`tap relative inline-flex flex-none items-center gap-[5px] rounded-[7px] whitespace-nowrap text-ink-3 tabular transition-colors duration-(--duration-fast) hover:text-ink ${
          card ? "-ml-1 h-[22px] px-1 text-caption" : "-my-px -ml-1.5 h-6 px-1.5 text-footnote"
        } ${open ? "hover:bg-surface-3" : "hover:bg-line"}`}
      >
        {tr("{done} of {total}", { done: num(got), total: num(of) })}
        <ChevronDown size={10} className={`transition-transform duration-(--duration-fast) ${open ? "" : "-rotate-90"}`} />
      </button>
    );
  }
  if (!offer) return null;
  return (
    <button
      type="button"
      aria-expanded={open}
      aria-label={trn(offer.length, "Claude suggests splitting “{title}” into {n} part", "Claude suggests splitting “{title}” into {n} parts", { title: task.title })}
      onClick={click}
      className="tap relative -my-px inline-flex h-6 flex-none items-center gap-[5px] rounded-[7px] pr-[9px] pl-1.5 text-footnote font-medium whitespace-nowrap text-ink-2 outline-1 -outline-offset-1 outline-ink-4 outline-dashed transition-[background-color,color,outline-color] duration-(--duration-fast) hover:bg-surface hover:text-ink hover:outline-ink-3 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent focus-visible:outline-solid aria-expanded:bg-surface-3 aria-expanded:text-ink aria-expanded:outline-transparent"
    >
      <SparkIcon size={14} className="flex-none text-ink" />
      {tr("Split into {n}", { n: num(offer.length) })}
    </button>
  );
}

/**
 * Under a task's words, inside its card: the parts Claude offers (with Split and Not now), or the task's own parts, and
 * the line a new part is written on. They open and fold with the card growing and shrinking around them.
 */
export function PartsList({
  task,
  offer,
  parts,
  open,
  writing,
  selected,
  card = false,
  actions,
}: {
  task: Task;
  offer: SplitPart[] | null;
  parts: Part[] | null;
  open: boolean;
  writing: boolean;
  selected: boolean;
  card?: boolean;
  actions: TableActions;
}) {
  // What was shown last stays while the list folds away (the offer waved off, the last part taken out).
  const [last, setLast] = useState({ offer, parts });
  if ((offer || parts) && (offer !== last.offer || parts !== last.parts)) setLast({ offer, parts });
  const shown = offer || parts ? { offer, parts } : last;
  return (
    <Accordion open={open} resize>
      <div data-parts="" className={card ? "" : "px-1"}>
        <ul aria-label={tr("Parts of “{title}”", { title: task.title })} className={card ? "pt-1" : "pb-2"}>
          {shown.parts
            ? shown.parts.map((p) => <PartRow key={p.id} task={task} part={p} selected={selected} card={card} actions={actions} />)
            : shown.offer?.map((p, i) => <OfferRow key={i} part={p} />)}
          {writing && (shown.parts?.length ?? 0) < PARTS_MAX && <NewPart task={task} card={card} actions={actions} />}
        </ul>
        {!card && (
          <Accordion open={!!offer} resize>
            <div className={PART_COLS}>
              <div className="col-start-2 flex gap-1 pt-1.5 pb-3">
                <Button
                  variant="primary"
                  size="sm"
                  className="px-[13px]"
                  onClick={(e) => {
                    e.stopPropagation();
                    actions.split(task);
                  }}
                >
                  {tr("Split")}
                </Button>
                <Button
                  variant="plain"
                  size="sm"
                  onClick={(e) => {
                    e.stopPropagation();
                    actions.keepWhole(task);
                  }}
                >
                  {tr("Not now")}
                </Button>
              </div>
            </div>
          </Accordion>
        )}
      </div>
    </Accordion>
  );
}

/** A box drawn dashed: a part that isn't one yet (Claude's offer, the agent's, or the line a new one is written on). */
export function DashedBox({ size, fill, className = "" }: { size: number; fill?: boolean; className?: string }) {
  const s = size - 1.5;
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} fill="none" aria-hidden="true" className={`flex-none ${className}`}>
      <rect x=".75" y=".75" width={s} height={s} rx={size <= 14 ? 3.25 : 4.25} pathLength={60} fill={fill ? "var(--surface)" : "none"} stroke="var(--check-ring)" strokeWidth={1.5} strokeDasharray="2.5 2.5" />
    </svg>
  );
}

/** A part Claude offers: its box dashed (it isn't a part yet), its words and its size. */
function OfferRow({ part }: { part: SplitPart }) {
  return (
    <li className={`${PART_COLS} h-9 items-center`}>
      <div className="col-start-2 flex min-w-0 items-center gap-1.5 pr-4 pl-1.5">
        <DashedBox size={16} fill />
        <span dir="auto" className="min-w-0 flex-1 truncate text-body text-ink-2">
          {part.title}
        </span>
        <span className="-mr-1 flex-none px-1">
          <SizeTag size={part.size} />
        </span>
      </div>
    </li>
  );
}

/**
 * One of a task's parts: its box, its words and its size. On a picked task the words are a button that edits them
 * (cleared, the part goes); under the pointer, × takes the part out.
 */
function PartRow({ task, part, selected, card, actions }: { task: Task; part: Part; selected: boolean; card: boolean; actions: TableActions }) {
  const [editing, setEditing] = useState(false);
  const words = useRef<HTMLButtonElement>(null);
  // Enter or Esc gives the keyboard back to the words it came from; leaving the field for elsewhere doesn't.
  const back = useRef(false);
  const stop = (byKey: boolean) => {
    back.current = byKey;
    setEditing(false);
  };
  useEffect(() => {
    if (editing || !back.current) return;
    back.current = false;
    words.current?.focus();
  }, [editing]);
  const list = task.parts ?? [];
  const change = (patch: Partial<Part>) => list.map((p) => (p.id === part.id ? { ...p, ...patch } : p));
  const takeOut = () => actions.parts(task, list.filter((p) => p.id !== part.id), tr("Part brought back"), tr("Part removed"));
  const text = (
    <span
      dir="auto"
      className={`min-w-0 flex-1 text-start transition-colors duration-(--duration-base) ${card ? "line-clamp-2 text-footnote break-words hyphens-calm" : "truncate text-body"} ${
        part.done ? "text-ink-3" : "text-ink"
      }`}
    >
      {part.title}
    </span>
  );
  const line = (
    <>
      <Checkbox
        size={card ? 14 : 16}
        className={card ? "mt-0.5" : ""}
        checked={part.done}
        onToggle={() => {
          actions.select(task.id);
          actions.parts(task, change({ done: !part.done }), part.done ? tr("“{title}” is done again", { title: part.title }) : tr("“{title}” is open again", { title: part.title }));
        }}
        label={part.done ? tr("Mark “{title}” as open", { title: part.title }) : tr("Mark “{title}” as done", { title: part.title })}
      />
      {editing ? (
        <PartField
          initial={part.title}
          label={tr("Part")}
          card={card}
          onDone={(title, _more, byKey) => {
            stop(byKey);
            if (!title) takeOut();
            else if (title !== part.title) actions.parts(task, change({ title }), tr("Edit undone"));
          }}
          onCancel={() => stop(true)}
        />
      ) : selected ? (
        <button
          ref={words}
          type="button"
          aria-label={tr("Edit “{title}”", { title: part.title })}
          onClick={(e) => {
            e.stopPropagation();
            setEditing(true);
          }}
          className="flex min-w-0 flex-1"
        >
          {text}
        </button>
      ) : (
        // The first click picks the task, as on its words.
        text
      )}
      {!card && (
        <SizeButton
          size={part.size}
          done={part.done}
          onPick={(size) => actions.parts(task, change({ size }), tr("Size change undone"))}
          className={`-mr-1 ${part.size !== null || selected ? "" : "opacity-0 group-hover/part:opacity-100 focus-visible:opacity-100 pointer-coarse:hidden"}`}
        />
      )}
    </>
  );
  if (card) return <li className={CARD_PART}>{line}</li>;
  return (
    <li
      className={`group/part ${PART_COLS} h-9 items-center rounded-[7px] transition-colors duration-(--duration-fast) ${
        task.done || selected ? "pointer-fine:hover:bg-line" : "pointer-fine:hover:bg-surface-2"
      }`}
    >
      <div className="col-start-2 flex min-w-0 items-center gap-1.5 pr-4 pl-1.5">{line}</div>
      <div className="col-start-3 flex justify-center">
        <IconButton
          size="sm"
          label={tr("Remove “{title}”", { title: part.title })}
          onClick={(e) => {
            e.stopPropagation();
            takeOut();
          }}
          className={`size-6! text-ink-3! hover:bg-surface! hover:text-ink! hover:shadow-[inset_0_0_0_1px_var(--line-2)] ${
            selected ? "pointer-fine:opacity-0 pointer-fine:group-hover/part:opacity-100" : "opacity-0 group-hover/part:opacity-100 pointer-coarse:hidden"
          } focus-visible:opacity-100`}
        >
          <XIcon size={12} />
        </IconButton>
      </div>
    </li>
  );
}

/**
 * The line a new part is written on (Enter adds it and starts the next; Esc, or Enter on an empty line, closes it). The
 * last part a task can have closes it too: there is no line for another.
 */
function NewPart({ task, card, actions }: { task: Task; card: boolean; actions: TableActions }) {
  const last = (task.parts?.length ?? 0) >= PARTS_MAX - 1;
  const field = (
    <>
      <DashedBox size={card ? 14 : 16} className={card ? "mt-0.5" : ""} />
      <PartField
        initial=""
        keepOpen={!last}
        card={card}
        placeholder={task.parts?.length ? tr("Next part") : tr("First part")}
        label={tr("New part of “{title}”", { title: task.title })}
        onDone={(title, more) => {
          if (title) actions.parts(task, [...(task.parts ?? []), { id: partId(), title, size: null, done: false }], tr("Part removed"));
          if (!title || !more) actions.writePart(null);
        }}
        onCancel={() => actions.writePart(null)}
      />
    </>
  );
  if (card) return <li className={CARD_PART}>{field}</li>;
  return (
    <li className={`${PART_COLS} h-9 items-center`}>
      <div className="col-start-2 flex min-w-0 items-center gap-1.5 pr-4 pl-1.5">{field}</div>
    </li>
  );
}

/**
 * A part's words being written. Enter keeps them (`more`: the line stays for the next one), and so does leaving the
 * field (`byKey` false); Esc drops them.
 */
function PartField({
  initial,
  label,
  placeholder,
  keepOpen = false,
  card,
  onDone,
  onCancel,
}: {
  initial: string;
  label: string;
  placeholder?: string;
  /** Enter clears the field for the next part rather than closing it. */
  keepOpen?: boolean;
  card: boolean;
  onDone: (title: string, more: boolean, byKey: boolean) => void;
  onCancel: () => void;
}) {
  const [value, setValue] = useState(initial);
  // Esc or Enter has already answered: the blur that follows says nothing more.
  const settled = useRef(false);
  const clean = () => value.replace(/\s+/g, " ").trim();
  return (
    <input
      autoFocus
      value={value}
      onChange={(e) => setValue(e.target.value)}
      onClick={(e) => e.stopPropagation()}
      onKeyDown={(e) => {
        if (e.nativeEvent.isComposing) return;
        if (e.key === "Escape") {
          e.preventDefault();
          e.stopPropagation();
          settled.current = true;
          onCancel();
        } else if (e.key === "Enter") {
          e.preventDefault();
          const title = clean();
          if (keepOpen && title) {
            setValue("");
            onDone(title, true, true);
            return;
          }
          settled.current = true;
          onDone(title, false, true);
        }
      }}
      onBlur={() => {
        if (!settled.current) onDone(clean(), false, false);
      }}
      aria-label={label}
      placeholder={placeholder}
      maxLength={PART_TITLE_MAX}
      dir="auto"
      enterKeyHint={keepOpen ? "next" : "done"}
      className={`min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none placeholder:text-ink-3 ${card ? "h-[18px] md:text-footnote" : "h-9 md:text-body"}`}
    />
  );
}
