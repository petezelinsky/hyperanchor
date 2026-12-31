"use client";

import { createContext, use, type CSSProperties, type ReactNode } from "react";
import { FIRST, STRIPS } from "./round";

/** How far from the front the card this is on stands as the page is drawn. */
export const Place = createContext(0);

/** Something flat on a card. */
export function Plane({ className, children }: { className: string; children?: ReactNode }) {
  return (
    <div className={`hp-w-plane ${className}`} style={{ transform: FIRST.plane(use(Place)) }} aria-hidden="true">
      {children}
    </div>
  );
}

/**
 * A card with `children` on it, that can bend: it is there as often as it has strips, and each strip is a window on its
 * own part of it (round.ts). So whatever lives on a card has to live once, outside of this.
 */
export function Bent({ children }: { children: ReactNode }) {
  const o = use(Place);
  return (
    <>
      <Plane className="hp-w-shadow" />
      {Array.from({ length: STRIPS }, (_, i) => (
        <div
          key={i}
          className="hp-strip"
          data-end={i === 0 ? "left" : i === STRIPS - 1 ? "right" : undefined}
          data-mid={i === STRIPS / 2 || undefined}
          style={{ transform: FIRST.strip(o, i), "--i": i } as CSSProperties}
        >
          <div aria-hidden="true" inert>
            <div className="hp-w-face">{children}</div>
          </div>
        </div>
      ))}
    </>
  );
}
