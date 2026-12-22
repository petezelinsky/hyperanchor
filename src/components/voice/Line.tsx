"use client";

import { useRef } from "react";

/** A small line whose words change softly: the new ones come in as the old ones go out, in the same place (Speak). */
export function Line({ text, strong = false, className = "" }: { text: string; strong?: boolean; className?: string }) {
  // Two places, one over the other: new words take the one that isn't seen.
  const { current: kept } = useRef({ at: 0, texts: ["", ""] });
  if (kept.texts[kept.at] !== text) {
    kept.at = 1 - kept.at;
    kept.texts[kept.at] = text;
  }
  return (
    <span className={`tabular grid min-h-5 items-end text-center text-footnote text-balance ${className}`}>
      {kept.texts.map((words, i) => {
        const on = i === kept.at;
        return (
          <span
            key={i}
            aria-hidden={!on || undefined}
            className={`transition-opacity duration-[420ms] ease-in-out [grid-area:1/1] ${strong && on ? "text-ink-2" : "text-ink-3"} ${on && words ? "" : "opacity-0"}`}
          >
            {words}
          </span>
        );
      })}
    </span>
  );
}
