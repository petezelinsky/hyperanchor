"use client";

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { useMeasured } from "./media";
import { exitCopy } from "./motion";

/** `stay`: it is there until it is answered. `over`: what it said no longer holds, so it goes. */
type Toast = { id: number; message: string; action?: { label: string; run: () => void }; stay: boolean; over?: boolean };

/**
 * How a message comes when not simply for a few seconds. "stay": until it is answered (what is said meanwhile goes before
 * it, and it comes back). "instead": in place of an Undo too, for that very Undo has just been done from the keyboard.
 */
type Manner = "stay" | "instead";
export type Notify = (message: string, action?: Toast["action"], manner?: Manner) => () => void;

/** How long one stays (ms): longer when there is something to do about it. */
const STAY = 4000;
const STAY_WITH_ACTION = 6000;

/** A task's title as a message quotes it: a long one is cut, so the sentence around it is read to its end. */
export const quoted = (title: string) => (title.length > 60 ? `${title.slice(0, 58).trimEnd()}…` : title);

/**
 * What the app says in passing: one line at a time. A new one takes the place of the last at once, unless that one holds
 * an Undo and the new one doesn't: then it waits its turn, so news never costs a person their way back.
 */
export function useToast() {
  // The one on the page, then those that wait.
  const [line, setLine] = useState<Toast[]>([]);
  const count = useRef(0);
  /** Says something for a few seconds. What this returns takes the message back, if it is still there. */
  const notify = useCallback<Notify>((message, action, manner) => {
    const id = ++count.current;
    const next: Toast = { id, message, action, stay: manner === "stay" };
    setLine(([now, ...rest]) => {
      const kept = rest.filter((t) => t.stay);
      if (now?.stay) kept.unshift(now);
      const waits = now?.action && !now.stay && !action && manner !== "instead";
      return waits ? [now, next, ...kept] : [next, ...kept];
    });
    return () => setLine((l) => (l[0]?.id === id ? [{ ...l[0], over: true }, ...l.slice(1)] : l.filter((t) => t.id !== id)));
  }, []);
  /** What was said in passing goes at once; what is there until it is answered stays. */
  const hush = useCallback(() => setLine((l) => l.filter((t) => t.stay)), []);
  /** One has gone: the next one comes. */
  const gone = useCallback((id: number) => setLine((l) => l.filter((t) => t.id !== id)), []);
  /** Said aloud only (to a screen reader): what the eye sees on the page by itself. */
  const [said, setSaid] = useState({ n: 0, words: "" });
  const say = useCallback((words: string) => setSaid((was) => ({ n: was.n + 1, words })), []);
  return { toast: line[0] ?? null, notify, hush, gone, said, say };
}

/**
 * The place where it is said: at the foot of the work area, in the middle of it (`area`; of the whole window without
 * one, as with Focus over the page), `raised` over what stands at the foot itself; on phones right above the bar there
 * (--foot: how much of the window it takes, PhoneBar.tsx). While something is being done there where it stands
 * (`data-foot`: a day picked, a step written on a phone), it is at the top; with a screen over the whole window, or the
 * page moved aside (`away`: Speak, the phone's list of pages), it is out of sight. The place is always there, so a screen
 * reader hears what is put into it.
 */
export function ToastPlace({
  toast,
  said,
  onGone,
  area,
  raised,
  away,
}: {
  toast: Toast | null;
  said: { n: number; words: string };
  onGone: (id: number) => void;
  area: HTMLElement | null;
  raised: boolean;
  away: boolean;
}) {
  const left = useMeasured(area, (el) => el.getBoundingClientRect().left, 0);
  const width = useMeasured(area, (el) => el.getBoundingClientRect().width, 0);
  return (
    <div
      role="status"
      inert={away}
      data-toast=""
      style={area && width ? { left, width } : undefined}
      className={`pointer-events-none fixed left-0 z-[120] grid w-full justify-center px-4 transition-opacity duration-(--duration-base) in-[:root:has([data-foot])]:top-[calc(env(safe-area-inset-top)+64px)] in-[:root:has([data-foot])]:bottom-auto! ${
        raised ? "bottom-[calc(env(safe-area-inset-bottom)+84px)] md:bottom-24" : "bottom-[max(env(safe-area-inset-bottom)_+_20px,var(--foot,0px)_+_6px)] md:bottom-6"
      } ${away ? "opacity-0" : ""}`}
    >
      {toast && <ToastView key={toast.id} toast={toast} onGone={onGone} />}
      <span key={`said-${said.n}`} className="sr-only">
        {said.words}
      </span>
    </div>
  );
}

/**
 * Rises in; leaves gently when its time is up or it has been answered, at once when another takes its place. While the
 * pointer or the keyboard is on it, it stays. Pressed with the pointer, it leaves the keyboard where it is: a task being
 * written goes on.
 */
function ToastView({ toast, onGone }: { toast: Toast; onGone: (id: number) => void }) {
  const ref = useRef<HTMLDivElement>(null);
  const [held, setHeld] = useState(false);
  const leaving = useRef(false);
  const { id, action, stay, over } = toast;
  const done = useCallback(() => {
    leaving.current = true;
    onGone(id);
  }, [onGone, id]);
  useEffect(() => {
    if (over) return done();
    if (held || stay) return;
    const timer = setTimeout(done, action ? STAY_WITH_ACTION : STAY);
    return () => clearTimeout(timer);
  }, [held, done, action, stay, over]);
  useLayoutEffect(() => {
    const el = ref.current;
    return () => {
      if (leaving.current) exitCopy(el, "down");
    };
  }, []);
  return (
    <div
      ref={ref}
      onPointerEnter={(e) => e.pointerType === "mouse" && setHeld(true)}
      onPointerLeave={() => setHeld(false)}
      onMouseDown={(e) => e.preventDefault()}
      onFocus={() => setHeld(true)}
      onBlur={() => setHeld(false)}
      // (a capsule while its words keep to one line, and as round at the corners when they take two)
      className={`pointer-events-auto flex min-h-11 animate-rise items-center gap-3 rounded-[22px] bg-ink text-footnote font-medium text-surface shadow-float [grid-area:1/1] ${
        toast.action ? "py-1.5 pr-1.5 pl-[18px]" : "px-[18px] py-2"
      }`}
    >
      {/* As wide as a phone allows beside its button, so a longer sentence (Russian, Polish) is read whole. */}
      <span dir="auto" className={`line-clamp-3 break-words ${toast.action ? "max-w-[min(100vw_-_9rem,420px)]" : "max-w-[min(100vw_-_4rem,420px)]"}`}>
        {toast.message}
      </span>
      {toast.action && (
        <button
          type="button"
          onClick={() => {
            toast.action?.run();
            done();
          }}
          className="tap press relative flex h-8 flex-none items-center rounded-full bg-surface/12 px-3.5 font-semibold outline-surface [--give:0.94] hover:bg-surface/20 active:bg-surface/28"
        >
          {toast.action.label}
        </button>
      )}
    </div>
  );
}
