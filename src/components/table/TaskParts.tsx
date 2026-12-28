"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { offerOf, partId, PARTS_MAX, PART_TITLE_MAX, tally } from "@/lib/parts";
import { num, tr, trn } from "@/lib/i18n";
import type { Part, SplitPart, Task } from "@/lib/types";
import { ChevronDown, SparkIcon, XIcon } from "../icons";
import { buzz } from "../buzz";
import { DashedBox } from "../marks";
import { matches, TOUCH } from "../media";
import { isLeaving } from "../motion";
import { afterPress } from "../press";
import { SizeButton, SizeTag } from "../SizeTag";
import { quoted } from "../Toast";
import { Accordion, Button, Checkbox, IconButton } from "../ui";
import type { TableActions } from "./types";

/*
 * A big task's parts, inside its card. Claude's offer first: "Split into 4" beside the task's words, dashed like every
 * suggestion, with the spark that marks what Claude did. A click shows the parts inside the task, each with its size;
 * Split makes them the task's parts, Keep as one takes the offer away for good. Once split, each part has its own box
 * and size, the task's box is drawn round as they get done, and the count beside the words folds them away and back.
 * On the week's narrow cards the parts fold out under the card's words, a line or two each (the offer waits for the
 * day's list, where there is room for it).
 */

/**
 * A row's last column under a finger, the task's own and its parts' alike: closed, so the sizes stand as far from the
 * edge as the boxes; on the picked task it opens for what a finger may want there (⋯, a part's ×).
 */
export const endColumn = (picked: boolean) =>
  `pointer-coarse:transition-[grid-template-columns] pointer-coarse:duration-(--duration-base) pointer-coarse:ease-(--ease-out) ${
    picked ? "pointer-coarse:grid-cols-[30px_minmax(0,1fr)_34px]" : "pointer-coarse:grid-cols-[30px_minmax(0,1fr)_0px]"
  }`;

// The parts keep to their task's columns: a part's box under the first letter of the task's words, its size under the
// task's size, and × where the task's ⋯ is (the list has 4px of its own on each side).
const partCols = (picked: boolean) => `grid grid-cols-[30px_minmax(0,1fr)_28px] px-2 pointer-coarse:pr-1.5 ${endColumn(picked)}`;
const PART_LINE = "col-start-2 flex min-w-0 items-start gap-3 pr-4 pointer-coarse:gap-2.5 pointer-coarse:pr-0";
/** What stands on a part's first line beside its words, in the middle of it (a finger's height on touch). */
const PART_SIDE = "flex h-9 flex-none items-center pointer-coarse:h-11";
const PART_WORDS = "py-2 text-task-sm pointer-coarse:py-[11px]";
// On a card: under the card's words, a line or two each, without sizes or the room for × (the day's list has those).
const CARD_PART = "flex min-w-0 items-start gap-2 py-[5px] pl-6";

/** The tasks whose parts were folded away by hand: they stay folded when the list is drawn anew (another day and back). */
const folded = new Set<string>();

/** What a task shows of its parts (Claude's offer, or its own parts) and whether they are out. */
export function useParts(task: Task, writing: boolean, card: boolean) {
  const offer = card ? null : offerOf(task);
  const parts = task.parts?.length ? task.parts : null;
  // In the day's list a task under way shows its parts and a finished one folds them away; on the week's cards they wait
  // to be unfolded. An offer waits to be opened.
  const [open, setOpen] = useState(() => !card && !!parts && !task.done && !folded.has(task.id));
  // A part being written by hand shows the list it goes in.
  if (writing && !open) setOpen(true);
  const toggle = () => {
    setOpen(!open);
    if (card || !parts) return;
    if (open) folded.add(task.id);
    else folded.delete(task.id);
  };
  return { offer, parts, open: open && (!!offer || !!parts || writing), toggle };
}

/**
 * Whether the offer's words have room beside the task's own on its line. The task's come first: where they would be cut
 * for the offer's, those go, and its mark and number say it ("✦ 4"). Seen to as the list's width or the words change,
 * except on a picked task, whose words stand on several lines (`still`).
 */
function useRoomFor(chip: React.RefObject<HTMLButtonElement | null>, words: string, still: boolean) {
  const [room, setRoom] = useState(true);
  useLayoutEffect(() => {
    const line = chip.current?.parentElement;
    const title = chip.current?.previousElementSibling;
    const said = chip.current?.querySelector<HTMLElement>("[data-said]");
    if (still || !line || !title || !said) return;
    // (the gap before the chip; its edges 16px, its mark 14 and the gap after that 5)
    const look = () => setRoom(title.scrollWidth + parseFloat(getComputedStyle(line).columnGap) + 35 + said.offsetWidth <= line.clientWidth);
    look();
    const seen = new ResizeObserver(look);
    seen.observe(line);
    return () => seen.disconnect();
  }, [chip, words, still]);
  return room;
}

/** Beside a task's words: Claude's offer to split it, or how many of its parts are done (it folds them away and back). */
export function PartsChip({
  task,
  offer,
  parts,
  open,
  picked = false,
  card = false,
  onToggle,
}: {
  task: Task;
  offer: SplitPart[] | null;
  parts: Part[] | null;
  open: boolean;
  /** Its task is picked: in a narrow list, where the task's words stand whole, the chip says it as shortly as it can. */
  picked?: boolean;
  card?: boolean;
  onToggle: () => void;
}) {
  const button = useRef<HTMLButtonElement>(null);
  const words = offer ? tr("Split into {n}", { n: num(offer.length) }) : "";
  const room = useRoomFor(button, `${words} ${task.title}`, picked);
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
        className={`tap relative inline-flex flex-none items-center gap-[5px] rounded-full whitespace-nowrap text-ink-3 tabular transition-colors duration-(--duration-fast) hover:text-ink ${
          card ? "-ml-1 h-[22px] px-1 text-caption" : `-my-px h-6 text-footnote ${picked ? "-ml-1 px-1" : "-ml-1.5 px-1.5"}`
        } ${open ? "hover:bg-surface-3" : "hover:bg-line"}`}
      >
        {tr("{done} of {total}", { done: num(got), total: num(of) })}
        <ChevronDown
          size={10}
          className={`transition-transform duration-(--duration-fast) ${open ? "" : "-rotate-90"} ${picked && !card ? "pointer-coarse:@max-[600px]/list:hidden" : ""}`}
        />
      </button>
    );
  }
  if (!offer) return null;
  return (
    <button
      ref={button}
      type="button"
      aria-expanded={open}
      aria-label={trn(offer.length, "Split into {n} part: Claude’s idea for “{title}”", "Split into {n} parts: Claude’s idea for “{title}”", { title: task.title })}
      onClick={click}
      className="tap relative -my-px inline-flex h-6 flex-none items-center gap-[5px] rounded-full pr-[9px] pl-[7px] text-footnote font-medium whitespace-nowrap text-ink-2 outline-1 -outline-offset-1 outline-ink-4 outline-dashed transition-[background-color,color,outline-color] duration-(--duration-fast) hover:bg-surface hover:text-ink hover:outline-ink-3 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent focus-visible:outline-solid aria-expanded:bg-surface-3 aria-expanded:text-ink not-focus-visible:aria-expanded:outline-transparent"
    >
      <SparkIcon size={14} className="flex-none text-ink" />
      <span data-said="" className={room ? (picked ? "pointer-coarse:@max-[600px]/list:hidden" : "") : "invisible absolute"}>
        {words}
      </span>
      <span className={room ? (picked ? "hidden pointer-coarse:@max-[600px]/list:inline" : "hidden") : ""}>{num(offer.length)}</span>
    </button>
  );
}

/**
 * Under a task's words, inside its card: the parts Claude offers (with Split and Keep as one), or the task's own, and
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
  /** Answers Claude's offer. Its buttons go with it: pressed with the keys, they go on from the task. */
  const answer = (say: (task: Task) => void) => (e: React.MouseEvent<HTMLElement>) => {
    e.stopPropagation();
    if (!e.detail) rowOf(e.currentTarget)?.focus({ preventScroll: true });
    say(task);
  };
  return (
    <Accordion open={open} resize>
      <div data-parts="" className={card ? "" : "px-1"}>
        <ul aria-label={tr("Parts of “{title}”", { title: task.title })} className={card ? "pt-1" : "pb-2"}>
          {shown.parts
            ? shown.parts.map((p) => <PartRow key={p.id} task={task} part={p} selected={selected} card={card} actions={actions} />)
            : shown.offer?.map((p, i) => <OfferRow key={i} part={p} selected={selected} />)}
          {writing && (shown.parts?.length ?? 0) < PARTS_MAX && <NewPart task={task} card={card} actions={actions} />}
        </ul>
        {!card && (
          <Accordion open={!!offer} resize>
            <div className={partCols(selected)}>
              <div className="col-start-2 flex gap-1 pt-1.5 pb-3">
                <Button variant="primary" size="sm" className="px-[13px]" onClick={answer(actions.split)}>
                  {tr("Split")}
                </Button>
                <Button variant="plain" size="sm" onClick={answer(actions.keepWhole)}>
                  {tr("Keep as one")}
                </Button>
              </div>
            </div>
          </Accordion>
        )}
      </div>
    </Accordion>
  );
}

/** The task's row that something in it belongs to. */
const rowOf = (el: HTMLElement) => el.closest<HTMLElement>("[data-task-row]");

/**
 * A part is taken out with the keys: they go on at once, from the same button of the next part that stays, else of the
 * one before it, else from the task.
 */
function goOn(part: HTMLElement, button: "[role=checkbox]" | "[data-remove]") {
  const all = part.parentElement?.querySelectorAll<HTMLElement>("[data-part]") ?? [];
  const stay = [...all].filter((el) => el === part || !isLeaving(el));
  const at = stay.indexOf(part);
  const next = stay[at + 1] ?? stay[at - 1];
  (next?.querySelector<HTMLElement>(button) ?? rowOf(part))?.focus({ preventScroll: true });
}

/** A part Claude offers: its box dashed (it isn't a part yet), its words, whole, and its size. */
function OfferRow({ part, selected }: { part: SplitPart; selected: boolean }) {
  return (
    <li className={partCols(selected)}>
      <div className={PART_LINE}>
        <span className={PART_SIDE}>
          <DashedBox size={16} fill />
        </span>
        <span dir="auto" className={`min-w-0 flex-1 cursor-default break-words text-ink-2 hyphens-calm ${PART_WORDS}`}>
          {part.title}
        </span>
        <span className={`${PART_SIDE} -mr-1 px-1`}>
          <SizeTag size={part.size} />
        </span>
      </div>
    </li>
  );
}

/**
 * One of a task's parts: its box, its words and its size. On a picked task the words stand whole and are a button that
 * edits them (cleared, the part goes); × under the pointer, or Backspace on any of its controls, takes the part out.
 */
function PartRow({
  task,
  part,
  selected,
  card,
  actions,
}: {
  task: Task;
  part: Part;
  selected: boolean;
  card: boolean;
  actions: TableActions;
}) {
  const row = useRef<HTMLLIElement>(null);
  const [editing, setEditing] = useState(false);
  const words = useRef<HTMLButtonElement>(null);
  // Enter or Esc gives the keyboard back to the words it came from; leaving the field for elsewhere doesn't, nor does a
  // phone's Return (its keyboard goes, and the row stays picked).
  const back = useRef(false);
  const stop = (byKey: boolean) => {
    back.current = byKey && !matches(TOUCH);
    setEditing(false);
  };
  useEffect(() => {
    if (editing || !back.current) return;
    back.current = false;
    words.current?.focus();
  }, [editing]);
  const list = task.parts ?? [];
  const change = (patch: Partial<Part>) => list.map((p) => (p.id === part.id ? { ...p, ...patch } : p));
  const takeOut = (keysFrom?: "[role=checkbox]" | "[data-remove]") => {
    if (keysFrom && row.current) goOn(row.current, keysFrom);
    actions.dropPart(task, part);
  };
  const line = {
    ref: row,
    "data-flip": part.id,
    "data-part": "",
    onKeyDown: (e: React.KeyboardEvent) => {
      if ((e.key !== "Backspace" && e.key !== "Delete") || (e.target as Element).matches("input")) return;
      e.preventDefault();
      e.stopPropagation();
      if (!e.repeat) takeOut("[role=checkbox]");
    },
  };
  const text = (
    <span
      dir="auto"
      className={`min-w-0 flex-1 text-start transition-colors duration-(--duration-base) ${selected ? "cursor-text" : "cursor-default"} ${
        card ? "line-clamp-2 text-footnote break-words hyphens-calm" : `${PART_WORDS} ${selected ? "break-words hyphens-calm" : "truncate"}`
      } ${part.done ? "text-ink-3" : "text-ink"}`}
    >
      {part.title}
    </span>
  );
  const box = (
    <Checkbox
      size={card ? 14 : 16}
      className={card ? "mt-0.5" : ""}
      checked={part.done}
      onToggle={(e) => {
        if (e.detail) buzz("done");
        actions.select(task.id);
        const title = quoted(part.title);
        actions.parts(task, change({ done: !part.done }), part.done ? tr("“{title}” is done again|part", { title }) : tr("“{title}” is open again|part", { title }));
      }}
      label={part.title}
    />
  );
  const title = editing ? (
    <PartField
      initial={part.title}
      label={tr("Part")}
      card={card}
      onDone={(title, _more, byKey) => {
        stop(byKey && !!title);
        if (!title) takeOut(byKey ? "[role=checkbox]" : undefined);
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
      className="flex min-w-0 flex-1 rounded-[6px]"
    >
      {text}
    </button>
  ) : (
    // The first click picks the task, as on its words.
    text
  );
  if (card)
    return (
      <li {...line} className={CARD_PART}>
        {box}
        {title}
      </li>
    );
  return (
    <li
      {...line}
      className={`group/part ${partCols(selected)} rounded-[7px] transition-colors duration-(--duration-fast) ${task.done || selected ? "pointer-fine:hover:bg-line" : "pointer-fine:hover:bg-surface-2"}`}
    >
      <div className={PART_LINE}>
        <span className={PART_SIDE}>{box}</span>
        {title}
        <span className={PART_SIDE}>
          <SizeButton
            size={part.size}
            done={part.done}
            onPick={(size) => actions.parts(task, change({ size }), tr("Size change undone"))}
            className={`-mr-1 ${part.size !== null || selected ? "" : "opacity-0 group-hover/part:opacity-100 focus-visible:opacity-100 aria-expanded:opacity-100 pointer-coarse:hidden"}`}
          />
        </span>
      </div>
      <div className={`${PART_SIDE} col-start-3 justify-center pointer-coarse:justify-end`}>
        <IconButton
          size="sm"
          label={tr("Remove “{title}”", { title: part.title })}
          tip={tr("Remove")}
          data-remove=""
          onClick={(e) => {
            e.stopPropagation();
            takeOut(e.detail ? undefined : "[data-remove]");
          }}
          className={`size-6! text-transparent! group-hover/part:text-ink-3! hover:bg-surface! hover:text-ink! hover:shadow-[inset_0_0_0_1px_var(--line-2)] focus-visible:text-ink-3! ${
            selected ? "pointer-coarse:text-ink-3!" : "pointer-coarse:hidden"
          }`}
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
  );
  if (card)
    return (
      <li className={CARD_PART}>
        <DashedBox size={14} className="mt-0.5" />
        {field}
      </li>
    );
  return (
    <li className={partCols(true)}>
      <div className={PART_LINE}>
        <span className={PART_SIDE}>
          <DashedBox size={16} />
        </span>
        {field}
      </div>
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
      onBlur={(e) => {
        // (left for another window, it goes on afterwards)
        if (document.activeElement !== e.target) afterPress(() => settled.current || onDone(clean(), false, false));
      }}
      aria-label={label}
      placeholder={placeholder}
      maxLength={PART_TITLE_MAX}
      dir="auto"
      enterKeyHint={keepOpen ? "next" : "done"}
      className={`min-w-0 flex-1 bg-transparent text-ink outline-none placeholder:text-ink-3 ${card ? "h-[18px] text-[16px] md:pointer-fine:text-footnote" : "h-9 text-task-sm pointer-coarse:h-11"}`}
    />
  );
}
