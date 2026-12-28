"use client";

import { useEffect, useRef, useState, type CSSProperties } from "react";
import { Check, Circle, Face, Finger, Iphone, Row, Size, Spark, Status, Watch } from "./ios";
import { DayBars, LiveCard, Notice, Road, Says } from "./pages";
import { useFace, useRound, useSeen, useSteps, useStill } from "./play";
import type { Words } from "./words";

/* The pieces of the app that stand on the main page larger than life, one to a card. */

// ── The agent ──

/** Three things it has noticed, one after another: a day too full (three tasks go to quieter days), a task put off, a goal near. */
export function AgentScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step } = useSteps(box, [500, 2900, 3250, 4900, 7000, 11200], { rest: 4300, end: 1 });
  useFace(box, step > 0);
  const at = step < 5 ? 0 : step < 6 ? 1 : 2;
  const moved = step === 3 || step === 4;
  return (
    <div ref={box} className="hp-agent i-part">
      <Face size={140} glad={step === 3} style={{ "--open": step ? 1 : 0.367, "--y": at === 0 && !moved ? 0.9 : at === 2 ? 0.7 : 0.4, "--x": at === 2 ? 0.6 : at === 1 ? -0.4 : 0 } as CSSProperties} />
      <div className="hp-turns">
        <div data-on={at === 0 || undefined}>
          <Says words={w.full} moved={w.moved} yes={moved} />
          <DayBars days={w.days} moved={moved} />
          <span className="i-key" data-press={step === 2 || undefined} data-taken={moved || undefined}>
            {w.move3}
            <Finger on={step === 2} />
          </span>
        </div>
        <div data-on={at === 1 || undefined}>
          <Says words={w.waited} />
          <Row title={w.portrait} under={w.road[3][0]} size="M" />
          <span className="i-key">{w.start}</span>
        </div>
        <div data-on={at === 2 || undefined}>
          <Says words={w.pace} />
          <Slope days={w.paceDays} />
          <span className="i-key">{w.addIt}</span>
        </div>
      </div>
    </div>
  );
}

/** Push-ups on the way to fifty: what is done, the next one in dashes, the rest as far as they go at this pace. */
const Slope = ({ days }: { days: string[] }) => {
  const at = (i: number) => ({ cx: 11.600 + i * 23.250, cy: 103 - i * 5.400 });
  const up = (i: number) => ({ x: at(i).cx, y: at(i).cy - 13 });
  return (
    <svg className="hp-slope" viewBox="0 0 372 136" fill="none">
      {Array.from({ length: 16 }, (_, i) =>
        i < 8 ? (
          <circle key={i} {...at(i)} r="6.500" fill="var(--ink)" />
        ) : i === 8 ? (
          <circle key={i} {...at(i)} r="5.700" stroke="var(--ink)" strokeWidth="1.600" strokeDasharray="2.400 2.080" />
        ) : (
          <circle key={i} {...at(i)} r="5.900" stroke="var(--check-ring)" strokeWidth="1.200" />
        ),
      )}
      <text {...up(7)}>41</text>
      <text {...up(15)}>50</text>
      <text className="hp-slope-day" x="5" y="133">
        {days[0]}
      </text>
      <text className="hp-slope-day" x="367" y="133">
        {days[1]}
      </text>
    </svg>
  );
};

// ── One tick a day ──

/** Thirty days to tick. The twelfth is ticked for you; the rest, whoever feels like it can tick here and now. */
export function DaysScene({ w, words }: { w: Words; words: { tick: string; reached: string } }) {
  const box = useRef<HTMLDivElement>(null);
  const seen = useSeen(box, 0.6);
  const still = useStill();
  const [done, setDone] = useState(11);
  const [touch, setTouch] = useState(false);
  const mine = useRef(false);
  useEffect(() => {
    if (!seen || still || mine.current || done !== 11) return;
    const a = setTimeout(() => setTouch(true), 900);
    const b = setTimeout(() => {
      setTouch(false);
      if (!mine.current) setDone(12);
    }, 1200);
    return () => [a, b].forEach(clearTimeout);
  }, [seen, still, done]);
  // All thirty: the goal is reached, and a while later it is the twelfth day again.
  useEffect(() => {
    if (done < 30) return;
    const id = setTimeout(() => setDone(12), 3600);
    return () => clearTimeout(id);
  }, [done]);
  return (
    <div ref={box} className="hp-month i-part" data-all={done >= 30 || undefined}>
      <div className="hp-sum">
        <b key={done}>{done}</b>
        <span>{done >= 30 ? words.reached : w.ofDays}</span>
      </div>
      <button
        type="button"
        aria-label={words.tick}
        onClick={() => {
          mine.current = true;
          setDone((d) => Math.min(30, d + 1));
        }}
      >
        {Array.from({ length: 30 }, (_, i) => (
          <span key={i} data-is={i < done ? "done" : i === done ? "now" : undefined}>
            <i>{i + 1}</i>
            <Check size={20} w={1.700} />
            <Finger on={touch && i === 11} />
          </span>
        ))}
      </button>
    </div>
  );
}

// ── Too big? Split it ──

export function SplitScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step } = useSteps(box, [900, 1200, 3300, 3600, 5000, 5300], { rest: 4200 });
  const open = step >= 2;
  const split = step >= 4;
  const one = step >= 6;
  return (
    <div ref={box} className="hp-split i-part">
      <Row title={w.yoga} under={w.yogaDay} size="S" />
      <div className="i-row" data-picked={open || undefined}>
        <div className="i-line">
          <span className="i-box">
            <Circle part={one ? 0.250 : 0} />
          </span>
          <span className="i-name">{w.move}</span>
          <span className={split ? "i-part-count" : "i-offer"}>
            {split ? (
              one ? (
                w.partsDone
              ) : (
                w.partsNone
              )
            ) : (
              <>
                <Spark />
                {w.splitInto}
              </>
            )}
            <Finger on={step === 1} />
          </span>
          <i className="i-gap" />
          <Size>XL</Size>
        </div>
        <div className="i-fold" data-open={open || undefined}>
          <div>
            {w.parts.map((part, i) => (
              <div key={part} className="i-piece" data-done={(one && i === 0) || undefined}>
                <span className="i-box">
                  <Circle size={16.500} dashed={!split} done={one && i === 0} />
                  <Finger on={step === 5 && i === 0} />
                </span>
                <span className="i-name">{part}</span>
                <i className="i-gap" />
                <Size>{["M", "S", "L", "S"][i]}</Size>
              </div>
            ))}
            <div className="i-fold" data-open={!split || undefined}>
              <div>
                <div className="i-answer">
                  <span className="i-key i-key-ink i-key-small" data-press={step === 3 || undefined}>
                    {w.split}
                    <Finger on={step === 3} />
                  </span>
                  <span>{w.whole}</span>
                  <span className="i-key i-key-small">
                    <Watch />
                    {w.focus}
                  </span>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
      <Row title={w.call} size="S" />
    </div>
  );
}

// ── All goals, one road ──

export function RoadScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const seen = useSeen(box, 0.4);
  const still = useStill();
  const [laid, setLaid] = useState(true);
  const first = useRef(true);
  useEffect(() => {
    if (still) return setLaid(true);
    if (first.current) {
      first.current = false;
      setLaid(false);
    }
    if (seen) setLaid(true);
  }, [seen, still]);
  return (
    <div ref={box} className="hp-road i-part">
      <Road w={w} laid={laid} far={5} />
    </div>
  );
}

// ── One thing at a time ──

/** Figures that roll one by one, out of a blur, as the app's do. */
export function Rolling({ text }: { text: string }) {
  return (
    <span className="hp-rolling">
      {[...text].map((c, i) => (
        <span key={text.length - i} data-dots={c === ":" || undefined}>
          <i key={c}>{c}</i>
        </span>
      ))}
    </span>
  );
}

/** The round's time, large, and under it the one task in hand on the deck of those that wait. */
export function FocusScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step, seen, still } = useSteps(box, [3400, 3700, 4700, 8200, 8500, 9500], { rest: 3200, end: 0 });
  const left = useRound(seen && !still, 25, 3);
  const deck = [w.draft, w.call, w.walk];
  const gone = step >= 6 ? 2 : step >= 3 ? 1 : 0;
  const press = step === 1 || step === 4;
  const ticked = step === 2 || step === 5;
  return (
    <div ref={box} className="hp-focus i-part">
      <Rolling text={left} />
      <div className="hp-deck">
        {[...deck, "", ""].map((title, i) => (
          <div key={i} data-at={i - gone} data-done={(ticked && i === gone) || undefined}>
            {title && (
              <>
                <Circle size={26} done={ticked && i === gone} />
                <span>{title}</span>
              </>
            )}
          </div>
        ))}
      </div>
      <div className="hp-keys">
        <span className="i-key">{w.later}</span>
        <span className="i-key i-key-ink" data-press={press || undefined}>
          <Check size={17} w={2.200} />
          {w.done}
          <Finger on={press} />
        </span>
      </div>
    </div>
  );
}

// ── It reminds you quietly ──

/** The Lock Screen over a day: the morning's message, one before what has a time, the round of focus, the evening's. */
export function LockScene({ w }: { w: Words }) {
  const box = useRef<HTMLDivElement>(null);
  const { step, seen, still } = useSteps(box, [700, 3000, 5600, 8400], { rest: 4600 });
  const left = useRound(seen && !still, 25, 720);
  const time = ["7:59", "8:00", "9:45", "11:20", "20:30"][step] ?? "20:30";
  const all = [
    <Notice key="a" title={w.morning[0]} text={w.morning[1]} when={w.now} />,
    <Notice key="b" title={w.soon[0]} text={w.soon[1]} when={w.now} />,
    <LiveCard key="c" w={w} left={left} />,
    <Notice key="d" title={w.evening[0]} text={w.evening[1]} when={w.now} />,
  ];
  return (
    <div ref={box} className="hp-lock">
      <Iphone>
        <Status time="" />
        <div className="i-lock">
          <span>{w.longDate}</span>
          <b>
            <Rolling text={time} />
          </b>
          <div>
            {all.map((it, i) => (
              <div key={i} data-on={i < step || undefined}>
                <div>{it}</div>
              </div>
            ))}
          </div>
        </div>
      </Iphone>
    </div>
  );
}

// ── The end ──

/** The agent looks out from behind the page's lower edge, after whoever is there. */
export function EndFace() {
  const box = useRef<HTMLDivElement>(null);
  useFace(box);
  return (
    <div ref={box} className="hp-peek" aria-hidden="true">
      <Face size={420} />
    </div>
  );
}
