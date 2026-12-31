"use client";

import { useEffect } from "react";
import { Sky } from "../sky/Sky";
import { useTalk } from "./useTalk";
import { LEAD } from "./widgets";
import type { Words } from "./words";

/** The sky that hears a day said out loud. `hear` is told how many of its words are there by now, and which second it is. */
export default function RingVoice({ w, speaks, said, hear }: { w: Words; speaks: boolean; said: boolean; hear: (words: number, second: number | null) => void }) {
  const { t, listen, engine, words } = useTalk(w.said, LEAD, speaks);
  const talks = speaks && t >= 0 && !said;
  const second = talks ? Math.floor(t / 1000) : null;
  useEffect(() => hear(words.length, second), [hear, words.length, second]);
  return <Sky mode={talks ? "voice" : "rest"} paused={!speaks} listen={listen} engine={engine} className="size-full" />;
}
