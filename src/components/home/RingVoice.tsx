"use client";

import { Sky } from "../sky/Sky";
import { useTalk } from "./useTalk";
import { LEAD } from "./widgets";
import type { Words } from "./words";

/** The sky hears a day said out loud, and its words come up under it. Before that it is at rest, and after it with all of them there. */
export default function RingVoice({ w, speaks, said }: { w: Words; speaks: boolean; said: boolean }) {
  const { t, listen, engine, words } = useTalk(w.said, LEAD, speaks);
  const talks = speaks && t >= 0;
  const heard = said ? Infinity : speaks ? words.length : 0;
  return (
    <>
      <time>{talks && !said ? `0:${String(Math.floor(t / 1000)).padStart(2, "0")}` : ""}</time>
      <div>
        <Sky mode={talks && !said ? "voice" : "rest"} paused={!speaks} listen={listen} engine={engine} className="size-full" />
      </div>
      <p>
        {w.said.split(" ").map((word, i) => (
          <span key={i} data-on={i < heard || undefined}>
            {word}{" "}
          </span>
        ))}
      </p>
    </>
  );
}
