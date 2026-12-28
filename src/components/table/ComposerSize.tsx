"use client";

import { useEffect, useRef, useState } from "react";
import { formatShort, parseYmd } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { sameTitle, SIZE_TIMES, SIZE_WORDS, SIZES } from "@/lib/sizes";
import { guessSize, type Guess } from "../sizing";
import { SIZE_TAG, SizeButton, sizeTagInk, useSizeList } from "../SizeTag";
import type { Draft } from "./types";

/** Claude's guess, and the words it was made for. */
type Guessed = Guess & { words: string };

/** A title in a sentence: one line, not too long (cut between whole characters: an emoji is several). */
const quote = (s: string) => {
  const letters = Array.from(new Intl.Segmenter().segment(s), (x) => x.segment);
  return letters.length > 40 ? `${letters.slice(0, 39).join("").trimEnd()}…` : s;
};

/** What the list of sizes says under them: what Claude guessed and why, or what the person's pick replaced. */
function noteOn(size: number, guess: Guess | null, pick: number | null) {
  if (!guess) return undefined;
  if (pick !== null) return pick === guess.size ? undefined : tr("Your pick. Claude guessed {word}.", { word: tr(SIZE_WORDS[guess.size]).toLowerCase() });
  const time = tr(SIZE_TIMES[size]);
  return guess.like
    ? tr("Claude’s guess: {time}, like “{title}” on {date}.", { time, title: quote(guess.like.title), date: formatShort(parseYmd(guess.like.date)) })
    : tr("Claude’s guess: {time}.", { time });
}

/**
 * A new task's size, as it is written: Claude guesses it from the words so far (a moment after typing stops), and the
 * guess shows at the end of the field. One click opens "How big is it?"; the person's pick wins and stays. The task
 * takes the pick, or a guess made for its very words (an older guess, for words since changed, isn't taken: the task
 * is sized in the background instead). Each new task has one of its own (give it a `key`).
 */
export function ComposerSize({
  title,
  sizing,
  onSize,
  field,
  compact = false,
  fallback = null,
  className,
}: {
  title: string;
  /** Claude may guess (the server can, and the person hasn't turned it off). */
  sizing: boolean;
  /** What the task would take with it now: its size, whose it is, and the parts Claude offers for these words. */
  onSize: (patch: Omit<Draft, "title">) => void;
  /** The text field: the keyboard goes back to it after a pick. */
  field: React.RefObject<HTMLElement | null>;
  /** The tag alone: with a place kept for it from the start (a card in Week), or only once there is a size (`late`: the phone's bar). */
  compact?: boolean | "late";
  /** What shows at the end of the field until there is a size. */
  fallback?: React.ReactNode;
  /** (for the tag alone) */
  className?: string;
}) {
  const [guess, setGuess] = useState<Guessed | null>(null);
  const [pick, setPick] = useState<number | null>(null);
  /** The words Claude has answered for. */
  const answered = useRef("");

  const words = sameTitle(title);
  // Asked a moment after typing stops; an answer for words since changed is dropped.
  useEffect(() => {
    if (!sizing || pick !== null || answered.current === words) return;
    if (words.length < 3) {
      answered.current = "";
      setGuess(null);
      return;
    }
    const ask = new AbortController();
    const timer = setTimeout(async () => {
      const g = await guessSize(title, ask.signal);
      if (!g || ask.signal.aborted) return;
      answered.current = words;
      setGuess({ ...g, words });
    }, 550);
    return () => {
      clearTimeout(timer);
      ask.abort();
    };
    // (title changes with words; the words decide)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [words, sizing, pick]);

  const fresh = guess !== null && guess.words === words;
  const guessed = pick === null;
  const size = pick ?? (sizing ? guess?.size : null) ?? null;

  // What the new task takes with it: its size, and the parts Claude offers for these words (kept if it ends up big).
  const tell = useRef(onSize);
  tell.current = onSize;
  useEffect(() => {
    const split = fresh && sizing ? guess.split : null;
    tell.current(pick !== null ? { size: pick, sizeBy: "me", split } : fresh && sizing ? { size: guess.size, sizeBy: "ai", split } : { size: null, sizeBy: null, split });
  }, [pick, fresh, guess, sizing]);

  const note = size === null ? undefined : noteOn(size, guess, pick);
  const onClosed = () => field.current?.focus();
  // A card keeps a place for its tag while Claude guesses (a dash), so nothing moves when the guess comes.
  if (compact && (size !== null || (compact !== "late" && sizing)))
    return <SizeButton size={size} by={guessed ? "ai" : "me"} faint={guessed && !fresh && size !== null} note={note} onPick={setPick} onClosed={onClosed} className={className} />;
  if (size === null) return fallback;
  return <SizeChip size={size} guessed={guessed} faint={guessed && !fresh} note={note} onPick={setPick} onClosed={onClosed} />;
}

/**
 * The size at the end of a line being written: its tag and its word, and whose guess it is; short of room, the tag alone.
 * It comes in quietly (nothing jumps in the field).
 */
function SizeChip({ size, guessed, faint, note, onPick, onClosed }: { size: number; guessed: boolean; faint: boolean; note?: string; onPick: (size: number) => void; onClosed: () => void }) {
  const { open, button, list } = useSizeList({ size, guessed, note, onPick, onClosed });
  return (
    <>
      <button
        {...button}
        className={`tap relative flex h-[34px] flex-none animate-[fade_var(--duration-fast)_var(--ease-out)] items-center rounded-full px-[13px] text-footnote shadow-[inset_0_0_0_1px_var(--line-2)] transition-colors duration-(--duration-fast) hover:bg-surface-3 active:bg-line @max-[420px]/composer:px-[8px] @max-[420px]/composer:shadow-none ${
          open ? "bg-surface-3" : ""
        }`}
      >
        <span className={`flex items-center gap-[9px] transition-opacity duration-(--duration-fast) ${faint ? "opacity-45" : ""}`}>
          <span className={`${SIZE_TAG} ${sizeTagInk(size, false)}`}>{SIZES[size]}</span>
          <span className="font-medium whitespace-nowrap text-ink @max-[420px]/composer:hidden">{tr(SIZE_WORDS[size])}</span>
          {guessed && <span className="whitespace-nowrap text-ink-3 @max-[560px]/composer:hidden">{tr("Claude’s guess")}</span>}
        </span>
      </button>
      {list}
    </>
  );
}
