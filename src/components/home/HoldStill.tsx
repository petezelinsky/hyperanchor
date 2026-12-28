"use client";

import { useState } from "react";
import { PauseIcon, PlayIcon } from "../icons";

/** Stops everything that moves on the page, and lets it go on. */
export function HoldStill({ stop, go }: { stop: string; go: string }) {
  const [held, setHeld] = useState(false);
  return (
    <button
      type="button"
      className="hp-still"
      onClick={() => {
        if (held) delete document.documentElement.dataset.motion;
        else document.documentElement.dataset.motion = "paused";
        setHeld(!held);
      }}
    >
      {held ? <PlayIcon size={11} /> : <PauseIcon size={11} />}
      {held ? go : stop}
    </button>
  );
}
