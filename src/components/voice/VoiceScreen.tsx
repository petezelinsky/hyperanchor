"use client";

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { createPortal, flushSync } from "react-dom";
import { allowanceResets, LISTEN_LEAST, LISTEN_SECONDS, speakableSeconds } from "@/lib/allowance";
import { formatMedium, formatTime, parseYmd, relativeDay, ymd, type WeekStart } from "@/lib/dates";
import type { TaskDraft, Usage } from "@/lib/types";
import { DRAFT_TEXT_MAX as TEXT_MAX } from "@/lib/validate";
import { m, tr, trn } from "@/lib/i18n";
import { AutoTextarea } from "../AutoTextarea";
import { CheckIcon, PlusIcon, XIcon } from "../icons";
import { reducedMotion } from "../motion";
import { SKY_BANDS, type SkyMode } from "../sky/engine";
import { murmur } from "../sky/murmur";
import { Sky } from "../sky/Sky";
import { SkyMark } from "../sky/SkyMark";
import { Button, Kbd } from "../ui";
import { canListen, Dictation, spokenLanguage, type StopReason } from "./dictation";
import { land, type Arrival } from "./landing";
import { canMeter, keepAudio, Meter, restAudio } from "./meter";
import { canRecord, Recorder, type Recorded, type RecordStop } from "./recorder";
import { SpokenWords } from "./SpokenWords";

/** A task found in what was said, and added at once; `fresh` until it has come in once. */
type Added = TaskDraft & { key: number; fresh?: boolean };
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

/** Today's tokens ran out on the way: said in place of the tasks. */
function limitMessage(todayKey: string) {
  const { time, tomorrow } = backAgain(todayKey);
  return tomorrow
    ? tr("That’s all of today’s AI tokens. Speaking is back tomorrow at {time}.", { time })
    : tr("That’s all of today’s AI tokens. Speaking is back at {time}.", { time });
}
/**
 * The least time the sky spends thinking: long enough for its clouds to drift a little, so the pause reads as thought,
 * not as a stall.
 */
const THINK_MS = 1900;

/**
 * Every screen tall enough, phones too: the sky at the top, the words under it, and the tasks added coming in right
 * under it. A phone on its side (and any window too short for that) keeps the sky in the middle and only says how many
 * were added.
 */
const DESK = "(min-height: 500px)";
/**
 * How long the added tasks show before the screen closes by itself (ms): time to see them come in and read them, a
 * little longer the more there are.
 */
const shownMs = (n: number) => Math.min(3200, 1700 + 250 * n);
/** Beside its tasks the sky is this much smaller (the dots keep their size). */
const SMALL = 0.54;
/** While it writes down or finds the tasks, a way out shows after this long (ms). */
const PATIENCE = 4000;
/** A voice acted out for the sky, while words come and there's no microphone to read. */
const acted = new Float32Array(SKY_BANDS);
/** The computer's buttons at the foot: round, and one size. */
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
 * The starry sky listens (../sky): the voice spreads over its stars as clouds of light, and each word comes into focus
 * under it. Once the person stops, clouds drift through the stars while the words are written down and the tasks
 * found; when they are, the stars flare and the tasks found are tasks, at once, with nothing to look over or approve:
 * the sky steps up and gets smaller, and the words said become the tasks, as the cards they now are, right under it.
 * (A phone on its side, or any window too short for that, keeps the sky in the middle and only says how many were
 * added.) A moment later the screen closes by itself (a click anywhere closes it at once), the tasks come into their
 * lists, and one Undo takes them all back.
 * Listening ends with Done, after a long silence, or at a minute, counted down over its last seconds; then what was
 * said is written down and sorted by itself. Near the end of the day's AI tokens it runs only as long as what's left can
 * hear and sort, and once they're used up the screen says when speaking is back and offers a task written by hand.
 * Typing (or pasting) works the same way, and takes over where the browser can't listen. Cancel (Esc) leaves at any
 * step: what was on its way to the server is dropped, and nothing is added.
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
  /** The tasks found, the moment they are found: they are tasks now (the page says so once the screen has closed). */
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
  // The tasks added (once they are, nothing is left to do here).
  const [added, setAdded] = useState<Added[]>([]);
  const [problem, setProblem] = useState<Problem>(null);
  // What's left of today's tokens, as last heard (null: not known); and whether a call was refused for want of them.
  const [left, setLeft] = useState<number | null>(known);
  const [spent, setSpent] = useState(false);
  // Today's tokens are used up (or too few are left for even a short note): nothing more can be heard or sorted today.
  const out = spent || (left !== null && speakableSeconds(left) < LISTEN_LEAST);
  // How long this listening may run, in seconds: a minute, or what's left of today's tokens can pay for.
  const [cap, setCap] = useState(LISTEN_SECONDS);

  const dialog = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  const dictation = useRef<Dictation | null>(null);
  const recorder = useRef<Recorder | null>(null);
  const meter = useRef<Meter | null>(null);
  const [elapsed, setElapsed] = useState(0);
  const alive = useRef(true);
  const nextKey = useRef(1);
  // What's on its way to the server (being written down, or sorted into tasks), so that it can be dropped.
  const work = useRef<AbortController | null>(null);
  // What had the focus as the screen opened (it gets it back as the screen closes).
  const [opener] = useState(() => (typeof document !== "undefined" ? document.activeElement : null));
  // Latest values for handlers that outlive a render (recognition callbacks, key listeners).
  const latest = useRef({ todayKey, weekStart, added, phase, typing, text, problem, left, out, desk, speaking, onAdd });
  latest.current = { todayKey, weekStart, added, phase, typing, text, problem, left, out, desk, speaking, onAdd };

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
   * Sends `words` to be sorted; the tasks that come back are added at once. Spoken, the sky thinks for at least a
   * moment, flares, and the tasks come in; typed, they come when they're found.
   */
  const sort = useCallback(async (words: string) => {
    const clean = words.trim();
    if (!clean) return;
    drop();
    if (clean.length > TEXT_MAX) {
      setPhase("idle");
      return setProblem({ message: tr("That’s too much for one go. Sort it in two or three parts.") });
    }
    const run = new AbortController();
    work.current = run;
    const { signal } = run;
    const spoken = !latest.current.typing;
    const began = performance.now();
    setPhase("sorting");
    setProblem(null);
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
        // Spoken: the tasks wait for the sky to have thought for a moment, then come in as it flares.
        if (spoken) {
          const wait = THINK_MS - (performance.now() - began);
          if (wait > 0) await new Promise((r) => setTimeout(r, wait));
          if (signal.aborted) return;
        }
        const ready = tasks
          .map(({ title, description, date }) => ({ title: title.replace(/\s+/g, " ").trim(), description, date }))
          .filter((t) => t.title);
        // (On a computer the words stay where they were said, to become the tasks.)
        if (!latest.current.desk) setSaid("");
        setText("");
        if (ready.length) {
          // They are tasks now, at once: nothing to look over or approve.
          latest.current.onAdd(ready);
          setAdded(ready.map((t) => ({ ...t, key: nextKey.current++, fresh: true })));
        } else setProblem({ message: tr("No tasks in that. Say what you need to do, and when.") });
      }
    } catch {
      if (signal.aborted) return;
      setProblem({ message: tr("You’re offline. What you said is kept: try again when you’re back."), again: clean });
    }
    if (signal.aborted) return;
    work.current = null;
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

  /** Starts listening, for a minute at most (less when today's tokens are running low). */
  const listen = useCallback(() => {
    drop();
    dictation.current?.cancel();
    hush();
    setProblem(null);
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

  // The tasks are added: once they've been seen, the screen closes by itself.
  useEffect(() => {
    if (!added.length) return;
    const id = setTimeout(close, shownMs(added.length));
    return () => clearTimeout(id);
  }, [added.length, close]);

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

  // Today's tokens are used up: the sky rests, gray and still, until they start over.
  const resting = out && phase === "idle" && !typing;

  // Esc leaves (nothing is added unless it already was); Enter is the next step: done speaking (or, once the tasks are
  // added, closing).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const l = latest.current;
      if (e.key === "Escape") {
        e.preventDefault();
        return close();
      }
      if (e.key !== "Enter" || e.shiftKey || e.altKey) return;
      const target = e.target as HTMLElement;
      if (target instanceof HTMLTextAreaElement) {
        // In the box for typing, Enter is a new line and ⌘/Ctrl Enter sorts.
        if (target !== field.current || !(e.metaKey || e.ctrlKey)) return;
        e.preventDefault();
        return void sort(l.text);
      }
      // A focused button answers Enter by itself.
      if (target instanceof HTMLButtonElement) return;
      e.preventDefault();
      if (l.added.length) close();
      else if (l.phase === "listening") stop();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [close, sort, stop]);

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

  const dayLabel = (key: string) => relativeDay(key, todayKey) ?? formatMedium(parseYmd(key));

  const n = added.length;
  const busy = phase === "sorting";
  const hearing = phase === "hearing";

  // ── The sky (computers and phones), the words said, and the tasks they become

  // The tasks are added: on a computer (and a phone held upright) they come in under a smaller sky, which flares as they
  // do; on a phone on its side the sky stays where it is and says how many.
  const up = added.length > 0;
  const lifted = desk && up && !typing;
  const fresh = added.some((d) => d.fresh);
  const skyMode: SkyMode = resting ? "off" : phase === "listening" ? "voice" : busy || hearing ? "think" : up && fresh ? "found" : "rest";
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
  const step = phase === "listening" ? "listen" : working ? "work" : up ? "added" : typing ? "type" : resting ? "rest" : "idle";
  // When the focus was on a button the step took away, it goes to the new step's next button, so the keyboard goes on
  // from where the person is. Focus anywhere else is left where it is.
  const stepWas = useRef(step);
  useLayoutEffect(() => {
    const from = stepWas.current;
    stepWas.current = step;
    const root = dialog.current;
    if (from === step || !root) return;
    const at = document.activeElement;
    if (at && at !== document.body && at !== root && (!root.contains(at) || reachable(at))) return;
    (nextIn(root) ?? root).focus({ preventScroll: true });
  }, [step]);

  // The words said become the tasks: new rows land once (and a moment later they're no longer new).
  const landed = useRef(new Set<number>());
  useLayoutEffect(() => {
    const root = dialog.current;
    if (!desk || !up || !root) return;
    const arriving = added.filter((d) => d.fresh && !landed.current.has(d.key));
    if (!arriving.length) return;
    for (const d of arriving) landed.current.add(d.key);
    const rows = arriving.flatMap((d): Arrival[] => {
      const row = root.querySelector<HTMLElement>(`[data-added="${d.key}"]`);
      const card = row?.querySelector<HTMLElement>("[data-card]");
      const title = row?.querySelector<HTMLElement>("[data-title]");
      const day = row?.querySelector<HTMLElement>("[data-day]");
      return row && card && title && day ? [{ row, card, title, day, label: dayLabel(d.date), rest: [...row.querySelectorAll("[data-rest]")] }] : [];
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
    // a word clipped at the top of the words (said long ago) has no place to fly from
    land(rows, spoken, (el) => el.getBoundingClientRect().bottom > top + 4);
  }, [desk, up, added, typing]);
  useEffect(() => {
    if (!desk || !fresh) return;
    const id = setTimeout(() => setAdded((list) => list.map((d) => (d.fresh ? { ...d, fresh: false } : d))), 1600);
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
  // What to say: a quiet line under the sky, and an example under it, smaller still (or, with few tokens left, how long
  // there is to speak).
  const hint: [string, string] | null =
    phase === "listening"
      ? [
          tr("Say what you’re going to do, and when."),
          cap < LISTEN_SECONDS
            ? trn(cap, "Few AI tokens left today: up to {n} second this time.", "Few AI tokens left today: up to {n} seconds this time.")
            : tr("“Call the bank tomorrow morning, book the dentist on Friday.”"),
        ]
      : typing || hearing || busy || up
        ? null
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
        disabled={busy || up}
        autoFocus={!hears}
        aria-label={tr("What you need to do")}
        placeholder={tr("Tomorrow morning call the bank. On Friday book the dentist…")}
        // (a phone's field keeps 16px type, or the phone zooms in on it)
        className={`mt-4 max-h-[36dvh] min-h-[112px] overflow-y-auto! rounded-lg bg-surface-2 p-3.5! leading-6 shadow-ring-line focus-visible:shadow-ring-line-2 ${desk ? "text-callout" : "text-[16px]"}`}
      />
    </>
  );

  /**
   * The computer's foot: the next step, as round buttons in the middle (or the line saying what it is doing, or what was
   * added), and how long it waits to come in. The step's next button is marked (`data-next`).
   */
  const deskFoot = (): [number, React.ReactNode] => {
    const cancel = (
      <Button size="lg" onClick={close} className={QUIET}>
        {tr("Cancel")}
      </Button>
    );
    const retry = problem?.audio ? () => hear(problem.audio!) : problem?.again ? () => sort(problem.again!) : null;
    switch (step) {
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
      case "added":
        // (once the tasks have come in)
        return [typing ? 300 : 750, <AddedNote key="added" n={n} />];
      case "type":
        // (the box to type in is the next step here)
        return [
          0,
          <>
            {cancel}
            <Button size="lg" variant="primary" disabled={!text.trim()} onClick={() => sort(text)} className={PILL}>
              {tr("Sort into tasks")}
            </Button>
          </>,
        ];
      case "rest":
        // Speaking is over for today: a task written by hand is the way on.
        return [
          0,
          <>
            {cancel}
            <Button size="lg" variant="primary" data-next onClick={onNewTask} className={PILL}>
              <PlusIcon size={14} />
              {tr("New task")}
            </Button>
          </>,
        ];
      default:
        return [
          0,
          <>
            {cancel}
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
        {hears && !(out && !typing) && !up && (
          <Button variant="plain" onClick={() => type(!typing)} disabled={working} className="absolute! top-4 right-4">
            {typing ? tr("Speak instead") : tr("Type instead")}
          </Button>
        )}

        {typing ? (
          // typed tasks take the box's place once they're found
          !up && (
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
              ) : said || saying ? (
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

        {/* The tasks added, right under the sky (or where the typing was), as they lie in their lists. */}
        {up && (
          // (as wide as the screen, so the words flying in from where they were said aren't cut off at its sides)
          <div data-rows="" className={`absolute inset-x-0 bottom-[134px] overflow-y-auto overscroll-contain py-1 ${typing ? "top-(--top)" : "top-[calc(var(--top)_+_var(--sky)_*_0.62)]"}`}>
            <ul aria-label={tr("Tasks added")} className="mx-auto flex w-full max-w-[584px] flex-col gap-1.5 px-3">
              {added.map((d) => (
                <AddedRow key={d.key} task={d} day={dayLabel(d.date)} />
              ))}
            </ul>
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
      // The tasks are added: nothing is left to do here, and a click anywhere closes the screen at once.
      onClick={up ? close : undefined}
      className="fixed inset-0 z-[90] flex animate-[fade_var(--duration-base)_var(--ease-out)_both] flex-col bg-surface outline-none"
    >
      {desk ? (
        desktop()
      ) : (
        <>
          <header className="flex h-[52px] flex-none items-center justify-between gap-2 px-3">
            <Button onClick={close} className="gap-2 pl-2.5">
              <XIcon size={14} />
              {tr("Cancel")}
              <span className="pointer-coarse:hidden">
                <Kbd>{tr("Esc")}</Kbd>
              </span>
            </Button>
            {hears && !(out && !typing) && !up && (
              <Button variant="plain" onClick={() => type(!typing)} disabled={busy || hearing}>
                {typing ? tr("Speak instead") : tr("Type instead")}
              </Button>
            )}
          </header>

          {/* The stage: the sky and the words, or a box to type into, in the middle of the room it has (the sky is sized by
              the stage's own height, and leaves room under it for four lines of words). */}
          <div className={`flex min-h-0 flex-1 flex-col overscroll-contain [container-type:size] ${typing ? "overflow-y-auto" : "overflow-hidden"}`}>
            <div className="my-auto flex w-full flex-col items-center px-4 pt-2 pb-4">
              {typing ? (
                <div className="w-full max-w-[600px] pt-4">
                  {typeBox}
                  {up ? (
                    <p className="mt-4">
                      <AddedNote n={n} />
                    </p>
                  ) : (
                    problem && !busy && <p className="mt-3 text-body text-pretty text-ink-2">{problem.message}</p>
                  )}
                </div>
              ) : (
                <>
                  <div aria-hidden="true" className="size-[min(320px,60cqh,100cqh_-_150px)] flex-none">
                    <Sky mode={skyMode} listen={hearSky} className="size-full" />
                  </div>
                  <p className="tabular mt-1 min-h-[18px] text-caption text-ink-3">{caption}</p>
                  <p
                    aria-live="off"
                    className={`mt-2 line-clamp-4 min-h-[52px] w-full max-w-[560px] text-center text-headline font-medium text-balance transition-colors duration-(--duration-base) ${
                      busy ? "text-ink-3" : ""
                    }`}
                  >
                    {up ? (
                      <AddedNote n={n} />
                    ) : resting ? (
                      <Spent todayKey={todayKey} />
                    ) : problem && phase !== "listening" ? (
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

          {/* The foot: the next step, in the middle, on the same white (none once the tasks are added). */}
          <div className="flex min-h-[calc(44px_+_max(1.5rem,env(safe-area-inset-bottom)_+_0.5rem))] flex-none items-center justify-center gap-2 px-4 pt-2 pb-[max(1rem,env(safe-area-inset-bottom))]">
            {up ? null : resting ? (
              // Speaking is over for today: a task written by hand is the way on.
              <Button size="lg" variant="primary" data-next onClick={onNewTask} className="gap-2 max-sm:flex-1">
                <PlusIcon size={14} />
                {tr("New task")}
              </Button>
            ) : typing ? (
              <Button size="lg" variant="primary" data-next disabled={busy || !text.trim()} onClick={() => sort(text)} className="max-sm:flex-1">
                {tr("Sort into tasks")}
              </Button>
            ) : (problem?.audio || problem?.again) && phase === "idle" ? (
              <>
                <Button size="lg" disabled={out} onClick={() => listen()} className="gap-2 max-sm:flex-1">
                  <SkyMark />
                  {tr("Speak again")}
                </Button>
                <Button size="lg" variant="primary" data-next onClick={() => (problem.audio ? hear(problem.audio) : sort(problem.again!))} className="max-sm:flex-1">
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
        </>
      )}

      {/* For assistive tech: what state the screen is in, without reading every word as it is heard. */}
      <p role="status" className="sr-only">
        {doing ||
          (phase === "listening"
            ? tr("Listening")
            : up
              ? trn(n, "{n} task added", "{n} tasks added")
              : problem
                ? problem.message
                : resting
                  ? tr("Today’s AI tokens are used up")
                  : "")}
      </p>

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
 * A task just added, as it lies in its list: its open box, its words (and its note, if it has one), and its day. Its
 * parts are marked for the landing (landing.ts): the card, the title, the day, and the rest.
 */
function AddedRow({ task, day }: { task: Added; day: string }) {
  return (
    <li data-added={task.key} className="relative flex min-h-[50px] items-center gap-3 py-2 pr-3.5 pl-3">
      <span data-card="" aria-hidden="true" className="absolute inset-0 rounded-[12px] bg-surface shadow-[inset_0_0_0_1px_var(--line)]" />
      <span data-rest="" aria-hidden="true" className="relative size-[18px] flex-none rounded-full border-[1.5px] border-check-ring bg-surface" />
      <span className="relative min-w-0 flex-1">
        <span data-title="" dir="auto" className="line-clamp-2 text-callout leading-[22px] text-ink">
          {task.title}
        </span>
        {task.description && (
          <span data-rest="" dir="auto" className="block truncate text-footnote text-ink-3">
            {task.description}
          </span>
        )}
      </span>
      <span data-day="" className="relative flex-none text-footnote text-ink-3">
        {day}
      </span>
    </li>
  );
}

/** "✓ 3 tasks added": said once they are tasks. */
function AddedNote({ n }: { n: number }) {
  return (
    <span className="inline-flex items-center gap-1.5 text-callout font-normal text-ink-2">
      <CheckIcon size={12} />
      {trn(n, "{n} task added", "{n} tasks added")}
    </span>
  );
}
