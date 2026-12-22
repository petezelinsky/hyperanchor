"use client";

import { useEffect, useMemo, useRef, useState, type RefObject } from "react";
import type { WeekStart } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import type { Task, TaskDraft } from "@/lib/types";
import { arriveOnRender, foldAway, prepareFlip, pulseDayOnRender, reducedMotion, slideAway } from "../motion";
import { fallInto, freshen, type Circle } from "./arrival";
import { limitMessage, PROBLEMS } from "./problems";
import type { Piece } from "./recorder";
import { Talk, type Made, type TalkFailure, type TalkHost, type TalkListener } from "./talk";

/*
 * Speak, as the app holds it. The talk (talk.ts) outlives its screen (VoiceScreen.tsx): while the person speaks, every
 * task goes into their list the moment it is known, and when they press Done the screen leaves at once; what is still on
 * its way lands in the list a second later.
 */

/** Where the screen is: not there, the whole window, over the list, or on its way out. */
export type SpeakStage = "off" | "sky" | "list" | "leaving";

/**
 * What has just been said, as the Day view shows it: these tasks lead the list of `day`, in the order they were said,
 * whatever day they are for (one for another day carries its date, and leaves for it once the talk is over). `waiting`:
 * one more is on its way.
 */
export type Spoken = { day: string; ids: string[]; waiting: boolean };

/** What the open screen lends: it is told about each phrase, says where its sky is, and can flash it and be ended. */
export type SpeakScreen = TalkListener & {
  /** The sky over the list, for the tasks that fall out of it (null: it isn't there). */
  sky?: () => Circle | null;
  flare?: () => void;
  /** As if Done was pressed. */
  done?: () => void;
};

type Undo = { run: () => boolean; done: string };

/** What Speak needs from the app; read only when something happens, so it is always the latest. */
export type SpeakApp = {
  tasks: Record<string, Task>;
  todayKey: string;
  weekStart: WeekStart;
  /** The day of a task said without one: the day on screen. */
  day: string;
  /** The task whose words are being changed by hand, and the one picked. */
  editing: string | null;
  picked: string | null;
  create: (task: TaskDraft & { done: boolean; position: number }) => string;
  edit: (id: string, patch: Partial<TaskDraft> & { position?: number }) => void;
  remove: (id: string) => void;
  /** The place at the top of a day. */
  atTop: (date: string) => number;
  /**
   * The list of `day` comes on, from its top. What it answers leads back to where the person was: to the page they were
   * on (`page`), or only to the mode they had left (focus).
   */
  show: (day: string) => (page: boolean) => void;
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
 * A task of this talk. `asked`: how it was when the server last read the list, so that what the person has changed by
 * hand since then stays as they left it. `lost`: they took it out of the list by hand.
 */
type Entry = { id: string; draft: TaskDraft; asked: TaskDraft; seen: boolean; gone: boolean; lost: boolean };

/** After a task has landed, how long until the list says another is on its way (ms): most phrases hold just one. */
const MORE_AFTER = 450;
/** Once everything has landed: how long the tasks of other days stay (ms), and how far apart they leave. */
const GUESTS_STAY = 2400;
const GUESTS_APART = 70;

const same = (a: TaskDraft, b: TaskDraft) => a.title === b.title && a.description === b.description && a.date === b.date;

export function useSpeak(app: RefObject<SpeakApp | null>, tasks: Record<string, Task>) {
  const [stage, setStage] = useState<SpeakStage>("off");
  // Each opening of the screen has a number: what an earlier one still sends doesn't end a later one.
  const [session, setSession] = useState(0);
  const [spoken, setSpoken] = useState<Spoken | null>(null);
  const [trouble, setTrouble] = useState<TalkFailure | null>(null);
  // How many tasks of this talk are in the list.
  const [count, setCount] = useState(0);

  const now = useRef({ stage, session, spoken });
  const talk = useRef<Talk | null>(null);
  const made = useRef<Entry[]>([]);
  const places = useRef(new Map<string, number>());
  const undo = useRef<Undo | null>(null);
  const day = useRef("");
  // The person's own words (their latest tasks), for the speech model to hear better by: gathered once for a talk.
  const context = useRef("");
  const back = useRef<((page: boolean) => void) | null>(null);
  const screen = useRef<SpeakScreen>({});
  // What was typed and hasn't become tasks yet: it is there again when the box is. `sent`: what of it is on its way.
  const typed = useRef("");
  const sent = useRef("");
  const typing = useRef(false);
  const more = useRef<ReturnType<typeof setTimeout>>(undefined);
  const leaving = useRef<ReturnType<typeof setTimeout>[]>([]);
  // What the list says stands in the way, until it no longer does.
  const said = useRef<{ why: TalkFailure; unsay: () => void } | null>(null);

  const act = useMemo(() => {
    const alive = () => made.current.filter((m) => !m.gone);
    const go = (stage: SpeakStage) => {
      now.current.stage = stage;
      setStage(stage);
    };
    const lead = (spoken: Spoken | null) => {
      now.current.spoken = spoken;
      setSpoken(spoken);
    };
    /** Something said isn't in the list yet: a place is kept for it there. */
    const waiting = (yes: boolean) => {
      clearTimeout(more.current);
      const s = now.current.spoken;
      if (!s || s.waiting === yes) return;
      prepareFlip();
      lead({ ...s, waiting: yes });
    };
    /** The list being spoken into comes on, what was just said at its top. */
    const list = (coming: boolean) => {
      back.current ??= app.current!.show(day.current);
      const s = now.current.spoken;
      lead(s ? { ...s, waiting: coming } : { day: day.current, ids: [], waiting: coming });
    };
    /** The screen gets out of its way: the sky goes up, the list is under it. */
    const over = () => {
      if (now.current.stage !== "sky") return;
      list(true);
      go("list");
    };
    const stay = () => {
      leaving.current.forEach(clearTimeout);
      leaving.current = [];
    };

    /**
     * Everything has landed: a moment later the tasks of other days leave the list for them, one after another, and
     * what was said stands where it belongs.
     */
    const release = () => {
      stay();
      const later = (run: () => void, ms: number) => void leaving.current.push(setTimeout(run, ms));
      const leave = () => {
        const { editing, picked } = app.current!;
        const guests = alive().filter((m) => m.draft.date !== day.current);
        // Ones the person has taken up wait for them.
        const held = (id: string) => id === editing || id === picked || !!document.querySelector(`[data-task-row="${id}"]:hover`);
        const busy = "dragging" in document.documentElement.dataset || !!document.querySelector("[data-floating]");
        if (busy || guests.some((m) => held(m.id))) return later(leave, 1200);
        const settle = () => {
          prepareFlip();
          lead(null);
          new Set(guests.map((m) => m.draft.date)).forEach(pulseDayOnRender);
        };
        if (!guests.length || !now.current.spoken || reducedMotion()) return settle();
        guests.forEach((m, i) => later(() => slideAway(m.id, m.draft.date > day.current, () => {}), i * GUESTS_APART));
        later(settle, (guests.length - 1) * GUESTS_APART + 260);
      };
      later(leave, GUESTS_STAY);
    };

    /** The talk is over, whichever way: what it had set up is put back. */
    const wrapUp = () => {
      waiting(false);
      setTrouble(null);
      // Nothing came of it: back to the page the person was on.
      if (!made.current.length) {
        lead(null);
        back.current?.(true);
        back.current = null;
      } else release();
      app.current!.onSpent();
    };

    /** Nothing stands in the way any more. */
    const unsay = () => {
      said.current?.unsay();
      said.current = null;
    };
    /** What stands in the way, said by the list itself (the screen has gone), with a way on where there is one. */
    const say = (why: TalkFailure) => {
      const { notify, todayKey } = app.current!;
      if (said.current?.why === why) return;
      if (why === "limit") notify(limitMessage(todayKey));
      else if (why === "not_configured") notify(tr(PROBLEMS.not_configured));
      else {
        const run = () => {
          said.current = null;
          talk.current?.again();
        };
        said.current = { why, unsay: notify(tr(PROBLEMS[why]), { label: tr("Try again"), run }, true) };
      }
    };

    const find = (id: string) => made.current.find((m) => m.id === id && !m.gone);
    /** The next place on a day: its top for the first task, right under the one before for the rest. */
    const place = (date: string) => {
      const above = places.current.get(date);
      const position = above === undefined ? app.current!.atTop(date) : above + 1;
      places.current.set(date, position);
      return position;
    };
    const counted = () => {
      const n = alive().length;
      setCount(n);
      if (undo.current) undo.current.done = trn(Math.max(1, n), "Task removed", "{n} tasks removed");
    };
    /**
     * One Undo takes back everything said in one go, however much of it there is by then, and what is still coming. It is
     * that talk's own: another one may have begun since.
     */
    const takeBack = (its: Talk, entries: Entry[]) => () => {
      const { tasks, remove } = app.current!;
      const left = entries.filter((m) => !m.gone && tasks[m.id]);
      const current = talk.current === its;
      if (current) {
        if (!its.closed) {
          its.drop();
          setTrouble(null);
          unsay();
        }
        stay();
        clearTimeout(more.current);
      }
      prepareFlip();
      for (const m of left) {
        m.gone = true;
        remove(m.id);
      }
      if (current) lead(null);
      return left.length > 0;
    };

    const host: TalkHost = {
      about: () => {
        const { todayKey, weekStart, titles } = app.current!;
        context.current ||= titles().slice(0, 12).join(". ").slice(0, 400);
        return { today: todayKey, weekStart, day: day.current, context: context.current };
      },
      list: () =>
        alive().map((m): Made => {
          m.asked = m.draft;
          return { id: m.id, ...m.draft };
        }),
      add: (task) => {
        const { create, remember } = app.current!;
        const position = place(task.date);
        const s = now.current.spoken;
        prepareFlip();
        const id = create({ ...task, done: false, position });
        made.current.push({ id, draft: task, asked: task, seen: false, gone: false, lost: false });
        if (typed.current.trim() === sent.current) typed.current = "";
        // (opened again over the last tasks: they land out of sight)
        if (now.current.stage !== "sky") {
          const from = screen.current.sky?.() ?? null;
          const placed = !!s?.waiting;
          arriveOnRender(id, (row) => fallInto(row, from, placed));
          screen.current.flare?.();
        }
        undo.current ??= remember(takeBack(talk.current!, made.current), "");
        counted();
        // It takes the place kept for it; if more is still coming, that shows a moment later.
        clearTimeout(more.current);
        if (s) lead({ ...s, waiting: false, ids: [...s.ids, id] });
        more.current = setTimeout(() => talk.current?.pending && waiting(true), MORE_AFTER);
      },
      change: (id, task) => {
        const m = find(id);
        // (changed by hand since the server read the list: that stays)
        if (!m || m.draft !== m.asked || app.current!.editing === id) return;
        const moved = task.date !== m.draft.date;
        const renamed = task.title !== m.draft.title;
        m.draft = m.asked = task;
        prepareFlip();
        app.current!.edit(id, { ...task, ...(moved ? { position: place(task.date) } : {}) });
        if (moved || renamed) arriveOnRender(id, (row) => freshen(row, renamed, moved));
      },
      remove: (id) => {
        const m = find(id);
        if (!m) return;
        m.gone = true;
        counted();
        foldAway(id, () => {
          const s = now.current.spoken;
          if (s) lead({ ...s, ids: s.ids.filter((x) => x !== id) });
          app.current!.remove(id);
        });
      },
      left: () => {},
      waiting,
      fail: (why) => {
        if (why === "limit" || why === "not_configured") {
          // Nothing more can be heard today: the screen leaves, and the list says why.
          talk.current?.drop();
          if (now.current.stage !== "off") go("leaving");
          wrapUp();
          return say(why);
        }
        setTrouble(why);
        if (!why) unsay();
        // While the screen is there, it says this itself.
        else if (now.current.stage === "off" || now.current.stage === "leaving") say(why);
      },
      signedOut: () => window.location.reload(),
      end: () => {
        const { notify, undoThis, dayLabel, speak } = app.current!;
        const all = alive();
        const n = all.length;
        const u = undo.current;
        if (n && u) {
          const days = new Set(all.map((m) => m.draft.date));
          const at = days.size === 1 ? dayLabel(all[0].draft.date) : null;
          const added = at ? trn(n, "Added {n} task for {day}", "Added {n} tasks for {day}", { day: at }) : trn(n, "Added {n} task", "Added {n} tasks");
          notify(talk.current?.refused ? `${added}. ${tr("Part of what you said couldn’t be sorted.")}` : added, {
            label: tr("Undo"),
            run: () => undoThis(u),
          });
        } else if (!made.current.length) {
          const why = talk.current?.refused ? PROBLEMS.refused : talk.current?.empty ? PROBLEMS.silent : PROBLEMS.none;
          // Typed: the words are still there to say another way.
          const again = !!sent.current && typed.current.trim() === sent.current;
          notify(tr(why), { label: again ? tr("Try again") : tr("Speak again"), run: () => ((typing.current = again), speak()) });
        }
        wrapUp();
      },
    };

    /** The person has finished: once everything said is in the list, the talk is over. */
    const finish = (session: number) => {
      // (Speak was opened again meanwhile: the talk goes on there)
      if (session !== now.current.session || !talk.current) return;
      talk.current.finish();
      if (!talk.current.closed) waiting(talk.current.pending);
    };

    return {
      screen,
      typed,
      /** Whether the screen opens with the box to type in. */
      typing,

      /**
       * Speak opens. Pressed again before the last tasks have come, the same talk goes on; pressed while it listens, over
       * the list, it is done.
       */
      open() {
        const { stage } = now.current;
        if (stage === "sky" || stage === "list") return screen.current.done?.();
        stay();
        if (talk.current && !talk.current.closed) {
          if (typed.current.trim() === sent.current) typed.current = "";
          talk.current.goOn();
        } else {
          talk.current = new Talk(host);
          talk.current.tell({ heard: (n, text) => screen.current.heard?.(n, text), sorted: (n, open) => screen.current.sorted?.(n, open) });
          made.current = [];
          places.current = new Map();
          undo.current = null;
          sent.current = "";
          context.current = "";
          setCount(0);
          lead(null);
          day.current = app.current!.day;
        }
        // (reopened as it was still leaving: the way back is the same)
        if (stage === "off") back.current = null;
        setTrouble(null);
        unsay();
        now.current.session++;
        setSession(now.current.session);
        go("sky");
      },
      /** The number the next phrase will have. */
      next: () => talk.current?.count ?? 0,
      /**
       * A phrase is over: its recording is sent, and the list comes into sight under the sky. (After the `last` one the
       * screen leaves anyway: `done`, `finish`.)
       */
      hear(session: number, piece: Piece, guess: string, last: boolean) {
        const here = session === now.current.session;
        talk.current?.hear(piece, guess, last && here);
        if (!last && here) over();
      },
      /** The same, with words already written down (by the browser's own recognition, or typed). */
      say(session: number, words: string, last: boolean) {
        const here = session === now.current.session;
        if (words === typed.current.trim()) sent.current = words;
        talk.current?.say(words, last && here);
        if (!last && here) over();
      },
      finish,
      /**
       * Done: the screen leaves at once, and the list is there. `coming`: something said just now is still to be sent
       * (then `hear` or `say` follows, and `finish`).
       */
      done(coming: boolean) {
        const { stage } = now.current;
        if (stage === "off" || stage === "leaving") return;
        const more = coming || !!talk.current?.pending;
        // (over the list already, the person may have gone on to another page: they stay there)
        if (stage === "sky") list(more);
        else waiting(more);
        go("leaving");
        const stuck = talk.current?.stuck;
        if (stuck) say(stuck);
      },
      /** Closed before anything was said: as if it had never been open. (What an earlier opening sent still comes.) */
      cancel() {
        if (talk.current?.count) finish(now.current.session);
        else talk.current?.drop();
        go("leaving");
      },
      /** Sends again what couldn't get through. */
      again: () => talk.current?.again(),
      /** The screen has gone. */
      closed() {
        typing.current = false;
        go("off");
        back.current?.(false);
      },
      /** The person went on to another page: what was said stands where it belongs. */
      forget() {
        stay();
        back.current = null;
        lead(null);
      },
      /** The person moved a task by hand: it stands where they put it, before another one said or in its own day. */
      moved(id: string, before?: string) {
        const s = now.current.spoken;
        if (!s) return;
        const ids = s.ids.filter((x) => x !== id);
        const at = before ? ids.indexOf(before) : -1;
        if (at >= 0) ids.splice(at, 0, id);
        if (ids.join() !== s.ids.join()) lead({ ...s, ids });
      },
      /** The list has changed: a task changed by hand is as it is there now, one taken out is gone (until it is back). */
      follow(tasks: Record<string, Task>) {
        let other = false;
        for (const m of made.current) {
          const t = tasks[m.id];
          if (t) {
            m.seen = true;
            if (m.lost) (m.gone = m.lost = false), (other = true);
            const is = { title: t.title, description: t.description, date: t.date };
            if (!same(is, m.draft)) m.draft = is;
          } else if (m.seen && !m.gone) m.gone = m.lost = other = true;
        }
        if (other) counted();
      },
      stay,
    };
  }, [app]);

  useEffect(() => act.follow(tasks), [act, tasks]);

  // Back on the network: what couldn't get through is sent again by itself.
  useEffect(() => {
    if (!trouble) return;
    window.addEventListener("online", act.again);
    return () => window.removeEventListener("online", act.again);
  }, [trouble, act]);

  // Something said isn't in the list yet: leaving the page asks first.
  const unsaved = !!spoken?.waiting;
  useEffect(() => {
    if (!unsaved) return;
    const hold = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", hold);
    return () => window.removeEventListener("beforeunload", hold);
  }, [unsaved]);

  useEffect(
    () => () => {
      clearTimeout(more.current);
      act.stay();
    },
    [act],
  );

  return useMemo(() => ({ act, stage, session, spoken, trouble, count }), [act, stage, session, spoken, trouble, count]);
}

export type Speech = ReturnType<typeof useSpeak>;
