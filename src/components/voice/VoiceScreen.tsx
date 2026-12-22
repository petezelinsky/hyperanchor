"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import { createPortal, flushSync } from "react-dom";
import { LISTEN_LEAST, LISTEN_SECONDS, speakableSeconds } from "@/lib/allowance";
import { tr, trn } from "@/lib/i18n";
import { DRAFT_TEXT_MAX as TEXT_MAX } from "@/lib/validate";
import { AutoTextarea } from "../AutoTextarea";
import { PlusIcon } from "../icons";
import { reducedMotion } from "../motion";
import { SKY_BANDS, type SkyEngine, type SkyMode } from "../sky/engine";
import { murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { SkyMark } from "../sky/SkyMark";
import { Button } from "../ui";
import { endArrival, readyArrival, skyIntoList } from "./arrival";
import { canListen, Dictation, spokenLanguage, type StopReason } from "./dictation";
import { Line } from "./Line";
import { canMeter, keepAudio, Meter, restAudio } from "./meter";
import { backAgain, PROBLEMS } from "./problems";
import { canRecord, Recorder, type RecordStop } from "./recorder";
import { BUTTONS, useRoom } from "./room";
import { SpokenWords, type Shown } from "./SpokenWords";
import type { Said, Speech } from "./useSpeak";

/** The last seconds of listening are counted down, so its end by itself is never a surprise. */
const COUNTDOWN = 10;
/** Before listening ends by itself, Done fills up for this long (ms). */
const FILL_MS = 4000;
/** Nobody has said a word for this long (seconds): an example of what to say helps. */
const LOST_AFTER = 3;
/** The words and the buttons make way after Done (ms). */
const CLEAR_MS = 340;
/** The page comes into sight a little after the stars set off (ms), so that they gather on empty ground. */
const PAGE_AFTER = 340;
const PAGE_MS = 800;
/** The screen's way out when there is nothing to show in the list (ms). */
const LEAVE_MS = 460;
/** How brightly the sky answers a task that has got into the list. */
const ANSWER = 0.5;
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
 * Whether the words can show while the person speaks: the voice is recorded for the server to write down (`server`),
 * and the browser's own recognition can listen beside the recording — where the two are known to share the microphone
 * (the same browsers the meter listens beside the recognition in).
 */
export const canShowWords = (server: boolean) => server && canRecord() && canListen() && canMeter();

/**
 * Speak your tasks: one still screen for the whole talk, and one movement at its end.
 *
 * The starry sky listens (../sky): the voice spreads over its stars as clouds of light, and what is said comes into focus
 * under it, word by word, as a calm caption. Nothing on the screen moves to make room for anything. The tasks go into
 * the to-do list behind it as they are said (useSpeak.ts); the line over the buttons says how many are there. After Done
 * the words make way, the sky takes in what was said last, and then its stars settle into the list as the new tasks
 * (arrival.ts). There is no step in between and nothing to confirm: anything to change is changed in the list, like any
 * other task. Cancel leaves the list as it was.
 *
 * Where the server hears speech itself (`server`), the voice is recorded and each phrase is written down there, in any
 * language, worked out without asking (Settings can name one); meanwhile, where the browser's own recognition can listen
 * beside the recording (Chrome and Edge on computers) and the person lets it (`words`: its speech service hears the
 * voice too, AiConsent.tsx), it shows the words as they are said. Without it each phrase shows once it is written down.
 * Elsewhere the browser's recognition writes the words, and they are what is sorted.
 *
 * Listening ends with Done, after a long silence, or at a minute; before it ends by itself, Done fills up. Near the end
 * of the day's AI tokens it runs only as long as what's left can hear and sort, and once they're used up the screen says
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
  /** With today's tokens used up: the screen closes and a task is written by hand instead. */
  onNewTask: () => void;
}) {
  const { act, stage, spoken, sorting, trouble, nothing, count } = speech;
  // The whole window is the screen's, until the list comes into sight.
  const whole = stage === "sky" || stage === "settling";
  // Recorded and written down on the server where it can, else heard by the browser itself.
  const record = useMemo(() => server && canRecord(), []);
  const hears = useMemo(() => record || canListen(), []);
  // Beside a recording the browser's own recognition shows the words as they are said, where it can and may.
  const shows = useMemo(() => allowed && canShowWords(server), []);
  const language = useMemo(() => spokenLanguage(sample), []);
  const room = useRoom();
  const [typing, setTyping] = useState(() => !hears || act.typing.current);
  const [listening, setListening] = useState(() => !typing);
  const [text, setText] = useState(act.typed.current);
  // What stood in the way before anything was heard, in words.
  const [problem, setProblem] = useState<string | null>(null);
  // What's left of today's tokens, as last heard (null: not known). Used up, or too few for even a short note: nothing
  // more can be heard or sorted today.
  const [left, setLeft] = useState<number | null>(known);
  const out = trouble === "limit" || trouble === "not_configured" || (left !== null && speakableSeconds(left) < LISTEN_LEAST);
  // How long this listening may run, in seconds: a minute, or what's left of today's tokens can pay for; and what is
  // left of that.
  const [cap, setCap] = useState(LISTEN_SECONDS);
  const [remaining, setRemaining] = useState(LISTEN_SECONDS);
  // It is about to end by itself, so many ms after this was noticed (0: it isn't).
  const [ending, setEnding] = useState(0);
  // It listens, and nothing has been said yet, for a while.
  const [lost, setLost] = useState(false);

  // The words as the browser hears them; and, where it doesn't, the phrases as the server has written them down, each
  // after so many of the browser's words.
  const [live, setLive] = useState<Shown[]>([]);
  const [written, setWritten] = useState<{ n: number; after: number; text: string }[]>([]);
  const heardNow = useRef<Shown[]>([]);
  // The phrases of this listening, by number: how many live words there were before it, and whether more could come.
  const phrases = useRef(new Map<number, { after: number; live: boolean }>());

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
  const unheard = useCallback((reason: RecordStop | StopReason) => {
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
    (it: Said, seconds: number) => {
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
              {
                onText: (said, saying) => preview.current === words && show(said, saying),
                onSpeaking: () => {},
                onStop: () => preview.current === words && (preview.current = null),
              },
              seconds,
              true,
            );
            preview.current = words;
            words.start();
          },
          onSpeaking: (on) => (speaking.current = on),
          onPiece: (piece, last) => {
            const words = heardNow.current;
            const guess = words.slice(guessed).map((w) => w.text);
            const n = act.hear(it, piece, guess.join(" "), last);
            phrases.current.set(n, { after: guessed, live: !!preview.current || guess.length > 0 });
            guessed = words.length;
          },
          onStop: (reason) => {
            // (after Done the screen has let go of it already, and may be gone)
            if (recorder.current === r) {
              recorder.current = null;
              hush();
              if (!it.talk.count) return unheard(reason);
              act.done();
            }
            act.finish(it);
          },
        },
        seconds,
      );
      recorder.current = r;
      meter.current = r.meter;
      void r.start();
    },
    [act, language, shows, show, hush, unheard],
  );

  /** The browser's own recognition: whatever it is sure of goes off to become tasks. */
  const startDictation = useCallback(
    (it: Said, seconds: number) => {
      let sent = 0;
      const send = (said: string, last: boolean) => {
        const words = said.slice(sent).trim();
        if (!words) return;
        sent = said.length;
        act.say(it, words, last);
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
            if (dictation.current === d) {
              dictation.current = null;
              hush();
              if (!it.talk.count) return unheard(reason);
              act.done();
            }
            act.finish(it);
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
    [act, language, show, hush, unheard],
  );

  // Latest values for handlers that outlive a render (key listeners, timers).
  const latest = useRef({ left, stage });
  latest.current = { left, stage };

  /** The words' place is empty again. */
  const clear = useCallback(() => {
    show("", "");
    setWritten([]);
    phrases.current.clear();
    setEnding(0);
  }, [show]);

  /** Starts listening, for a minute at most (less when today's tokens are running low). */
  const listen = useCallback(() => {
    hush();
    clear();
    setProblem(null);
    setListening(true);
    const { left } = latest.current;
    const seconds = left === null ? LISTEN_SECONDS : Math.max(LISTEN_LEAST, speakableSeconds(left));
    setCap(seconds);
    setRemaining(seconds);
    (record ? startRecording : startDictation)(act.start(), seconds);
  }, [act, hush, clear, record, startRecording, startDictation]);

  /**
   * Done. What was said is on its way or in the list already, so the screen goes on at once; the last phrase follows from
   * the recorder, which goes on without the screen. With nothing said yet, the screen waits for what the recorder makes
   * of it.
   */
  const done = useCallback(() => {
    const r = recorder.current;
    const d = dictation.current;
    if (!r && !d) return;
    if (act.start().talk.count || (r ? r.saying : heardNow.current.length)) {
      recorder.current = dictation.current = null;
      // (the recorder's own meter goes on with it)
      if (r) meter.current = null;
      hush();
      act.done();
    }
    r?.stop();
    d?.stop();
  }, [act, hush]);

  /** What was typed goes the same way as what is said (after what was said before it, if anything). */
  const send = useCallback(() => {
    const words = act.typed.current.trim();
    if (!words && !count) return;
    const it = act.start(words);
    if (words) act.say(it, words, true);
    act.done();
    act.finish(it);
  }, [act, count]);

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

  // What the screen lends to the talk.
  useEffect(() => {
    act.screen.current = {
      heard: (n, text) => {
        const p = phrases.current.get(n);
        // (its words are on the screen already, as the browser heard them)
        if (!p || !text || (p.live && heardNow.current.length > p.after)) return;
        setWritten((was) => [...was, { n, after: p.after, text }].sort((a, b) => a.n - b.n));
      },
      flare: () => engine.current?.flare(ANSWER),
      done,
      hush: () => {
        hush();
        setListening(false);
      },
    };
    return () => {
      act.screen.current = {};
    };
  }, [act, done, hush]);

  // The time that is left while it listens, whether it is about to end by itself, and whether anything has been said.
  useEffect(() => {
    if (!listening || stage !== "sky") return;
    const id = setInterval(() => {
      const r = recorder.current;
      const seconds = r?.elapsed ?? dictation.current?.elapsed ?? 0;
      const ms = Math.min((r ?? dictation.current)?.silenceLeft ?? Infinity, (cap - seconds) * 1000);
      setRemaining(Math.max(1, Math.ceil(cap - seconds)));
      setEnding((was) => (ms > FILL_MS ? 0 : was || ms));
      setLost(seconds >= LOST_AFTER && (r ? r.silent : !speaking.current) && !heardNow.current.length);
    }, 200);
    return () => clearInterval(id);
  }, [listening, stage, cap]);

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
        clear();
        setListening(false);
      })
      .catch(() => {});
    return () => {
      here = false;
      hush();
      // Closed: nothing keeps audio running.
      restAudio();
    };
    // Once, on opening.
  }, []);

  // The page behind holds still for as long as it is out of sight.
  useLayoutEffect(() => {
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

  // Esc steps back: out of the screen; after Done, on to the list without waiting any longer. Enter is the next step.
  useEffect(() => {
    if (!whole) return;
    const onKey = (e: KeyboardEvent) => {
      if ((e.key !== "Escape" && e.key !== "Enter") || e.defaultPrevented || e.isComposing) return;
      if (e.key === "Escape") {
        e.preventDefault();
        return stage === "sky" ? act.cancel() : act.hurry();
      }
      if (e.shiftKey || e.altKey || stage !== "sky") return;
      // In the box for typing, Enter is a new line and ⌘/Ctrl Enter sorts.
      if (e.target === field.current) {
        if (!(e.metaKey || e.ctrlKey)) return;
        e.preventDefault();
        return send();
      }
      // A focused button answers Enter by itself.
      if (e.target instanceof HTMLButtonElement) return;
      e.preventDefault();
      if (!typing) done();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [whole, stage, act, done, send, typing]);

  // Done: the way over into the list is made ready. When nothing comes of it, the screen is there as before, and says why.
  const stageWas = useRef(stage);
  useLayoutEffect(() => {
    const was = stageWas.current;
    stageWas.current = stage;
    if (was === "settling" && stage === "sky") {
      setListening(false);
      clear();
      endArrival();
    }
    if (stage !== "settling") return;
    const id = setTimeout(readyArrival, CLEAR_MS);
    return () => clearTimeout(id);
  }, [stage, clear]);

  // The way out. The list stands behind the screen as it will stay: the sky's stars settle into its new tasks, and the
  // page comes into sight around them. (Or there is nothing to show, and the screen just goes.) The focus goes back to
  // what opened the screen, unless something else has taken it, as the title of a new task does.
  useLayoutEffect(() => {
    if (whole) return;
    hush();
    const at = document.activeElement;
    if ((!at || at === document.body || dialog.current?.contains(at)) && reachable(opener)) opener.focus({ preventScroll: true });
    let ms = 0;
    if (stage === "landing" && spoken && engine.current && skyBox.current) {
      const rows = spoken.ids.flatMap((id) => document.querySelector<HTMLElement>(`[data-task-row="${id}"]`) ?? []);
      ms = skyIntoList(engine.current.dots(), rows);
      if (ms) skyBox.current.style.visibility = "hidden";
    }
    if (!ms) endArrival();
    const id = setTimeout(act.closed, reducedMotion() ? 160 : Math.max(ms, stage === "landing" ? PAGE_AFTER + PAGE_MS : LEAVE_MS));
    return () => clearTimeout(id);
    // Once, as the screen leaves (tasks that come meanwhile come in by themselves).
  }, [whole]);

  // The step the screen is at: what its buttons are for (the foot is drawn anew for each). It stays as it was while the
  // screen goes: nothing changes on it then.
  const step = useKept(stage === "sky", typing ? "type" : listening ? "listen" : out ? "rest" : trouble ? "held" : "idle");
  // When the focus was on a button the step took away, it goes to the new step's next button (or to the screen itself),
  // so the keyboard goes on from where the person is. Focus anywhere else is left where it is.
  const stepWas = useRef(step);
  useLayoutEffect(() => {
    const was = stepWas.current;
    stepWas.current = step;
    const root = dialog.current;
    if (was === step || !root || !whole) return;
    const at = document.activeElement;
    if (at && at !== document.body && at !== root && (!root.contains(at) || reachable(at))) return;
    (nextIn(root) ?? root).focus({ preventScroll: true });
  }, [step, whole]);

  // What the sky hears: the microphone when there is one to read, else (words coming, no microphone) a voice acted out.
  const hearSky = useCallback(() => {
    const m = meter.current;
    if (m && m.read()) return m.bands;
    return speaking.current ? murmur(performance.now() / 1000, acted) : null;
  }, []);
  const skyMode: SkyMode = stage !== "sky" ? "think" : step === "listen" ? "voice" : step === "rest" ? "off" : "rest";

  const shown = useMemo((): Shown[] => {
    const words: Shown[] = [];
    let i = 0;
    for (const p of written) {
      while (i < p.after && i < live.length) words.push(live[i++]);
      p.text
        .split(/\s+/)
        .filter(Boolean)
        .forEach((text, k) => words.push({ key: `p${p.n}.${k}`, text, sure: true }));
    }
    return [...words, ...live.slice(i)];
  }, [written, live]);

  const inList = count ? trn(count, "{n} task in your list", "{n} tasks in your list") : "";
  // The line over the buttons, one thing at a time: what stands in the way, the last seconds, how many tasks there are.
  const line =
    step !== "listen"
      ? ""
      : trouble && trouble !== "limit"
        ? tr(PROBLEMS[trouble])
        : remaining <= COUNTDOWN
          ? trn(remaining, "Listening · {n} second left", "Listening · {n} seconds left")
          : inList || (cap < LISTEN_SECONDS ? trn(cap, "Few AI tokens left today: up to {n} second this time.", "Few AI tokens left today: up to {n} seconds this time.") : "");
  // In the words' place: what stood in the way, or why nothing came of it.
  const message = problem ?? (nothing ? tr(PROBLEMS[nothing]) : trouble && trouble !== "limit" ? tr(PROBLEMS[trouble]) : null);

  // After Done everything but the sky makes way.
  const making = `transition-opacity ease-in-out ${stage === "sky" ? "" : "pointer-events-none opacity-0"}`;
  const makeWay: CSSProperties = { transitionDuration: `${CLEAR_MS}ms` };
  const said = "text-[22px] leading-8 tracking-[-0.011em]";

  const cancel = (
    <Button key="cancel" size="lg" onClick={act.cancel} className={QUIET}>
      {tr("Cancel")}
    </Button>
  );
  /** The next step, as round buttons in the middle. The step's next button is marked (`data-next`): the focus finds it. */
  const foot = {
    listen: (
      <>
        {cancel}
        <Button key="done" size="lg" variant="primary" data-next="" onClick={done} aria-label={tr("Done speaking")} className={PILL}>
          {/* (about to end by itself: it fills up; a word, and it runs back) */}
          <span aria-hidden="true" className="absolute inset-0 overflow-hidden rounded-full">
            <span
              className="absolute inset-0 origin-left bg-surface/25 transition-transform"
              style={{ transform: `scaleX(${ending ? 1 : 0})`, transitionDuration: `${ending || 320}ms`, transitionTimingFunction: ending ? "linear" : "ease-out" }}
            />
          </span>
          <span className="relative">{tr("Done|speaking")}</span>
        </Button>
      </>
    ),
    type: (
      <>
        {cancel}
        <Button size="lg" variant="primary" disabled={!text.trim() && !count} onClick={send} className={PILL}>
          {text.trim() || !count ? tr("Sort into tasks") : tr("Done|speaking")}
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
    // What was said couldn't get through: it is kept.
    held: (
      <>
        {cancel}
        <Button size="lg" variant="primary" data-next="" onClick={act.again} className={PILL}>
          {tr("Try again")}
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
      aria-hidden={!whole || undefined}
      tabIndex={-1}
      data-floating={whole ? "" : undefined}
      className={`fixed inset-0 z-[90] outline-none ${whole ? "" : "pointer-events-none"}`}
    >
      {/* The ground: the whole window. */}
      <div
        className="absolute inset-0 animate-[fade_460ms_ease-out_backwards] bg-surface transition-opacity ease-in-out"
        style={{ opacity: whole ? 1 : 0, transitionDuration: `${stage === "leaving" ? LEAVE_MS - 80 : PAGE_MS}ms`, transitionDelay: `${stage === "landing" ? PAGE_AFTER : 80}ms` }}
      />

      {/* The sky opens from its middle, and stands there until its stars go into the list. */}
      <div
        ref={skyBox}
        aria-hidden="true"
        className="pointer-events-none absolute transition-opacity duration-[320ms] ease-in-out"
        style={{ width: room.sky, height: room.sky, left: `calc(50% - ${room.sky / 2}px)`, top: room.skyTop, opacity: whole ? 1 : 0 }}
      >
        <Sky mode={skyMode} shown={stage === "leaving" ? false : !typing || stage !== "sky"} listen={hearSky} engine={engine} className="size-full" />
      </div>

      {hears && (typing || !out) && (
        <div className={`absolute top-4 right-4 z-10 ${making}`} style={makeWay}>
          <Button variant="plain" onClick={() => type(!typing)} className="animate-[fade_400ms_ease_450ms_backwards]">
            {typing ? tr("Speak instead") : tr("Type instead")}
          </Button>
        </div>
      )}

      {typing ? (
        // The box, and its buttons right under it (a phone's keyboard covers the foot).
        <div className={`absolute inset-x-0 mx-auto flex max-w-[648px] flex-col px-6 ${making}`} style={{ ...makeWay, top: Math.max(64, room.skyTop) }}>
          <div className="animate-[fade_400ms_ease_backwards]">
            <h1 className="font-display text-title-2 font-semibold tracking-[-0.02em]">{tr("Type your tasks")}</h1>
            <p className="mt-1 text-body text-ink-2">
              {message ??
                (hears ? tr("In any order, as it comes. Each thing to do becomes a task on its day.") : tr("This browser can’t listen, so type or paste. Each thing to do becomes a task on its day."))}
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
            <div className="mt-5 flex flex-wrap items-center justify-center gap-2.5">{foot}</div>
            <Line text={inList} className="mt-4" />
          </div>
        </div>
      ) : (
        <>
          {/* The place for what is said, word by word; or for what stands in the way. */}
          <div className={`absolute inset-x-0 mx-auto max-w-[688px] px-6 text-center ${making}`} style={{ ...makeWay, top: room.wordsTop }}>
            {step === "listen" ? (
              <>
                <div aria-hidden={!!shown.length} className={`absolute inset-x-6 top-0 transition-opacity duration-[260ms] ease-out ${shown.length ? "opacity-0" : ""}`}>
                  <span className={`block animate-[fade_600ms_ease_600ms_backwards] text-ink-3 ${said}`}>{tr("Listening…")}</span>
                  <span className={`mt-1.5 block text-[17px] leading-6 text-balance text-ink-3 transition-opacity duration-[600ms] ${lost ? "" : "opacity-0"}`} aria-hidden={!lost}>
                    {tr("“Call the bank tomorrow morning, book the dentist on Friday.”")}
                  </span>
                </div>
                <SpokenWords words={shown} lines={room.lines} />
              </>
            ) : step === "rest" && trouble !== "not_configured" ? (
              <Spent todayKey={todayKey} />
            ) : (
              message && (
                <span key={message} className="block animate-[fade_420ms_ease_backwards] text-[17px] leading-6 text-pretty text-ink-2">
                  {message}
                </span>
              )
            )}
          </div>
          <div className={`absolute inset-x-0 px-6 ${making}`} style={{ ...makeWay, bottom: room.count }}>
            <Line text={line} strong={!!trouble} />
          </div>
          <div className={`absolute inset-x-0 px-6 ${making}`} style={{ ...makeWay, bottom: room.buttons }}>
            <div
              key={step}
              className="flex animate-[fade_400ms_ease_backwards] items-center justify-center gap-2.5"
              style={{ height: BUTTONS, animationDelay: `${reducedMotion() || step !== "listen" ? 0 : 450}ms` }}
            >
              {foot}
            </div>
          </div>
        </>
      )}

      {/* After Done, in the words' place, for as long as it takes. */}
      <p
        aria-hidden="true"
        className={`pointer-events-none absolute inset-x-0 px-6 text-center text-ink-3 transition-opacity duration-[380ms] ease-in-out ${said} ${sorting ? "" : "opacity-0"}`}
        style={{ top: room.wordsTop }}
      >
        {tr("Sorting…")}
      </p>

      {/* For assistive tech: what state the screen is in, without reading every word as it is heard. */}
      <p role="status" className="sr-only">
        {stage === "settling" ? tr("Sorting…") : step === "rest" ? tr("Today’s AI tokens are used up") : (message ?? (inList || (listening ? tr("Listening") : "")))}
      </p>
    </div>,
    document.body,
  );
}

/** `value`, or the last one from while `live`. */
function useKept<T>(live: boolean, value: T): T {
  const kept = useRef(value);
  if (live) kept.current = value;
  return kept.current;
}

/** Today's tokens are used up: said once, calmly, with when speaking is back and what can be done meanwhile. */
function Spent({ todayKey }: { todayKey: string }) {
  const { time, tomorrow } = backAgain(todayKey);
  return (
    <span className="block animate-[fade_420ms_ease_backwards]">
      <span className="block text-[17px] leading-6 text-ink">{tr("Today’s AI tokens are used up")}</span>
      <span className="mt-1.5 block text-footnote font-normal text-pretty text-ink-3">
        {tomorrow
          ? tr("Speaking is back tomorrow at {time}. Until then, add tasks by hand.", { time })
          : tr("Speaking is back at {time}. Until then, add tasks by hand.", { time })}
      </span>
    </span>
  );
}
