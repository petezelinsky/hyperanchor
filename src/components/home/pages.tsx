import type { CSSProperties } from "react";
import { Check, Chevron, Chips, Circle, Face, Field, Finger, Plus, Row, Spark, Tabs, type Tab } from "./ios";
import type { Words } from "./words";

/* The pages of the iPhone app the main page shows, each drawn from where its story stands. */

// ── Tasks ──

/**
 * Today: a meeting from the calendar, the day's tasks, and the groups under them. `came`: what was said out loud is in the
 * list, over the others, each with its day; `ticked`: the client has their answer.
 */
export function DayPage({ w, speak, came, toast, touched, ticked, gone, tap }: { w: Words; speak?: boolean; came?: boolean; toast?: boolean; touched?: boolean; ticked?: boolean; gone?: boolean; tap?: Tab }) {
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
          {came && w.found.map(([title, day, size]) => <Row key={title} title={title} day={day === w.today ? undefined : day} size={size} isNew />)}
          <Row title={w.yoga} under={w.yogaDay} size="S" />
          <div className="i-goes" data-gone={gone || undefined}>
            <div>
              <Row title={w.client} size="S" touched={touched} done={ticked} />
            </div>
          </div>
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
        <Chips words={w.groups} count={[1, 2, gone ? 3 : 2]} />
      </div>
      <Toast w={w} on={!!toast} />
      <Field words={w.newTask} speak={speak} />
      <Tabs on="tasks" tap={tap} />
    </>
  );
}

/** What was just done, and the way back from it. */
const Toast = ({ w, on }: { w: Words; on: boolean }) => (
  <span className="i-toast" data-on={on || undefined}>
    {w.added}
    <b>{w.undo}</b>
  </span>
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
export const GoalCard = ({ w, done, touched }: { w: Words; done: number; touched?: boolean }) => (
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
        <Finger on={!!touched} />
      </span>
      <span>{done > 11 ? w.doneToday : w.forToday}</span>
      <em>{w.yogaCard}</em>
    </div>
  </div>
);

export function GoalsPage({ w, done, touched, turning, tap }: { w: Words; done: number; touched?: boolean; turning?: boolean; tap?: Tab }) {
  return (
    <>
      <div className="i-head">
        {w.goals}
        <em>
          {w.roadmap}
          <Finger on={!!turning} />
        </em>
        <span className="i-glass">
          <Plus />
        </span>
      </div>
      <GoalCard w={w} done={done} touched={touched} />
      <div className="i-goal i-goal-next">
        <Circle size={20} />
        <h4>{w.road[0][0]}</h4>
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
      <Tabs on="goals" tap={tap} />
    </>
  );
}

// ── The Roadmap ──

/** How far apart the goals turn off the road (points), and its own line. */
const TURN = 62;
const AXIS = 24;
/** The road narrows with distance, as roads do: its width at the goal that is `up` goals beyond the nearest one. */
const wide = (up: number) => 10.600 - up * 0.920;
/** Goals that have no step yet: their turns are drawn, not laid. */
const DRAWN = [1, 5];

/**
 * All goals on one road: today at the foot of it, the nearest goal in ink, the later ones up the road and quiet, what is
 * behind you under today. It is laid from today upwards as it comes into sight (`data-laid`, scenes.css). `far`: how
 * many goals up the road it shows.
 */
export function Road({ w, laid = true, far = 7 }: { w: Words; laid?: boolean; far?: number }) {
  const goals = w.road.slice(-far);
  const last = goals.length - 1;
  const near = last * TURN + 12;
  const here = near + 72;
  const now = here + 62;
  const end = now + 330;
  const top = wide(last) / 2;
  const at = (ms: number, long = 340) => ({ "--at": `${ms}ms`, "--for": `${long}ms` }) as CSSProperties;
  const turn = (y: number, r = 17) => `M${AXIS} ${y + r}Q${AXIS} ${y} ${AXIS + r} ${y}H68`;
  return (
    <div className="i-road" data-laid={laid || undefined} style={{ height: end } as CSSProperties}>
      <svg width="80" height={end} viewBox={`0 0 80 ${end}`} fill="none" strokeLinecap="round">
        <g stroke="var(--i-road)">
          {goals.slice(0, -1).map((_, i) =>
            DRAWN.includes(i + 7 - far) ? (
              <g key={i}>
                <path className="i-lay" pathLength="1" d={turn(i * TURN + 12)} stroke="var(--i-road-edge)" strokeWidth={wide(last - i)} style={at(900 - i * 90)} />
                <path className="i-lay" pathLength="1" d={turn(i * TURN + 12)} stroke="var(--i-page)" strokeWidth={wide(last - i) - 2.200} style={at(900 - i * 90)} />
              </g>
            ) : (
              <path key={i} className="i-lay" pathLength="1" d={turn(i * TURN + 12)} strokeWidth={wide(last - i)} style={at(900 - i * 90)} />
            ),
          )}
          <path className="i-lay" pathLength="1" d={`M${AXIS} ${now + 104}Q${AXIS} ${now + 90} ${AXIS + 14} ${now + 90}h20`} strokeWidth="10" style={at(0)} />
        </g>
        <path className="i-grow" d={`M${AXIS - 5.700} ${now}L${AXIS - top} 28h${top * 2}L${AXIS + 5.700} ${now}L${AXIS + 4.400} ${end}h-8.800Z`} fill="var(--i-road)" />
        <path className="i-lay" pathLength="1" d={`M${AXIS} ${now}V${near + 28}Q${AXIS} ${near} ${AXIS + 28} ${near}H67`} stroke="var(--ink)" strokeWidth="11" style={at(760, 820)} />
        <g className="i-pop" style={at(1150)}>
          <circle cx={AXIS} cy={here} r="15" fill="var(--i-page)" stroke="var(--ink)" strokeWidth="4.200" />
        </g>
        <g className="i-pop" style={at(560)}>
          <circle cx={AXIS} cy={now} r="17" fill="var(--ink)" />
          <path d={`M${AXIS} ${now - 9.500}l7.200 17-7.200-3.900-7.200 3.900Z`} fill="var(--i-page)" stroke="var(--i-page)" strokeWidth="1.200" strokeLinejoin="round" />
        </g>
        {[
          [AXIS, now + 43],
          [AXIS + 35, now + 90],
        ].map(([x, y]) => (
          <g key={y} strokeLinejoin="round">
            <circle cx={x} cy={y} r="8.400" fill="var(--check-ring)" />
            <path d={`M${x - 3.500} ${y + 0.200}l2.500 2.500 4.600-5.200`} stroke="var(--i-page)" strokeWidth="1.700" />
          </g>
        ))}
        <circle cx={AXIS} cy={now + 141} r="7.600" fill="var(--i-page)" stroke="var(--check-ring)" strokeWidth="1.900" />
      </svg>
      {goals.map(([title, when, days], i) => (
        <div key={title} className="i-stop" data-next={i === last || undefined} style={{ top: i * TURN, ...at(1180 - i * 90) }}>
          <b>{title}</b>
          <span>{when}</span>
          <em>{days}</em>
        </div>
      ))}
      <div className="i-stop i-here" style={{ top: here - 13, ...at(1250) }}>
        <b>{w.yoga}</b>
        <span>{w.yogaHere}</span>
      </div>
      <div className="i-stop i-now" style={{ top: now - 11, ...at(640) }}>
        <b>{w.today}</b>
      </div>
      <div className="i-stop i-now i-was" style={{ top: now + 32, ...at(420) }}>
        <b>{w.pushups}</b>
        <em>{w.yesterday}</em>
      </div>
      <div className="i-stop i-was" style={{ top: now + 79, ...at(300) }}>
        <b>{w.shelf[0][0]}</b>
        <span>{w.shelf[0][1]}</span>
      </div>
      <div className="i-stop i-now i-was" style={{ top: now + 130, ...at(200) }}>
        <b>{w.portrait}</b>
        <em>{w.today} →</em>
      </div>
    </div>
  );
}

export function RoadPage({ w, laid, tap }: { w: Words; laid: boolean; tap?: Tab }) {
  return (
    <>
      <div className="i-head">
        <em>{w.goals}</em>
        {w.roadmap}
        <span className="i-glass">
          <Plus />
        </span>
      </div>
      <div className="i-roadpage">
        <Road w={w} laid={laid} />
      </div>
      <Tabs on="goals" tap={tap} />
    </>
  );
}

// ── The agent ──

/** What it noticed and what it asks; said yes to, what became of it. */
export const Says = ({ words: [says, asks], moved, yes }: { words: string[]; moved?: string; yes?: boolean }) => (
  <p className="i-says" data-yes={yes || undefined}>
    <span>
      {says} <em>{asks}</em>
    </span>
    {moved && <span>{moved}</span>}
  </p>
);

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

export function AgentPage({ w, awake, press, moved, glad, tap }: { w: Words; awake: boolean; press?: boolean; moved: boolean; glad?: boolean; tap?: Tab }) {
  return (
    <>
      <div className="i-head">
        {w.agent}
        <span className="i-glass i-rules">{w.rules}</span>
      </div>
      <div className="i-agent" data-awake={awake || undefined}>
        <Face size={65} glad={glad} style={{ "--y": moved ? 0 : 1, "--open": awake ? 1 : 0.367 } as CSSProperties} />
        <Says words={w.full} moved={w.moved} yes={moved} />
        <DayBars days={w.days} moved={moved} />
        <div data-taken={moved || undefined}>
          <span className="i-key i-key-bare">{w.notNow}</span>
          <span className="i-key" data-press={press || undefined}>
            {w.move3}
            <Finger on={!!press} />
          </span>
        </div>
      </div>
      <Field words={w.ask} />
      <Tabs on="agent" tap={tap} />
    </>
  );
}

// ── Out of the app: what iOS shows of it ──

/** A message from the app, as iOS sets it. */
export const Notice = ({ title, text, when }: { title: string; text: string; when: string }) => (
  <div className="i-notice">
    <Logo />
    <div>
      <b>{title}</b>
      <span>{when}</span>
      <p>{text}</p>
    </div>
  </div>
);

/** The app's icon. */
export const Logo = () => (
  <svg className="i-logo" viewBox="0 0 100 100" aria-hidden="true">
    <rect width="100" height="100" rx="23" fill="#fff" />
    <path
      transform="translate(24 20) scale(.288)"
      fill="#111"
      d="M0 0L48 0L48 56L58 56A58 58 0 0 1 113.430 96.940A10 10 0 0 0 132.990 94L132.990 56L180.990 56L180.990 208L132.990 208L132.990 152L122.990 152A58 58 0 0 1 67.560 111.060A10 10 0 0 0 48 114L48 152L0 152Z"
    />
  </svg>
);

/** Focus on the Lock Screen: the task in hand, and what is left of the round. */
export const LiveCard = ({ w, left, ticked }: { w: Words; left: string; ticked?: boolean }) => (
  <div className="i-live">
    <Circle size={26} done={ticked} />
    <div>
      <b>{w.slides}</b>
      <span>{w.thirdOf}</span>
    </div>
    <em>{left}</em>
    <i />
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
