/*
 * A day said out loud on the main page's phone (Speak.tsx): when each word of the sentence is written down, when each
 * phrase has become a task, and when it all turns into the list. Worked out from the sentence itself, so it is spoken at
 * the same pace in every language.
 */

const VOWEL = /[aeiouyąęóаеёиоуыэюяі]/i;
/** How many syllables a word has: its vowels, near enough for a voice that is only acted out. */
const syllables = (word: string) => Math.max(1, [...word].filter((c) => VOWEL.test(c)).length);

export type Speech = {
  words: string[];
  /** When each word is there (ms since the sky began to listen). */
  heard: number[];
  /** When each syllable is said: the sky lights up with it. */
  beats: number[];
  /** When each phrase's task is in the list. */
  sorted: number[];
  /** Done is pressed; the words make way; the stars set off for the list. */
  press: number;
  done: number;
  land: number;
};

export function speechOf(sentence: string): Speech {
  const words = sentence.split(" ");
  const heard: number[] = [];
  const beats: number[] = [];
  const sorted: number[] = [];
  let t = 650;
  for (const word of words) {
    const n = syllables(word);
    for (let i = 0; i < n; i++) beats.push(t + i * 108);
    t += n * 108 + 45;
    heard.push(t);
    if (/[,.]$/.test(word)) {
      sorted.push(t + 520);
      t += 300;
    }
  }
  const press = t + 650;
  return { words, heard, beats, sorted, press, done: press + 220, land: press + 1050 };
}
