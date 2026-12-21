"use client";

import { useLayoutEffect, useRef, useState } from "react";
import { reducedMotion } from "../motion";
import { WORDS_LINE } from "./room";

/** A word on the screen. Its key stays the same for as long as it is there, whatever comes or goes around it. */
export type Shown = { key: string; text: string; sure: boolean };

/** Where a word stood in the box after the last render: from its left, from its top, and the line of the text it was on. */
type Place = { x: number; y: number; line: number; text: string };

/** Words that arrive together come one after another (ms), up to so many. */
const APART = 45;
const MOST_APART = 16;

/**
 * What is said, word by word, under the sky (Speak). Each word comes into focus as it arrives; the words the browser
 * isn't sure of yet are gray. When the words at the front have become tasks they go out, and the ones after them close
 * up. Whatever changes, the words that stay slide to their new places instead of jumping. The newest `lines` lines show.
 */
export function SpokenWords({ words, lines }: { words: Shown[]; lines: number }) {
  const box = useRef<HTMLDivElement>(null);
  const text = useRef<HTMLParagraphElement>(null);
  const places = useRef(new Map<string, Place>());
  // How late each word comes into focus.
  const delays = useRef(new Map<string, number>());
  const [deep, setDeep] = useState(false);
  let fresh = 0;
  for (const { key } of words) if (!delays.current.has(key)) delays.current.set(key, Math.min(fresh++, MOST_APART) * APART);

  useLayoutEffect(() => {
    const el = text.current;
    const frame = box.current;
    if (!el || !frame) return;
    // The newest lines show: what doesn't fit goes out at the top.
    const over = Math.max(0, el.offsetHeight - lines * WORDS_LINE);
    el.style.marginTop = `${-over}px`;
    setDeep(over > 0);
    const before = places.current;
    const now = new Map<string, Place>();
    el.querySelectorAll<HTMLElement>("[data-word]").forEach((s) => now.set(s.dataset.word!, { x: s.offsetLeft, y: s.offsetTop - over, line: s.offsetTop, text: s.textContent ?? "" }));
    places.current = now;
    for (const key of delays.current.keys()) if (!now.has(key)) delays.current.delete(key);
    if (reducedMotion()) return;
    el.querySelectorAll<HTMLElement>("[data-word]").forEach((s) => {
      const was = before.get(s.dataset.word!);
      const is = now.get(s.dataset.word!)!;
      if (!was) return;
      const dx = was.x - is.x;
      const dy = was.y - is.y;
      if (Math.abs(dx) < 0.5 && Math.abs(dy) < 0.5) return;
      // A word that went on to the next line, or came up from the far end of one, just stands there.
      if (is.line > was.line) return;
      if (dy && Math.abs(dx) > 200) return void s.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 300, easing: "ease-out" });
      // (up on to a line that is just being left: once the words before it have gone)
      const wait = dy ? 110 : 0;
      s.animate([{ transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px)` }, { transform: "none" }], { duration: 380, delay: wait, easing: "cubic-bezier(.2,.8,.2,1)", composite: "add", fill: "backwards" });
    });
    // The words that have gone go out where they stood.
    let nth = 0;
    for (const [key, p] of before) {
      if (now.has(key) || p.y < -WORDS_LINE / 2) continue;
      const ghost = document.createElement("span");
      ghost.textContent = p.text;
      Object.assign(ghost.style, { position: "absolute", left: `${p.x}px`, top: `${p.y}px`, whiteSpace: "pre" });
      ghost.setAttribute("aria-hidden", "true");
      frame.appendChild(ghost);
      const out = ghost.animate(
        [
          { opacity: 1, filter: "blur(0)" },
          { opacity: 0, filter: "blur(6px)" },
        ],
        { duration: 200, delay: Math.min(nth++, MOST_APART) * 9, easing: "ease-out", fill: "both" },
      );
      out.onfinish = out.oncancel = () => ghost.remove();
      // (a tab out of sight doesn't finish animations)
      setTimeout(() => ghost.remove(), 600);
    }
  }, [words, lines]);

  return (
    <div
      ref={box}
      className={`relative overflow-hidden text-center text-[22px] leading-8 tracking-[-0.011em] text-ink ${deep && lines > 1 ? "[mask-image:linear-gradient(to_bottom,transparent,black_32px)]" : ""}`}
      style={{ height: lines * WORDS_LINE }}
    >
      <p ref={text} dir="auto">
        {words.map(({ key, text, sure }, i) => (
          <span key={key}>
            {i > 0 && " "}
            <span
              data-word={key}
              className={`inline-block animate-[word-in_500ms_cubic-bezier(.2,.7,.2,1)_both] transition-colors duration-(--duration-base) ${sure ? "" : "text-ink-3"}`}
              style={{ animationDelay: `${delays.current.get(key) ?? 0}ms` }}
            >
              {text}
            </span>
          </span>
        ))}
      </p>
    </div>
  );
}
