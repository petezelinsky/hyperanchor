"use client";

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { tr } from "@/lib/i18n";
import { AutoTextarea } from "./AutoTextarea";
import { buzz } from "./buzz";
import { ArrowUpIcon, FocusIcon, PlusIcon } from "./icons";
import { useMeasured } from "./media";
import { motion, reducedMotion } from "./motion";
import { afterPress } from "./press";
import { SkyMark } from "./sky/SkyMark";
import { ComposerSize } from "./table/ComposerSize";
import type { Draft } from "./table/types";

/*
 * Phones: what there is to do, at the foot of the planner, where the thumb is. Focus, the field new tasks are written in,
 * and Speak. The field works as a messenger's does: write, then Enter or the arrow adds the task and the field stays for
 * the next one, with the keyboard. Until there are words the round button after it is Speak; with them it is the arrow.
 * While writing the bar stands on the keyboard, and Focus steps aside. The keyboard goes the usual ways: a tap elsewhere,
 * the list dragged, its own ✓, Enter in an empty field. None of them adds anything: what is written waits in the field,
 * from day to day, from page to page and over a reload. (Computers write a new task at the top of its day: ListRows.)
 */

const draftKey = (account: string) => `hyperanchor:draft:${account}`;

function readDraft(account: string) {
  try {
    return localStorage.getItem(draftKey(account)) ?? "";
  } catch {
    return "";
  }
}

function saveDraft(account: string, words: string) {
  try {
    if (words.trim()) localStorage.setItem(draftKey(account), words);
    else localStorage.removeItem(draftKey(account));
  } catch {}
}

/** All data is erased: the words of a task that never was go too. */
export const forgetDraft = (account: string) => saveDraft(account, "");

/**
 * Puts the keys into the bar's field, at the end of what is written there. Said within a tap, a phone shows its keyboard.
 * (Where the bar is still out of reach, behind a screen that is just going, or coming with its page, a moment later.)
 */
export function writeInBar(tries = 30) {
  const field = document.querySelector<HTMLTextAreaElement>("[data-bar-field]");
  // (the page isn't to be scrolled for it: the bar comes up to the keyboard by itself)
  field?.focus({ preventScroll: true });
  if (field && document.activeElement === field) field.setSelectionRange(field.value.length, field.value.length);
  else if (tries) requestAnimationFrame(() => writeInBar(tries - 1));
}

/** How much of the foot of the page the keyboard lies over (px). (Zoomed in with two fingers, what is out of sight isn't covered.) */
function covered(place: HTMLElement) {
  const seen = window.visualViewport;
  if (!seen || seen.scale > 1.05) return 0;
  return Math.max(0, Math.round(place.getBoundingClientRect().bottom - seen.offsetTop - seen.height));
}

const FIELD = "input:not([type='range'], [type='checkbox'], [type='radio']), textarea, [contenteditable='true']";

/** Whether something else on the page is being written in: a task's title, a part (a window over the page isn't the page). */
function useOtherField(own: React.RefObject<HTMLElement | null>) {
  const [on, setOn] = useState(false);
  const look = useCallback(() => {
    const at = document.activeElement;
    setOn(!!at && at !== own.current && at.matches(FIELD) && !at.closest("[data-floating], [inert]"));
  }, [own]);
  useEffect(() => {
    const later = () => requestAnimationFrame(look);
    document.addEventListener("focusin", look);
    document.addEventListener("focusout", later);
    // (a field taken off the page while it is written in goes without a word)
    const watch = on ? window.setInterval(look, 200) : 0;
    return () => {
      document.removeEventListener("focusin", look);
      document.removeEventListener("focusout", later);
      clearInterval(watch);
    };
  }, [look, on]);
  return on;
}

/** The page's own glide to a place, in step with what moves on it. A finger on the page takes it over. */
let gliding = 0;
function glide(by: number, ms: number) {
  cancelAnimationFrame(gliding);
  if (Math.abs(by) < 1) return;
  if (reducedMotion() || document.hidden) return window.scrollBy(0, by);
  const from = window.scrollY;
  const start = performance.now();
  const stop = () => cancelAnimationFrame(gliding);
  window.addEventListener("pointerdown", stop, { once: true, passive: true });
  const step = (now: number) => {
    const t = Math.min(1, (now - start) / ms);
    window.scrollTo(0, from + by * (1 - (1 - t) ** 3));
    if (t < 1) gliding = requestAnimationFrame(step);
    else window.removeEventListener("pointerdown", stop);
  };
  gliding = requestAnimationFrame(step);
}

/** Where the next task will land (the empty place TaskTable keeps for it) comes to stand right above the bar. */
function showLanding(top: number, ms: number) {
  const room = document.querySelector<HTMLElement>("[data-landing]");
  if (room) glide(room.getBoundingClientRect().bottom - top, ms);
}

/** One of the bar's round buttons. */
const ROUND =
  "press absolute inset-0 flex items-center justify-center rounded-full outline-offset-2 [--give:0.92] [&>svg[data-icon]]:size-5 [&>svg[data-icon]]:[stroke-width:1.5px]";

export function PhoneBar({
  account,
  date,
  day,
  shown,
  away,
  sizing,
  canFocus,
  onFocus,
  onSpeak,
  onAdd,
  onWriting,
  first,
}: {
  account: string;
  /** The day a new task goes to, and Focus is about. */
  date: string;
  /** Its name, where the page shows more than one day (Week, Month). */
  day?: string;
  /** The planner is on screen (elsewhere the bar waits out of sight, with what is written in it). */
  shown: boolean;
  /** Something has the whole screen: the bar is out of reach. */
  away: boolean;
  /** Claude guesses a new task's size as it is written. */
  sizing: boolean;
  /** The day has something left to do. */
  canFocus: boolean;
  onFocus: () => void;
  /** Opens the voice screen; absent where the server can't sort speech into tasks. */
  onSpeak?: () => void;
  onAdd: (task: Draft) => void;
  /** The field has the keys, or gives them up. */
  onWriting: (on: boolean) => void;
  /** First visit: the two ways to begin, over the bar until something is written. */
  first?: React.ReactNode;
}) {
  const place = useRef<HTMLDivElement>(null);
  const rise = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  const [body, setBody] = useState<HTMLDivElement | null>(null);
  const [greeting, setGreeting] = useState<HTMLDivElement | null>(null);
  const [title, setTitle] = useState(() => readDraft(account));
  const [writing, setWriting] = useState(false);
  /** Each task written gets a size of its own (ComposerSize starts afresh with it). */
  const [n, setN] = useState(0);
  const sized = useRef<Omit<Draft, "title">>({ size: null, sizeBy: null, split: null });
  const other = useOtherField(field);
  const has = title.trim() !== "";
  const out = !shown || other;

  const change = (words: string) => {
    setTitle(words);
    saveDraft(account, words);
  };
  const clear = () => {
    change("");
    setN((i) => i + 1);
  };

  // ── The keyboard, and the room the bar takes ────────────────────────────────
  const high = useMeasured(body, (el) => el.offsetHeight, 66);
  const greets = useMeasured(greeting, (el) => el.offsetHeight, 0);
  const tall = high + (greeting && !writing ? greets : 0);
  useLayoutEffect(() => {
    const root = document.documentElement;
    if (!shown) return;
    // What stands at the foot of the page, for the page's own end, what is brought into view and what the app says there.
    root.style.setProperty("--foot", other ? "var(--keys, 0px)" : `calc(${tall}px + max(env(safe-area-inset-bottom), var(--keys, 0px)))`);
    return () => void root.style.removeProperty("--foot");
  }, [shown, other, tall]);

  /** The top of the bar, once it stands where it is going (px down the window). */
  const topOf = useCallback(() => {
    if (!place.current || !rise.current) return window.innerHeight;
    const safe = parseFloat(getComputedStyle(rise.current).paddingBottom) || 0;
    return place.current.getBoundingClientRect().bottom - Math.max(safe, covered(place.current)) - high;
  }, [high]);
  const follow = useRef(() => {});
  follow.current = () => {
    if (writing) showLanding(topOf(), motion().move);
  };

  const typing = shown && (writing || other);
  useEffect(() => {
    const el = place.current;
    const seen = window.visualViewport;
    if (!typing || !el || !seen) return;
    const root = document.documentElement;
    let last = 0;
    const look = (e?: Event) => {
      const now = covered(el);
      if (now === last) return;
      last = now;
      // The keys come and go, and the bar glides with them; dragged with the page, it holds its place above them.
      rise.current?.toggleAttribute("data-held", e?.type === "scroll");
      root.style.setProperty("--keys", `${now}px`);
      if (e?.type !== "scroll") follow.current();
    };
    look();
    seen.addEventListener("resize", look);
    seen.addEventListener("scroll", look);
    const up = rise.current;
    return () => {
      seen.removeEventListener("resize", look);
      seen.removeEventListener("scroll", look);
      up?.removeAttribute("data-held");
      root.style.removeProperty("--keys");
    };
  }, [typing]);
  // The place the task will land in stays above the bar: as writing starts, as the field grows, as the day changes.
  useLayoutEffect(() => follow.current(), [writing, high, date]);

  // ── Writing ─────────────────────────────────────────────────────────────────
  const told = useRef(onWriting);
  told.current = onWriting;
  const turn = (on: boolean) => {
    setWriting(on);
    told.current(on);
  };
  useEffect(() => {
    if (!writing) return;
    // Anywhere else: a tap puts the keyboard away before what was tapped answers, and so does dragging the list.
    const down = (e: PointerEvent) => {
      // (a day picked in the month's numbers only changes where the task goes: TaskApp gives the keys back)
      if ((e.target as Element).closest?.("[data-bar], [data-floating], [data-toast], [data-month]")) return;
      afterPress(() => field.current?.blur());
    };
    window.addEventListener("pointerdown", down);
    return () => window.removeEventListener("pointerdown", down);
  }, [writing]);
  // Another page, or something over the whole screen: the keys don't stay behind.
  useEffect(() => {
    if (!shown || away) field.current?.blur();
  }, [shown, away]);

  /** What was added last, and when: a correction that comes late (the keyboard's, of its last word) isn't the next task. */
  const added = useRef({ title: "", at: 0 });
  const add = () => {
    const words = title.replace(/\s+/g, " ").trim();
    if (!words) return void field.current?.blur();
    added.current = { title: words, at: performance.now() };
    onAdd({ title: words, ...sized.current });
    sized.current = { size: null, sizeBy: null, split: null };
    clear();
    buzz("add");
    // (at once, within the tap: with the keyboard away it comes back for the next one)
    writeInBar();
  };
  // The task is in the list now: the page goes up by its height, and the next one's place is above the bar again.
  useLayoutEffect(() => {
    if (n) follow.current();
  }, [n]);

  const label = day ? tr("New task · {day}", { day }) : tr("New task");
  const quiet = `transition-[opacity,transform] duration-200 ease-(--ease-out)`;
  /** (a button of the bar never takes the keyboard from the field) */
  const keep = { onPointerDown: (e: React.PointerEvent) => e.preventDefault(), onMouseDown: (e: React.MouseEvent) => e.preventDefault() };

  return (
    // (SidePanel moves it aside with the page.)
    <div ref={place} data-bar="" inert={away || out} className="pointer-events-none fixed inset-x-0 bottom-0 z-40 md:hidden">
      <div
        ref={rise}
        style={{ transform: out ? "translateY(100%)" : "translateY(calc(-1 * max(0px, var(--keys, 0px) - env(safe-area-inset-bottom))))" }}
        className={`relative pb-[env(safe-area-inset-bottom)] transition-[transform,opacity,visibility] duration-(--duration-move) ease-(--ease-out) data-held:transition-none ${
          out ? "invisible opacity-0" : ""
        } before:absolute before:inset-x-0 before:-top-6 before:bottom-0 before:bg-[linear-gradient(transparent,var(--surface)_32px)] before:content-['']`}
      >
        {first && !writing && (
          <div ref={setGreeting} className="pointer-events-auto relative flex animate-[rise_500ms_315ms_var(--ease-out)_backwards] flex-col gap-2.5 px-4 pt-2 pb-1.5">
            {first}
          </div>
        )}
        {/* (Within the bar nothing behind it answers: a tap beside a button never reaches a row it can't see.) */}
        <div ref={setBody} className="pointer-events-auto relative flex items-end px-[max(16px,env(safe-area-inset-left),env(safe-area-inset-right))] py-2 [--gap:10px] [--round:50px] max-[339px]:[--gap:6px] max-[339px]:[--round:46px]">
          <div
            inert={writing}
            className={`relative h-(--round) flex-none transition-[width,margin,opacity,transform] duration-(--duration-base) ease-(--ease-out) ${
              writing ? "mr-0 w-0 scale-60 opacity-0" : "mr-(--gap) w-(--round)"
            }`}
          >
            <button
              type="button"
              onClick={onFocus}
              disabled={!canFocus}
              aria-label={tr("Focus")}
              className={`${ROUND} left-auto! w-(--round) bg-elevated text-ink shadow-(--shadow-bar) active:bg-surface-3 disabled:[&>svg]:opacity-40`}
            >
              <FocusIcon size={20} />
            </button>
          </div>

          <div
            className={`press relative flex min-h-(--round) min-w-0 flex-1 items-end gap-3 rounded-[25px] bg-elevated pr-[18px] pl-4 shadow-(--shadow-bar) [--give:0.985] max-[339px]:gap-2 max-[339px]:pr-3 max-[339px]:pl-3 ${
              writing ? "[--give:1]!" : "has-[[data-open]:active]:bg-surface-3"
            }`}
            onKeyDown={(e) => {
              if (e.nativeEvent.isComposing || e.key !== "Escape") return;
              e.preventDefault();
              e.stopPropagation();
              clear();
              field.current?.blur();
            }}
          >
            {/* "+" at rest; while writing, the empty box of the task about to be. */}
            <span aria-hidden="true" className="relative flex h-(--round) w-5 flex-none items-center justify-center self-start text-ink-2 [&>svg[data-icon]]:[stroke-width:1.5px]">
              <PlusIcon size={18} className={`${quiet} ${writing ? "scale-60 opacity-0" : ""}`} />
              <span className={`absolute size-5 rounded-full shadow-[inset_0_0_0_1.5px_var(--check-ring)] ${quiet} ${writing ? "" : "scale-60 opacity-0"}`} />
            </span>
            <span className="relative min-w-0 flex-1 py-[13px] max-[339px]:py-[11px]">
              {!title && (
                <span aria-hidden="true" className="pointer-events-none absolute inset-x-0 truncate text-[16px] leading-6 text-ink-3">
                  {label}
                </span>
              )}
              <AutoTextarea
                ref={field}
                data-bar-field=""
                value={title}
                aria-label={day ? label : tr("New task title")}
                maxLength={500}
                dir="auto"
                autoComplete="off"
                // Enter adds and goes on to the next one, and the phone's keyboard says so.
                enterKeyHint="next"
                onFocus={() => turn(true)}
                onBlur={(e) => {
                  // (the list of sizes takes the keys for a moment, and gives them back)
                  if (e.relatedTarget?.closest("[data-floating]") || document.activeElement === e.target) return;
                  turn(false);
                }}
                onChange={(e) => {
                  const words = e.target.value.replace(/\s*\n\s*/g, " ");
                  const late = (e.nativeEvent as InputEvent).inputType === "insertReplacementText" && performance.now() - added.current.at < 600;
                  if (late && !title && added.current.title.toLowerCase().includes(words.trim().toLowerCase())) return;
                  change(words);
                }}
                onKeyDown={(e) => {
                  if (e.nativeEvent.isComposing || e.key !== "Enter") return;
                  e.preventDefault();
                  add();
                }}
                // (four lines at most, then they scroll)
                className="max-h-24 min-h-6 overflow-y-auto! text-[16px] leading-6 text-ink [scrollbar-width:none]"
              />
            </span>
            {/* At rest the whole capsule takes the tap, and the field gets the keys within it. */}
            {!writing && <span data-open="" aria-hidden="true" onClick={() => writeInBar()} className="absolute inset-0 cursor-text rounded-[25px]" />}
            <span {...keep} className={`relative -mr-[13px] -ml-1.5 flex h-(--round) flex-none items-center self-start max-[339px]:-mr-2 ${has ? "" : "hidden"}`}>
              {has && (
                <ComposerSize
                  key={n}
                  title={title}
                  sizing={sizing}
                  onSize={(patch) => void Object.assign(sized.current, patch)}
                  field={field}
                  compact="late"
                  className="animate-[tile-in_200ms_var(--ease-out)]"
                />
              )}
            </span>
          </div>

          <div className="relative ml-(--gap) size-(--round) flex-none">
            {onSpeak ? (
              <button
                type="button"
                inert={has}
                onClick={() => {
                  field.current?.blur();
                  onSpeak();
                }}
                aria-label={tr("Speak your tasks")}
                className={`${ROUND} bg-elevated text-ink shadow-(--shadow-bar) active:bg-surface-3`}
              >
                <SkyMark size={24} />
              </button>
            ) : (
              // No Speak to offer: the arrow waits, gray, for the first word.
              <span aria-hidden="true" onClick={() => writeInBar()} className={`${ROUND} bg-surface-3 text-ink-3`}>
                <ArrowUpIcon size={20} />
              </span>
            )}
            {/* The arrow grows over it with the first letter: black all the way, never a gray in between. */}
            <span className={`absolute inset-0 transition-[transform,visibility] duration-200 ease-(--ease-out) ${has ? "" : "invisible scale-[0.01]"}`}>
              <button type="button" {...keep} onClick={add} aria-label={tr("Add task")} className={`${ROUND} bg-primary text-on-primary active:bg-primary-hover [&>svg[data-icon]]:[stroke-width:2px]!`}>
                <ArrowUpIcon size={20} />
              </button>
            </span>
          </div>
        </div>
      </div>
    </div>
  );
}
