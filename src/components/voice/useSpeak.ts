"use client";

import { useEffect, useMemo, useRef, useState, type RefObject } from "react";
import type { WeekStart } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import type { Task, TaskDraft } from "@/lib/types";
import { arriveOnRender, foldAway, prepareFlip } from "../motion";
import { comeIn, endArrival, freshen, goOut } from "./arrival";
import { limitMessage, PROBLEMS } from "./problems";
import type { Piece } from "./recorder";
import { Talk, type Made, type TalkFailure, type TalkHost } from "./talk";

/*
 * Speak, as the app holds it: one calm movement from the voice to the list.
 *
 * While the person talks, the screen (VoiceScreen.tsx) has the whole window and stands still. Each task goes into their
 * list the moment it is known (talk.ts), behind that screen, where nobody has to watch things come and go; a line on the
 * screen counts them. When they press Done, the screen waits a second or so for the last ones, while the list gets ready
 * behind it just as it will stay. Then the sky turns into the new tasks there (arrival.ts), and that is the only time
 * anything moves. A task that takes longer still comes into the list softly, by itself.
 */

/**
 * Where the screen is: not there; the whole window; the whole window, Done (what was said last is on its way into the
 * list); turning into the new tasks in the list, which is there to use again; or fading out, with nothing to show there.
 */
export type SpeakStage = "off" | "sky" | "settling" | "landing" | "leaving";

/**
 * What has just been said, as the Day view shows it: these tasks lead the list of `day`, in the order they were said,
 * whatever day they are for (one for another day carries its date). They stay there for as long as the person looks at
 * that list; the next time it comes on, each task is on its own day.
 */
export type Spoken = { day: string; ids: string[] };

/** What the open screen lends: it is told what each phrase was, and can make its sky flare, be ended, and be muted. */
export type SpeakScreen = {
  heard?: (n: number, text: string) => void;
  flare?: () => void;
  /** As if Done was pressed. */
  done?: () => void;
  /** Nothing more can be heard: the microphone closes. */
  hush?: () => void;
};

type Undo = { run: () => boolean; done: string };

/** What Speak needs from the app; read only when something happens, so it is always the latest. */
export type SpeakApp = {
  tasks: Record<string, Task>;
  todayKey: string;
  weekStart: WeekStart;
  /** The day of a task said without one: the day on screen. */
  day: string;
  /** The task whose words are being changed by hand. */
  editing: string | null;
  create: (task: TaskDraft & { done: boolean; position: number }) => string;
  edit: (id: string, patch: Partial<TaskDraft> & { position?: number }) => void;
  remove: (id: string) => void;
  /** Puts a removed task back as it was. */
  restore: (task: Task) => void;
  /** The place at the top of a day. */
  atTop: (date: string) => number;
  /**
   * The list of `day` comes on, from its top. What it answers leads back to the page the person was on; null: there is
   * no list to show (in focus they stay with their task).
   */
  show: (day: string) => (() => void) | null;
  remember: (run: () => boolean, done: string) => Undo;
  undoThis: (u: Undo) => void;
  /** Says something at the foot of the window; what it answers takes it back. */
  notify: (message: string, action?: { label: string; run: () => void }, stay?: boolean) => () => void;
  /** A day as a message names it ("tomorrow"). */
  dayLabel: (date: string) => string;
  /** The person's latest task titles: the speech model hears their names and terms better for them. */
  titles: () => string[];
  /** Tokens were spent: what's left of today is asked again. */
  onSpent: () => void;
  /** Opens Speak (from a message that offers it). */
  speak: () => void;
};

/**
 * A task of a talk. `asked`: how it was when the server last read the list, so that what the person has changed by hand
 * since then stays as they left it. `lost`: they took it out of the list by hand.
 */
type Entry = { id: string; draft: TaskDraft; asked: TaskDraft; seen: boolean; gone: boolean; lost: boolean };

/** One talk and what came of it. It goes on by itself until all of it is in the list, whatever its screen does. */
export type Said = {
  talk: Talk;
  day: string;
  /** The person's own words (their latest tasks), for the speech model to hear better by: gathered once for a talk. */
  context: string;
  entries: Entry[];
  /** The last place given out on each day. */
  places: Map<string, number>;
  undo: Undo | null;
  /** The person has finished with it. */
  over: boolean;
  /** What of it was typed. */
  typed: string;
  /** Why it had to stop halfway, for today. */
  why: "limit" | "not_configured" | null;
  /** Something is to be said about it, once the screen of another talk has gone. */
  untold: boolean;
};

/** Why nothing came of a talk. */
export type Nothing = "refused" | "silent" | "none";

/**
 * From Done to the list (ms). At least: the words go out first, and the sky takes that in (typed, it has to open first).
 * At most: with some tasks there already the last ones can come later, softly; with none yet, a slow answer isn't worth
 * holding the person up for.
 */
const LEAST = 700;
const LEAST_TYPED = 1300;
const MOST = 2800;
const MOST_EMPTY = 7000;
/** When what was said last isn't sorted by then, the screen says that it is on it (ms), and for long enough to be read. */
const SORTING_AFTER = 420;
const LEAST_SORTING = 1300;
/** At the foot of the window, that it is still being sorted stands for at least so long (ms). */
const LEAST_NOTE = 1200;
/** The tab out of sight for so long (ms): when it is looked at again, the tasks of other days are on their own days. */
const AWAY = 60_000;

const same = (a: TaskDraft, b: TaskDraft) => a.title === b.title && a.description === b.description && a.date === b.date;
const alive = (it: Said) => it.entries.filter((m) => !m.gone);
const nothingIn = (it: Said): Nothing => (it.talk.refused ? "refused" : it.talk.empty ? "silent" : "none");

export function useSpeak(app: RefObject<SpeakApp | null>, tasks: Record<string, Task>) {
  const [stage, setStage] = useState<SpeakStage>("off");
  // Each opening of the screen has a number (it is drawn anew for each).
  const [session, setSession] = useState(0);
  const [spoken, setSpoken] = useState<Spoken | null>(null);
  // Of the talk on the screen: what stands in its way, why nothing came of it, how many of its tasks are in the list.
  const [trouble, setTrouble] = useState<TalkFailure | null>(null);
  const [nothing, setNothing] = useState<Nothing | null>(null);
  const [count, setCount] = useState(0);
  // Something said isn't in the list yet.
  const [pending, setPending] = useState(false);
  // After Done: what was said last is still being sorted.
  const [sorting, setSorting] = useState(false);

  const now = useRef({ stage, spoken });
  // The talks still going on, and the one whose tasks lead the list.
  const talks = useRef<Said[]>([]);
  const leading = useRef<Said | null>(null);
  // The talk on the screen.
  const open = useRef<Said | null>(null);
  // What led the list before Done, and the way back to the page the person was on, for when nothing comes of it.
  const before = useRef<{ it: Said | null; spoken: Spoken | null }>({ it: null, spoken: null });
  const back = useRef<(() => void) | null>(null);
  const settling = useRef<{ since: number; sorting: boolean; timer?: ReturnType<typeof setTimeout> }>({ since: 0, sorting: false });
  // What Cancel has taken out of the list again.
  const canceled = useRef<{ it: Said; tasks: Task[] } | null>(null);
  // What the foot of the window says about a talk whose screen has gone, for as long as it is so.
  const said = useRef<{ it: Said; why: TalkFailure | null; at: number; unsay: () => void } | null>(null);
  const screen = useRef<SpeakScreen>({});
  // What was typed and hasn't become tasks yet: it is there again when the box is.
  const typed = useRef("");
  const typing = useRef(false);

  const act = useMemo(() => {
    const go = (stage: SpeakStage) => {
      now.current.stage = stage;
      setStage(stage);
      setSorting((settling.current.sorting = false));
    };
    /** Whether the screen covers the page: what changes in the list then is out of sight. */
    const covered = () => now.current.stage === "sky" || now.current.stage === "settling";
    const lead = (it: Said | null, spoken: Spoken | null) => {
      leading.current = it;
      now.current.spoken = spoken;
      setSpoken(spoken);
    };
    const changed = () => setPending(talks.current.some((it) => it.talk.pending));
    const counted = (it: Said) => {
      const n = alive(it).length;
      if (it === open.current) setCount(n);
      // (once they are taken back, what Undo says is how many there were)
      if (it.undo && n) it.undo.done = trn(n, "Task removed", "{n} tasks removed");
    };

    /** Done: the list gets ready behind the screen, just as it will be when it comes into sight. */
    const settle = (it: Said) => {
      before.current = { it: leading.current, spoken: now.current.spoken };
      back.current = app.current!.show(it.day);
      if (back.current) lead(it, { day: it.day, ids: alive(it).map((m) => m.id) });
      settling.current.since = performance.now();
      go("settling");
      check();
      setTimeout(() => {
        if (now.current.stage !== "settling" || open.current !== it || ready(it)) return;
        setSorting((settling.current.sorting = true));
      }, SORTING_AFTER);
    };
    /** All of it is in the list, or can't get there for now. */
    const ready = (it: Said) => it.talk.closed || !!it.talk.stuck;
    /** The new tasks are shown. (In focus there is no list to show them in: the screen just leaves.) */
    const land = () => go(back.current ? "landing" : "leaving");
    /** Goes on once what was said last is in the list, or has been waited for long enough. */
    const check = () => {
      clearTimeout(settling.current.timer);
      const it = open.current;
      if (now.current.stage !== "settling" || !it) return;
      const some = alive(it).length > 0;
      const over = ready(it);
      const { since, sorting } = settling.current;
      const wait = over ? (it.typed ? LEAST_TYPED : sorting ? LEAST_SORTING : LEAST) : some ? MOST : MOST_EMPTY;
      const left = wait - (performance.now() - since);
      if (left > 0) settling.current.timer = setTimeout(check, left);
      else if (some) land();
      else if (over) stay(it);
      else go("leaving");
    };
    /** Nothing came of it (yet): the screen stays and says why, and the page behind it is as it was. */
    const stay = (it: Said) => {
      back.current?.();
      back.current = null;
      lead(before.current.it, before.current.spoken);
      if (it.talk.closed) {
        open.current = null;
        if (!it.why) setNothing(nothingIn(it));
      }
      go("sky");
    };

    /** The foot of the window says what stands in the way of a talk whose screen has gone, or (null) that more is to come. */
    const say = (it: Said, why: TalkFailure | null) => {
      it.untold = covered();
      if (it.untold || (said.current?.it === it && said.current.why === why)) return;
      const { notify } = app.current!;
      const unsay = why
        ? notify(tr(PROBLEMS[why === "limit" ? "busy" : why]), { label: tr("Try again"), run: () => it.talk.again() }, true)
        : notify(alive(it).length ? tr("Sorting the rest…") : tr("Sorting what you said…"), undefined, true);
      said.current = { it, why, at: performance.now(), unsay };
    };
    const unsay = (it: Said) => {
      if (said.current?.it !== it) return;
      said.current.unsay();
      said.current = null;
    };
    /** The talk is over and its screen has gone: what came of it is said, with one Undo for all of it. */
    const announce = (it: Said) => {
      const { notify, undoThis, dayLabel, todayKey, speak } = app.current!;
      const note = said.current;
      if (note?.it === it && !note.why) {
        // (words that come and go in a blink only startle)
        const left = LEAST_NOTE - (performance.now() - note.at);
        if (left > 0) return void setTimeout(() => said.current === note && announce(it), left);
      }
      unsay(it);
      it.untold = covered();
      if (it.untold) return;
      const all = alive(it);
      const n = all.length;
      const u = it.undo;
      const stopped = it.why === "limit" ? limitMessage(todayKey) : it.why ? tr(PROBLEMS[it.why]) : "";
      if (n && u) {
        const days = new Set(all.map((m) => m.draft.date));
        const at = days.size === 1 ? dayLabel(all[0].draft.date) : null;
        const added = at ? trn(n, "Added {n} task for {day}", "Added {n} tasks for {day}", { day: at }) : trn(n, "Added {n} task", "Added {n} tasks");
        const more = stopped || (it.talk.refused ? tr("Part of what you said couldn’t be sorted.") : "");
        notify(more ? `${added}. ${more}` : added, { label: tr("Undo"), run: () => undoThis(u) });
      } else if (stopped) notify(stopped);
      else if (!it.entries.length) {
        // Typed: the words are still there to say another way.
        const words = !!it.typed && typed.current.trim() === it.typed;
        notify(tr(PROBLEMS[nothingIn(it)]), { label: words ? tr("Try again") : tr("Speak again"), run: () => ((typing.current = words), speak()) });
      }
    };

    /** Where a talk stands, now that no screen is there to show it. */
    const tell = (it: Said) => {
      if (it.talk.closed) announce(it);
      else if (it.talk.stuck) say(it, it.talk.stuck);
      else if (it.over) say(it, null);
    };

    /**
     * One Undo takes back everything said in one go, however much of it there is by then, and what is still coming. The
     * tasks go out together, and the list closes up.
     */
    const takeBack = (it: Said) => () => {
      const { tasks, remove } = app.current!;
      const left = alive(it).filter((m) => tasks[m.id]);
      it.talk.drop();
      changed();
      unsay(it);
      for (const m of left) m.gone = true;
      counted(it);
      goOut(
        left.map((m) => m.id),
        () => {
          prepareFlip(undefined, true);
          for (const m of left) remove(m.id);
          if (leading.current === it) lead(null, null);
        },
      );
      return left.length > 0;
    };
    /** Not canceled after all: the tasks are there again. */
    const bringBack = (it: Said, list: Task[]) => {
      prepareFlip(undefined, true);
      for (const task of list) {
        app.current!.restore(task);
        arriveOnRender(task.id, comeIn);
        const m = it.entries.find((m) => m.id === task.id);
        if (m) m.gone = false;
      }
      lead(it, { day: it.day, ids: list.map((t) => t.id) });
      counted(it);
      announce(it);
    };

    const hostOf = (it: Said): TalkHost => {
      const find = (id: string) => it.entries.find((m) => m.id === id && !m.gone);
      /** The next place on a day: its top for the first task, right under the one before for the rest. */
      const place = (date: string) => {
        const above = it.places.get(date);
        const position = above === undefined ? app.current!.atTop(date) : above + 1;
        it.places.set(date, position);
        return position;
      };
      return {
        about: () => {
          const { todayKey, weekStart, titles } = app.current!;
          it.context ||= titles().slice(0, 12).join(". ").slice(0, 400);
          return { today: todayKey, weekStart, day: it.day, context: it.context };
        },
        list: () =>
          alive(it).map((m): Made => {
            m.asked = m.draft;
            return { id: m.id, ...m.draft };
          }),
        add: (task) => {
          const { create, remember } = app.current!;
          const position = place(task.date);
          const seen = !covered();
          if (seen) prepareFlip(undefined, true);
          const id = create({ ...task, done: false, position });
          it.entries.push({ id, draft: task, asked: task, seen: false, gone: false, lost: false });
          it.undo ??= remember(takeBack(it), "");
          counted(it);
          if (it.typed && typed.current.trim() === it.typed) typed.current = "";
          const s = now.current.spoken;
          if (s && leading.current === it) lead(it, { ...s, ids: [...s.ids, id] });
          if (seen) arriveOnRender(id, comeIn);
          else if (it === open.current) screen.current.flare?.();
          check();
        },
        change: (id, task) => {
          const m = find(id);
          // (changed by hand since the server read the list: that stays)
          if (!m || m.draft !== m.asked || app.current!.editing === id) return;
          const moved = task.date !== m.draft.date;
          const renamed = task.title !== m.draft.title;
          const seen = !covered();
          m.draft = m.asked = task;
          if (seen) prepareFlip(undefined, true);
          app.current!.edit(id, { ...task, ...(moved ? { position: place(task.date) } : {}) });
          if (seen && (moved || renamed)) arriveOnRender(id, (row) => freshen(row, renamed, moved));
        },
        remove: (id) => {
          const m = find(id);
          if (!m) return;
          m.gone = true;
          counted(it);
          const out = () => {
            const s = now.current.spoken;
            if (s && leading.current === it) lead(it, { ...s, ids: s.ids.filter((x) => x !== id) });
            app.current!.remove(id);
          };
          if (covered()) out();
          else foldAway(id, out);
        },
        left: () => {},
        waiting: changed,
        fail: (why) => {
          const here = it === open.current;
          if (why === "limit" || why === "not_configured") {
            // Nothing more can be heard today.
            it.talk.drop();
            it.why = why;
            changed();
            app.current!.onSpent();
            if (here) screen.current.hush?.();
          }
          if (here) setTrouble(why);
          if (!why) {
            // It goes on again. When that takes a while, the foot of the window says so.
            if (said.current?.it === it && said.current.why) setTimeout(() => said.current || it.talk.closed || tell(it), SORTING_AFTER);
            unsay(it);
          } else if (!here) (it.why ? announce : say)(it, why);
          else if (now.current.stage === "sky" && it.why) {
            // What there is goes into the list; with nothing there yet, the screen says it.
            if (alive(it).length) settle(it);
            else open.current = null;
          } else check();
        },
        signedOut: () => window.location.reload(),
        end: () => {
          changed();
          app.current!.onSpent();
          if (it === open.current) check();
          else announce(it);
        },
      };
    };

    /** The screen has gone. What is left to say is said at the foot of the window. */
    const closed = () => {
      const it = open.current;
      const taken = canceled.current;
      open.current = canceled.current = back.current = null;
      typing.current = false;
      setTrouble(null);
      setNothing(null);
      go("off");
      // (one message at a time: this talk's own comes last, and stays)
      talks.current.filter((t) => t.untold && t !== it).forEach(tell);
      if (it) tell(it);
      if (!taken?.tasks.length) return;
      const n = taken.tasks.length;
      app.current!.notify(tr("Canceled. Nothing was added."), { label: trn(n, "Add {n} task", "Add {n} tasks"), run: () => bringBack(taken.it, taken.tasks) });
    };

    return {
      screen,
      typed,
      /** Whether the screen opens with the box to type in. */
      typing,

      /** Speak opens; pressed again while it listens, it is done. What an earlier talk still has to do goes on by itself. */
      open() {
        const { stage } = now.current;
        if (stage === "sky") return screen.current.done?.();
        if (stage === "settling") return;
        if (stage !== "off") {
          endArrival();
          closed();
        }
        setCount(0);
        setSession((n) => n + 1);
        go("sky");
      },
      /**
       * The talk that what is said now belongs to: the one on the screen, or a new one once that is over. `typed`: what
       * has been typed for it.
       */
      start(typed = ""): Said {
        let it = open.current;
        if (!it || it.over) {
          // (typed before, and it couldn't get through: the box has it still, so it goes with these words)
          if (it?.typed) it.talk.drop();
          it = { day: app.current!.day, context: "", entries: [], places: new Map(), undo: null, over: false, typed: "", why: null, untold: false } as Partial<Said> as Said;
          const made = it;
          it.talk = new Talk(hostOf(it));
          it.talk.tell({ heard: (n, text) => made === open.current && screen.current.heard?.(n, text) });
          talks.current = [...talks.current.filter((t) => !t.talk.closed || t === leading.current), it];
          open.current = it;
          setCount(0);
          setNothing(null);
          setTrouble(null);
          changed();
        }
        if (typed) it.typed = typed;
        return it;
      },
      /** A phrase is over: its recording is sent. Answers its number. (After the `last` one `finish` follows.) */
      hear(it: Said, piece: Piece, guess: string, last: boolean) {
        const n = it.talk.count;
        it.talk.hear(piece, guess, last);
        return n;
      },
      /** The same, with words already written down (by the browser's own recognition, or typed). */
      say: (it: Said, words: string, last: boolean) => it.talk.say(words, last),
      /** Done: the screen goes over into the list as soon as what was said last is there. */
      done() {
        if (now.current.stage === "sky" && open.current) settle(open.current);
      },
      /** Nothing more is coming from this talk's microphone, or its box. */
      finish(it: Said) {
        it.over = true;
        it.talk.finish();
        // (what couldn't get through while they talked gets another chance now)
        it.talk.again();
      },
      /** Sends again what couldn't get through. */
      again() {
        const it = open.current;
        if (it?.over && it.talk.stuck && now.current.stage === "sky") settle(it);
        for (const { talk } of talks.current) talk.again();
      },
      /** Enough waiting: what there is so far is shown. */
      hurry() {
        if (now.current.stage !== "settling") return;
        if (open.current && alive(open.current).length) land();
        else go("leaving");
      },
      /** Closed instead of Done: nothing is added. What was in the list already is taken out again, still out of sight. */
      cancel() {
        if (now.current.stage !== "sky") return;
        const it = open.current;
        if (it) {
          const { tasks, remove } = app.current!;
          it.talk.drop();
          changed();
          canceled.current = { it, tasks: alive(it).flatMap((m) => tasks[m.id] ?? []) };
          for (const m of alive(it)) {
            m.gone = true;
            remove(m.id);
          }
          open.current = null;
        }
        go("leaving");
      },
      closed,
      /** The person went on to another page: what was said stands where it belongs. */
      forget: () => lead(null, null),
      /** The person moved a task by hand: it stands where they put it, before another one said or in its own day. */
      moved(id: string, before?: string) {
        const s = now.current.spoken;
        if (!s) return;
        const ids = s.ids.filter((x) => x !== id);
        const at = before ? ids.indexOf(before) : -1;
        if (at >= 0) ids.splice(at, 0, id);
        if (ids.join() !== s.ids.join()) lead(leading.current, { ...s, ids });
      },
      /** The list has changed: a task changed by hand is as it is there now, one taken out is gone (until it is back). */
      follow(tasks: Record<string, Task>) {
        for (const it of talks.current) {
          let other = false;
          for (const m of it.entries) {
            const t = tasks[m.id];
            if (t) {
              m.seen = true;
              if (m.lost) (m.gone = m.lost = false), (other = true);
              const is = { title: t.title, description: t.description, date: t.date };
              if (!same(is, m.draft)) m.draft = is;
            } else if (m.seen && !m.gone) m.gone = m.lost = other = true;
          }
          if (other) counted(it);
        }
      },
    };
  }, [app]);

  useEffect(() => act.follow(tasks), [act, tasks]);

  // Back on the network: what couldn't get through is sent again by itself.
  useEffect(() => {
    window.addEventListener("online", act.again);
    return () => window.removeEventListener("online", act.again);
  }, [act]);

  // The tasks of other days go to them while nobody is looking.
  useEffect(() => {
    let id: ReturnType<typeof setTimeout> | undefined;
    const on = () => {
      clearTimeout(id);
      if (document.hidden) id = setTimeout(() => now.current.stage === "off" && act.forget(), AWAY);
    };
    document.addEventListener("visibilitychange", on);
    return () => {
      clearTimeout(id);
      document.removeEventListener("visibilitychange", on);
    };
  }, [act]);

  // Something said isn't in the list yet: leaving the page asks first.
  useEffect(() => {
    if (!pending) return;
    const hold = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", hold);
    return () => window.removeEventListener("beforeunload", hold);
  }, [pending]);

  useEffect(
    () => () => {
      clearTimeout(settling.current.timer);
      endArrival();
    },
    [],
  );

  return useMemo(
    () => ({ act, stage, session, spoken, sorting, trouble, nothing, count, pending }),
    [act, stage, session, spoken, sorting, trouble, nothing, count, pending],
  );
}

export type Speech = ReturnType<typeof useSpeak>;
