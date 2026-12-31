"use client";

import { useCallback, useEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent as Press } from "react";
import { useSeen, useStill } from "./play";
import { speechOf } from "./speech";
import { AgentCard, FocusCard, GoalCard, LEAD, MonthCard, MorningCard, RoadCard, TodayCard, VoiceCard } from "./widgets";
import type { Words } from "./words";

/** The cards stand on a ring, all the way round; whoever is `GONE` places from the front is out of sight there. */
const N = 8;
const GONE = 3;
/** From −N/2 to N/2: how far round the ring something is, by the shorter way. */
const near = (o: number) => ((((o + N / 2) % N) + N) % N) - N / 2;
/**
 * How a card stands on it, `o` places from the front: how far the eye is, how far away the front, how wide the ring, and
 * how far apart its cards. (Each is seen by an eye of its own, all of them in the same place: put into one space together,
 * Chrome cuts the cards up along each other's planes and loses some of the pieces. And it is said here, not by a variable
 * in the styles: that would have everything on a card looked through again for every frame.)
 */
const EYE = 1220;
const AWAY = 232;
const ROUND = 1450;
const TURN = 14.2;
const place = (o: number) => `perspective(${EYE}px) translateZ(${ROUND - AWAY}px) rotateY(${(-o * TURN).toFixed(3)}deg) translateZ(${-ROUND}px)`;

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
  const engine = useRef<{ go: (to: number, quick?: boolean) => void; hold: (by: number) => void } | null>(null);

  /** Turns it until `to` is in front. (Whoever leaves the front has played its part, however early it is turned away.) */
  const go = useCallback(
    (to: number, quick?: boolean) => {
      setFront((from) => {
        if (from !== to) setIs((was) => ({ ...was, ...Object.fromEntries(Object.keys(plan[((from % N) + N) % N].plays).map((moment) => [moment, true])) }));
        return to;
      });
      engine.current?.go(to, quick);
    },
    [plan],
  );

  // The ring's own movement: a spring that never overshoots.
  useEffect(() => {
    const cards = [...box.current!.querySelectorAll<HTMLElement>(".hp-w")];
    let at = 0;
    let to = 0;
    let speed = 0;
    let pull = 3;
    let raf = 0;
    let last = 0;
    const put = () =>
      cards.forEach((card, i) => {
        const o = near(i - at);
        card.style.transform = place(o);
        card.style.visibility = Math.abs(o) > 3.7 ? "hidden" : "";
      });
    const frame = (now: number) => {
      const t = Math.min(0.05, last ? (now - last) / 1000 : 0.016);
      last = now;
      const k = Math.exp(-pull * t);
      const a = speed + pull * (at - to);
      at = to + (at - to + a * t) * k;
      speed = (speed - pull * a * t) * k;
      const rests = Math.abs(at - to) < 0.0004 && Math.abs(speed) < 0.002;
      if (rests) [at, speed] = [to, 0];
      put();
      raf = rests ? 0 : requestAnimationFrame(frame);
      if (rests) last = 0;
    };
    const run = () => void (raf ||= requestAnimationFrame(frame));
    engine.current = {
      go(next, quick) {
        to = next;
        pull = quick ? 5.5 : 3;
        if (still) [at, speed] = [to, 0];
        run();
      },
      hold(by) {
        at = to = by;
        speed = 0;
        run();
      },
    };
    return () => {
      cancelAnimationFrame(raf);
      engine.current = null;
    };
  }, [still]);

  // The part of the card in front, and then the next one's turn.
  const card = ((front % N) + N) % N;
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
  const drag = useRef<{ x: number; from: number; at: number; when: number; v: number; far: boolean; id: number } | null>(null);
  const step = () => (box.current!.querySelector<HTMLElement>(".hp-w")!.getBoundingClientRect().width || 280) * 1.12;
  const down = (e: Press<HTMLDivElement>) => {
    if (e.button) return;
    drag.current = { x: e.clientX, from: front, at: front, when: e.timeStamp, v: 0, far: false, id: e.pointerId };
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
    const now = d.from - by / step();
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
    const over = document.elementsFromPoint(e.clientX, e.clientY).find((el) => el.classList.contains("hp-w")) as HTMLElement | undefined;
    const by = over ? Math.round(near(Number(over.dataset.i) - front)) : 0;
    if (by) go(front + by, true);
  };
  const keys = (e: KeyboardEvent) => {
    const by = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!by) return;
    e.preventDefault();
    go(front + by, true);
  };

  const on = (i: number) => near(i - front) === 0;
  const all = still || undefined;
  const cards = [
    <VoiceCard key="voice" w={w} speaks={on(0) && seen && !still} said={all ?? is.said} />,
    <TodayCard key="today" w={w} landed={all ?? is.landed} ticked={all ?? is.ticked} />,
    <GoalCard key="goal" w={w} done={all || is.further ? 12 : 11} />,
    <MorningCard key="morning" w={w} rang={all ?? is.rang} />,
    <RoadCard key="road" w={w} drawn={all ?? is.drawn} />,
    <MonthCard key="month" w={w} filled={all ?? is.filled} />,
    <FocusCard key="focus" w={w} runs={!still && seen} />,
    <AgentCard key="agent" w={w} agreed={is.agreed} eased={all ?? is.eased} />,
  ];
  return (
    <div className="hp-ring" role="group" aria-label={label} tabIndex={0} ref={box} data-held={held || undefined} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onKeyDown={keys}>
      <div>
        {cards.map((content, i) => (
          <div key={i} data-i={i} data-front={on(i) || undefined} className={`hp-w i-part ${[0, 2, 6].includes(i) ? "hp-night" : [1, 4].includes(i) ? "" : "hp-w-gray"}`} role="img" aria-label={w.cards[i]} style={{ transform: place(near(i)) }}>
            <div aria-hidden="true" inert>
              {content}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
