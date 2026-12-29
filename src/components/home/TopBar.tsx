"use client";

import { useEffect, useState, type ReactNode } from "react";

/**
 * The bar over the page: the name on the page's own axis, signing in on its right and, while neither of the page's App
 * Store badges is in sight, the way to the app on its left. Off the top it lies on glass, dark glass over the
 * night the page ends in. That is all it does.
 */
export function TopBar({ name, get, enter }: { name: ReactNode; get: ReactNode; enter: ReactNode }) {
  const [at, setAt] = useState({ off: false, past: false, night: false });
  useEffect(() => {
    let raf = 0;
    const look = () => {
      raf = 0;
      const [first, last] = [...document.querySelectorAll(".hp-badge")].map((badge) => badge.getBoundingClientRect());
      const end = document.querySelector(".hp-end")?.getBoundingClientRect().top ?? Infinity;
      const now = { off: window.scrollY > 12, past: !!last && first.bottom < 64 && last.top > window.innerHeight, night: end < 34 };
      setAt((was) => (was.off === now.off && was.past === now.past && was.night === now.night ? was : now));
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
