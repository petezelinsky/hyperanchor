"use client";

import { useCallback, useEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent as Press } from "react";
import { Place } from "./Bent";
import { useSeen, useStill } from "./play";
import { CARDS, FIRST, narrow, near, ring } from "./round";
import { speechOf } from "./speech";
import { AgentCard, FocusCard, GoalCard, LEAD, MonthCard, MorningCard, RoadCard, TodayCard, VoiceCard } from "./widgets";
import type { Words } from "./words";

/** Whoever is so many places from the front is behind the reader's back; and which cards are black. */
const GONE = 3;
const NIGHT = [0, 2, 6];

/** What happens on a card while it is in front: when (ms after it began to come), and how long it stays. */
type Moment = "landed" | "said" | "ticked" | "further" | "rang" | "drawn" | "filled" | "agreed" | "eased";
const turns = (said: string): { stay: number; plays: Partial<Record<Moment, number>> }[] => {
  const speech = speechOf(said);
  return [
    { stay: LEAD + speech.press + 900, plays: { landed: LEAD + speech.sorted[0], said: LEAD + speech.press } },
    { stay: 4600, plays: { ticked: 1500 } },
    { stay: 4400, plays: { further: 1200 } },
    { stay: 4600, plays: { rang: 1100 } },
    { stay: 5000, plays: { drawn: 800 } },
    { stay: 4600, plays: { filled: 700 } },
    { stay: 5600, plays: {} },
    { stay: 6200, plays: { agreed: 2700, eased: 3100 } },
  ];
};

/**
 * What it does, on eight cards that stand round the reader: the one in front plays its part, the others wait at its
 * sides, and by and by the ring turns by one. It can be turned by hand as well: dragged, by a press on a card at its side,
 * with the arrow keys.
 */
export function Ring({ w, label }: { w: Words; label: string }) {
  const box = useRef<HTMLDivElement>(null);
  const seen = useSeen(box, 0.3);
  const still = useStill();
  // (which card is in front: it counts on, round after round)
  const [front, setFront] = useState(0);
  const [is, setIs] = useState<Partial<Record<Moment, boolean>>>({});
  const [held, setHeld] = useState(false);
  const plan = useMemo(() => turns(w.said), [w.said]);
  const engine = useRef<{ go: (to: number, quick?: boolean) => void; hold: (by: number) => void; step: () => number } | null>(null);

  /** Turns it until `to` is in front. (Whoever leaves the front, or is only passed, has played its part, however early that is.) */
  const go = useCallback(
    (to: number, quick?: boolean) => {
      setFront((from) => {
        const past = Array.from({ length: Math.abs(to - from) }, (_, i) => plan[(((from + Math.sign(to - from) * i) % CARDS) + CARDS) % CARDS].plays);
        if (past.length) setIs((was) => ({ ...was, ...Object.fromEntries(past.flatMap((plays) => Object.keys(plays)).map((moment) => [moment, true])) }));
        return to;
      });
      engine.current?.go(to, quick);
    },
    [plan],
  );

  // The ring's own movement: a spring that never overshoots. (And it comes round as soon as its window needs it to: round.ts.)
  const turned = useRef({ at: 0, to: 0, speed: 0 });
  useEffect(() => {
    const all = (card: HTMLElement, what: string) => [...card.querySelectorAll<HTMLElement>(what)];
    const cards = all(box.current!, ".hp-w").map((card) => ({ card, strips: all(card, ".hp-strip"), planes: all(card, ".hp-w-plane") }));
    const now = turned.current;
    let pull = 3;
    let raf = 0;
    let last = 0;
    let half = 0;
    let fit = 0;
    let by = 0;
    let on = ring(by);
    const put = () =>
      cards.forEach(({ card, strips, planes }, i) => {
        const o = near(i - now.at);
        const look = on.look(o, half);
        Object.assign(card.style, look);
        card.toggleAttribute("data-flat", !o);
        if (!look.opacity) return;
        strips.forEach((el, k) => (el.style.transform = on.strip(o, k)));
        planes.forEach((el) => (el.style.transform = on.plane(o)));
      });
    const frame = (ms: number) => {
      const t = Math.min(0.12, last ? (ms - last) / 1000 : 0.016);
      last = ms;
      const { at, to, speed } = now;
      const k = still ? 0 : Math.exp(-pull * t);
      const a = speed + pull * (at - to);
      now.at = to + (at - to + a * t) * k;
      now.speed = (speed - pull * a * t) * k;
      if (by !== fit) on = ring((by = still || Math.abs(fit - by) < 0.002 ? fit : fit + (by - fit) * Math.exp(-3 * t)));
      const rests = by === fit && Math.abs(now.at - to) < 0.0004 && Math.abs(now.speed) < 0.002;
      if (rests) Object.assign(now, { at: to, speed: 0 });
      put();
      raf = rests ? 0 : requestAnimationFrame(frame);
      if (rests) last = 0;
    };
    const run = () => void (raf ||= requestAnimationFrame(frame));
    const size = () => parseFloat(getComputedStyle(box.current!).getPropertyValue("--k")) || 1;
    const measure = () => {
      half = document.documentElement.clientWidth / size() / 2;
      fit = narrow(half);
      run();
    };
    engine.current = {
      go(to, quick) {
        now.to = to;
        pull = quick ? 5.5 : 3;
        run();
      },
      hold(at) {
        Object.assign(now, { at, to: at, speed: 0 });
        run();
      },
      step: () => on.step * size(),
    };
    measure();
    addEventListener("resize", measure);
    return () => {
      removeEventListener("resize", measure);
      cancelAnimationFrame(raf);
      engine.current = null;
    };
  }, [still]);

  // The part of the card in front, and then the next one's turn.
  const card = ((front % CARDS) + CARDS) % CARDS;
  useEffect(() => {
    if (still || !seen || held) return;
    const timers = Object.entries(plan[card].plays).map(([moment, ms]) => setTimeout(() => setIs((was) => ({ ...was, [moment]: true })), ms));
    timers.push(setTimeout(() => go(front + 1), plan[card].stay));
    return () => timers.forEach(clearTimeout);
  }, [front, card, seen, still, held, plan, go]);
  // Out of sight, a card goes back to its beginning.
  useEffect(() => {
    setIs((was) => {
      const now = { ...was };
      plan.forEach(({ plays }, i) => {
        for (const moment of Object.keys(plays) as Moment[])
          // (what was said lands on the card beside the one that hears it)
          if (Math.abs(near((moment === "landed" ? 1 : i) - front)) >= GONE) delete now[moment];
      });
      return now;
    });
  }, [front, plan]);

  // By hand.
  const drag = useRef<{ x: number; step: number; from: number; at: number; when: number; v: number; far: boolean; id: number } | null>(null);
  const down = (e: Press<HTMLDivElement>) => {
    if (e.button) return;
    drag.current = { x: e.clientX, step: engine.current?.step() ?? 1, from: front, at: front, when: e.timeStamp, v: 0, far: false, id: e.pointerId };
  };
  const move = (e: Press<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    const by = e.clientX - d.x;
    if (!d.far && Math.abs(by) < 7) return;
    if (!d.far) {
      d.far = true;
      box.current!.setPointerCapture(e.pointerId);
      setHeld(true);
    }
    const now = d.from - by / d.step;
    const ms = Math.max(1, e.timeStamp - d.when);
    d.v = 0.7 * ((now - d.at) / ms) + 0.3 * d.v;
    [d.at, d.when] = [now, e.timeStamp];
    engine.current?.hold(now);
  };
  const up = (e: Press<HTMLDivElement>) => {
    const d = drag.current;
    drag.current = null;
    if (!d) return;
    if (d.far) {
      setHeld(false);
      const far = Math.max(-1.500, Math.min(1.500, e.type === "pointercancel" ? 0 : d.v * 260));
      go(Math.round(d.at + far), true);
      return;
    }
    const over = document.elementsFromPoint(e.clientX, e.clientY).map((el) => el.closest<HTMLElement>(".hp-w")).find(Boolean);
    const by = over ? Math.round(near(Number(over.dataset.i) - front)) : 0;
    if (by) go(front + by, true);
  };
  const keys = (e: KeyboardEvent) => {
    const by = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!by) return;
    e.preventDefault();
    go(front + by, true);
  };

  // (only the card in front is alive)
  const on = (i: number) => near(i - front) === 0;
  const all = still || undefined;
  const cards = [
    <VoiceCard key="voice" w={w} speaks={on(0) && seen && !still} said={all ?? is.said} />,
    <TodayCard key="today" w={w} landed={all ?? is.landed} ticked={all ?? is.ticked} />,
    <GoalCard key="goal" w={w} done={all || is.further ? 12 : 11} />,
    <MorningCard key="morning" w={w} rang={all ?? is.rang} />,
    <RoadCard key="road" w={w} drawn={all ?? is.drawn} />,
    <MonthCard key="month" w={w} filled={all ?? is.filled} />,
    <FocusCard key="focus" w={w} runs={on(6) && seen && !still} />,
    <AgentCard key="agent" w={w} awake={on(7)} agreed={is.agreed} eased={all ?? is.eased} />,
  ];
  return (
    <div className="hp-ring" role="group" aria-label={label} tabIndex={0} ref={box} data-held={held || undefined} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onKeyDown={keys}>
      <div className="hp-round">
        {cards.map((content, i) => {
          const o = near(i);
          return (
            <div
              key={i}
              data-i={i}
              data-front={on(i) || undefined}
              data-flat={!o || undefined}
              className={`hp-w i-part ${NIGHT.includes(i) ? "hp-night" : [1, 4].includes(i) ? "" : "hp-w-gray"}`}
              role="img"
              aria-label={w.cards[i]}
              style={FIRST.look(o)}
            >
              <Place value={o}>{content}</Place>
            </div>
          );
        })}
      </div>
    </div>
  );
}
