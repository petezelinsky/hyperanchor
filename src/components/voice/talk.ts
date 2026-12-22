import type { WeekStart } from "@/lib/dates";
import { joinWords, SPEAK_LIST_MAX, type SpeakEvent } from "@/lib/speak";
import type { TaskDraft } from "@/lib/types";
import { DRAFT_TEXT_MAX } from "@/lib/validate";
import type { Piece } from "./recorder";

/*
 * A talk: what the person says becomes tasks in their list, phrase by phrase, while they are still talking. Each phrase
 * goes to /api/voice/speak the moment it is over, as a recording (`hear`) or as words (`say`), and what comes back is
 * done in the list at once (`TalkHost`): a task added, corrected, taken back.
 *
 * One request at a time sorts, in the order things were said, so each phrase is read against the list the ones before it
 * have made. A phrase that ends while another is being sorted isn't left waiting: it is written down meanwhile, so that
 * only its words are left to sort when its turn comes. Nothing said is lost: a request that fails is sent again, with
 * the words if they were written down already, and what still can't get through is kept until `again`. A phrase that stops
 * in the middle of a thought leaves its last words to the next one; when there is none, they are sorted as they are. Only
 * a phrase the server can make nothing of, however often it is asked, is passed over (`refused`): it would hold up the rest.
 */

/** A task this talk has put in the list. */
export type Made = TaskDraft & { id: string };

/** What goes with every request: the person's date, the day of a task said without one, and their latest task titles. */
export type TalkAbout = { today: string; weekStart: WeekStart; day: string; context: string };

/** Why a talk can't go on: today's tokens are used up, the server has no AI, no connection, or it kept failing. */
export type TalkFailure = "limit" | "not_configured" | "offline" | "busy" | "failed";

export type TalkHost = {
  about(): TalkAbout;
  /** The tasks of this talk that are in the list now, in the order they were said. */
  list(): Made[];
  add(task: TaskDraft): void;
  change(id: string, task: TaskDraft): void;
  remove(id: string): void;
  /** Today's tokens left, after a request. */
  left(tokens: number): void;
  /** Something said isn't in the list yet (true), or all of it is (false). */
  waiting(yes: boolean): void;
  /** It can't go on for now; what was said is kept (see `again`). Null: it goes on. */
  fail(why: TalkFailure | null): void;
  /** Everything said is in the list, and nothing more will come. */
  end(): void;
  /** The session ran out: back to signing in. */
  signedOut(): void;
};

/** What the screen is told about the phrases (their numbers count from 0). */
export type TalkListener = {
  /** A phrase has been written down ("": there was nothing in it). */
  heard?(n: number, text: string): void;
  /** Everything up to this phrase is in the list. `open`: it stops in the middle of a thought, and waits for the rest. */
  sorted?(n: number, open: boolean): void;
};

/** `failed`: how many times the server could make nothing of it. */
type Phrase = { audio: Piece | null; guess: string; text: string | null; busy: boolean; done: boolean; failed: number };

/** Before a failed request is sent again (ms): a hiccup is over in a moment. After the last, it waits for `again`. */
const AGAIN_AFTER = [600, 1500, 3000];
/** A phrase the server can make nothing of is asked for this many times, then passed over. */
const ASKED_MOST = 3;
/**
 * No answer in this long (ms) means there will be none: before its first byte (and what sending the recording takes on a
 * poor line, some 5 KB a second), and between two lines of it.
 */
const FIRST_BYTE = 12_000;
const BYTES_PER_MS = 5;
const NEXT_LINE = 25_000;
/** How many phrases are written down side by side. */
const AT_ONCE = 4;

/** What a request says besides the date and the like (`Ask`, lib/speakWork.ts). */
type Body = { earlier?: string; open?: string; words?: string; list?: TaskDraft[]; last?: boolean; sort?: boolean; guess?: string };

/** The lines of a streamed answer, as they come. */
async function* lines(body: ReadableStream<Uint8Array>): AsyncGenerator<SpeakEvent> {
  const reader = body.getReader();
  const decoder = new TextDecoder();
  let rest = "";
  for (;;) {
    const { done, value } = await reader.read();
    rest += done ? decoder.decode() : decoder.decode(value, { stream: true });
    const whole = rest.split("\n");
    rest = done ? "" : whole.pop()!;
    for (const line of whole) if (line.trim()) yield JSON.parse(line) as SpeakEvent;
    if (done) return;
  }
}

export class Talk {
  private phrases: Phrase[] = [];
  /** The last words sorted, when they stopped in the middle of a thought: no task yet, they go with the next phrase. */
  private unfinished = "";
  private sorting = false;
  private ended = false;
  private over = false;
  private failed: TalkFailure | null = null;
  /** Nothing is sent, until there's a reason to try again. */
  private held = false;
  private waits = false;
  private tries = 0;
  private wait: ReturnType<typeof setTimeout> | undefined;
  private requests = new Set<AbortController>();
  private listener: TalkListener = {};
  /** What an answer that was cut off had added already: the same words, sent again, don't add it a second time. */
  private landed = new Set<string>();
  /** Some of what was said couldn't be sorted at all (Claude won't, or the server can't): it was passed over. */
  refused = false;

  constructor(
    private readonly host: TalkHost,
    private readonly send: typeof fetch = (...args) => fetch(...args),
  ) {}

  /** The one who hears about the phrases from now on. */
  tell(listener: TalkListener) {
    this.listener = listener;
  }

  /** Whether everything said is in the list and the talk is closed. */
  get closed() {
    return this.over;
  }

  /** Whether something said isn't in the list yet. */
  get pending() {
    return !this.over && (this.phrases.some((p) => !p.done) || (this.ended && !!this.unfinished));
  }

  /** What it can't go on for, if anything. */
  get stuck() {
    return this.failed;
  }

  /** Whether nothing at all was made out of what was heard. */
  get empty() {
    return this.phrases.every((p) => !p.text);
  }

  /** How many phrases there are so far (the next one's number). */
  get count() {
    return this.phrases.length;
  }

  /**
   * A phrase, recorded; `guess`: what the browser's own recognition made of it, if it listens too. `last`: the person
   * has finished with it (`finish` still has to be called).
   */
  hear(audio: Piece, guess = "", last = false) {
    this.ended = last;
    this.push({ audio, guess, text: null, busy: false, done: false, failed: 0 });
  }

  /** Words written down already: typed, or heard by the browser itself. `last`: as in `hear`. */
  say(words: string, last = false) {
    const text = words.trim();
    if (!text) return;
    this.ended = last;
    this.push({ audio: null, guess: "", text, busy: false, done: false, failed: 0 });
  }

  /** The person has finished: once everything said is in the list, the talk is over. */
  finish() {
    this.ended = true;
    this.pump();
  }

  /** They have more to say after all (Speak was pressed again before the last tasks had come). */
  goOn() {
    this.ended = false;
    this.again();
  }

  /** Tries again after it couldn't go on. */
  again() {
    if (this.over || !this.failed) return;
    this.tries = 0;
    this.through();
    this.pump();
  }

  /** Lets go of everything not in the list yet. */
  drop() {
    this.over = true;
    clearTimeout(this.wait);
    for (const run of this.requests) run.abort();
  }

  private push(phrase: Phrase) {
    if (this.over) return;
    this.phrases.push(phrase);
    // More was said: worth another try (just one, and it is said that it can't go on until something gets through).
    this.held = false;
    this.pump();
  }

  /** Something got through, or is tried again: nothing is held back any more. */
  private through() {
    this.held = false;
    if (!this.failed) return;
    this.failed = null;
    this.host.fail(null);
  }

  /** Sends what can be sent now. */
  private pump() {
    if (this.over) return;
    if (this.pending !== this.waits) {
      this.waits = this.pending;
      this.host.waiting(this.waits);
    }
    if (this.held || this.wait !== undefined) return;
    const left = this.phrases.filter((p) => !p.done);
    if (!left.length) return void (this.ended && !this.sorting && this.close());
    if (!this.sorting) {
      // What is written down already, up to the first phrase that isn't (and as much as one request takes), is sorted
      // together; or that phrase is heard and sorted in one go.
      const at = left.findIndex((p) => p.text === null);
      let size = 0;
      const ready = (at < 0 ? left : left.slice(0, at)).filter((p, i) => (size += p.text!.length + 1) <= DRAFT_TEXT_MAX || !i);
      if (ready.length) void this.sort(ready);
      else if (!left[0].busy) void this.sort([left[0]]);
    }
    let room = AT_ONCE - left.filter((p) => p.busy && p.text === null).length;
    for (const p of left) if (p.text === null && !p.busy && room-- > 0) void this.write(p);
  }

  /** Everything is sorted. A thought left in the middle is given one more look, now that no more is coming. */
  private close() {
    if (this.unfinished) return void this.sort([]);
    this.over = true;
    this.host.end();
  }

  /**
   * Sorts phrases into the list: their words, or (a single one, not written down yet) its recording. What the ones before
   * left in the middle comes first; with no phrases at all, that is all there is.
   */
  private async sort(phrases: Phrase[]) {
    this.sorting = true;
    for (const p of phrases) p.busy = true;
    const first = phrases.at(0);
    const recorded = first?.text === null ? first : null;
    const from = first ? this.phrases.indexOf(first) : this.phrases.length;
    const upTo = first ? this.phrases.indexOf(phrases.at(-1)!) : from - 1;
    // The numbers in the answer count these tasks, as they are now.
    const list = this.host.list().slice(-SPEAK_LIST_MAX);
    const last = this.ended && this.phrases.slice(upTo + 1).every((p) => p.done);
    let open = "";
    const why = await this.ask(
      {
        earlier: this.wordsOf(this.phrases.slice(0, from)),
        open: this.unfinished,
        words: recorded ? "" : this.wordsOf(phrases),
        list: list.map(({ title, description, date }) => ({ title, description, date })),
        last,
        guess: recorded?.guess ?? "",
      },
      recorded?.audio ?? null,
      (event) => {
        if (event.type === "text" && recorded) this.written(recorded, event.text);
        else if (event.type === "add") this.land(event.task);
        else if (event.type === "change" && list[event.n - 1]) this.host.change(list[event.n - 1].id, event.task);
        else if (event.type === "remove" && list[event.n - 1]) this.host.remove(list[event.n - 1].id);
        else if (event.type === "done") open = event.open;
      },
    );
    this.sorting = false;
    for (const p of phrases) p.busy = false;
    if (this.over) return;
    if (!why || why === "refused") {
      if (why) this.refused = true;
      for (const p of phrases) {
        p.done = true;
        p.text ??= "";
      }
      this.unfinished = last ? "" : open;
      this.landed.clear();
      this.tries = 0;
      this.through();
      this.listener.sorted?.(upTo, !!this.unfinished);
    } else if (why === "failed" && this.passOver(phrases)) {
      if (phrases.every((p) => p.done)) this.landed.clear();
    } else this.trouble(why);
    this.pump();
  }

  /** A new task, unless an answer cut off before had added it (the person may have renamed or deleted it since). */
  private land(task: TaskDraft) {
    const key = `${task.date}|${task.title.toLowerCase()}`;
    if (this.landed.has(key)) return;
    this.landed.add(key);
    this.host.add(task);
  }

  /**
   * The server had an answer for these, but could make nothing of them (unlike `busy` and `offline`, waiting is no use).
   * For a recording, the words the browser heard meanwhile will do; what has been asked for often enough is passed over.
   * Answers whether that lets the talk go on.
   */
  private passOver(phrases: Phrase[]) {
    const [first] = phrases;
    if (first?.text === null && first.guess) {
      this.written(first, first.guess);
      return true;
    }
    const hopeless = phrases.filter((p) => ++p.failed >= ASKED_MOST);
    if (phrases.length ? !hopeless.length : this.tries < ASKED_MOST - 1) return false;
    // (a thought left in the middle was sorted with their words; after a recording nobody could hear, it waits on)
    if (hopeless.every((p) => p.text !== null)) this.unfinished = "";
    for (const p of hopeless) {
      p.done = true;
      p.text ??= "";
      this.listener.sorted?.(this.phrases.indexOf(p), false);
    }
    this.refused = true;
    this.tries = 0;
    return true;
  }

  /** Writes a phrase down while others are being sorted. */
  private async write(phrase: Phrase) {
    phrase.busy = true;
    const at = this.phrases.indexOf(phrase);
    const why = await this.ask({ sort: false, earlier: this.wordsOf(this.phrases.slice(0, at)) }, phrase.audio, (event) => {
      if (event.type === "text") this.written(phrase, event.text);
    });
    phrase.busy = false;
    if (this.over) return;
    if (why && phrase.text === null) {
      const kind = why === "refused" ? "failed" : why;
      if (kind !== "failed" || !this.passOver([phrase])) this.trouble(kind);
    }
    this.pump();
  }

  private wordsOf = (phrases: Phrase[]) => phrases.reduce((said, p) => joinWords(said, p.text ?? ""), "");

  private written(phrase: Phrase, text: string) {
    phrase.text = text.trim();
    // Nothing in it: nothing to sort.
    if (!phrase.text) phrase.done = true;
    this.listener.heard?.(this.phrases.indexOf(phrase), phrase.text);
  }

  /** A request failed: it is sent again in a moment, a few times; then (or at once, when that is no use) it waits. */
  private trouble(why: TalkFailure) {
    if (this.held || this.wait !== undefined) return;
    const cut = why === "offline" && typeof navigator !== "undefined" && navigator.onLine === false;
    const final = why === "limit" || why === "not_configured";
    // (What the server is still working on comes first: its tasks are kept, and it may leave enough tokens for the rest.)
    const others = final && this.requests.size > 0;
    if ((final && !others) || cut || this.tries >= AGAIN_AFTER.length) {
      this.held = true;
      this.failed = why;
      return this.host.fail(why);
    }
    this.wait = setTimeout(
      () => {
        this.wait = undefined;
        this.pump();
      },
      others ? AGAIN_AFTER[0] : AGAIN_AFTER[this.tries++],
    );
  }

  /** One request. `on` hears each line of the answer. Answers null when all went well, or what went wrong. */
  private async ask(body: Body, audio: Piece | null, on: (event: SpeakEvent) => void): Promise<TalkFailure | "refused" | null> {
    const run = new AbortController();
    this.requests.add(run);
    let timer = setTimeout(() => run.abort(), FIRST_BYTE + (audio ? audio.blob.size / BYTES_PER_MS : 0));
    const heardFrom = () => {
      clearTimeout(timer);
      timer = setTimeout(() => run.abort(), NEXT_LINE);
    };
    try {
      const form = new FormData();
      form.set("talk", JSON.stringify({ ...this.host.about(), ...body, ...(audio ? { seconds: audio.seconds, voice: audio.voice } : {}) }));
      if (audio) form.set("audio", audio.blob, "speech");
      const res = await this.send("/api/voice/speak", { method: "POST", body: form, signal: run.signal });
      heardFrom();
      if (res.status === 401) {
        this.drop();
        this.host.signedOut();
        return "failed";
      }
      if (!res.ok || !res.body) {
        const code = ((await res.json().catch(() => null)) as { error?: string } | null)?.error;
        // (429 or 403 without a word of our own is the site's firewall: a moment, and again)
        return code === "limit" || code === "not_configured" ? code : code && res.status < 500 ? "failed" : "busy";
      }
      for await (const event of lines(res.body)) {
        heardFrom();
        if (this.over) return null;
        if (event.type === "error") return event.error === "refused" || event.error === "not_configured" || event.error === "busy" ? event.error : "failed";
        on(event);
        if (event.type !== "done") continue;
        // (the answer closes a moment later, once the server has counted what it cost: nothing waits for that)
        this.host.left(event.left);
        return null;
      }
      // Cut off on the way.
      return "offline";
    } catch {
      return "offline";
    } finally {
      clearTimeout(timer);
      this.requests.delete(run);
    }
  }
}
