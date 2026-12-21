import type { CSSProperties } from "react";

/**
 * Three words taking turns in one place, inline at the end of a line: each leaves upward as the next one comes into focus
 * from below (`word-turn`, globals.css). With reduced motion the first one stands. Decorative: give the sentence to
 * screen readers separately.
 */
export function RotatingWord({ words }: { words: [string, string, string] }) {
  return (
    <span aria-hidden="true" className="word-turn inline-grid">
      {words.map((w, i) => (
        <span key={w} style={{ "--i": i } as CSSProperties}>
          {w}
        </span>
      ))}
    </span>
  );
}

/** When words are changing places, in parts of a word's own round: as it comes in, and from when it starts to leave until
 *  the one after it is in (the keyframes of `word-turn`). */
const TURNS = [
  [0, 0.07],
  [0.32, 0.404],
];

/** Stops the words for the page's pause, always with a whole word showing: a turn that has begun ends first. Returns what
 *  lets them go on. */
export function holdWords() {
  const rounds = [...document.querySelectorAll(".word-turn > span")].flatMap((word) => word.getAnimations());
  const left = rounds.map((round) => {
    const { progress, duration } = round.effect?.getComputedTiming() ?? {};
    const turn = TURNS.find(([from, to]) => progress != null && progress > from && progress < to);
    return turn ? (turn[1] - progress!) * Number(duration) : 0;
  });
  const id = setTimeout(() => rounds.forEach((round) => round.pause()), Math.max(0, ...left));
  return () => {
    clearTimeout(id);
    // (only what stands: on a page that has been left the words are gone, and played they would run on unseen for ever)
    rounds.forEach((round) => round.playState === "paused" && round.play());
  };
}
