"use client";

import { memo, useLayoutEffect, useRef, useState } from "react";
import { reducedMotion } from "../motion";
import { WORDS_LINE } from "./room";

/** A word on the screen. Its key stays the same for as long as it is there, whatever comes or goes around it. */
export type Shown = { key: string; text: string; sure: boolean };

/**
 * Where a word stands in the box (from its left and its top, and the line of the text it is on), how far from there it
 * still is, and how fast it is moving (px, px a second).
 */
type Place = { el: HTMLElement; x: number; y: number; line: number; dx: number; dy: number; vx: number; vy: number };

/** Words that arrive together come one after another (ms), up to so many. */
const APART = 55;
const MOST_APART = 16;
/** How quickly the words glide to their places (1/s): a word sets the line moving, and it is still about a second later. */
const PULL = 7;

/**
 * What is said, word by word, under the sky (Speak): a calm caption. Each word comes into focus as it arrives; the words
 * the browser isn't sure of yet are gray. A line stays centred as it grows and glides over as it does, in one unbroken
 * movement however quickly the words come (each word is on a spring that never overshoots); once there are more than
 * `lines` lines, they all glide up and the oldest goes out at the top. Nothing said is taken away again.
 */
export const SpokenWords = memo(function SpokenWords({ words, lines }: { words: Shown[]; lines: number }) {
  const text = useRef<HTMLParagraphElement>(null);
  const places = useRef(new Map<string, Place>());
  const raf = useRef(0);
  // How late each word comes into focus.
  const delays = useRef(new Map<string, number>());
  const [deep, setDeep] = useState(false);
  let fresh = 0;
  for (const { key } of words) if (!delays.current.has(key)) delays.current.set(key, Math.min(fresh++, MOST_APART) * APART);

  useLayoutEffect(() => {
    const el = text.current;
    if (!el) return;
    // The newest lines show.
    const over = Math.max(0, el.offsetHeight - lines * WORDS_LINE);
    el.style.marginTop = `${-over}px`;
    setDeep(over > 0);
    const before = places.current;
    const now = new Map<string, Place>();
    const still = reducedMotion();
    // The word before it: a new one comes in beside it, wherever that one is on its way.
    let beside: Place | null = null;
    for (const s of el.querySelectorAll<HTMLElement>("[data-word]")) {
      const line = Math.round((s.offsetTop - el.offsetTop) / WORDS_LINE);
      const is: Place = { el: s, x: s.offsetLeft, y: s.offsetTop, line, dx: 0, dy: 0, vx: 0, vy: 0 };
      const was = before.get(s.dataset.word!);
      if (!still && was?.line === line) Object.assign(is, { dx: was.x + was.dx - is.x, dy: was.y + was.dy - is.y, vx: was.vx, vy: was.vy });
      else if (!still) {
        if (beside) Object.assign(is, { dy: beside.dy, vy: beside.vy }, beside.line === line ? { dx: beside.dx, vx: beside.vx } : {});
        // (one that went on to the next line, or came back from it, is there anew)
        if (was) s.firstElementChild?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 420, easing: "ease-out" });
      }
      now.set(s.dataset.word!, is);
      beside = is;
    }
    places.current = now;
    for (const key of delays.current.keys()) if (!now.has(key)) delays.current.delete(key);

    const put = () => {
      for (const p of now.values()) p.el.style.transform = p.dx || p.dy ? `translate(${p.dx.toFixed(2)}px, ${p.dy.toFixed(2)}px)` : "";
    };
    put();
    cancelAnimationFrame(raf.current);
    if (![...now.values()].some((p) => p.dx || p.dy)) return;
    let last = performance.now();
    const step = (at: number) => {
      const t = Math.min(0.05, Math.max(0, (at - last) / 1000));
      last = at;
      const k = Math.exp(-PULL * t);
      // A spring damped just enough not to swing.
      const pull = (d: number, v: number): [number, number] => {
        const a = v + PULL * d;
        const x = (d + a * t) * k;
        return Math.abs(x) < 0.04 && Math.abs(v) < 2 ? [0, 0] : [x, (v - PULL * a * t) * k];
      };
      let moving = false;
      for (const p of now.values()) {
        [p.dx, p.vx] = pull(p.dx, p.vx);
        [p.dy, p.vy] = pull(p.dy, p.vy);
        moving ||= !!(p.dx || p.dy);
      }
      put();
      if (moving) raf.current = requestAnimationFrame(step);
    };
    raf.current = requestAnimationFrame(step);
  }, [words, lines]);

  useLayoutEffect(() => () => cancelAnimationFrame(raf.current), []);

  return (
    // (room at the sides: a word comes in a little further out, and glides in with its line)
    <div className="relative -mx-6 overflow-hidden px-6 text-center text-[22px] leading-8 tracking-[-0.011em] text-ink" style={{ height: lines * WORDS_LINE }}>
      <p ref={text} dir="auto">
        {words.map(({ key, text, sure }, i) => (
          <span key={key}>
            {i > 0 && " "}
            {/* (the outer one is moved, the inner one comes into focus) */}
            <span data-word={key} className="inline-block">
              <span
                className={`inline-block animate-[word-in_620ms_cubic-bezier(.3,.5,.2,1)_both] transition-colors duration-[400ms] ${sure ? "" : "text-ink-3"}`}
                style={{ animationDelay: `${delays.current.get(key) ?? 0}ms` }}
              >
                {text}
              </span>
            </span>
          </span>
        ))}
      </p>
      {/* The oldest line in sight goes out softly at the top (into the ground it stands on: `--ground`, else the page's). */}
      <span
        aria-hidden="true"
        className={`absolute inset-x-0 top-0 h-9 bg-linear-to-b from-(--ground,var(--surface)) to-transparent transition-opacity duration-[600ms] ${deep && lines > 1 ? "" : "opacity-0"}`}
      />
    </div>
  );
});
