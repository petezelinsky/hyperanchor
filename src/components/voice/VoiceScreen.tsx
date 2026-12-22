"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { createPortal, flushSync } from "react-dom";
import { LISTEN_LEAST, LISTEN_SECONDS, speakableSeconds } from "@/lib/allowance";
import { tr, trn } from "@/lib/i18n";
import { wordsOf } from "@/lib/speak";
import { DRAFT_TEXT_MAX as TEXT_MAX } from "@/lib/validate";
import { AutoTextarea } from "../AutoTextarea";
import { PlusIcon } from "../icons";
import { reducedMotion } from "../motion";
import { SKY_BANDS, type SkyEngine, type SkyMode } from "../sky/engine";
import { murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { SkyMark } from "../sky/SkyMark";
import { Button } from "../ui";
import { Before } from "./Before";
import { canListen, Dictation, spokenLanguage, type StopReason } from "./dictation";
import { canMeter, keepAudio, Meter, restAudio } from "./meter";
import { backAgain, PROBLEMS } from "./problems";
import { canRecord, Recorder, type RecordStop } from "./recorder";
import { useRoom } from "./room";
import { SpokenWords, type Shown } from "./SpokenWords";
import type { Speech } from "./useSpeak";

/** The last seconds of listening are counted down, so its end by itself is never a surprise. */
const COUNTDOWN = 10;
/** Nobody has said a word for this long (seconds): an example of what to say helps. */
const LOST_AFTER = 3;
/** The sky, the words and Done glide to their places over the list, as the sky gets smaller (its own time: engine.ts). */
const GLIDE_MS = 720;
const GLIDE = "cubic-bezier(.65,0,.15,1)";
/** The screen's way out (ms). */
const LEAVE_MS = 440;
/** Without the browser's own words, a phrase as it was written down stays at least this long, to be read (ms). */
const READ_MS = 1400;
/** A voice acted out for the sky, while words come and there's no microphone to read. */
const acted = new Float32Array(SKY_BANDS);
/** The buttons at the foot: round, and one size. */
const PILL = "min-w-[112px] gap-2 px-5";
const QUIET = `${PILL} bg-surface-3! shadow-none! hover:bg-line-2!`;

/** Whether the keyboard can reach `el` now: it is in the page and on the screen, not switched off, nothing covers it. */
function reachable(el: Element | null): el is HTMLElement {
  return el instanceof HTMLElement && el.isConnected && !el.matches(":disabled") && !el.closest("[inert]") && el.getClientRects().length > 0;
}

/** The step's next button (marked `data-next`, the first one that can be reached). */
function nextIn(root: HTMLElement) {
  return [...root.querySelectorAll("[data-next]")].find(reachable);
}

/**
 * How many of the live words had been said by the end of a phrase: as many as were there then (`mark`), or a few more or
 * less, where its last word is. (The browser's words come a little late, and it may think again about them.)
 */
function endOf(phrase: string, words: Shown[], mark: number) {
  const last = wordsOf(phrase).at(-1);
  if (last)
    for (const off of [0, 1, -1, 2, -2, 3, -3]) {
      const word = words[mark + off - 1];
      if (word && wordsOf(word.text).at(-1) === last) return mark + off;
    }
  return Math.min(mark, words.length);
}

/** Where the work area is, side to side, kept up to date: over the list, Speak stands in the middle of it. */
function useColumn(el: HTMLElement | null) {
  const [at, setAt] = useState({ left: 0, right: 0 });
  useLayoutEffect(() => {
    if (!el) return;
    const measure = () => {
      const r = el.getBoundingClientRect();
      const right = document.documentElement.clientWidth - r.right;
      setAt((was) => (was.left === r.left && was.right === right ? was : { left: r.left, right }));
    };
    measure();
    const seen = new ResizeObserver(measure);
    seen.observe(el);
    return () => seen.disconnect();
  }, [el]);
  return at;
}

/**
 * Whether the words can show while the person speaks: the voice is recorded for the server to write down (`server`),
 * and the browser's own recognition can listen beside the recording — where the two are known to share the microphone
 * (the same browsers the meter listens beside the recognition in).
 */
export const canShowWords = (server: boolean) => server && canRecord() && canListen() && canMeter();

/**
 * Speak your tasks. It opens as the whole screen, plain: the starry sky listens (../sky), the voice spreads over its
 * stars as clouds of light, and what is said comes into focus under it, word by word. At the first pause the sky gets
 * smaller and goes up, and the to-do list itself comes into sight under it: each thing to do falls out of the stars into
 * its place there, about a second after it was said, while the person goes on talking. Done, and the screen is gone;
 * whatever is still on its way lands in the list a moment later (useSpeak.ts). There is no step in between and nothing
 * to confirm: anything to change is changed in the list, like any other task.
 *
 * Where the server hears speech itself (`server`), the voice is recorded and each phrase is written down there, in any
 * language, worked out without asking (Settings can name one); meanwhile, where the browser's own recognition can listen
 * beside the recording (Chrome and Edge on computers) and the person lets it (`words`: its speech service hears the
 * voice too, AiConsent.tsx), it shows the words as they are said. Without it each phrase shows once it is written down.
 * Elsewhere the browser's recognition writes the words, and they are what is sorted.
 *
 * Listening ends with Done, after a long silence, or at a minute, counted down over its last seconds. Near the end of
 * the day's AI tokens it runs only as long as what's left can hear and sort, and once they're used up the screen says
 * when speaking is back and offers a task written by hand. Typing (or pasting) works the same way, and takes over where
 * the browser can't listen.
 */
export function VoiceScreen({
  speech,
  todayKey,
  server,
  words: allowed,
  sample,
  left: known = null,
  column,
  onNewTask,
}: {
  speech: Speech;
  todayKey: string;
  /** The server writes down what is said (a speech model); otherwise the browser's recognition does. */
  server: boolean;
  /** The person lets the browser's own speech service show the words meanwhile (asked in AiConsent.tsx). */
  words: boolean;
  /** The person's latest task titles: what the spoken language is guessed from. */
  sample: string[];
  /** Today's AI tokens left, as last heard (null: not known); asked again as the screen opens. */
  left?: number | null;
  /** The app's work area, which the list is in. */
  column: HTMLElement | null;
  /** With today's tokens used up: the screen closes and a task is written by hand instead. */
  onNewTask: () => void;
}) {
  const { act, stage, trouble, count } = speech;
  // This opening of the screen: what it still sends after it has gone doesn't end a later one.
  const [mine] = useState(speech.session);
  // Recorded and written down on the server where it can, else heard by the browser itself.
  const record = useMemo(() => server && canRecord(), []);
  const hears = useMemo(() => record || canListen(), []);
  // Beside a recording the browser's own recognition shows the words as they are said, where it can and may.
  const shows = useMemo(() => allowed && canShowWords(server), []);
  const language = useMemo(() => spokenLanguage(sample), []);
  const room = useRoom();
  const side = useColumn(column);
  const [typing, setTyping] = useState(() => !hears || act.typing.current);
  const [listening, setListening] = useState(() => !typing);
  const [text, setText] = useState(act.typed.current);
  // What stood in the way before anything was heard, in words.
  const [problem, setProblem] = useState<string | null>(null);
  // What's left of today's tokens, as last heard (null: not known). Used up, or too few for even a short note: nothing
  // more can be heard or sorted today.
  const [left, setLeft] = useState<number | null>(known);
  const out = left !== null && speakableSeconds(left) < LISTEN_LEAST;
  // How long this listening may run, in seconds: a minute, or what's left of today's tokens can pay for.
  const [cap, setCap] = useState(LISTEN_SECONDS);
  const [elapsed, setElapsed] = useState(0);
  // It listens, and nothing has been said yet, for a while.
  const [lost, setLost] = useState(false);

  // The words as the browser hears them, all of them, and the first one that hasn't become a task yet.
  const [live, setLive] = useState<Shown[]>([]);
  const [from, setFrom] = useState(0);
  // Without those: the phrases written down by the server, until they are tasks (and have been read).
  const [written, setWritten] = useState<{ n: number; text: string }[]>([]);
  const heardNow = useRef<Shown[]>([]);
  // Each phrase, by its number: how many live words there were at its end, what was written down of it, and when.
  const marks = useRef(new Map<number, number>());
  const texts = useRef(new Map<number, { text: string; at: number }>());

  const dialog = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  const skyBox = useRef<HTMLDivElement>(null);
  const engine = useRef<SkyEngine | null>(null);
  const dictation = useRef<Dictation | null>(null);
  const recorder = useRef<Recorder | null>(null);
  // The browser's recognition beside a recording: it only shows the words meanwhile.
  const preview = useRef<Dictation | null>(null);
  const meter = useRef<Meter | null>(null);
  const speaking = useRef(false);
  const timers = useRef<ReturnType<typeof setTimeout>[]>([]);
  // What had the focus as the screen opened (it gets it back as the screen closes).
  const [opener] = useState(() => (typeof document !== "undefined" ? document.activeElement : null));

  /** The microphone closes: the recording (if any) is dropped, the words stop coming, the meter stops. */
  const hush = useCallback(() => {
    recorder.current?.cancel();
    recorder.current = null;
    dictation.current?.cancel();
    dictation.current = null;
    preview.current?.cancel();
    preview.current = null;
    meter.current?.stop();
    meter.current = null;
    speaking.current = false;
  }, []);

  /** Listening ended before anything was heard: said here, with a way to go on. */
  const nothing = useCallback((reason: RecordStop | StopReason) => {
    setListening(false);
    setProblem(
      reason === "denied"
        ? tr("The microphone is blocked for this site. Allow it in the address bar, or type instead.")
        : reason === "no-microphone"
          ? tr("No microphone was found. Connect one, or type instead.")
          : reason === "network"
            ? tr("Listening needs a connection. Try again, or type instead.")
            : reason === "error"
              ? tr("Listening didn’t start. Try again, or type instead.")
              : tr("Nothing was heard. Try again a little closer to the microphone."),
    );
  }, []);

  const show = useCallback((said: string, saying: string) => {
    const words = (text: string, sure: boolean, at: number) =>
      text
        .split(/\s+/)
        .filter(Boolean)
        .map((text, i): Shown => ({ key: `w${at + i}`, text, sure }));
    const sure = words(said, true, 0);
    heardNow.current = [...sure, ...words(saying, false, sure.length)];
    setLive(heardNow.current);
  }, []);

  /** The recording, a phrase at a time: each goes off to become tasks while the next is being said (talk.ts). */
  const startRecording = useCallback(
    (seconds: number) => {
      // The live words that went with the phrases so far, as the server's hint for the next.
      let guessed = 0;
      const r: Recorder = new Recorder(
        {
          // The microphone is open (and allowed): the browser's recognition starts beside it and shows the words as they
          // are said. Whatever it runs into, the recording goes on.
          onReady: () => {
            if (!shows || recorder.current !== r) return;
            const words: Dictation = new Dictation(
              language,
              { onText: (said, saying) => preview.current === words && show(said, saying), onSpeaking: () => {}, onStop: () => {} },
              seconds,
              true,
            );
            preview.current = words;
            words.start();
          },
          onSpeaking: (on) => (speaking.current = on),
          onPiece: (piece, last) => {
            const words = heardNow.current;
            marks.current.set(act.next(), words.length);
            const guess = words.slice(guessed).map((w) => w.text);
            guessed = words.length;
            act.hear(mine, piece, guess.join(" "), last);
          },
          onStop: (reason, heard) => {
            // (after Done the screen has let go of it already, and may be gone)
            const here = recorder.current === r;
            if (here) {
              recorder.current = null;
              hush();
              if (!heard && latest.current.stage !== "list") return nothing(reason);
              act.done(false);
            }
            act.finish(mine);
          },
        },
        seconds,
      );
      recorder.current = r;
      meter.current = r.meter;
      void r.start();
    },
    [act, mine, language, shows, show, hush, nothing],
  );

  /** The browser's own recognition: whatever it is sure of goes off to become tasks. */
  const startDictation = useCallback(
    (seconds: number) => {
      let sent = 0;
      const send = (said: string, last: boolean) => {
        const words = said.slice(sent).trim();
        if (!words) return;
        marks.current.set(act.next(), said.split(/\s+/).filter(Boolean).length);
        sent = said.length;
        act.say(mine, words, last);
      };
      const d: Dictation = new Dictation(
        language,
        {
          onText: (said, saying) => {
            if (dictation.current === d) show(said, saying);
            send(said, false);
          },
          onSpeaking: (on) => (speaking.current = on),
          onStop: (reason, said) => {
            send(said, true);
            const here = dictation.current === d;
            if (here) {
              dictation.current = null;
              hush();
              if (!said.trim() && latest.current.stage !== "list") return nothing(reason);
              act.done(false);
            }
            act.finish(mine);
          },
        },
        seconds,
      );
      dictation.current = d;
      d.start();
      // Computers: the microphone's level moves the sky (the same permission the recognition has just asked for).
      if (!canMeter()) return;
      const m = new Meter();
      meter.current = m;
      void m.start().then((ok) => {
        if (!ok && meter.current === m) meter.current = null;
      });
    },
    [act, mine, language, show, hush, nothing],
  );

  // Latest values for handlers that outlive a render (key listeners, timers).
  const latest = useRef({ left, stage, room });
  latest.current = { left, stage, room };

  /** Starts listening, for a minute at most (less when today's tokens are running low). */
  const listen = useCallback(() => {
    hush();
    setProblem(null);
    show("", "");
    setFrom(0);
    setWritten([]);
    setListening(true);
    const { left } = latest.current;
    const seconds = left === null ? LISTEN_SECONDS : Math.max(LISTEN_LEAST, speakableSeconds(left));
    setCap(seconds);
    setElapsed(0);
    if (record) startRecording(seconds);
    else startDictation(seconds);
  }, [hush, show, record, startRecording, startDictation]);

  /**
   * Done. What was said is on its way or in the list already, so the screen leaves at once; the last phrase follows from
   * the recorder, which goes on without the screen. With nothing said yet, the screen waits for what the recorder makes
   * of it.
   */
  const done = useCallback(() => {
    const r = recorder.current;
    const d = dictation.current;
    if (!r && !d) return;
    const coming = r ? r.saying : heardNow.current.some((w) => !w.sure);
    if (coming || latest.current.stage === "list") {
      recorder.current = dictation.current = null;
      // (the recorder's own meter goes on with it)
      if (r) meter.current = null;
      hush();
      act.done(coming);
    }
    r?.stop();
    d?.stop();
  }, [act, hush]);

  /** What was typed goes the same way as what is said. */
  const send = useCallback(() => {
    const words = act.typed.current.trim();
    if (!words) return;
    act.say(mine, words, true);
    act.done(true);
    act.finish(mine);
  }, [act, mine]);

  const type = (on: boolean) => {
    hush();
    setProblem(null);
    if (!on) {
      setTyping(false);
      return listen();
    }
    // The box is drawn at once and takes the focus inside the press: a phone brings its keyboard up only for that.
    flushSync(() => {
      setTyping(true);
      setListening(false);
    });
    field.current?.focus();
  };

  // What the screen lends to the talk and to the list.
  useEffect(() => {
    /** A phrase is in the list: it goes, once there has been time to read it. */
    const gone = (n: number) => {
      const t = texts.current.get(n);
      const wait = t?.text ? READ_MS - (performance.now() - t.at) : 0;
      timers.current.push(setTimeout(() => setWritten((was) => was.filter((p) => p.n > n)), Math.max(0, wait)));
    };
    act.screen.current = {
      heard: (n, text) => {
        texts.current.set(n, { text, at: performance.now() });
        // (its words are on the screen already, as the browser heard them)
        if (text && !marks.current.get(n)) setWritten((was) => [...was, { n, text }].sort((a, b) => a.n - b.n));
      },
      sorted: (n, open) => {
        // (it stops in the middle of a thought: its words stay until the rest has come)
        if (open) return;
        gone(n);
        const mark = marks.current.get(n);
        if (mark) setFrom((was) => Math.max(was, endOf(texts.current.get(n)?.text ?? "", heardNow.current, mark)));
      },
      sky: () => {
        const at = skyBox.current?.getBoundingClientRect();
        const { stage, room } = latest.current;
        return at && stage === "list" ? { x: at.left + at.width / 2, y: at.top + at.height / 2, r: room.small / 2 } : null;
      },
      flare: () => engine.current?.flare(),
      done,
    };
    return () => {
      act.screen.current = {};
    };
  }, [act, done]);

  // The time spoken so far, while listening, and whether anything has been said at all.
  useEffect(() => {
    if (!listening) return;
    const id = setInterval(() => {
      const r = recorder.current;
      const seconds = r?.elapsed ?? dictation.current?.elapsed ?? 0;
      setElapsed(seconds);
      setLost(seconds >= LOST_AFTER && (r ? r.silent : !speaking.current) && !heardNow.current.length);
    }, 250);
    return () => clearInterval(id);
  }, [listening]);

  // Opens listening (the press that opened this screen is the gesture browsers ask for), unless today's tokens are known to
  // be used up. Meanwhile it asks what's left of them: listening runs only as long as that can pay for, and with too
  // little for even a short note it stops at once, before anything is said. (The question also wakes the server, so the
  // first phrase doesn't have to.)
  useEffect(() => {
    let here = true;
    keepAudio();
    // The focus comes in: to the next step (Done, while it listens), else to the screen itself.
    const root = dialog.current;
    if (root && !root.contains(document.activeElement)) (nextIn(root) ?? root).focus({ preventScroll: true });
    if (listening && !out) listen();
    else setListening(false);
    fetch("/api/voice/speak")
      .then((r) => (r.ok ? (r.json() as Promise<{ left: number }>) : null))
      .then((u) => {
        if (!here || !u) return;
        setLeft(u.left);
        const seconds = speakableSeconds(u.left);
        if (seconds >= LISTEN_LEAST) {
          if (recorder.current) recorder.current.longest = seconds;
          dictation.current?.limitTo(seconds);
          return setCap(seconds);
        }
        if (latest.current.stage !== "sky") return;
        hush();
        show("", "");
        setListening(false);
      })
      .catch(() => {});
    return () => {
      here = false;
      hush();
      timers.current.forEach(clearTimeout);
      // Closed: nothing keeps audio running.
      restAudio();
    };
    // Once, on opening.
  }, []);

  // The page behind holds still, until the list comes into sight.
  const whole = stage === "sky";
  useEffect(() => {
    if (!whole) return;
    const root = document.documentElement;
    const s = root.style;
    const { overflow, scrollbarGutter } = s;
    const scrolls = root.scrollHeight > root.clientHeight;
    s.overflow = "hidden";
    if (scrolls) s.scrollbarGutter = "stable";
    return () => {
      s.overflow = overflow;
      s.scrollbarGutter = scrollbarGutter;
    };
  }, [whole]);

  // Esc steps back: out of the screen, or, with the list in sight, done (what was said stays). Enter is the next step.
  // Over the list, keys pressed in the list are the list's.
  useEffect(() => {
    if (stage === "leaving") return;
    const onKey = (e: KeyboardEvent) => {
      if ((e.key !== "Escape" && e.key !== "Enter") || e.defaultPrevented || e.isComposing) return;
      const target = e.target as HTMLElement;
      const inside = !!dialog.current?.contains(target);
      if (stage === "list" && ((!inside && target !== document.body) || document.querySelectorAll("[data-floating]").length > 1)) return;
      if (e.key === "Escape") {
        e.preventDefault();
        return stage === "list" ? done() : act.cancel();
      }
      if (e.shiftKey || e.altKey) return;
      // In the box for typing, Enter is a new line and ⌘/Ctrl Enter sorts.
      if (target === field.current) {
        if (!(e.metaKey || e.ctrlKey)) return;
        e.preventDefault();
        return send();
      }
      // A focused button answers Enter by itself.
      if (target instanceof HTMLButtonElement) return;
      e.preventDefault();
      if (!typing) done();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [stage, act, done, send, typing]);

  // The way out: the sky folds, the list is there. The focus goes back to what opened the screen (unless something else
  // has taken it, as the title of a new task does).
  useEffect(() => {
    if (stage !== "leaving") return;
    hush();
    const at = document.activeElement;
    if ((!at || at === document.body || dialog.current?.contains(at)) && reachable(opener)) opener.focus({ preventScroll: true });
    const id = setTimeout(act.closed, reducedMotion() ? 160 : LEAVE_MS);
    return () => clearTimeout(id);
  }, [stage, act, opener, hush]);

  // Over the list, or still the whole screen (leaving, it stays as it was).
  const overList = useRef(false);
  if (stage !== "leaving") overList.current = stage === "list";
  const over = overList.current;

  // From the whole screen to the list: the sky, the words and Done glide from where they were.
  const stood = useRef(new Map<string, DOMRect>());
  const parts = () => [...(dialog.current?.querySelectorAll<HTMLElement>("[data-glide]") ?? [])];
  useLayoutEffect(() => {
    const was = stood.current;
    stood.current = new Map();
    if (reducedMotion()) return;
    if (stage === "leaving")
      // The sky folds; over the list it goes up with it.
      skyBox.current?.animate([{ opacity: 1, transform: "none" }, { opacity: 0, transform: `translateY(${over ? -40 : 0}px)` }], {
        duration: LEAVE_MS,
        easing: "cubic-bezier(.4,0,.6,1)",
        fill: "forwards",
      });
    else
      for (const el of parts()) {
        const a = was.get(el.dataset.glide!);
        const b = el.getBoundingClientRect();
        if (a) el.animate([{ transform: `translate(${(a.left - b.left).toFixed(1)}px, ${(a.top - b.top).toFixed(1)}px)` }, { transform: "none" }], { duration: GLIDE_MS, easing: GLIDE });
      }
  }, [stage]);

  // The step the screen is at: what its buttons are for (the foot is drawn anew for each).
  const step = typing ? "type" : listening || over ? "listen" : out ? "rest" : "idle";
  // When the focus was on a button the step took away, it goes to the new step's next button (or to the screen itself),
  // so the keyboard goes on from where the person is. Focus anywhere else is left where it is.
  const stepWas = useRef(step);
  useLayoutEffect(() => {
    const was = stepWas.current;
    stepWas.current = step;
    const root = dialog.current;
    if (was === step || !root) return;
    const at = document.activeElement;
    if (at && at !== document.body && at !== root && (!root.contains(at) || reachable(at))) return;
    (nextIn(root) ?? root).focus({ preventScroll: true });
  }, [step]);

  // What the sky hears: the microphone when there is one to read, else (words coming, no microphone) a voice acted out.
  const hearSky = useCallback(() => {
    const m = meter.current;
    if (m && m.read()) return m.bands;
    return speaking.current ? murmur(performance.now() / 1000, acted) : null;
  }, []);
  const skyMode: SkyMode = step === "listen" ? "voice" : step === "rest" ? "off" : "rest";

  // Time, only when it matters: few tokens left, then the last seconds counted down.
  const remaining = Math.max(1, Math.ceil(cap - elapsed));
  const countdown = listening && remaining <= COUNTDOWN;
  const note = countdown
    ? trn(remaining, "Listening · {n} second left", "Listening · {n} seconds left")
    : listening && cap < LISTEN_SECONDS
      ? trn(cap, "Few AI tokens left today: up to {n} second this time.", "Few AI tokens left today: up to {n} seconds this time.")
      : "";

  const shown = useMemo(
    (): Shown[] => [
      ...written.flatMap((p) => p.text.split(/\s+/).filter(Boolean).map((text, i): Shown => ({ key: `${p.n}.${i}`, text, sure: true }))),
      ...live.slice(from),
    ],
    [written, live, from],
  );

  const calm = reducedMotion();
  const leaving = stage === "leaving";
  // The words and the buttons make way at once when the screen leaves.
  const going = `transition-opacity duration-[160ms] ${leaving ? "opacity-0" : ""}`;
  // Over the list everything stands in the middle of the work area, not of the window.
  const across = over ? side : { left: 0, right: 0 };
  const lines = !over ? room.most : room.tall ? room.lines : 1;
  const message = "block animate-[fade_var(--duration-base)_var(--ease-out)_both] text-[17px] leading-6 text-pretty text-ink-2";

  /** The typing: the box, and its buttons right under it (a phone's keyboard covers the foot). */
  const typeBox = (
    <>
      <h1 className="font-display text-title-2 font-semibold tracking-[-0.02em]">{tr("Type your tasks")}</h1>
      <p className="mt-1 text-body text-ink-2">
        {hears ? tr("In any order, as it comes. Each thing to do becomes a task on its day.") : tr("This browser can’t listen, so type or paste. Each thing to do becomes a task on its day.")}
      </p>
      <AutoTextarea
        ref={field}
        data-next=""
        value={text}
        onChange={(e) => {
          act.typed.current = e.target.value;
          setText(e.target.value);
        }}
        maxLength={TEXT_MAX}
        autoFocus
        aria-label={tr("What you need to do")}
        placeholder={tr("Tomorrow morning call the bank. On Friday book the dentist…")}
        // (a phone's field keeps 16px type, or the phone zooms in on it)
        className="mt-4 max-h-[36dvh] min-h-[112px] overflow-y-auto! rounded-lg bg-surface-2 p-3.5! text-[16px] leading-6 shadow-ring-line focus-visible:shadow-ring-line-2 md:text-callout"
      />
    </>
  );

  const cancel = (
    <Button key="cancel" size="lg" onClick={act.cancel} className={QUIET}>
      {tr("Cancel")}
    </Button>
  );
  /** The next step, as round buttons in the middle. The step's next button is marked (`data-next`): the focus finds it. */
  const foot = {
    listen: (
      <>
        {!over && cancel}
        {over && trouble && (
          <Button key="again" size="lg" onClick={act.again} className={QUIET}>
            {tr("Try again")}
          </Button>
        )}
        <Button key="done" size="lg" variant="primary" data-next="" data-glide="done" onClick={done} aria-label={tr("Done speaking")} className={PILL}>
          {tr("Done|speaking")}
        </Button>
      </>
    ),
    type: (
      <>
        {cancel}
        <Button size="lg" variant="primary" disabled={!text.trim()} onClick={send} className={PILL}>
          {tr("Sort into tasks")}
        </Button>
      </>
    ),
    // Speaking is over for today: a task written by hand is the way on.
    rest: (
      <>
        {cancel}
        <Button size="lg" variant="primary" data-next="" onClick={onNewTask} className={PILL}>
          <PlusIcon size={14} />
          {tr("New task")}
        </Button>
      </>
    ),
    idle: (
      <>
        {cancel}
        <Button size="lg" variant="primary" data-next="" onClick={listen} className={PILL}>
          <SkyMark />
          {tr("Speak again")}
        </Button>
      </>
    ),
  }[step];

  return createPortal(
    <div
      ref={dialog}
      role="dialog"
      aria-modal={whole || undefined}
      aria-label={tr("Speak your tasks")}
      aria-hidden={leaving || undefined}
      tabIndex={-1}
      data-floating={leaving ? undefined : ""}
      className={`fixed inset-0 z-[90] outline-none ${whole ? "" : "pointer-events-none"}`}
    >
      <Before when={stage} look={() => parts().forEach((el) => stood.current.set(el.dataset.glide!, el.getBoundingClientRect()))} />
      {/* The ground: the whole window, until the list comes into sight (a little later than the words set off, so that
          they don't cross it). On a phone the list then scrolls away under the sky and the words, which keep a ground of
          their own. */}
      <div
        className={`absolute inset-0 animate-[fade_var(--duration-base)_var(--ease-out)_backwards] bg-surface transition-opacity ease-out ${leaving ? "duration-[260ms]" : "delay-[240ms] duration-[320ms]"} ${whole ? "" : "opacity-0"}`}
      />
      {over && room.phone && room.tall && (
        <div
          className={`absolute inset-x-0 top-0 bg-surface [mask-image:linear-gradient(to_top,transparent,black_20px)] transition-opacity duration-[260ms] ${leaving ? "opacity-0" : ""}`}
          style={{ height: room.reach + 8 }}
        />
      )}
      {over && <div className={`absolute bottom-0 h-[136px] bg-linear-to-t from-surface from-40% to-transparent ${going}`} style={across} />}

      {whole && hears && !(out && !typing) && (
        <Button variant="plain" onClick={() => type(!typing)} className="absolute! top-4 right-4 z-10">
          {typing ? tr("Speak instead") : tr("Type instead")}
        </Button>
      )}

      {typing ? (
        <div className={`absolute inset-x-0 mx-auto flex max-w-[648px] flex-col px-6 ${going}`} style={{ top: Math.max(64, room.skyTop) }}>
          {typeBox}
          <div className="mt-5 flex flex-wrap items-center justify-center gap-2.5">{foot}</div>
        </div>
      ) : (
        <>
          {/* The sky: it opens from its middle; over the list it is smaller (the engine) and higher (here). */}
          {(!over || room.tall) && (
            <div
              ref={skyBox}
              data-glide="sky"
              aria-hidden="true"
              className="pointer-events-none absolute"
              style={{
                width: room.sky,
                height: room.sky,
                left: `calc(50% + ${(across.left - across.right) / 2 - room.sky / 2}px)`,
                top: over ? room.smallTop + (room.small - room.sky) / 2 : room.skyTop,
              }}
            >
              <Sky mode={skyMode} size={over ? room.small / room.sky : 1} shown={!leaving} listen={hearSky} engine={engine} className="size-full" />
            </div>
          )}
          {/* The place for what is said, word by word; or for what stands in the way. */}
          <div
            data-glide="words"
            className={`absolute mx-auto max-w-[688px] px-6 text-center ${going}`}
            style={over && !room.tall ? { left: across.left, right: across.right + 160, bottom: 26 } : { ...across, top: over ? room.wordsTop : room.wordsUnder }}
          >
            {step === "rest" ? (
              <Spent todayKey={todayKey} />
            ) : problem && step === "idle" ? (
              <span key={problem} className={message}>
                {problem}
              </span>
            ) : shown.length ? (
              <SpokenWords words={shown} lines={lines} />
            ) : (
              step === "listen" && (
                <>
                  <span className="block animate-[fade_500ms_ease_550ms_both] text-[22px] leading-8 tracking-[-0.011em] text-ink-3">{tr("Listening…")}</span>
                  {lost && (
                    <span className="mt-1.5 block animate-[fade_500ms_ease_both] text-[17px] leading-6 text-balance text-ink-3">
                      {tr("“Call the bank tomorrow morning, book the dentist on Friday.”")}
                    </span>
                  )}
                </>
              )
            )}
          </div>
          {/* Time, when it matters, and what keeps the last words from becoming tasks. */}
          <p
            className={`tabular absolute px-6 text-center text-footnote text-ink-3 ${going}`}
            style={over ? { ...across, bottom: room.tall ? 82 : 66 } : { ...across, top: room.skyTop + room.sky - 6 }}
          >
            {over && trouble ? <span className="text-ink-2">{tr(PROBLEMS[trouble === "limit" ? "busy" : trouble])}</span> : note}
          </p>
          <div
            key={step}
            className={`absolute flex h-11 animate-[fade_400ms_ease_backwards] items-center gap-2.5 px-6 ${over && !room.tall ? "justify-end" : "justify-center"} ${leaving ? "" : "pointer-events-auto"} ${going}`}
            style={{ ...across, bottom: over ? (room.tall ? 28 : 16) : room.foot - 60, animationDelay: `${calm || step !== "listen" ? 0 : 450}ms` }}
          >
            {foot}
          </div>
        </>
      )}

      {/* For assistive tech: what state the screen is in, without reading every word as it is heard. */}
      <p role="status" className="sr-only">
        {count ? trn(count, "Added {n} task", "Added {n} tasks") : listening ? tr("Listening") : (problem ?? (step === "rest" ? tr("Today’s AI tokens are used up") : ""))}
      </p>
    </div>,
    document.body,
  );
}

/** Today's tokens are used up: said once, calmly, with when speaking is back and what can be done meanwhile. */
function Spent({ todayKey }: { todayKey: string }) {
  const { time, tomorrow } = backAgain(todayKey);
  return (
    <span className="block animate-[fade_var(--duration-base)_var(--ease-out)_both]">
      <span className="block text-[17px] leading-6 text-ink">{tr("Today’s AI tokens are used up")}</span>
      <span className="mt-1.5 block text-footnote font-normal text-pretty text-ink-3">
        {tomorrow
          ? tr("Speaking is back tomorrow at {time}. Until then, add tasks by hand.", { time })
          : tr("Speaking is back at {time}. Until then, add tasks by hand.", { time })}
      </span>
    </span>
  );
}
