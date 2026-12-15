"use client";

import { useLayoutEffect, useRef, useState } from "react";
import { reducedMotion } from "../motion";

/** The most lines shown: what was said before them fades out at the top. */
const LINES = 4;

/**
 * What is said, word by word, under the sky (Speak on a computer). Each word comes into focus as it arrives (words that
 * arrive together, one after another); the words the browser isn't sure of yet are gray; when a word lands on a line,
 * the line slides over to stay centered instead of jumping. The newest lines show.
 */
export function SpokenWords({ said, saying }: { said: string; saying: string }) {
  const sure = said.split(/\s+/).filter(Boolean);
  const words = [...sure, ...saying.split(/\s+/).filter(Boolean)];
  const box = useRef<HTMLDivElement>(null);
  const text = useRef<HTMLParagraphElement>(null);
  // how many words were on screen before this render, where they stood, and how late each came into focus
  const seen = useRef(0);
  const places = useRef<{ x: number; y: number }[]>([]);
  const delays = useRef<number[]>([]);
  const [deep, setDeep] = useState(false);
  const from = seen.current;
  for (let i = from; i < words.length; i++) delays.current[i] ??= Math.min(i - from, 16) * 45;

  useLayoutEffect(() => {
    const el = text.current;
    if (!el) return;
    const spans = Array.from(el.querySelectorAll<HTMLElement>("[data-word]"));
    const before = places.current;
    const now = spans.map((s) => ({ x: s.offsetLeft, y: s.offsetTop }));
    if (!reducedMotion())
      spans.forEach((s, i) => {
        const p = before[i];
        if (!p || i >= from) return;
        const dx = p.x - now[i].x;
        // a word that went on to the next line just stands there
        if (Math.abs(dx) < 0.5 || Math.abs(p.y - now[i].y) > 1) return;
        s.animate([{ transform: `translateX(${dx.toFixed(1)}px)` }, { transform: "none" }], { duration: 420, easing: "cubic-bezier(.2,.8,.2,1)", composite: "add" });
      });
    places.current = now;
    seen.current = spans.length;
    delays.current.length = spans.length;
    setDeep(el.offsetHeight > (box.current?.clientHeight ?? Infinity) + 1);
  }, [said, saying, from]);

  return (
    <div
      ref={box}
      data-words=""
      className={`flex flex-col justify-end overflow-hidden ${deep ? "[mask-image:linear-gradient(to_bottom,transparent,black_40px)]" : ""}`}
      style={{ maxHeight: `${LINES * 32}px` }}
    >
      <p ref={text} dir="auto" className="text-center text-[22px] leading-8 tracking-[-0.011em] text-ink">
        {words.map((w, i) => (
          <span key={i}>
            {i > 0 && " "}
            <span
              data-word=""
              className={`inline-block animate-[word-in_500ms_cubic-bezier(.2,.7,.2,1)_both] transition-colors duration-(--duration-base) ${i >= sure.length ? "text-ink-3" : ""}`}
              style={{ animationDelay: `${delays.current[i] ?? 0}ms` }}
            >
              {w}
            </span>
          </span>
        ))}
      </p>
    </div>
  );
}
