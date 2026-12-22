import type { TaskDraft } from "./types";

/*
 * Speak, phrase by phrase: while the person is still talking, each piece of the recording goes to the server at the
 * next pause, is written down and sorted there (speakWork.ts), and the tasks go straight into the to-do list
 * (components/voice/talk.ts). Here is what both sides share: what an answer looks like, and how words are compared.
 */

/**
 * One line of the answer of POST /api/voice/speak, a line of JSON each, sent as soon as it is known: what was heard in
 * the piece, then every change its words make in the list (`n`: the task's number in the list the request gave, from 1),
 * then the end: the tokens left today, and the words at its end that stop in the middle of a thought (`open`, "" when
 * there are none): they made no task yet, and go with the next piece, in front of its own words, so that nothing said is
 * left out. Or what went wrong (`error`, in the words the other AI requests use).
 */
export type SpeakEvent =
  | { type: "text"; text: string }
  | { type: "add"; task: TaskDraft }
  | { type: "change"; n: number; task: TaskDraft }
  | { type: "remove"; n: number }
  | { type: "done"; left: number; open: string }
  | { type: "error"; error: string };

/** What a piece changes in the list. */
export type SpeakChange = Extract<SpeakEvent, { type: "add" | "change" | "remove" }>;

/** The most tasks of one listening the server is told about: far more than a minute holds. */
export const SPEAK_LIST_MAX = 60;

/** The words themselves: no case, no punctuation, ё as е, so that two ways of writing down the same speech compare. */
export const wordsOf = (s: string) =>
  s
    .toLowerCase()
    .replace(/ё/g, "е")
    .replace(/[^\p{L}\p{N}\s]+/gu, " ")
    .split(/\s+/)
    .filter(Boolean);

/** The same words, written down twice. */
export const sameWords = (a: string, b: string) => {
  const x = wordsOf(a);
  const y = wordsOf(b);
  return x.length > 0 && x.length === y.length && x.every((w, i) => w === y[i]);
};

/** Two pieces of speech, one after the other. */
export const joinWords = (a: string, b: string) => `${a.trim()} ${b.trim()}`.trim();

/** What was said, without the words it ends with, when they are `end` (whatever its dots and capitals). */
export function withoutEnd(said: string, end: string) {
  const words = said.split(/\s+/);
  const n = end.split(/\s+/).filter(Boolean).length;
  return n && sameWords(words.slice(-n).join(" "), end) ? words.slice(0, -n).join(" ") : said;
}

/**
 * Text no voice could have said in the time there was one: a speech model given a cough or a breath sometimes "hears" a
 * whole sentence, most often one it was shown as context (`shown`). `voice`: how long a voice was heard in the `seconds`
 * of it (0: there's no telling). People say two to four words a second, six at a gallop.
 */
export function madeUp(text: string, voice: number, seconds: number, shown: string): boolean {
  const said = wordsOf(text);
  // (hardly any voice: a silence, or a microphone too faint to tell by)
  if (said.length > 4 + (voice < 0.25 ? seconds : voice) * 7) return true;
  if (!voice || voice >= 0.6 || said.length < 2) return false;
  return ` ${wordsOf(shown).join(" ")} `.includes(` ${said.join(" ")} `);
}
