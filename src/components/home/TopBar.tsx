"use client";

import { useEffect, useState, type ReactNode } from "react";

/**
 * The bar over the page. The name stands on the page's own axis, with signing in on its right and, once the page has gone
 * past the App Store's badge, the way to the app on its left: neither ever moves the other. At the top of the page they
 * are part of it; further down they draw together into a capsule of glass, black over what is black.
 */
export function TopBar({ name, get, enter }: { name: ReactNode; get: ReactNode; enter: ReactNode }) {
  const [at, setAt] = useState({ off: false, past: false, night: false });
  useEffect(() => {
    let raf = 0;
    const look = () => {
      raf = 0;
      const off = window.scrollY > 24;
      const badge = document.querySelector(".hp-hero .hp-badge")?.getBoundingClientRect();
      const past = !!badge && badge.bottom < 80;
      const night = [...document.querySelectorAll(".hp-panel.hp-night")].some((el) => {
        const { top, bottom } = el.getBoundingClientRect();
        return top < 44 && bottom > 44;
      });
      setAt((was) => (was.off === off && was.past === past && was.night === night ? was : { off, past, night }));
    };
    const ask = () => void (raf ||= requestAnimationFrame(look));
    look();
    window.addEventListener("scroll", ask, { passive: true });
    window.addEventListener("resize", ask);
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener("scroll", ask);
      window.removeEventListener("resize", ask);
    };
  }, []);
  return (
    <header className={`hp-top ${at.night ? "hp-night" : ""}`} data-off={at.off || undefined} data-past={at.past || undefined}>
      <div>
        <span className="hp-top-get" inert={!at.past}>
          {get}
        </span>
        {name}
        {enter}
      </div>
    </header>
  );
}
