"use client";

import { useRef } from "react";
import { Mark } from "../Brand";
import { useSeen } from "./play";

/** Hyperanchor's sign, as large as the end of the page: it comes up from under its edge, and stays. */
export function EndMark() {
  const box = useRef<HTMLDivElement>(null);
  const seen = useSeen(box, 0.350);
  return (
    <div ref={box} className="hp-sign" data-seen={seen || undefined} aria-hidden="true">
      <Mark size={300} />
    </div>
  );
}
