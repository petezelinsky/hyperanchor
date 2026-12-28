"use client";

import { useState } from "react";
import { tr } from "@/lib/i18n";
import type { SizeBy } from "@/lib/types";
import { isSize, SIZE_TIMES, SIZE_WORDS, SIZES } from "@/lib/sizes";
import { Menu, type MenuEntry } from "./Menu";
import { SIZE_TAG, sizeTagInk } from "./sizeTagStyle";

export { SIZE_TAG, sizeTagInk };

/** What a size means, for its tooltip: "Some effort · about an hour". */
export const sizeTip = (size: number) => `${tr(SIZE_WORDS[size])} · ${tr(SIZE_TIMES[size])}`;

/** A task's size, XS to XXL, as a small outlined tag; a dash when nobody has said. Its tooltip says what it means. */
export function SizeTag({ size, done = false, className = "" }: { size: number | null | undefined; done?: boolean; className?: string }) {
  const s = isSize(size) ? size : null;
  return (
    <span
      role="img"
      className={`${SIZE_TAG} ${sizeTagInk(s, done)} ${className}`}
      data-tip={s === null ? undefined : sizeTip(s)}
      aria-label={s === null ? tr("No size") : tr("Size: {size}", { size: `${SIZES[s]}, ${sizeTip(s)}` })}
    >
      {s === null ? "–" : SIZES[s]}
    </span>
  );
}

/** The six sizes as a menu lists them: each one's tag (filled on the size it has now), its word and its time. */
export const sizeChoices = (value: number | null, onPick: (size: number) => void): MenuEntry[] =>
  SIZES.map((name, i) => ({
    icon: <span className={`${SIZE_TAG} ${i === value ? "bg-ink text-surface" : "text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)]"}`}>{name}</span>,
    label: tr(SIZE_WORDS[i]),
    hint: tr(SIZE_TIMES[i]),
    checked: i === value,
    onSelect: () => onPick(i),
  }));

/** What the button that opens the list is called: the size it has, whose it is, and that it can be changed. */
function sizeName(size: number | null, guessed: boolean) {
  if (size === null) return tr("Size: none. Set it");
  const means = { size: SIZES[size], word: `${tr(SIZE_WORDS[size])}, ${tr(SIZE_TIMES[size])}` };
  return guessed ? tr("Size {size}: {word}, Claude’s guess. Change", means) : tr("Size {size}: {word}. Change", means);
}

/**
 * "How big is it?" under the button that asks it: what that button needs, and the list while it is open. `size`: the one
 * shown as chosen (the person's pick, or Claude's guess); `note`: a quiet line under the sizes (what Claude guessed, and
 * why); `onClosed`: the list has gone, whether something was picked or not.
 */
export function useSizeList({
  size,
  guessed,
  note,
  onPick,
  onClosed,
}: {
  size: number | null;
  guessed: boolean;
  note?: string;
  onPick: (size: number) => void;
  onClosed?: () => void;
}) {
  // The button, while its list hangs from it.
  const [from, setFrom] = useState<HTMLElement | null>(null);
  const close = () => {
    setFrom(null);
    onClosed?.();
  };
  return {
    open: !!from,
    button: {
      type: "button",
      "aria-haspopup": "menu",
      "aria-expanded": !!from,
      "aria-label": sizeName(size, guessed),
      onClick: (e: React.MouseEvent<HTMLElement>) => {
        e.stopPropagation();
        if (from) close();
        else setFrom(e.currentTarget);
      },
    },
    list: from && (
      <Menu
        anchor={from}
        trigger={from}
        align="end"
        label={tr("Size")}
        title={tr("How big is it?")}
        entries={[{ heading: tr("How big is it?") }, ...sizeChoices(size, onPick)]}
        note={note}
        className="w-max min-w-[272px]"
        onClose={close}
      />
    ),
  } as const;
}

/**
 * A task's size as a button: the tag, a little larger to the touch, with what it means as its tooltip. A click opens
 * "How big is it?"; the size picked there is the person's own (Claude never guesses over it).
 */
export function SizeButton({
  size,
  by,
  done = false,
  faint = false,
  note,
  onPick,
  onClosed,
  className = "",
}: {
  size: number | null | undefined;
  by?: SizeBy | null;
  done?: boolean;
  /** A guess for words since changed: it stands faintly until the new one comes. */
  faint?: boolean;
  note?: string;
  onPick: (size: number) => void;
  onClosed?: () => void;
  className?: string;
}) {
  const s = isSize(size) ? size : null;
  const guessed = s !== null && by === "ai";
  const { open, button, list } = useSizeList({ size: s, guessed, note: note ?? (guessed ? tr("Claude’s guess. Your pick replaces it.") : undefined), onPick, onClosed });
  return (
    <>
      <button
        {...button}
        data-tip={open ? undefined : s === null ? tr("How big is it?") : sizeTip(s)}
        className={`group/size tap relative grid h-[26px] flex-none place-items-center rounded-[7px] px-1 ${className}`}
      >
        <span
          className={`${SIZE_TAG} ${sizeTagInk(s, done)} transition-[box-shadow,color,background-color,opacity] duration-(--duration-fast) group-hover/size:text-ink group-hover/size:shadow-[inset_0_0_0_1px_var(--ink-3)] group-active/size:bg-line ${
            open ? "text-ink! shadow-[inset_0_0_0_1px_var(--ink-3)]!" : ""
          } ${faint ? "opacity-45" : ""}`}
        >
          {s === null ? "–" : SIZES[s]}
        </span>
      </button>
      {list}
    </>
  );
}
