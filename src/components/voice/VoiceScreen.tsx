"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { createPortal, flushSync } from "react-dom";
import { allowanceResets, LISTEN_LEAST, LISTEN_SECONDS, speakableSeconds } from "@/lib/allowance";
import { addDays, formatMedium, formatTime, parseYmd, relativeDay, startOfWeek, ymd, type WeekStart } from "@/lib/dates";
import type { TaskDraft, Usage } from "@/lib/types";
import { DRAFT_TEXT_MAX as TEXT_MAX } from "@/lib/validate";
import { m, tr, trn } from "@/lib/i18n";
import { AutoTextarea } from "../AutoTextarea";
import { ChevronDown, PlusIcon, XIcon } from "../icons";
import { reducedMotion } from "../motion";
import { MiniMonth } from "../Sidebar";
import { SKY_BANDS, type SkyMode } from "../sky/engine";
import { murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { SkyMark } from "../sky/SkyMark";
import { Button, IconButton, Kbd, Menu, Popover, type MenuEntry } from "../ui";
import { canListen, Dictation, spokenLanguage, type StopReason } from "./dictation";
import { land, type Arrival } from "./landing";
import { canMeter, keepAudio, Meter, restAudio } from "./meter";
import { ParticleRing, type RingMode } from "./ParticleRing";
import { canRecord, Recorder, type Recorded, type RecordStop } from "./recorder";
import { SpokenWords } from "./SpokenWords";

/** A task understood from what was said; `fresh` until it has come into the sheet once. */
type Draft = TaskDraft & { key: number; fresh?: boolean };
/** Listening; writing down what was said (on the server); waiting for the tasks to come back; or at rest. */
type Phase = "listening" | "hearing" | "sorting" | "idle";
/**
 * Something went wrong, in words. `again`: the text to sort once more, `audio`: the recording to write down once more,
 * when trying again makes sense.
 */
type Problem = { message: string; again?: string; audio?: Recorded } | null;

const PROBLEMS: Record<string, string> = {
  not_configured: m("Sorting into tasks isn’t set up on this server yet."),
  refused: m("That couldn’t be sorted into tasks. Try saying it another way."),
  busy: m("The sorter is busy right now."),
  failed: m("That couldn’t be sorted into tasks."),
};
const HEARING: Record<string, string> = {
  not_configured: m("Listening isn’t set up on this server yet. Type instead."),
  too_long: m("That was too long to write down at once. Say it in two or three parts."),
  busy: m("Couldn’t write that down right now. Try again in a moment."),
  failed: m("That couldn’t be written down. Try again."),
};
const clock = (s: number) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;
/** The last seconds of listening are counted down, so its end by itself is never a surprise. */
const COUNTDOWN = 10;

/** When speaking works again: the day's tokens start over at midnight UTC, which is later today or tomorrow here. */
function backAgain(todayKey: string) {
  const at = allowanceResets();
  return { time: formatTime(at), tomorrow: ymd(at) !== todayKey };
}

/** Today's tokens ran out on the way: said in the sheet, beside the tasks already sorted. */
function limitMessage(todayKey: string) {
  const { time, tomorrow } = backAgain(todayKey);
  return tomorrow
    ? tr("That’s all of today’s AI tokens. Speaking is back tomorrow at {time}.", { time })
    : tr("That’s all of today’s AI tokens. Speaking is back at {time}.", { time });
}
/**
 * The least time the sphere (or the sky) spends thinking: about one turn of its wave, so the pause reads as thought,
 * not as a stall.
 */
const THINK_MS = 1900;

/**
 * Every screen tall enough sees the starry sky, phones too; a phone on its side keeps the sphere (and so does any window
 * too short to hold the sky, the words under it and the buttons).
 */
const DESK = "(min-height: 500px)";
/** Beside its tasks the sky is this much smaller (the dots keep their size). */
const SMALL = 0.54;
/** While it writes down or finds the tasks, a way out shows after this long (ms). */
const PATIENCE = 4000;
/** A voice acted out for the sky, while words come and there's no microphone to read. */
const acted = new Float32Array(SKY_BANDS);
/** The computer's buttons at the foot: round, and one size. */
const PILL = "min-w-[112px] gap-2 rounded-full! px-5";
const QUIET = `${PILL} bg-surface-3! shadow-none! hover:bg-line-2!`;

/** Whether the keyboard can reach `el` now: it is in the page and on the screen, not switched off, nothing covers it. */
function reachable(el: Element | null): el is HTMLElement {
  return el instanceof HTMLElement && el.isConnected && !el.matches(":disabled") && !el.closest("[inert]") && el.getClientRects().length > 0;
}

/** The step's next button (marked `data-next`, the first one that can be reached). */
function nextIn(root: HTMLElement) {
  return [...root.querySelectorAll("[data-next]")].find(reachable);
}

/** Whether the window is a computer's (or a tablet's), kept up to date as it changes. */
function useDesk() {
  const [desk, setDesk] = useState(() => typeof window !== "undefined" && window.matchMedia(DESK).matches);
  useEffect(() => {
    const mq = window.matchMedia(DESK);
    const on = () => setDesk(mq.matches);
    on();
    mq.addEventListener("change", on);
    return () => mq.removeEventListener("change", on);
  }, []);
  return desk;
}

/**
 * Speak your tasks: the whole screen, plain. Where the server hears speech itself (`server`), the voice is recorded and
 * written down there once the person stops — in any language, worked out without asking (Settings can name one);
 * elsewhere the browser's own recognition writes the words as they come.
 * On a computer the starry sky listens (../sky): the voice spreads over its stars as clouds of light, and each word comes
 * into focus under it. Once the person stops, clouds drift through the stars while the words are written down and the
 * tasks found; when they are, the stars flare, the sky steps up and gets smaller, and the words said become the tasks,
 * in rows right under it.
 * On a phone the sphere listens in the middle and moves to every sound. Once the person stops, it thinks (one smooth
 * wave goes round it, clockwise, and the dots it passes swell) while the words are written down and sorted; then a
 * sheet with the tasks comes up from under the screen and lifts the stage with it: the sphere stays in sight above,
 * smaller, and the sheet takes no more than half the screen (a long list scrolls inside it), or on a phone on its side
 * what two tasks need. The sheet can be pulled down and brought back.
 * Each task can be reworded, moved to another day (any day, from a calendar) or left out. From there it's one step to
 * add them, to speak some more, or to leave.
 * Listening ends with Done, after a long silence, or at a minute, counted down over its last seconds; then what was
 * said is written down and sorted by itself. Near the end of the day's AI tokens it runs only as long as what's left can
 * hear and sort, and once they're used up the screen says when speaking is back and offers a task written by hand.
 * Typing (or pasting) works the same way, and takes over where the browser can't listen.
 */
export function VoiceScreen({
  todayKey,
  weekStart,
  server,
  sample,
  left: known = null,
  onAdd,
  onNewTask,
  onClose,
}: {
  todayKey: string;
  weekStart: WeekStart;
  /** The server writes down what is said (a speech model); otherwise the browser's recognition does. */
  server: boolean;
  /** The person's latest task titles: what the spoken language is guessed from. */
  sample: string[];
  /** Today's AI tokens left, as last heard (null: not known); asked again as the screen opens. */
  left?: number | null;
  onAdd: (drafts: TaskDraft[]) => void;
  /** With today's tokens used up: the screen closes and a task is written by hand instead. */
  onNewTask: () => void;
  onClose: () => void;
}) {
  // Recorded and written down on the server where it can, else heard by the browser itself.
  const record = useMemo(() => server && canRecord(), []);
  const hears = useMemo(() => record || canListen(), []);
  const language = useMemo(() => spokenLanguage(sample), []); // for this opening of the screen
  const desk = useDesk();
  const [typing, setTyping] = useState(!hears);
  const [phase, setPhase] = useState<Phase>(hears ? "listening" : "idle");
  const [said, setSaid] = useState("");
  const [saying, setSaying] = useState("");
  const [speaking, setSpeaking] = useState(false);
  const [text, setText] = useState("");
  const [drafts, setDrafts] = useState<Draft[]>([]);
  const [problem, setProblem] = useState<Problem>(null);
  // What's left of today's tokens, as last heard (null: not known); and whether a call was refused for want of them.
  const [left, setLeft] = useState<number | null>(known);
  const [spent, setSpent] = useState(false);
  // Today's tokens are used up (or too few are left for even a short note): nothing more can be heard or sorted today.
  const out = spent || (left !== null && speakableSeconds(left) < LISTEN_LEAST);
  // How long this listening may run, in seconds: a minute, or what's left of today's tokens can pay for.
  const [cap, setCap] = useState(LISTEN_SECONDS);
  // The window with the tasks: up from the moment sorting starts.
  const [review, setReview] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const [dayMenu, setDayMenu] = useState<{ key: number; anchor: DOMRect; trigger: HTMLElement } | null>(null);
  const [calendar, setCalendar] = useState<{ key: number; anchor: DOMRect; trigger: HTMLElement; y: number; m: number } | null>(null);
  // How far the sheet is being pulled down (px), while it's held.
  const [pull, setPull] = useState(0);

  const dialog = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  const ring = useRef<ParticleRing | null>(null);
  const dictation = useRef<Dictation | null>(null);
  const recorder = useRef<Recorder | null>(null);
  const meter = useRef<Meter | null>(null);
  const [elapsed, setElapsed] = useState(0);
  const alive = useRef(true);
  const nextKey = useRef(1);
  // What's on its way to the server (being written down, or sorted into tasks), so that it can be dropped.
  const work = useRef<AbortController | null>(null);
  // What had the focus as the screen opened (it gets it back as the screen closes), and as the question came up.
  const [opener] = useState(() => (typeof document !== "undefined" ? document.activeElement : null));
  const asker = useRef<Element | null>(null);
  // Latest values for handlers that outlive a render (recognition callbacks, key listeners).
  const latest = useRef({ todayKey, weekStart, drafts, phase, typing, text, problem, review, confirming, left, out, desk, speaking });
  latest.current = { todayKey, weekStart, drafts, phase, typing, text, problem, review, confirming, left, out, desk, speaking };

  /** The microphone closes: the recording (if any) is dropped, the meter stops. */
  const hush = useCallback(() => {
    recorder.current?.cancel();
    recorder.current = null;
    meter.current?.stop();
    meter.current = null;
  }, []);

  /** What's on its way (being written down or sorted) is dropped: its answer, whenever it comes, changes nothing. */
  const drop = useCallback(() => {
    work.current?.abort();
    work.current = null;
  }, []);

  /**
   * Sends `words` to be sorted; the tasks that come back join the ones already there. Spoken, the sphere (or the sky)
   * thinks for at least a moment, breathes out (or flares), and the tasks come up; typed, on a phone, the sheet comes up
   * at once with lines filling in, and on a computer the tasks come when they're found. A question on the screen stays:
   * what comes back never answers it.
   */
  const sort = useCallback(async (words: string) => {
    const clean = words.trim();
    if (!clean) return;
    drop();
    if (clean.length > TEXT_MAX) {
      setPhase("idle");
      setReview(true);
      return setProblem({ message: tr("That’s too much for one go. Sort it in two or three parts.") });
    }
    const run = new AbortController();
    work.current = run;
    const { signal } = run;
    const { typing, desk } = latest.current;
    const spoken = !typing && (desk || !!canvas.current);
    const began = performance.now();
    setPhase("sorting");
    setProblem(null);
    setReview(!spoken && !desk);
    // Spoken: the tasks wait for it to have thought for a moment, then come up as the sphere breathes out (the sky flares).
    const settle = async () => {
      if (!spoken) return;
      const wait = THINK_MS - (performance.now() - began);
      if (wait > 0) await new Promise((r) => setTimeout(r, wait));
      if (signal.aborted) return;
      ring.current?.pulse();
      setReview(true);
    };
    try {
      const res = await fetch("/api/tasks/parse", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ text: clean, today: latest.current.todayKey, weekStart: latest.current.weekStart }),
        signal,
      });
      if (signal.aborted) return;
      if (res.status === 401) return window.location.reload(); // the session ran out: back to signing in
      if (!res.ok) {
        const code = ((await res.json().catch(() => null)) as { error?: string } | null)?.error ?? "failed";
        if (signal.aborted) return;
        if (code === "limit") setSpent(true);
        const message = code === "limit" ? limitMessage(latest.current.todayKey) : tr(PROBLEMS[code] ?? PROBLEMS.failed);
        setProblem({ message, again: code === "busy" || code === "failed" ? clean : undefined });
      } else {
        const { tasks, left } = (await res.json()) as { tasks: TaskDraft[]; left?: number };
        if (signal.aborted) return;
        if (typeof left === "number") setLeft(left);
        await settle();
        if (signal.aborted) return;
        // (On a computer the words stay where they were said, to become the tasks.)
        if (!latest.current.desk) setSaid("");
        setText("");
        if (tasks.length) setDrafts((list) => [...list, ...tasks.map((t) => ({ ...t, key: nextKey.current++, fresh: true }))]);
        else setProblem({ message: tr("No tasks in that. Say what you need to do, and when.") });
      }
    } catch {
      if (signal.aborted) return;
      setProblem({ message: tr("You’re offline. What you said is kept: try again when you’re back."), again: clean });
    }
    if (signal.aborted) return;
    work.current = null;
    // Whatever came of it, the sheet is up now (with the tasks, or with what went wrong).
    setReview(true);
    setPhase("idle");
  }, [drop]);

  const heard = useCallback(
    (reason: StopReason, words: string) => {
      dictation.current = null;
      hush();
      setSaying("");
      setSpeaking(false);
      // Whatever ended the listening, words that were heard are sorted: nothing said is lost to a late hiccup.
      if (words.trim()) {
        setSaid(words);
        return void sort(words);
      }
      setPhase("idle");
      setProblem({
        message:
          reason === "denied"
            ? tr("The microphone is blocked for this site. Allow it in the address bar, or type instead.")
            : reason === "no-microphone"
              ? tr("No microphone was found. Connect one, or type instead.")
              : reason === "network"
                ? tr("Listening needs a connection. Try again, or type instead.")
                : reason === "error"
                  ? tr("Listening didn’t start. Try again, or type instead.")
                  : tr("Nothing was heard. Try again a little closer to the microphone."),
      });
    },
    [sort, hush],
  );

  /** Sends a recording to be written down; the words that come back are sorted into tasks. */
  const hear = useCallback(
    async (audio: Recorded) => {
      drop();
      const run = new AbortController();
      work.current = run;
      const { signal } = run;
      setPhase("hearing");
      setProblem(null);
      try {
        const q = new URLSearchParams({ seconds: audio.seconds.toFixed(1) });
        // No language is named: the speech model hears it, and a mix of them (Russian with English words in it) stays a
        // mix. What it gets instead is the person's latest task titles, as the words that came before: their names,
        // their terms, and the way they mix languages, so those come back written the same way.
        // (In a header, not the address: addresses end up in request logs.)
        const context = sample.slice(0, 12).join(". ").slice(0, 400);
        const headers: Record<string, string> = { "Content-Type": audio.blob.type || "audio/webm" };
        if (context) headers["X-Transcribe-Context"] = encodeURIComponent(context);
        const res = await fetch(`/api/voice/transcribe?${q}`, { method: "POST", headers, body: audio.blob, signal });
        if (signal.aborted) return;
        if (res.status === 401) return window.location.reload(); // the session ran out: back to signing in
        if (!res.ok) {
          const code = ((await res.json().catch(() => null)) as { error?: string } | null)?.error ?? "failed";
          if (signal.aborted) return;
          work.current = null;
          if (code === "limit") setSpent(true);
          setPhase("idle");
          const message = code === "limit" ? limitMessage(latest.current.todayKey) : tr(HEARING[code] ?? HEARING.failed);
          return setProblem({ message, audio: code === "busy" || code === "failed" ? audio : undefined });
        }
        const { text, left } = (await res.json()) as { text: string; left?: number };
        if (signal.aborted) return;
        work.current = null;
        if (typeof left === "number") setLeft(left);
        if (!text.trim()) {
          setPhase("idle");
          return setProblem({ message: tr("Nothing was heard. Try again a little closer to the microphone.") });
        }
        setSaid(text);
        void sort(text);
      } catch {
        if (signal.aborted) return;
        work.current = null;
        setPhase("idle");
        setProblem({ message: tr("You’re offline. What you said is kept: try again when you’re back."), audio });
      }
    },
    [sort, sample, drop],
  );

  const recorded = useCallback(
    (reason: RecordStop, audio: Recorded | null) => {
      recorder.current = null;
      hush();
      setSpeaking(false);
      if (audio) return void hear(audio);
      setPhase("idle");
      setProblem({
        message:
          reason === "denied"
            ? tr("The microphone is blocked for this site. Allow it in the address bar, or type instead.")
            : reason === "no-microphone"
              ? tr("No microphone was found. Connect one, or type instead.")
              : reason === "error"
                ? tr("Listening didn’t start. Try again, or type instead.")
                : tr("Nothing was heard. Try again a little closer to the microphone."),
      });
    },
    [hear, hush],
  );

  /**
   * Starts listening, for a minute at most (less when today's tokens are running low). `keepSheet`: the sheet is on its
   * way down by itself (it leaves when its slide is over).
   */
  const listen = useCallback((keepSheet = false) => {
    drop();
    dictation.current?.cancel();
    hush();
    setProblem(null);
    if (!keepSheet) setReview(false);
    setConfirming(false);
    setSaid("");
    setSaying("");
    setPhase("listening");
    const { left } = latest.current;
    const seconds = left === null ? LISTEN_SECONDS : speakableSeconds(left);
    setCap(seconds);
    setElapsed(0);
    if (record) {
      const r = new Recorder({ onSpeaking: setSpeaking, onStop: recorded }, seconds);
      recorder.current = r;
      meter.current = r.meter;
      void r.start();
      return;
    }
    const d = new Dictation(
      language,
      {
        onText: (a, b) => {
          setSaid(a);
          setSaying(b);
        },
        onSpeaking: setSpeaking,
        onStop: heard,
      },
      seconds,
    );
    dictation.current = d;
    d.start();
    // Computers: the microphone's level moves the sky (the same permission the recognition has just asked for).
    if (canMeter()) {
      const m = new Meter();
      meter.current = m;
      void m.start().then((ok) => {
        if (!ok && meter.current === m) meter.current = null;
      });
    }
  }, [heard, recorded, hush, drop, language, record]);

  const stop = useCallback(() => (recorder.current ? recorder.current.stop() : dictation.current?.stop()), []);

  // The time spoken so far, while listening.
  useEffect(() => {
    if (phase !== "listening") return;
    const id = setInterval(() => setElapsed(recorder.current?.elapsed ?? dictation.current?.elapsed ?? 0), 250);
    return () => clearInterval(id);
  }, [phase]);

  const close = useCallback(() => {
    drop();
    dictation.current?.cancel();
    dictation.current = null;
    hush();
    onClose();
  }, [onClose, hush, drop]);

  /**
   * Leaving the stage: listening stops, and so does writing down or sorting (what was on its way is dropped). With tasks
   * waiting, they're shown first, so nothing said is lost to a slip of the hand.
   */
  const leave = useCallback(() => {
    if (!latest.current.drafts.length) return close();
    drop();
    dictation.current?.cancel();
    dictation.current = null;
    hush();
    setSaying("");
    setSpeaking(false);
    setPhase("idle");
    setReview(true);
  }, [close, hush, drop]);

  /** Closing the window: with tasks in it, only after a second, deliberate step (whatever else is going on). */
  const discard = useCallback(() => {
    const { drafts, confirming } = latest.current;
    if (drafts.length && !confirming) {
      asker.current = document.activeElement;
      return setConfirming(true);
    }
    close();
  }, [close]);

  /**
   * One step back (Esc, Cancel): the question goes away; listening, writing down or sorting stops (back to the tasks,
   * if there are any); at the tasks, the window closes, after asking.
   */
  const back = useCallback(() => {
    const { confirming, review, phase } = latest.current;
    if (confirming) return setConfirming(false);
    if (review && phase === "idle") return discard();
    leave();
  }, [discard, leave]);

  const add = useCallback(() => {
    const { drafts, phase } = latest.current;
    const ready = drafts.map(({ title, description, date }) => ({ title: title.replace(/\s+/g, " ").trim(), description, date })).filter((d) => d.title);
    if (!ready.length || phase === "sorting") return;
    dictation.current?.cancel();
    dictation.current = null;
    hush();
    onAdd(ready);
    onClose();
  }, [onAdd, onClose, hush]);

  // Opens listening (the press that opened this screen is the gesture browsers ask for), unless today's tokens are known to
  // be used up. Meanwhile it asks what's left of them: listening runs only as long as that can pay for, and with too
  // little for even a short note it stops at once, before anything is said.
  useEffect(() => {
    alive.current = true;
    keepAudio();
    // The focus comes in: to the next step (Done, while it listens), else to the screen itself.
    const root = dialog.current;
    if (root && !root.contains(document.activeElement)) (nextIn(root) ?? root).focus({ preventScroll: true });
    if (hears && !latest.current.out) listen();
    fetch("/api/usage")
      .then((r) => (r.ok ? (r.json() as Promise<Usage>) : null))
      .then((u) => {
        if (!alive.current || !u) return;
        setLeft(u.today.left);
        const seconds = speakableSeconds(u.today.left);
        if (seconds >= LISTEN_LEAST) {
          if (recorder.current) recorder.current.longest = seconds;
          dictation.current?.limitTo(seconds);
          if (latest.current.phase === "listening") setCap(seconds);
          return;
        }
        dictation.current?.cancel();
        dictation.current = null;
        recorder.current?.cancel();
        recorder.current = null;
        meter.current?.stop();
        meter.current = null;
        setSpeaking(false);
        setSaying("");
        if (latest.current.phase === "listening") setPhase("idle");
      })
      .catch(() => {});
    return () => {
      alive.current = false;
      drop();
      dictation.current?.cancel();
      dictation.current = null;
      recorder.current?.cancel();
      recorder.current = null;
      meter.current?.stop();
      meter.current = null;
      // Closed: nothing keeps audio running, and the focus goes back to what opened the screen (unless something else
      // has taken it, as the title of a new task does).
      restAudio();
      const at = document.activeElement;
      if ((!at || at === document.body) && reachable(opener)) opener.focus({ preventScroll: true });
    };
    // Once, on opening.
  }, []);

  // The page behind holds still.
  useEffect(() => {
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
  }, []);

  // The sphere (phones): built for the size it is shown at, so the dots keep their size on any screen.
  const showRing = !typing && !desk;
  useLayoutEffect(() => {
    const el = canvas.current;
    if (!el || !showRing) return;
    const size = el.clientWidth || 280;
    const r = new ParticleRing(el, { count: Math.round((5200 * size) / 280), dotSize: 706 / size, reduced: reducedMotion(), color: getComputedStyle(el).color });
    // What the microphone hears, when there is a meter: the sphere moves to that.
    r.listen = () => {
      const m = meter.current;
      return m && m.read() ? m : null;
    };
    ring.current = r;
    r.start();
    const resized = new ResizeObserver(() => r.resize());
    resized.observe(el);
    const visible = () => (document.hidden ? r.stop() : r.start());
    document.addEventListener("visibilitychange", visible);
    return () => {
      document.removeEventListener("visibilitychange", visible);
      resized.disconnect();
      r.stop();
      ring.current = null;
    };
  }, [showRing]);
  const mode: RingMode = phase === "listening" ? "speech" : phase === "sorting" || phase === "hearing" ? "think" : "silent";
  // Today's tokens are used up: the sphere rests, in gray, until they start over.
  const resting = out && phase === "idle" && !typing;
  useEffect(() => {
    const r = ring.current;
    if (!r) return;
    r.o.mode = mode;
    r.o.intensity = mode === "think" ? 0.8 : 1;
    r.gate = mode === "speech" ? (speaking ? 1 : 0) : null;
    r.o.color = getComputedStyle(r.canvas).color;
  }, [mode, speaking, showRing, resting]);

  // Esc steps back (the day menu, the question, the window, the screen); Enter is the next step: done speaking, or add.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const l = latest.current;
      if (e.key === "Escape") {
        // An open menu or calendar takes its own Escape.
        if (document.querySelector('[role="menu"], [aria-label="Pick a date"]')) return;
        e.preventDefault();
        return back();
      }
      if (e.key !== "Enter" || e.shiftKey || e.altKey) return;
      const target = e.target as HTMLElement;
      if (target instanceof HTMLTextAreaElement) {
        // In the box for typing, Enter is a new line and ⌘/Ctrl Enter sorts; in a task's title it finishes the edit.
        if (target === field.current) {
          if (!(e.metaKey || e.ctrlKey)) return;
          e.preventDefault();
          return void sort(l.text);
        }
        e.preventDefault();
        return target.blur();
      }
      // A focused button answers Enter by itself.
      if (target instanceof HTMLButtonElement) return;
      e.preventDefault();
      if (l.review) add();
      else if (l.phase === "listening") stop();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [add, back, sort, stop]);

  const type = (on: boolean) => {
    dictation.current?.cancel();
    dictation.current = null;
    hush();
    setSpeaking(false);
    setSaying("");
    setSaid("");
    setProblem(null);
    if (!on) {
      setTyping(false);
      return listen();
    }
    // The box is drawn at once and takes the focus inside the press: a phone brings its keyboard up only for that.
    flushSync(() => {
      setTyping(true);
      setPhase("idle");
    });
    field.current?.focus();
  };

  /** From the sheet back to the stage, for more: listening again (at once, as the sheet slides down), or the box to type in. */
  const more = () => {
    if (typing) {
      // (the box takes the focus inside the press, as above)
      flushSync(() => {
        setProblem(null);
        lower();
      });
      field.current?.focus();
    } else {
      listen(true);
      lower();
    }
  };

  const today = parseYmd(todayKey);
  const dayLabel = (key: string) => relativeDay(key, todayKey) ?? formatMedium(parseYmd(key));
  const dayEntries = (draft: Draft): MenuEntry[] => {
    const days = Array.from({ length: 7 }, (_, i) => ymd(addDays(today, i)));
    const nextWeek = ymd(addDays(startOfWeek(today), 7));
    if (!days.includes(nextWeek)) days.push(nextWeek);
    if (!days.includes(draft.date)) days.push(draft.date);
    const pick = (date: string) => () => setDrafts((list) => list.map((d) => (d.key === draft.key ? { ...d, date } : d)));
    return [
      ...days.sort().map((date) => ({ label: date === nextWeek && !relativeDay(date, todayKey) ? `${formatMedium(parseYmd(date))} · ${tr("next week")}` : dayLabel(date), onSelect: pick(date), checked: date === draft.date })),
      { separator: true },
      {
        label: tr("Pick a date…"),
        onSelect: () => {
          if (!dayMenu) return;
          const d = parseYmd(draft.date);
          setCalendar({ key: draft.key, anchor: dayMenu.anchor, trigger: dayMenu.trigger, y: d.getFullYear(), m: d.getMonth() });
        },
      },
    ];
  };
  const calendarDraft = calendar && drafts.find((d) => d.key === calendar.key);

  /** The sheet goes back down (the tasks stay; a button on the stage brings it back). */
  const lower = (then?: () => void) => {
    setPull(0);
    setReview(false);
    then?.();
  };

  /** Holding the sheet's handle: it follows the finger down, and let go far (or fast) enough it goes down for good. */
  const hold = (e: React.PointerEvent<HTMLElement>) => {
    if (e.button > 0) return;
    const el = e.currentTarget;
    el.setPointerCapture(e.pointerId);
    const y0 = e.clientY;
    const t0 = performance.now();
    let dy = 0;
    const move = (ev: PointerEvent) => {
      const raw = ev.clientY - y0;
      dy = raw > 0 ? raw : raw / 4;
      setPull(dy);
    };
    const up = (ev: PointerEvent) => {
      el.removeEventListener("pointermove", move);
      el.removeEventListener("pointerup", up);
      el.removeEventListener("pointercancel", up);
      const fast = dy / Math.max(1, performance.now() - t0) > 0.6;
      if (ev.type === "pointerup" && (dy > 120 || (fast && dy > 30))) lower();
      else setPull(0);
    };
    el.addEventListener("pointermove", move);
    el.addEventListener("pointerup", up);
    el.addEventListener("pointercancel", up);
  };
  const openDayMenu = dayMenu && drafts.find((d) => d.key === dayMenu.key);

  const n = drafts.filter((d) => d.title.trim()).length;
  const busy = phase === "sorting";
  const hearing = phase === "hearing";

  // ── On a computer: the sky, the words said, and the tasks they become

  // The tasks are up, under a smaller sky (it flares as new ones come in, not when the same ones come back up).
  const lifted = desk && review && drafts.length > 0 && !typing;
  const fresh = drafts.some((d) => d.fresh);
  const skyMode: SkyMode = resting ? "off" : phase === "listening" ? "voice" : busy || hearing ? "think" : lifted && fresh ? "found" : "rest";
  // What the sky hears: the microphone when there is one to read, else (words coming, no microphone) a voice acted out.
  const hearSky = useCallback(() => {
    const m = meter.current;
    if (m && m.read()) return m.bands;
    return latest.current.speaking ? murmur(performance.now() / 1000, acted) : null;
  }, []);

  // Writing down or finding the tasks takes long: a way out shows.
  const working = busy || hearing;
  const [waited, setWaited] = useState(false);
  useEffect(() => {
    if (!working) return;
    const id = setTimeout(() => setWaited(true), PATIENCE);
    return () => {
      clearTimeout(id);
      setWaited(false);
    };
  }, [working]);

  // The step the screen is at: what its buttons are for (on a computer the foot is drawn anew for each).
  const step = confirming ? "ask" : phase === "listening" ? "listen" : working ? "work" : review && drafts.length ? "act" : typing ? "type" : resting ? "rest" : "idle";
  // When the focus was on a button the step took away, it goes to the new step's next button (back from the question,
  // to what asked it), so the keyboard goes on from where the person is. Focus anywhere else is left where it is.
  const stepWas = useRef(step);
  useLayoutEffect(() => {
    const from = stepWas.current;
    stepWas.current = step;
    const root = dialog.current;
    if (from === step || !root) return;
    const at = document.activeElement;
    if (at && at !== document.body && at !== root && (!root.contains(at) || reachable(at))) return;
    let to: HTMLElement | undefined;
    if (from === "ask") {
      const asked = asker.current;
      asker.current = null;
      // the same button, or the one in its place in the foot drawn anew
      const same = asked instanceof HTMLElement && asked.dataset.foot;
      to = asked && root.contains(asked) && reachable(asked) ? asked : same ? [...root.querySelectorAll(`[data-foot="${same}"]`)].find(reachable) : undefined;
    }
    (to ?? nextIn(root) ?? root).focus({ preventScroll: true });
  }, [step]);

  // The words said become the tasks: new rows land once (and a moment later they're no longer new).
  const landed = useRef(new Set<number>());
  useLayoutEffect(() => {
    const root = dialog.current;
    if (!desk || !review || !root) return;
    const arriving = drafts.filter((d) => d.fresh && !landed.current.has(d.key));
    if (!arriving.length) return;
    for (const d of arriving) landed.current.add(d.key);
    const rows = arriving.flatMap((d): Arrival[] => {
      const row = root.querySelector<HTMLElement>(`[data-draft="${d.key}"]`);
      const card = row?.querySelector<HTMLElement>("[data-card]");
      const title = row?.querySelector("textarea");
      const day = row?.querySelector<HTMLElement>("[data-day]");
      return row && card && title && day ? [{ row, card, title, day, label: dayLabel(d.date), rest: [...row.querySelectorAll("[data-rest]"), ...day.querySelectorAll("svg")] }] : [];
    });
    // the new rows in sight, as many as fit (the ones from before scroll up out of the way)
    const list = root.querySelector<HTMLElement>("[data-rows]");
    const first = rows[0]?.row;
    const last = rows[rows.length - 1]?.row;
    if (list && first && last) {
      const need = last.offsetTop + last.offsetHeight + 4 - list.clientHeight;
      if (need > list.scrollTop) list.scrollTop = Math.min(need, first.offsetTop - 4);
    }
    if (reducedMotion()) return;
    const area = root.querySelector<HTMLElement>("[data-words]");
    const top = area?.getBoundingClientRect().top ?? 0;
    const spoken = typing || !area ? [] : Array.from(area.querySelectorAll<HTMLElement>("[data-word]"));
    const before = drafts.filter((d) => !arriving.includes(d)).flatMap((d) => root.querySelector<HTMLElement>(`[data-draft="${d.key}"]`) ?? []);
    // a word clipped at the top of the words (said long ago) has no place to fly from
    land(rows, spoken, (el) => el.getBoundingClientRect().bottom > top + 4, before);
  }, [desk, review, drafts, typing]);
  useEffect(() => {
    if (!desk || !fresh) return;
    const id = setTimeout(() => setDrafts((list) => list.map((d) => (d.fresh ? { ...d, fresh: false } : d))), 1600);
    return () => clearTimeout(id);
  }, [desk, fresh]);

  // What it is doing while the person waits, in the same words on the screen and for assistive tech.
  const doing = hearing ? tr("Writing it down…") : busy ? (desk ? tr("Finding tasks…") : tr("Sorting into tasks…")) : "";
  // The time spoken so far, and over the last seconds the time left before listening ends by itself.
  const remaining = Math.max(1, Math.ceil(cap - elapsed));
  const caption =
    phase === "listening"
      ? remaining <= COUNTDOWN
        ? trn(remaining, "Listening · {n} second left", "Listening · {n} seconds left")
        : `${tr("Listening")} · ${clock(elapsed)}`
      : doing;
  // What to say: a quiet line under the sphere, and an example under it, smaller still (or, with few tokens left, how
  // long there is to speak).
  const hint: [string, string] | null =
    phase === "listening"
      ? [
          tr("Say what you’re going to do, and when."),
          cap < LISTEN_SECONDS
            ? trn(cap, "Few AI tokens left today: up to {n} second this time.", "Few AI tokens left today: up to {n} seconds this time.")
            : tr("“Call the bank tomorrow morning, book the dentist on Friday.”"),
        ]
      : typing || hearing || busy
        ? null
        : n
          ? [tr("Anything else? Speak again, or add what you have."), ""]
          : [tr("Press Speak again and say what you’re going to do."), ""];

  // On a computer, under the sky: time, only when it matters (few tokens left, then the last seconds counted down).
  const countdown = phase === "listening" && remaining <= COUNTDOWN;
  const note = countdown ? caption : phase === "listening" && cap < LISTEN_SECONDS ? (hint?.[1] ?? "") : "";
  const calm = reducedMotion();

  // The typing box, the same on both.
  const typeBox = (
    <>
      <h1 className="font-display text-title-2 font-semibold tracking-[-0.02em]">{tr("Type your tasks")}</h1>
      <p className="mt-1 text-body text-ink-2">
        {hears ? tr("In any order, as it comes. Each thing to do becomes a task on its day.") : tr("This browser can’t listen, so type or paste. Each thing to do becomes a task on its day.")}
      </p>
      <AutoTextarea
        ref={field}
        // (on a computer it is where a step that types goes on; on a phone the keyboard comes up only at a press)
        data-next={desk || undefined}
        value={text}
        onChange={(e) => setText(e.target.value)}
        maxLength={TEXT_MAX}
        disabled={busy}
        autoFocus={!hears}
        aria-label={tr("What you need to do")}
        placeholder={tr("Tomorrow morning call the bank. On Friday book the dentist…")}
        // (a phone's field keeps 16px type, or the phone zooms in on it)
        className={`mt-4 max-h-[36dvh] min-h-[112px] overflow-y-auto! rounded-lg bg-surface-2 p-3.5! leading-6 shadow-ring-line focus-visible:shadow-ring-line-2 ${desk ? "text-callout" : "text-[16px]"}`}
      />
    </>
  );

  /**
   * The computer's foot: the next step, as round buttons in the middle (or the line saying what it is doing), and how
   * long it waits to come in. The step's next button is marked (`data-next`), and each button says which it is
   * (`data-foot`), so the focus can find its place in the foot drawn anew.
   */
  const deskFoot = (): [number, React.ReactNode] => {
    const cancel = (
      <Button size="lg" data-foot="cancel" onClick={back} className={QUIET}>
        {tr("Cancel")}
      </Button>
    );
    const reviewIt = (next = false) =>
      n > 0 && (
        <Button size="lg" data-foot="review" data-next={next || undefined} onClick={() => setReview(true)} className={QUIET}>
          {trn(n, "Review {n} task", "Review {n} tasks")}
        </Button>
      );
    const retry = problem?.audio ? () => hear(problem.audio!) : problem?.again ? () => sort(problem.again!) : null;
    switch (step) {
      case "ask":
        return [
          0,
          <>
            <span className="mr-2 text-callout text-ink">{trn(n, "Leave without adding this task?", "Leave without adding these {n} tasks?")}</span>
            <Button size="lg" data-next autoFocus onClick={() => setConfirming(false)} className={QUIET}>
              {tr("Keep")}
            </Button>
            <Button size="lg" variant="danger-quiet" onClick={close} className={PILL}>
              {tr("Leave")}
            </Button>
          </>,
        ];
      case "listen":
        return [
          450,
          <>
            {cancel}
            <Button size="lg" variant="primary" data-next onClick={stop} aria-label={tr("Done speaking")} className={PILL}>
              {tr("Done|speaking")}
            </Button>
          </>,
        ];
      case "work":
        return [
          220,
          <>
            <span className="text-callout text-ink-3">{doing}</span>
            {waited && <span className="ml-2 animate-[fade_var(--duration-base)_var(--ease-out)_both]">{cancel}</span>}
          </>,
        ];
      case "act":
        return [
          fresh && !typing ? 1100 : 200,
          <>
            {cancel}
            {problem?.again ? (
              <Button size="lg" data-foot="more" data-next={!n || undefined} onClick={() => sort(problem.again!)} className={QUIET}>
                {tr("Try again")}
              </Button>
            ) : (
              <Button size="lg" data-foot="more" data-next={!n || undefined} disabled={out} onClick={more} className={QUIET}>
                {!typing && <SkyMark />}
                {typing ? tr("Type more") : n ? tr("Speak more") : tr("Speak again")}
              </Button>
            )}
            <Button size="lg" variant="primary" data-foot="add" data-next={n > 0 || undefined} disabled={!n} onClick={add} className={PILL}>
              {n ? trn(n, "Add {n} task", "Add {n} tasks") : tr("Add tasks")}
            </Button>
          </>,
        ];
      case "type":
        // (the box to type in is the next step here)
        return [
          0,
          <>
            {cancel}
            {reviewIt()}
            <Button size="lg" variant="primary" disabled={!text.trim()} onClick={() => sort(text)} className={PILL}>
              {tr("Sort into tasks")}
            </Button>
          </>,
        ];
      case "rest":
        // Speaking is over for today: a task written by hand is the way on (the tasks already sorted come first).
        return [
          0,
          <>
            {cancel}
            {reviewIt(true) || (
              <Button size="lg" variant="primary" data-next onClick={onNewTask} className={PILL}>
                <PlusIcon size={14} />
                {tr("New task")}
              </Button>
            )}
          </>,
        ];
      default:
        return [
          0,
          <>
            {cancel}
            {reviewIt()}
            <Button size="lg" variant={retry ? "secondary" : "primary"} data-next={!retry || undefined} disabled={out} onClick={() => listen()} className={retry ? QUIET : PILL}>
              <SkyMark />
              {tr("Speak again")}
            </Button>
            {retry && (
              <Button size="lg" variant="primary" data-next onClick={retry} className={PILL}>
                {tr("Try again")}
              </Button>
            )}
          </>,
        ];
    }
  };

  const desktop = () => {
    const [footDelay, foot] = deskFoot();
    return (
      // The sky is as large as leaves room under it for three lines of words above the foot (whose top is 110px up from
      // the bottom, and 16px more to spare): 126 + 96 = 222px.
      <div className="relative min-h-0 flex-1 [--sky:min(400px,44.5dvh,(100dvh_-_var(--top)_-_222px)/1.07,100vw_-_40px)] [--top:13.8dvh]">
        {hears && !(out && !typing) && (
          <Button variant="plain" onClick={() => type(!typing)} disabled={working} className="absolute! top-4 right-4">
            {typing ? tr("Speak instead") : tr("Type instead")}
          </Button>
        )}

        {typing ? (
          // typed tasks take the box's place once they're found
          !(review && drafts.length > 0) && (
            // (down to the room above the foot: in a short window the box gets smaller)
            <div className="absolute inset-x-0 top-(--top) bottom-[126px] mx-auto flex w-full max-w-[648px] flex-col px-6">
              {typeBox}
              {problem && !busy && <p className="mt-3 text-body text-pretty text-ink-2">{problem.message}</p>}
            </div>
          )
        ) : (
          <>
            {/* The sky: it opens from its middle; beside the tasks it is smaller (the engine) and higher (here). */}
            <div
              aria-hidden="true"
              className="pointer-events-none absolute top-(--top) left-[calc(50%_-_var(--sky)/2)] size-(--sky) transition-transform duration-[850ms] ease-[cubic-bezier(.65,0,.15,1)]"
              style={lifted ? { transform: "translateY(calc(var(--sky) * -0.29))" } : undefined}
            >
              <Sky mode={skyMode} size={lifted ? SMALL : 1} listen={hearSky} className="size-full" />
            </div>
            <p className="tabular absolute inset-x-0 top-[calc(var(--top)_+_var(--sky)_-_6px)] px-6 text-center text-footnote text-ink-3">{note}</p>
            {/* What was said, word by word; once the tasks are found it becomes them (the words that became nothing fade). */}
            <div
              aria-hidden={lifted || undefined}
              className={`absolute inset-x-0 top-[calc(var(--top)_+_var(--sky)_*_1.07)] bottom-[126px] mx-auto w-full max-w-[688px] px-6 text-center transition-opacity duration-[250ms] ${lifted ? "opacity-0" : ""}`}
            >
              {resting ? (
                <Spent todayKey={todayKey} desk />
              ) : problem && phase !== "listening" ? (
                <span key={problem.message} className="block animate-[fade_var(--duration-base)_var(--ease-out)_both] text-[17px] leading-6 text-pretty text-ink-2">
                  {problem.message}
                </span>
              ) : (said || saying) && (!review || lifted) ? (
                <SpokenWords said={said} saying={saying} />
              ) : phase === "listening" ? (
                !countdown && <span className="block animate-[fade_500ms_ease_550ms_both] text-[22px] leading-8 tracking-[-0.011em] text-ink-3">{tr("Listening…")}</span>
              ) : (
                hint && (
                  <span key={hint[0]} className="block animate-[fade_var(--duration-base)_var(--ease-out)_both] text-[17px] leading-6 text-ink-2">
                    {hint[0]}
                  </span>
                )
              )}
            </div>
          </>
        )}

        {/* The tasks, right under the sky (or where the typing was): each can be reworded, moved, or left out. */}
        {review && drafts.length > 0 && (
          // (as wide as the screen, so the words flying in from where they were said aren't cut off at its sides)
          <div data-rows="" className={`absolute inset-x-0 bottom-[134px] overflow-y-auto overscroll-contain py-1 ${typing ? "top-(--top)" : "top-[calc(var(--top)_+_var(--sky)_*_0.62)]"}`}>
            <ul aria-label={tr("Tasks to add")} aria-busy={busy} className="mx-auto flex w-full max-w-[584px] flex-col gap-1.5 px-3">
              {drafts.map((d) => (
                <li key={d.key} data-draft={d.key} className="relative flex min-h-[50px] items-center gap-1 py-1.5 pr-2 pl-1.5">
                  <span data-card="" aria-hidden="true" className="absolute inset-0 rounded-[12px] bg-surface shadow-[inset_0_0_0_1px_var(--line)]" />
                  <AutoTextarea
                    value={d.title}
                    onChange={(e) => setDrafts((list) => list.map((x) => (x.key === d.key ? { ...x, title: e.target.value.replace(/\n/g, " ") } : x)))}
                    maxLength={500}
                    aria-label={tr("Task")}
                    dir="auto"
                    className="relative min-w-0 flex-1 rounded-sm px-2! py-1.5! text-callout leading-[22px] text-ink transition-shadow duration-(--duration-fast) hover:shadow-ring-line focus-visible:bg-surface-2 focus-visible:shadow-ring-line-2"
                  />
                  <Button
                    data-day=""
                    size="sm"
                    variant="plain"
                    aria-haspopup="menu"
                    aria-label={tr("Day: {day}. Change", { day: dayLabel(d.date) })}
                    onClick={(e) => setDayMenu({ key: d.key, anchor: e.currentTarget.getBoundingClientRect(), trigger: e.currentTarget })}
                    className="flex-none gap-1 pr-2"
                  >
                    {dayLabel(d.date)}
                    <ChevronDown size={11} className="text-ink-3" />
                  </Button>
                  <IconButton data-rest="" size="sm" label={tr("Leave out “{title}”", { title: d.title })} tip={tr("Leave out")} onClick={() => setDrafts((list) => list.filter((x) => x.key !== d.key))}>
                    <XIcon size={13} />
                  </IconButton>
                </li>
              ))}
            </ul>
            {problem && !busy && <p className="mx-auto max-w-[584px] px-5 pt-4 text-body text-pretty text-ink-2">{problem.message}</p>}
            {/* Why there's no speaking more: said once, quietly, under the tasks. */}
            {out && !problem && !busy && n > 0 && <p className="mx-auto max-w-[584px] px-5 pt-3 text-footnote text-pretty text-ink-3">{limitMessage(todayKey)}</p>}
          </div>
        )}

        {/* The foot: one thing at a time; each comes once what it follows is there. */}
        <div
          key={step}
          className="absolute inset-x-0 bottom-[66px] flex h-11 animate-[fade_400ms_ease_both] items-center justify-center gap-2.5 px-6"
          style={{ animationDelay: `${calm ? 0 : footDelay}ms` }}
        >
          {foot}
        </div>
      </div>
    );
  };

  return createPortal(
    <div
      ref={dialog}
      role="dialog"
      aria-modal="true"
      aria-label={tr("Speak your tasks")}
      tabIndex={-1}
      data-floating=""
      className="fixed inset-0 z-[90] flex animate-[fade_var(--duration-base)_var(--ease-out)_both] flex-col bg-surface outline-none"
    >
      {desk ? (
        desktop()
      ) : (
        <>
          <header className="flex h-[52px] flex-none items-center justify-between gap-2 px-3">
            <Button onClick={back} className="gap-2 pl-2.5">
              <XIcon size={14} />
              {tr("Cancel")}
              <span className="pointer-coarse:hidden">
                <Kbd>{tr("Esc")}</Kbd>
              </span>
            </Button>
            {hears && !(out && !typing) && (
              <Button variant="plain" onClick={() => type(!typing)} disabled={busy || hearing}>
                {typing ? tr("Speak instead") : tr("Type instead")}
              </Button>
            )}
          </header>

          {/* The stage: the sphere and the words, or a box to type into, in the middle of the room it has. When the sheet
              comes up the room gets smaller, and the sphere with it (it is sized by the stage's own height, and leaves
              room under it for four lines of words). */}
          <div className={`flex min-h-0 flex-1 flex-col overscroll-contain [container-type:size] ${typing ? "overflow-y-auto" : "overflow-hidden"}`}>
            <div className={`my-auto flex w-full flex-col items-center px-4 ${review && !typing ? "py-2" : "pt-2 pb-4"}`}>
              {typing ? (
                <div className="w-full max-w-[600px] pt-4">{typeBox}</div>
              ) : (
                <>
                  <canvas ref={canvas} aria-hidden="true" className={`flex-none ${resting ? "text-ink-4" : "text-ink"} ${review ? "size-[min(240px,84cqh)]" : "size-[min(240px,56cqh,100cqh_-_150px)]"}`} />
                  <p className={`tabular mt-1 min-h-[18px] text-caption text-ink-3 ${review ? "hidden" : ""}`}>{caption}</p>
                  <p
                    aria-live="off"
                    className={`mt-2 line-clamp-4 min-h-[52px] w-full max-w-[560px] text-center text-headline font-medium text-balance transition-colors duration-(--duration-base) ${
                      busy ? "text-ink-3" : ""
                    } ${review ? "hidden" : ""}`}
                  >
                    {resting && !review ? (
                      <Spent todayKey={todayKey} />
                    ) : problem && phase !== "listening" && !review ? (
                      <span className="text-callout font-normal text-ink-2">{problem.message}</span>
                    ) : said || saying ? (
                      <>
                        <span>{said}</span>
                        {saying && <span className="text-ink-3"> {saying}</span>}
                      </>
                    ) : hint ? (
                      <span key={hint[0]} className="block animate-[fade_var(--duration-base)_var(--ease-out)_both] font-normal">
                        <span className="block text-callout text-ink-2">{hint[0]}</span>
                        {hint[1] && <span className="mt-1.5 block text-footnote text-ink-3">{hint[1]}</span>}
                      </span>
                    ) : null}
                  </p>
                </>
              )}
            </div>
          </div>

          {/* The foot: the next step, in the middle, on the same white (the sheet brings its own). */}
          <div className={`flex-none items-center justify-center gap-2 px-4 pt-2 pb-[max(1rem,env(safe-area-inset-bottom))] ${review ? "hidden" : "flex"}`}>
            {n > 0 && !review && (
              <Button size="lg" variant={resting ? "primary" : undefined} data-next={resting || undefined} onClick={() => setReview(true)} className="max-sm:flex-1">
                {trn(n, "Review {n} task", "Review {n} tasks")}
              </Button>
            )}
            {resting ? (
              // Speaking is over for today: a task written by hand is the way on (the tasks already sorted come first).
              !n && (
                <Button size="lg" variant="primary" data-next onClick={onNewTask} className="gap-2 max-sm:flex-1">
                  <PlusIcon size={14} />
                  {tr("New task")}
                </Button>
              )
            ) : typing ? (
              <Button size="lg" variant="primary" data-next disabled={busy || !text.trim()} onClick={() => sort(text)} className="max-sm:flex-1">
                {tr("Sort into tasks")}
              </Button>
            ) : problem?.audio && phase === "idle" ? (
              <>
                <Button size="lg" onClick={() => listen()} className="gap-2 max-sm:flex-1">
                  <SkyMark />
                  {tr("Speak again")}
                </Button>
                <Button size="lg" variant="primary" data-next onClick={() => hear(problem.audio!)} className="max-sm:flex-1">
                  {tr("Try again")}
                </Button>
              </>
            ) : phase === "listening" ? (
              <Button size="lg" variant="primary" data-next onClick={stop} aria-label={tr("Done speaking")} className="gap-2 max-sm:flex-1">
                {tr("Done|speaking")}
                <span className="pointer-coarse:hidden">
                  <kbd className="inline-flex h-5 min-w-5 items-center justify-center rounded-[5px] bg-on-primary/18 px-1.5 font-sans text-caption-2 font-medium">↵</kbd>
                </span>
              </Button>
            ) : (
              <Button size="lg" variant="primary" data-next disabled={busy || hearing || out} onClick={() => listen()} className="gap-2 max-sm:flex-1">
                <SkyMark />
                {tr("Speak again")}
              </Button>
            )}
          </div>

          {/* The sheet: it comes up from under the screen and lifts the stage with it, never past half the screen (a long
              list scrolls inside) unless half is too little for two tasks (a phone on its side): then up to 280px, the
              sphere still in sight. Its handle pulls it back down (the tasks stay, a button on the stage brings them back). */}
          <Rise open={review}>
            <section
              role="dialog"
              aria-label={tr("Tasks to add")}
              aria-busy={busy}
              className="mx-auto flex max-h-[max(50dvh,min(100dvh_-_140px,280px))] w-full max-w-[720px] flex-col overflow-hidden rounded-t-[24px] bg-elevated pb-[env(safe-area-inset-bottom)] shadow-[0_0_0_1px_var(--line),var(--shadow-rise)]"
              style={pull ? { transform: `translateY(${pull}px)` } : { transition: "transform var(--duration-base) var(--ease-out)" }}
            >
              <div onPointerDown={hold} aria-hidden="true" className="flex h-6 flex-none cursor-grab touch-none items-end justify-center active:cursor-grabbing">
                <span className="h-[5px] w-10 rounded-full bg-line-2" />
              </div>
              <header onPointerDown={(e) => !(e.target as HTMLElement).closest("button") && hold(e)} className="flex h-14 flex-none touch-none items-center gap-3 pr-3 pl-5">
                {busy && <span aria-hidden="true" className="size-4 flex-none animate-spin rounded-full border-[1.5px] border-line-2 border-t-ink" />}
                <div className="min-w-0 flex-1">
                  <h2 className="truncate text-headline font-semibold">{busy ? doing : n ? trn(n, "{n} task to add", "{n} tasks to add") : tr("Nothing to add yet")}</h2>
                  {!busy && n > 0 && <p className="truncate text-caption text-ink-3">{tr("Edit a task, change its day, or leave it out.")}</p>}
                </div>
                <IconButton label={tr("Close")} onClick={discard} className="shadow-[inset_0_0_0_1px_var(--line-2)]">
                  <XIcon size={14} />
                </IconButton>
              </header>

              <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain border-t border-line">
                <ul aria-label={tr("Tasks to add")}>
                  {drafts.map((d, i) => (
                    <li
                      key={d.key}
                      onAnimationEnd={() => d.fresh && setDrafts((list) => list.map((x) => (x.key === d.key ? { ...x, fresh: false } : x)))}
                      style={d.fresh ? { animationDelay: `${120 + i * 70}ms` } : undefined}
                      className={`flex min-h-[52px] items-center gap-2 border-b border-line pr-3 pl-5 ${d.fresh ? "summary-in" : ""}`}
                    >
                      <AutoTextarea
                        value={d.title}
                        onChange={(e) => setDrafts((list) => list.map((x) => (x.key === d.key ? { ...x, title: e.target.value.replace(/\n/g, " ") } : x)))}
                        maxLength={500}
                        aria-label={tr("Task")}
                        dir="auto"
                        className="-ml-2 min-w-0 flex-1 rounded-sm px-2! py-1.5! text-[16px] leading-[22px] text-ink transition-shadow duration-(--duration-fast) hover:shadow-ring-line focus-visible:bg-surface-2 focus-visible:shadow-ring-line-2"
                      />
                      <Button
                        size="sm"
                        aria-haspopup="menu"
                        aria-label={tr("Day: {day}. Change", { day: dayLabel(d.date) })}
                        onClick={(e) => setDayMenu({ key: d.key, anchor: e.currentTarget.getBoundingClientRect(), trigger: e.currentTarget })}
                        className="flex-none gap-1 pr-2"
                      >
                        {dayLabel(d.date)}
                        <ChevronDown size={11} className="text-ink-3" />
                      </Button>
                      <IconButton size="sm" label={tr("Leave out “{title}”", { title: d.title })} tip={tr("Leave out")} onClick={() => setDrafts((list) => list.filter((x) => x.key !== d.key))} className="flex-none">
                        <XIcon size={13} />
                      </IconButton>
                    </li>
                  ))}
                  {/* While it sorts: lines where the tasks will be. */}
                  {busy &&
                    [72, 54, 63].map((w, i) => (
                      <li key={`wait-${i}`} aria-hidden="true" className="flex h-[52px] items-center justify-between gap-6 border-b border-line pr-5 pl-5 last:border-0">
                        <span className="skeleton h-3 rounded-full" style={{ width: `${w}%`, animationDelay: `${i * 140}ms` }} />
                        <span className="skeleton h-3 w-14 flex-none rounded-full" style={{ animationDelay: `${i * 140 + 70}ms` }} />
                      </li>
                    ))}
                </ul>
                {problem && !busy && <p className="px-5 py-4 text-body text-ink-2">{problem.message}</p>}
                {/* Why there's no speaking more: said once, quietly, under the tasks. */}
                {out && !problem && !busy && n > 0 && <p className="px-5 py-3 text-footnote text-pretty text-ink-3">{limitMessage(todayKey)}</p>}
              </div>

              <footer className="flex min-h-16 flex-none items-center gap-2 border-t border-line px-5 py-3">
                {confirming ? (
                  <>
                    <span className="min-w-0 flex-1 text-body text-ink">{trn(n, "Leave without adding this task?", "Leave without adding these {n} tasks?")}</span>
                    <Button size="lg" data-next autoFocus onClick={() => setConfirming(false)}>
                      {tr("Keep")}
                    </Button>
                    <Button size="lg" variant="danger-quiet" onClick={close}>
                      {tr("Leave")}
                    </Button>
                  </>
                ) : (
                  <>
                    {problem?.again && !busy ? (
                      <Button size="lg" data-next={!(n > 0 && !busy) || undefined} onClick={() => sort(problem.again!)} className="max-sm:flex-1">
                        {tr("Try again")}
                      </Button>
                    ) : (
                      <Button size="lg" data-next={!(n > 0 && !busy) || undefined} disabled={busy || out} onClick={more} className="gap-2 max-sm:flex-1">
                        {!typing && <SkyMark />}
                        {typing ? tr("Type more") : n ? tr("Speak more") : tr("Speak again")}
                      </Button>
                    )}
                    <span className="flex-1 max-sm:hidden" />
                    <Button size="lg" variant="primary" data-next={(n > 0 && !busy) || undefined} disabled={!n || busy} onClick={add} className="gap-2 max-sm:flex-1">
                      {n ? trn(n, "Add {n} task", "Add {n} tasks") : tr("Add tasks")}
                      {n > 0 && !busy && (
                        <span className="pointer-coarse:hidden">
                          <kbd className="inline-flex h-5 min-w-5 items-center justify-center rounded-[5px] bg-on-primary/18 px-1.5 font-sans text-caption-2 font-medium">↵</kbd>
                        </span>
                      )}
                    </Button>
                  </>
                )}
              </footer>
            </section>
          </Rise>
        </>
      )}

      {/* For assistive tech: what state the screen is in, without reading every word as it is heard. */}
      <p role="status" className="sr-only">
        {doing ||
          (phase === "listening"
            ? tr("Listening")
            : problem
              ? problem.message
              : n
                ? trn(n, "{n} task ready to add", "{n} tasks ready to add")
                : resting
                  ? tr("Today’s AI tokens are used up")
                  : "")}
      </p>

      {openDayMenu && dayMenu && <Menu anchor={dayMenu.anchor} trigger={dayMenu.trigger} align="end" label={tr("Day")} entries={dayEntries(openDayMenu)} onClose={() => setDayMenu(null)} />}
      {calendar && calendarDraft && (
        // Any day at all: a month to pick from, opened from the day's menu.
        <Popover anchor={calendar.anchor} trigger={calendar.trigger} align="end" label={tr("Pick a date")} onClose={() => setCalendar(null)} className="w-[268px] p-2.5">
          <MiniMonth
            year={calendar.y}
            month={calendar.m}
            selected={calendarDraft.date}
            todayKey={todayKey}
            byDate={() => []}
            onShift={(k) => setCalendar((c) => (c ? { ...c, y: new Date(c.y, c.m + k, 1).getFullYear(), m: new Date(c.y, c.m + k, 1).getMonth() } : c))}
            onSelect={(date) => {
              setDrafts((list) => list.map((x) => (x.key === calendar.key ? { ...x, date } : x)));
              setCalendar(null);
            }}
          />
        </Popover>
      )}
    </div>,
    document.body,
  );
}

/**
 * Today's tokens are used up: said once, calmly, with when speaking is back and what can be done meanwhile (on a
 * computer as large as the words said under the sky).
 */
function Spent({ todayKey, desk = false }: { todayKey: string; desk?: boolean }) {
  const { time, tomorrow } = backAgain(todayKey);
  return (
    <span className="block animate-[fade_var(--duration-base)_var(--ease-out)_both]">
      <span className={`block text-ink ${desk ? "text-[17px] leading-6" : "text-callout"}`}>{tr("Today’s AI tokens are used up")}</span>
      <span className="mt-1.5 block text-footnote font-normal text-pretty text-ink-3">
        {tomorrow
          ? tr("Speaking is back tomorrow at {time}. Until then, add tasks by hand.", { time })
          : tr("Speaking is back at {time}. Until then, add tasks by hand.", { time })}
      </span>
    </span>
  );
}

/**
 * Something that comes up from under the screen and takes its place in it, pushing what's above it up (and letting it
 * back down as it leaves). Its height opens from nothing to what it holds; it is in the page only while it's up or on
 * its way.
 */
function Rise({ open, children }: { open: boolean; children: React.ReactNode }) {
  const [mounted, setMounted] = useState(open);
  const [up, setUp] = useState(false);
  if (open && !mounted) setMounted(true);
  useEffect(() => {
    if (!open) {
      setUp(false);
      // With reduced motion nothing slides, so nothing tells when it's gone: it goes at once.
      if (reducedMotion()) setMounted(false);
      return;
    }
    // Two frames: the closed state has to be on screen before it can open from it.
    let id = requestAnimationFrame(() => {
      id = requestAnimationFrame(() => setUp(true));
    });
    return () => cancelAnimationFrame(id);
  }, [open]);
  if (!mounted) return null;
  return (
    <div
      // (on its way down it is out of reach: the focus and assistive tech stay with the stage)
      inert={!open}
      className="grid flex-none px-0 transition-[grid-template-rows] duration-[520ms] ease-[cubic-bezier(0.16,1,0.3,1)] motion-reduce:transition-none"
      style={{ gridTemplateRows: up ? "1fr" : "0fr" }}
      onTransitionEnd={(e) => e.target === e.currentTarget && !open && setMounted(false)}
    >
      <div className="min-h-0 overflow-hidden pt-4">{children}</div>
    </div>
  );
}
