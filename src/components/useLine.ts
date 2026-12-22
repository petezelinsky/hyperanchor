"use client";

import { useEffect, useRef, useState } from "react";
import { afterPress } from "./press";

/**
 * A line to write on that loses nothing: its words are kept (`keep`) with Enter (`done`), as the line is left and as
 * what it stands in closes (a window, focus), the way a task being written is kept anywhere. Only Esc drops them (`drop`).
 */
export function useLine(keep: (words: string) => void) {
  const [value, setValue] = useState("");
  // (at hand the moment the line goes, whatever has been drawn by then)
  const typed = useRef("");
  const type = (words: string) => {
    typed.current = words;
    setValue(words);
  };
  const done = () => {
    const words = typed.current.trim();
    type("");
    if (words) keep(words);
  };
  const closing = useRef(done);
  closing.current = done;
  useEffect(() => () => closing.current(), []);
  return {
    field: {
      value,
      onChange: (e: React.ChangeEvent<HTMLInputElement>) => type(e.target.value),
      // (left for another window, it goes on afterwards)
      onBlur: (e: React.FocusEvent) => {
        if (document.activeElement !== e.target) afterPress(done);
      },
    },
    done,
    drop: () => type(""),
  };
}
