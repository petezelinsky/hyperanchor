import { LISTEN_SECONDS } from "@/lib/allowance";
import { Meter } from "./meter";

/**
 * Listening, with the hearing done on the server: the microphone is recorded here, a phrase at a time. At a pause the
 * piece just said is handed over (`onPiece`), a whole recording of its own, while the microphone stays open and the next
 * piece is already being recorded: so it goes to /api/voice/speak and its tasks reach the list while the person is still
 * talking (talk.ts). A speech model writes it down there, far better than a browser's own recognition, in any language,
 * mixed ones too. The same microphone moves the sky (the meter) and hears the pauses.
 *
 * Listening ends with Done, after a long silence, or at a minute (`longest`); a pause to think never ends it. (Where the
 * browser can, its own recognition shows the words meanwhile, as they are said: see `Dictation`, `follows`.)
 */

export const canRecord = () =>
  typeof window !== "undefined" && typeof MediaRecorder !== "undefined" && !!navigator.mediaDevices?.getUserMedia;

/** A silence this long after something was said ends the listening by itself: longer than a pause to think. */
const SILENCE_AFTER_WORDS = 10_000;
/** Nothing said at all for this long: there's no point in listening on. */
const SILENCE_AT_START = 15_000;
/** The meter's level (0…1) that counts as a voice, and the lower one it has to fall under to count as a pause. */
const VOICE_ON = 0.16;
const VOICE_OFF = 0.08;
const SPEAKING_HOLD = 600;
/** How often the microphone is looked at (ms): a pause is noticed this soon after it is long enough. */
const LOOK = 50;

/** The least voice (seconds) that is worth hearing: less is a cough, a click, a chair. */
const VOICE_LEAST = 0.25;
/**
 * How long a pause ends a piece (ms), by how much has been said in it so far (seconds of voice). A lone word waits a
 * little longer for the rest of its phrase, which is heard better whole; after a long stretch any breath will do, so
 * that its tasks don't keep the person waiting.
 */
const pauseAfter = (voice: number) => (voice < VOICE_LEAST ? Infinity : voice < 0.6 ? 900 : voice < 6 ? 450 : voice < 12 ? 300 : 180);
/** Silence at the front of a piece is left out once it is this long (ms), except for the last bit, before the voice. */
const SILENCE_MOST = 2500;
const SILENCE_KEPT = 600;

/** What browsers record, best first: Opus in WebM (Chrome, Firefox, Edge), AAC in MP4 (Safari). */
const TYPES = ["audio/webm;codecs=opus", "audio/webm", "audio/mp4", "audio/ogg;codecs=opus"];
/** As much as speech needs: Opus is clear at 32 kbit/s (and arrives sooner), AAC wants a little more. */
const bitsFor = (type: string) => (/mp4/.test(type) ? 48_000 : 32_000);

/** Why listening ended: the person stopped it, a long silence, the time ran out, or something in the way. */
export type RecordStop = "stopped" | "silence" | "limit" | "denied" | "no-microphone" | "error";
/**
 * A piece of what was said, from one pause to the next: its recording, how long it is and how much of it was a voice (in
 * seconds; 0: there was no telling).
 */
export type Piece = { blob: Blob; seconds: number; voice: number };

type Handlers = {
  /** The microphone is open and the recording runs (the permission, if it was asked for, has been given). */
  onReady?: () => void;
  /** A voice is heard (true) or there's a pause (false): what the sky moves to. */
  onSpeaking: (speaking: boolean) => void;
  /** A phrase is over: its recording. Always in the order they were said; `last`: listening ended with it. */
  onPiece: (piece: Piece, last: boolean) => void;
  /** Listening is over. `heard`: at least one piece was handed over. */
  onStop: (reason: RecordStop, heard: boolean) => void;
};

/** One run of the browser's recorder: the piece being recorded. (`sure`: how much of it was a voice is known.) */
type Take = { rec: MediaRecorder; chunks: Blob[]; from: number; voice: number; sure: boolean };

/** Ends a take at once; resolves when all it recorded is there (a browser that never says so is not waited for). */
const finish = (take: Take) =>
  new Promise<void>((done) => {
    if (take.rec.state === "inactive") return done();
    take.rec.onstop = () => done();
    setTimeout(done, 1500);
    try {
      take.rec.stop();
    } catch {
      done();
    }
  });

/** Ends a take nobody needs. */
const discard = (take: Take | null) => {
  if (!take) return;
  const { rec } = take;
  rec.ondataavailable = rec.onstop = rec.onerror = rec.onstart = null;
  if (rec.state !== "inactive")
    try {
      rec.stop();
    } catch {}
};

export class Recorder {
  readonly meter = new Meter();
  private stream: MediaStream | null = null;
  /** The piece being recorded. */
  private take: Take | null = null;
  /** Through a silence: a second take beside it, which takes over with less silence at its front. */
  private next: Take | null = null;
  /** At a pause: hands the piece over at once, instead of when the next take has started. */
  private handNow: (() => void) | null = null;
  /** The browser records one piece at a time: what is said stays whole. */
  private whole = false;
  /** The pieces on their way out, one after another. */
  private handing: Promise<void> = Promise.resolve();
  private heard = false;
  private started = 0;
  private looked = 0;
  private voiceAt = 0;
  private spoke = false;
  private speaking = false;
  private watching: ReturnType<typeof setInterval> | undefined;
  private reason: RecordStop | null = null;
  private over = false;

  /**
   * `longest`: how many seconds listening may run before it ends by itself and what was said is sent (a minute, or less
   * when the day's tokens are running low). It can be lowered while listening.
   */
  constructor(
    private readonly on: Handlers,
    public longest = LISTEN_SECONDS,
  ) {}

  async start() {
    let stream: MediaStream;
    try {
      // The voice cleaned up the way a call would want it: steadier for the speech model, too.
      stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true, channelCount: 1 } });
    } catch (e) {
      const name = e instanceof DOMException ? e.name : "";
      return this.end(name === "NotAllowedError" || name === "SecurityError" ? "denied" : name === "NotFoundError" || name === "OverconstrainedError" ? "no-microphone" : "error");
    }
    if (this.over) return stream.getTracks().forEach((t) => t.stop());
    this.stream = stream;
    this.take = this.record();
    if (!this.take) return this.end("error");
    this.meter.attach(stream);
    this.started = this.voiceAt = this.looked = performance.now();
    this.watching = setInterval(() => this.watch(), LOOK);
    this.on.onReady?.();
  }

  /** The person is done: the last piece is handed over, then `onStop` is called. */
  stop(reason: RecordStop = "stopped") {
    if (this.over || this.reason) return;
    this.reason = reason;
    clearInterval(this.watching);
    this.handNow?.();
    discard(this.next);
    this.next = null;
    if (this.take) this.hand(this.take, true);
    this.take = null;
    void this.handing.then(() => this.end(reason));
  }

  /** Stops at once and hands over nothing more (the screen is closing, or listening starts over). */
  cancel() {
    this.over = true;
    clearInterval(this.watching);
    discard(this.take);
    discard(this.next);
    this.take = this.next = null;
    this.release();
  }

  /** Whether the piece being recorded holds a voice already, as far as the meter can tell. */
  get saying() {
    return !!this.take && this.meter.live && this.take.voice >= VOICE_LEAST;
  }

  /** Whether nobody has said a word yet. (While the browser keeps its audio asleep there's no telling.) */
  get silent() {
    return this.meter.live && !this.spoke;
  }

  /** How long until this silence ends the listening (ms); null while there is a voice, and before the first word. */
  get silenceLeft() {
    if (!this.spoke || this.speaking || !this.meter.live || this.over || this.reason) return null;
    return Math.max(0, SILENCE_AFTER_WORDS - (performance.now() - this.voiceAt));
  }

  /** Seconds since listening started. */
  get elapsed() {
    return this.started ? (performance.now() - this.started) / 1000 : 0;
  }

  /** Starts recording a new piece on the open microphone; null when the browser won't. */
  private record(): Take | null {
    if (!this.stream || this.whole) return null;
    try {
      const type = TYPES.find((t) => MediaRecorder.isTypeSupported?.(t));
      const rec = new MediaRecorder(this.stream, { ...(type ? { mimeType: type } : {}), audioBitsPerSecond: bitsFor(type ?? "") });
      const take: Take = { rec, chunks: [], from: performance.now(), voice: 0, sure: true };
      rec.ondataavailable = (e) => {
        if (e.data.size) take.chunks.push(e.data);
      };
      // Stopped without being asked (the microphone was unplugged, the browser gave up): what was said until then counts.
      rec.onstop = () => take === this.take && this.stop();
      rec.onerror = () => take === this.take && this.stop("error");
      rec.start(1000);
      return take;
    } catch {
      this.whole = true;
      return null;
    }
  }

  /** A pause after a phrase: the next piece starts, and once it is being recorded, this one is handed over. */
  private cut() {
    const was = this.take;
    if (!was || this.handNow) return;
    const next = this.record();
    if (!next) return;
    this.take = next;
    const hand = () => {
      if (this.handNow !== hand) return;
      this.handNow = null;
      clearTimeout(late);
      next.rec.onstart = null;
      this.hand(was, false);
    };
    this.handNow = hand;
    next.rec.onstart = hand;
    // (a browser that doesn't say it has started has had its time)
    const late = setTimeout(hand, 250);
  }

  /** Ends a take and hands it over, after the ones before it. */
  private hand(take: Take, last: boolean) {
    const seconds = (performance.now() - take.from) / 1000;
    const ended = finish(take);
    this.handing = this.handing.then(async () => {
      await ended;
      if (this.over) return;
      const blob = new Blob(take.chunks, { type: take.rec.mimeType || take.chunks[0]?.type || "audio/webm" });
      // While the browser keeps its audio asleep there's no telling a silence from a voice: everything is worth hearing.
      // So is all there is when the person says they are done, whatever the meter made of it.
      const { live } = this.meter;
      const worth = !live || take.voice >= VOICE_LEAST || (last && this.reason === "stopped" && !this.heard);
      if (!worth || !blob.size || seconds < 0.3) return;
      this.heard = true;
      // (0 is for not knowing: when there was no voice in it, that is said, so that nothing gets made up out of a silence)
      this.on.onPiece({ blob, seconds, voice: live && take.sure ? Math.max(take.voice, 0.01) : 0 }, last);
    });
  }

  /**
   * The voice and the pauses, from the meter: a pause after a phrase ends its piece; a long silence after words, or no
   * words at all, ends the listening.
   */
  private watch() {
    const now = performance.now();
    if (now - this.started >= this.longest * 1000) return this.stop("limit");
    const m = this.meter;
    const since = now - this.looked;
    this.looked = now;
    // The sky reads the meter every frame; when it doesn't (a hidden tab), this does.
    if (now - m.at > LOOK - 10) m.read();
    const { take } = this;
    // While the browser keeps its audio asleep there's no telling a pause from a voice: listening waits for Done.
    if (!m.live) {
      if (take) take.sure = false;
      return;
    }
    const voice = m.level > (this.speaking ? VOICE_OFF : VOICE_ON);
    // (a tab out of sight is looked at once a second: too seldom to say how much was said)
    if (take && since > 5 * LOOK) take.sure = false;
    if (voice) {
      this.voiceAt = now;
      this.spoke = true;
      if (take) take.voice += since / 1000;
      // Both takes have this voice; the one with more before it stays.
      discard(this.next);
      this.next = null;
    }
    const speaking = voice || (this.spoke && now - this.voiceAt < SPEAKING_HOLD);
    if (speaking !== this.speaking) {
      this.speaking = speaking;
      this.on.onSpeaking(speaking);
    }
    const quiet = now - this.voiceAt;
    if (this.spoke ? quiet > SILENCE_AFTER_WORDS : now - this.started > SILENCE_AT_START) return this.stop("silence");
    if (voice || !take) return;
    if (quiet >= pauseAfter(take.voice)) return this.cut();
    // Nothing (or next to nothing) said in this piece yet: the silence so far is left out of it.
    if (take.voice >= VOICE_LEAST || this.handNow) return;
    if (!this.next) {
      if (Math.min(quiet, now - take.from) > SILENCE_MOST) this.next = this.record();
    } else if (now - this.next.from > SILENCE_KEPT) {
      discard(take);
      this.take = this.next;
      this.next = null;
    }
  }

  private end(reason: RecordStop) {
    if (this.over) return;
    this.over = true;
    clearInterval(this.watching);
    this.release();
    if (this.speaking) this.on.onSpeaking(false);
    this.on.onStop(reason, this.heard);
  }

  private release() {
    this.meter.stop();
    this.stream?.getTracks().forEach((t) => t.stop());
    this.stream = null;
  }
}
