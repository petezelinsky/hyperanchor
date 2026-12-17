"use client";

import { useEffect, useRef, useState } from "react";
import { formatShort, parseYmd } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { sameTitle, SIZE_TIMES, SIZE_WORDS, SIZES } from "@/lib/sizes";
import { motion } from "../motion";
import { guessSize, type Guess } from "../sizing";
import { SIZE_TAG, SizePicker, sizeTagInk, sizeTip } from "../SizeTag";
import type { TableActions } from "./types";

/** Claude's guess, and the words it was made for. */
type Guessed = Guess & { words: string };

/** A title in a sentence: one line, not too long. */
const quote = (s: string) => (s.length > 40 ? `${s.slice(0, 39).trimEnd()}…` : s);

/**
 * A new task's size, as it is written: Claude guesses it from the words so far (a moment after typing stops), and the
 * guess shows at the end of the field. One click opens "How big is it?"; the person's pick wins and stays. The task
 * takes the pick, or a guess made for its very words (an older guess, for words since changed, isn't taken: the task
 * is sized in the background instead).
 */
export function ComposerSize({
  title,
  nonce,
  sizing,
  actions,
  field,
  compact = false,
  fallback = null,
}: {
  title: string;
  /** A new composer starts afresh. */
  nonce: number;
  /** Claude may guess (the server can, and the person hasn't turned it off). */
  sizing: boolean;
  actions: TableActions;
  /** The text field: the keyboard goes back to it after a pick. */
  field: React.RefObject<HTMLElement | null>;
  /** A narrow card (Week): the tag alone. */
  compact?: boolean;
  /** What shows at the end of the field until there is a size. */
  fallback?: React.ReactNode;
}) {
  const [guess, setGuess] = useState<Guessed | null>(null);
  const [pick, setPick] = useState<number | null>(null);
  const [open, setOpen] = useState<DOMRect | null>(null);
  const button = useRef<HTMLButtonElement>(null);
  const guessFor = useRef("");
  guessFor.current = guess?.words ?? "";

  useEffect(() => {
    setGuess(null);
    setPick(null);
    setOpen(null);
  }, [nonce]);

  const words = sameTitle(title);
  // Asked a moment after typing stops; an answer for words since changed is dropped.
  useEffect(() => {
    if (!sizing || pick !== null) return;
    if (words.length < 3) {
      setGuess(null);
      return;
    }
    if (guessFor.current === words) return;
    const ask = new AbortController();
    const timer = setTimeout(async () => {
      const g = await guessSize(title, ask.signal);
      if (g && !ask.signal.aborted) setGuess({ ...g, words });
    }, 550);
    return () => {
      clearTimeout(timer);
      ask.abort();
    };
    // (title changes with words; the words decide)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [words, sizing, pick]);

  const fresh = guess !== null && guess.words === words;
  const size = pick ?? (sizing ? guess?.size : null) ?? null;
  const guessed = pick === null;

  // What the new task takes with it: its size, and the parts Claude offers for these words (kept if it ends up big).
  useEffect(() => {
    const split = fresh && sizing ? guess.split : null;
    actions.composerChange(pick !== null ? { size: pick, sizeBy: "me", split } : fresh && sizing ? { size: guess.size, sizeBy: "ai", split } : { size: null, sizeBy: null, split });
  }, [pick, fresh, guess, sizing, actions]);

  // The chip comes in quietly the first time it shows (nothing jumps in the field).
  const shown = size !== null && !compact;
  useEffect(() => {
    if (shown)
      button.current?.animate([{ opacity: 0 }, { opacity: 1 }], {
        duration: motion().fast,
        easing: motion().out,
      });
  }, [shown]);

  // A card keeps a place for its tag while Claude guesses (a dash), so nothing moves when the guess comes.
  if (size === null && !(compact && sizing)) return fallback;
  const word = size === null ? "" : tr(SIZE_WORDS[size]);
  const footer =
    size === null
      ? undefined
      : guessed
        ? guess?.like
          ? tr("Claude's guess: {time}, like “{title}” on {date}.", {
              time: tr(SIZE_TIMES[size]),
              title: quote(guess.like.title),
              date: formatShort(parseYmd(guess.like.date)),
            })
          : tr("Claude's guess: {time}.", { time: tr(SIZE_TIMES[size]) })
        : guess
          ? tr("Your pick. Claude guessed {word}.", {
              word: tr(SIZE_WORDS[guess.size]).toLowerCase(),
            })
          : undefined;

  return (
    <>
      <button
        ref={button}
        type="button"
        aria-haspopup="listbox"
        aria-expanded={!!open}
        aria-label={
          size === null
            ? tr("Size: none. Set it")
            : guessed
              ? tr("Size {size}: {word}, Claude's guess. Change", {
                  size: SIZES[size],
                  word,
                })
              : tr("Size {size}: {word}. Change", { size: SIZES[size], word })
        }
        data-tip={compact && !open ? (size === null ? tr("How big is it?") : sizeTip(size)) : undefined}
        onClick={() => setOpen(open ? null : button.current!.getBoundingClientRect())}
        className={
          compact
            ? "group/size tap relative grid h-[26px] flex-none place-items-center rounded-[7px] px-1"
            : `flex h-[34px] min-w-0 flex-none items-center gap-[9px] rounded-full px-[13px] text-footnote shadow-[inset_0_0_0_1px_var(--line-2)] transition-[background-color,opacity] duration-(--duration-fast) hover:bg-surface-3 max-[380px]:px-[9px] ${
                open ? "bg-surface-3" : ""
              }`
        }
      >
        {/* A guess for words since changed shows faintly until the new one comes. */}
        <span className={`flex items-center gap-[9px] transition-opacity duration-(--duration-fast) ${guessed && !fresh ? "opacity-45" : ""}`}>
          <span
            aria-hidden="true"
            className={`${SIZE_TAG} ${sizeTagInk(size, false)} ${
              compact
                ? `transition-[box-shadow,color] duration-(--duration-fast) group-hover/size:text-ink group-hover/size:shadow-[inset_0_0_0_1px_var(--ink-3)] ${
                    open ? "text-ink! shadow-[inset_0_0_0_1px_var(--ink-3)]!" : ""
                  }`
                : ""
            }`}
          >
            {size === null ? "–" : SIZES[size]}
          </span>
          {!compact && <span className="font-medium whitespace-nowrap text-ink max-[380px]:hidden">{word}</span>}
          {!compact && guessed && <span className="whitespace-nowrap text-ink-3 max-md:hidden">{tr("Claude's guess")}</span>}
        </span>
      </button>
      {open && (
        <SizePicker
          anchor={open}
          value={size}
          composer
          trigger={button.current}
          returnFocus={field.current}
          onPick={setPick}
          onClose={() => setOpen(null)}
          footer={footer}
        />
      )}
    </>
  );
}
