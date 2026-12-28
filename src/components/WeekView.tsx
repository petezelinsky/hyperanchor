"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { matches, PHONE, useRoom } from "./media";
import { TaskTable } from "./table/TaskTable";
import type { Section, TableActions, TableState } from "./table/types";
import { WeekBoard } from "./table/WeekBoard";

const BOARD_MIN = 1000; // px of work area below which seven lanes get too narrow and the week becomes a list of days

type Props = {
  sections: Section[];
  state: TableState;
  actions: TableActions;
  /** The week's tasks have come. */
  ready: boolean;
  onOpenDay: (date: string) => void;
};

/**
 * The week, from edge to edge of the work area: seven lanes side by side where they fit, a list of days on smaller
 * screens. Which week it is, and the way to others, is in the bar above.
 */
export function WeekView({ sections, state, actions, ready, onOpenDay }: Props) {
  const [box, setBox] = useState<HTMLDivElement | null>(null);
  const board = useRoom(box, BOARD_MIN);

  // This week's list starts at today (the days before it are a flick up); any other week starts at its top. Seen to
  // again once its tasks have come, and the days have their height: unless the person has scrolled on by then.
  const week = sections[0]?.date;
  const placed = useRef<{ week?: string; top: number }>({ top: 0 });
  useLayoutEffect(() => {
    if (!box || board === null) return;
    const main = box.closest("main");
    const top = () => window.scrollY + (main?.scrollTop ?? 0);
    if (placed.current.week === week && placed.current.top !== top()) return;
    const today = board ? null : box.querySelector('[data-today=""]');
    if (today) {
      today.scrollIntoView({ block: "start" });
      // (phones: under the bar's second row as well, which stays until the list is scrolled on from here: Sidebar's AppBar)
      if (matches(PHONE)) window.scrollBy(0, -56);
    } else {
      main?.scrollTo({ top: 0 });
      window.scrollTo({ top: 0 });
    }
    if (matches(PHONE)) document.documentElement.style.setProperty("--start", `${Math.max(0, Math.round(window.scrollY))}px`);
    placed.current = { week, top: top() };
  }, [box, board, week, ready]);
  useEffect(() => () => void document.documentElement.style.removeProperty("--start"), []);

  return (
    <div ref={setBox} className="flex min-h-full flex-col">
      {board === true && <WeekBoard sections={sections} state={state} actions={actions} onOpenDay={onOpenDay} />}
      {board === false && (
        // The days one under another, in the same column as Day.
        <div className="mx-auto w-full max-w-[792px] pt-1 pb-6 md:px-6 md:pb-16">
          <TaskTable sections={sections} state={state} actions={actions} grouped onOpenDay={onOpenDay} />
        </div>
      )}
    </div>
  );
}
