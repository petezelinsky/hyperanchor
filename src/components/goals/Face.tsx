"use client";

import { memo, useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type Ref } from "react";
import { dayDiff, parseYmd } from "@/lib/dates";
import { WEEK_STEPS, type Due, type GoalWeek } from "@/lib/goals";
import { num, tr, trn } from "@/lib/i18n";
import type { Goal } from "@/lib/types";
import { GOAL_TITLE_MAX } from "@/lib/validate";
import { ChevronDown, SparkIcon } from "../icons";
import { dueShort, reachedOn } from "./words";

// The title's sizes, largest first, each with the note's beside it: the first pair that fits the card is the one used.
const LADDER = [
  [30, 15],
  [27, 15],
  [27, 14],
  [24, 14],
  [24, 13],
  [21, 13],
  [21, 12],
  [19, 12],
  [17, 12],
  [16, 11],
] as const;
// On the grid every card has the same sizes, three lines of each at most, so the lines of a row of cards meet.
const EVEN = LADDER[3];
const EVEN_LINES = 3;

/**
 * Sets the title and the note to the largest sizes at which both stay inside the card (`even`: to the grid's sizes).
 * `glide`: from the sizes they had, so on the sheet the words grow as it opens off its card and shrink as it lands.
 */
function fit(face: HTMLElement, even: boolean, glide: boolean) {
  const t = face.querySelector<HTMLElement>(".gl-t");
  const d = face.querySelector<HTMLElement>(".gl-d");
  const body = face.querySelector<HTMLElement>(".gl-body");
  if (!t || !d || !body) return;
  const sizes = () => [t.style.fontSize, t.style.lineHeight, d.style.fontSize, d.style.lineHeight, t.style.height] as const;
  const restore = (s: ReturnType<typeof sizes>) => {
    [t.style.fontSize, t.style.lineHeight, d.style.fontSize, d.style.lineHeight, t.style.height] = s;
  };
  const from = glide && t.style.fontSize ? sizes() : null;
  // Measured without motion: only the sizes it ends on are shown.
  face.classList.add("fitting");
  for (const [ts, ds] of even ? [EVEN] : LADDER) {
    const line = Math.round(ts * 1.17);
    t.style.fontSize = `${ts}px`;
    t.style.lineHeight = `${line}px`;
    d.style.fontSize = `${ds}px`;
    d.style.lineHeight = `${Math.round(ds * 1.5)}px`;
    t.classList.toggle("small", ts <= 21);
    if (t instanceof HTMLTextAreaElement) {
      t.style.height = "auto";
      t.style.height = `${even ? Math.min(t.scrollHeight, EVEN_LINES * line) : t.scrollHeight}px`;
    }
    if (body.scrollHeight <= body.clientHeight + 1) break;
  }
  const to = sizes();
  if (from) restore(from);
  void face.offsetWidth;
  face.classList.remove("fitting");
  if (from) restore(to);
}

// How full each goal's weeks were when last drawn: a week that filled since then is seen filling.
const lastSeen = new Map<string, number[]>();

function useFills(id: string, weeks: GoalWeek[]) {
  const now = weeks.map((w) => Math.min(w.done, WEEK_STEPS) / WEEK_STEPS);
  const key = now.join();
  const [shown, setShown] = useState(() => lastSeen.get(id) ?? now);
  useEffect(() => {
    lastSeen.set(id, now);
    // A beat after the card is on screen, so the change is seen.
    const t = setTimeout(() => setShown(now), 280);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [id, key]);
  return shown.length === now.length ? shown : now;
}

export type FaceProps = {
  /** Names the goal to the squares' memory ("new" for the empty card). */
  id: string;
  title: string;
  description: string;
  due: Due;
  ai: boolean;
  reachedAt: string | null;
  weeks: GoalWeek[];
  /** Steps done in those weeks. */
  inWeeks: number;
  todayKey: string;
  /** Drawn as reached (what holds the face turns the paper to ink with `gl-won`; the face changes its words). */
  won?: boolean;
  /** The empty card: the question where a title would be. */
  empty?: boolean;
  /** The sheet's cover: the title is a field (`locked` while the details aren't open: it can be read, not typed in). */
  edit?: { onChange: (title: string) => void; onEnter: () => void; locked?: boolean };
  titleRef?: Ref<HTMLTextAreaElement>;
  /** Makes the weeks a button (they open what was done). */
  onWeeks?: () => void;
  weeksLabel?: string;
  weeksOpen?: boolean;
  /** Laid out in the flow of a page (phones), at fixed sizes, instead of fitted into a card. */
  flow?: boolean;
  /** At the grid's sizes, like every card on it, instead of the largest that fit. */
  even?: boolean;
  /** A goal in progress: the ring at its head marks it as reached (`ticked`: it just did). */
  onReach?: () => void;
  ticked?: boolean;
  /** What it took, in place of the days left, on a goal just reached (Moment.tsx): the steps, and over how long. (Nothing of it for a goal without steps.) */
  took?: { steps: number; over: string };
};

/**
 * The ring of a goal, as a task has its circle: open while the goal is in progress, filled and ticked once it is reached
 * (`just`: at this very moment, so the tick is seen being drawn).
 */
const Ring = ({ on = false, just = false }: { on?: boolean; just?: boolean }) => (
  <i className={`gl-ring${on ? " on" : ""}${just ? " just" : ""}`} aria-hidden="true">
    <svg viewBox="0 0 12 12" fill="none">
      <path d="M2.6 6.3 5 8.6 9.4 3.7" stroke="currentColor" strokeWidth="1.45" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  </i>
);

/**
 * The face of a goal: what it is, why, how many days are left (large: the one number a card is read for), and its
 * weeks, a bar a week as tall as what was done in it. The same face is a card on the grid, the cover of the open
 * sheet, and both sides of the card that turns over when its goal is reached. At its head is the ring that marks the goal
 * as reached; in an open goal the ring has the words beside it, as one button.
 */
export const Face = memo(function Face({ id, title, description, due, ai, reachedAt, weeks, inWeeks, todayKey, won = false, empty = false, edit, titleRef, onWeeks, weeksLabel, weeksOpen, flow = false, even = false, onReach, ticked = false, took }: FaceProps) {
  const ref = useRef<HTMLDivElement>(null);
  // The sizes it was last fitted at: the sheet's cover glides from the grid's sizes to its own, and back.
  const wasEven = useRef(even);
  const shown = useFills(id, weeks);
  // Fonts that arrive after the first paint change what fits.
  const [fonts, setFonts] = useState(0);
  useEffect(() => {
    let alive = true;
    void document.fonts?.ready.then(() => alive && setFonts(1));
    return () => {
      alive = false;
    };
  }, []);
  useLayoutEffect(() => {
    const face = ref.current;
    if (!face) return;
    const glide = !!edit && wasEven.current !== even;
    wasEven.current = even;
    if (!flow) return fit(face, even, glide);
    // In the flow of a page nothing is fitted; the title's field is as tall as its text.
    const field = face.querySelector<HTMLTextAreaElement>("textarea.gl-t");
    if (!field) return;
    field.style.height = "auto";
    field.style.height = `${field.scrollHeight}px`;
  }, [title, description, empty, flow, fonts, !!edit, even]);

  // Days to the deadline (past it: how many over). A goal reached, or one with no deadline, has none.
  const left = won || empty || !due.due ? null : dayDiff(parseYmd(due.due), parseYmd(todayKey));

  const squares = (
    <>
      <span className="gl-sq">
        {weeks.map((w, i) => (
          <i key={w.start} className={i === weeks.length - 1 ? "now" : undefined} style={{ "--f": shown[i] } as CSSProperties} />
        ))}
      </span>
      <span className="gl-cap">
        <span className="min-w-0 flex-1 truncate">{took ? took.over : <Done n={inWeeks} weeks={weeks.length} won={won} />}</span>
        {ai && (
          <span className="gl-aim">
            <SparkIcon size={12} />
            AI
          </span>
        )}
        {onWeeks && (
          <span className="gl-chev">
            <ChevronDown size={12} />
          </span>
        )}
      </span>
    </>
  );

  return (
    <div ref={ref} className={`gl-face font-sans${even ? " even" : ""}`}>
      <div className="gl-meta">
        {won ? (
          <span className="gl-kind">
            <Ring on />
            <span>{tr("Reached")}</span>
          </span>
        ) : onReach || ticked ? (
          <span className="gl-kind gl-do">
            <button
              type="button"
              role="checkbox"
              aria-checked={ticked}
              aria-label={tr("Mark as reached")}
              // (in an open goal the words are there to be read)
              data-tip={edit ? undefined : tr("Mark as reached")}
              onClick={(e) => {
                e.stopPropagation();
                if (!ticked) onReach?.();
              }}
            >
              <Ring on={ticked} just={ticked} />
            </button>
            <span className="gl-word" aria-hidden="true">
              <span>{tr("Goal")}</span>
              {edit && <span>{tr("Mark as reached|button")}</span>}
            </span>
          </span>
        ) : (
          <span className="gl-kind">{tr("Goal")}</span>
        )}
        <span className="tabular">{won && reachedAt ? reachedOn(reachedAt, todayKey) : dueShort(due, todayKey)}</span>
      </div>
      <div className="gl-body">
        {edit ? (
          <textarea
            ref={titleRef}
            className={`gl-t font-display${flow ? " text-[26px] leading-[30px]" : ""}`}
            rows={1}
            maxLength={GOAL_TITLE_MAX}
            dir="auto"
            spellCheck={false}
            enterKeyHint="next"
            placeholder={tr("What do you want to reach?")}
            aria-label={tr("Goal")}
            readOnly={edit.locked}
            tabIndex={edit.locked ? -1 : undefined}
            value={title}
            onChange={(e) => edit.onChange(e.target.value.replace(/[\r\n]+/g, " "))}
            onKeyDown={(e) => {
              if (e.key !== "Enter" || e.nativeEvent.isComposing || e.metaKey || e.ctrlKey) return;
              e.preventDefault();
              edit.onEnter();
            }}
          />
        ) : (
          <p dir="auto" className={`gl-t font-display${empty ? " ph" : ""}`}>
            {empty ? tr("What do you want to reach?") : title}
          </p>
        )}
        <p dir="auto" className={`gl-d${flow ? " text-callout" : ""}`}>
          {description}
        </p>
      </div>
      {took ? (
        took.steps > 0 && (
          <p className={`gl-big${took.steps >= 1000 ? " long" : ""}`}>
            <b data-count="">{num(took.steps)}</b>
            <span>{trn(took.steps, "step done", "steps done")}</span>
          </p>
        )
      ) : left !== null && (
        <p className={`gl-big${Math.abs(left) >= 1000 ? " long" : ""}`}>
          <b>{num(Math.abs(left))}</b>
          <span>{left >= 0 ? trn(left, "day left", "days left") : trn(-left, "day overdue", "days overdue")}</span>
        </p>
      )}
      {took?.steps === 0 ? null : onWeeks ? (
        <button type="button" className="gl-weeks" onClick={onWeeks} aria-label={weeksLabel} aria-expanded={weeksOpen}>
          {squares}
        </button>
      ) : (
        <div className="gl-weeks" style={{ cursor: "inherit", background: "none" }}>
          {squares}
        </div>
      )}
    </div>
  );
});

/** How many steps are done, and in how many weeks. (A goal reached without any has nothing to say about that.) */
function Done({ n, weeks, won }: { n: number; weeks: number; won: boolean }) {
  if (!n) return won ? null : tr("Nothing done yet");
  return (
    <>
      <b>{num(n)}</b> {trn(weeks, "done in {n} week", "done in {n} weeks")}
    </>
  );
}

/**
 * A goal reached, on the shelf: its card folded down to a tile of the same material, with what the card says first
 * (Reached, the day), the goal, and the steps done. The whole tile opens the goal (without `onOpen`, it is a picture of
 * one on its way). `held`: its place is kept, out of sight, for the card that is flying there; `lit`: it has just landed.
 */
export function Tile({ ref, goal, weeks, inWeeks, todayKey, onOpen, held, lit }: { ref?: Ref<HTMLButtonElement>; goal: Goal; weeks: number; inWeeks: number; todayKey: string; onOpen?: () => void; held?: boolean; lit?: boolean }) {
  return (
    <button ref={ref} type="button" data-goal={goal.id} className={`gl-tile gl-won${held ? " held" : ""}${lit ? " lit" : ""}`} aria-label={tr("Open “{title}”", { title: goal.title })} onClick={onOpen}>
      <span className="gl-meta">
        <span className="gl-kind">
          <Ring on />
          <span>{tr("Reached")}</span>
        </span>
        {goal.reachedAt && <span className="tabular">{reachedOn(goal.reachedAt, todayKey)}</span>}
      </span>
      <span dir="auto" className="gl-tile-t font-display">
        {goal.title}
      </span>
      <span className="gl-cap">
        <span className="min-w-0 flex-1 truncate">
          <Done n={inWeeks} weeks={weeks} won />
        </span>
      </span>
    </button>
  );
}
