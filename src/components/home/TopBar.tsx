"use client";

import { useEffect, useState, type ReactNode } from "react";

/**
 * The bar over the page: at its top it is part of it; once the page goes on it is a sheet of glass that stays, and the
 * way to the app is always at hand there. Over what is black it is black glass.
 */
export function TopBar({ children, get }: { children: ReactNode; get: ReactNode }) {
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
        return top < 40 && bottom > 40;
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
        {children}
        <span className="hp-top-get" inert={!at.past}>
          {get}
        </span>
      </div>
    </header>
  );
}
