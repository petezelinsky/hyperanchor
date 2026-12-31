import type { CSSProperties, ReactNode } from "react";
import { AppIcon } from "../Brand";
import { Check, Chevron, Chips, Circle, Face, Field, Plus, Row, Spark } from "./ios";
import type { Words } from "./words";

/* The pages of the iPhone app the main page shows, each drawn from where its story stands. */

// ── Tasks ──

/**
 * Today: a meeting from the calendar, the day's tasks, and the groups under them. `came`: what was said out loud is in the
 * list, over the others, each with its day; `ticked`: today's yoga is done.
 */
export function DayPage({ w, came, ticked }: { w: Words; came?: boolean; ticked?: boolean }) {
  return (
    <>
      <div className="i-head">
        {w.today}
        <Chevron size={16} w={2.200} />
        <span className="i-glass i-date">
          <Chevron to="left" />
          {w.date}
          <Chevron to="right" />
        </span>
      </div>
      <div className="i-list">
        <div className="i-meet">
          <span>{w.meeting[0]}</span>
          <span>{w.meeting[1]}</span>
        </div>
        <div className="i-tasks">
          <div className="i-came" data-on={came || undefined}>
            <div>
              {w.found.map(([title, day, size]) => (
                <Row key={title} title={title} day={day === w.today ? undefined : day} size={size} isNew />
              ))}
            </div>
          </div>
          <Row title={w.yoga} under={w.yogaDay} size="S" done={ticked} />
          <Row title={w.client} size="S" />
          <Row title={w.slides} size="L" />
          <Row
            title={w.move}
            size="XL"
            chip={
              <span className="i-offer">
                <Spark />
                {w.splitInto}
              </span>
            }
          />
          <Row title={w.bills} size="XS" />
        </div>
        <Chips words={w.groups} count={[1, 2, 2]} />
      </div>
      <Field words={w.newTask} />
    </>
  );
}

// ── Speak ──

/** What is said there before anything is said; `off` once it is. */
export const Prompt = ({ w, off }: { w: Words; off?: boolean }) => (
  <p className="i-prompt" data-off={off || undefined}>
    <b>{w.prompt[0]}</b>
    <span>{w.prompt[1]}</span>
  </p>
);
export const Answers = ({ w, press }: { w: Words; press?: boolean }) => (
  <div className="i-answers">
    <span>{w.cancel}</span>
    <span data-press={press || undefined}>{w.ready}</span>
  </div>
);

/** Speak's night. Its words are there from the start; the sky and the voice (`children`) lie down over them when they come. */
export const SpeakPage = ({ w, children }: { w: Words; children: ReactNode }) => (
  <>
    <div className="i-night">
      <div className="i-told">
        <Prompt w={w} />
      </div>
      <Answers w={w} />
    </div>
    {children}
  </>
);

// ── Goals ──

/** The days of a goal as small circles, ten in a row; today's has a heavier line. */
export const Dots = ({ done, of = 30 }: { done: number; of?: number }) => (
  <span className="i-dots">
    {Array.from({ length: of }, (_, i) => (
      <i key={i} data-is={i < done ? "done" : i === done ? "now" : undefined} />
    ))}
  </span>
);

/** The card of a goal that is one small thing every day. */
const GoalCard = ({ w, done }: { w: Words; done: number }) => (
  <div className="i-goal">
    <div className="i-goal-top">
      <span>{w.everyDay}</span>
      <span>{w.until}</span>
    </div>
    <h4>{w.yoga}</h4>
    <p>{w.yogaNote}</p>
    <div className="i-goal-sum">
      <b key={done}>{done}</b>
      <span>{w.ofDays}</span>
    </div>
    <Dots done={done} />
    <div className="i-goal-now">
      <span className="i-box">
        <Circle size={20} done={done > 11} />
      </span>
      <span>{done > 11 ? w.doneToday : w.forToday}</span>
      <em>{w.yogaCard}</em>
    </div>
  </div>
);

export function GoalsPage({ w, done }: { w: Words; done: number }) {
  return (
    <>
      <div className="i-head">
        {w.goals}
        <em>{w.roadmap}</em>
        <span className="i-glass">
          <Plus />
        </span>
      </div>
      <GoalCard w={w} done={done} />
      <div className="i-goal i-goal-next">
        <Circle size={20} />
        <h4>{w.saving}</h4>
        <div className="i-goal-sum">
          <b>246</b>
        </div>
      </div>
      <div className="i-reached">
        <span>
          {w.reached} <em>2</em>
        </span>
        {w.shelf.map(([title, day]) => (
          <div key={title}>
            <i>
              <Check size={12} w={2.200} />
            </i>
            <em>{day}</em>
            <p>{title}</p>
            <u />
          </div>
        ))}
      </div>
    </>
  );
}

// ── The Roadmap ──

/** How far apart the goals turn off the road (points), and its own line. */
const TURN = 62;
const AXIS = 24;
/** The road narrows with distance, as roads do: its width at the goal that is `up` goals beyond the nearest one. */
const wide = (up: number) => 10.6 - up * 0.92;

/**
 * Every goal turns off the one road: today at the foot of it, the nearest goal in ink, the later ones up the road and
 * quiet; the one between them has no step planned yet, and its turn is only drawn. `drawn`: the way to the nearest goal is.
 */
export function Road({ w, drawn }: { w: Words; drawn: boolean }) {
  const last = w.road.length - 1;
  const near = last * TURN + 12;
  const now = near + 72;
  const end = now + 17;
  const top = wide(last) / 2;
  const turn = (y: number) => `M${AXIS} ${y + 17}Q${AXIS} ${y} ${AXIS + 17} ${y}H68`;
  return (
    <div className="i-road" data-drawn={drawn || undefined} style={{ height: end }}>
      <svg width="80" height={end} viewBox={`0 0 80 ${end}`} fill="none" strokeLinecap="round">
        <path d={turn(12)} stroke="var(--i-road)" strokeWidth={wide(2)} />
        <path d={turn(TURN + 12)} stroke="var(--i-road-edge)" strokeWidth={wide(1)} />
        <path d={turn(TURN + 12)} stroke="var(--i-page)" strokeWidth={wide(1) - 2.2} />
        <path d={`M${AXIS - 5.7} ${now}L${AXIS - top} 28h${top * 2}L${AXIS + 5.7} ${now}Z`} fill="var(--i-road)" />
        <path className="i-next" pathLength="1" d={`M${AXIS} ${now}V${near + 28}Q${AXIS} ${near} ${AXIS + 28} ${near}H67`} stroke="var(--ink)" strokeWidth="11" />
        <circle cx={AXIS} cy={now} r="17" fill="var(--ink)" />
        <path d={`M${AXIS} ${now - 9.5}l7.2 17-7.2-3.9-7.2 3.9Z`} fill="var(--i-page)" stroke="var(--i-page)" strokeWidth="1.2" strokeLinejoin="round" />
      </svg>
      {w.road.map(([title, when, days], i) => (
        <div key={title} className="i-stop" data-next={i === last || undefined} style={{ top: i * TURN }}>
          <b>{title}</b>
          <span>{when}</span>
          <em>{days}</em>
        </div>
      ))}
      <div className="i-stop i-now" style={{ top: now - 11 }}>
        <b>{w.today}</b>
      </div>
    </div>
  );
}

// ── The agent ──

/** Seven days as bars, one block a task. The three tasks to be moved lie on today as blocks of ink, then on the days with room. */
export function DayBars({ days, moved }: { days: string[]; moved: boolean }) {
  const all = [5, 4, 3, 1, 3, 1, 1];
  const goes = [3, 5, 6];
  return (
    <div className="i-bars" data-moved={moved || undefined}>
      {days.map((day, i) => {
        const at = goes.indexOf(i);
        return (
          <div key={day} data-now={i === 0 || undefined}>
            <em style={{ "--n": i === 0 ? (moved ? 5 : 8) : all[i] + (at < 0 ? 0 : 1) } as CSSProperties}>{i === 0 ? (moved ? 5 : 8) : all[i] + (at < 0 ? 0 : 1)}</em>
            {at >= 0 && <u style={{ "--n": all[i] } as CSSProperties} />}
            <i style={{ "--n": all[i] } as CSSProperties} />
            <span>{day}</span>
          </div>
        );
      })}
      {goes.map((to, k) => (
        <s key={to} style={{ "--k": k, "--to": to, "--n": 5 + k, "--m": all[to] } as CSSProperties} />
      ))}
    </div>
  );
}

// ── Out of the app: what iOS shows of it ──

/** A message from the app, as iOS sets it. */
export const Notice = ({ title, text, when }: { title: string; text: string; when: string }) => (
  <div className="i-notice">
    <AppIcon size={42} />
    <div>
      <b>{title}</b>
      <span>{when}</span>
      <p>{text}</p>
    </div>
  </div>
);

/** Focus in the Dynamic Island, opened. */
export const Island = ({ w, left }: { w: Words; left: string }) => (
  <div className="i-island">
    <span>{w.thirdOf}</span>
    <em>{left}</em>
    <b>{w.slides}</b>
    <i />
    <div>
      <span>{w.later}</span>
      <span>{w.done}</span>
    </div>
  </div>
);
