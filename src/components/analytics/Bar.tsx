import type { ReactNode } from "react";
import { vars } from "./Pointed";

/**
 * A bar of a chart, in hundredths of its height: what got done, filled in ink, inside the outline of all there was (the
 * way a done task's box is filled and an open one's is empty), with its number on top. `at` is its place across the
 * chart, 0 to 1: the bars change their heights in a small wave.
 */
export function Bar({ at, done, open = 0, children }: { at: number; done: number; open?: number; children?: ReactNode }) {
  return (
    <span className="an-bar" data-open={open > 0} style={vars({ "--at": at, "--d": done, "--o": open })}>
      <i />
      <i />
      {children && <b>{children}</b>}
    </span>
  );
}
