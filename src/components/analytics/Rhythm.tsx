"use client";

import { useMemo, useState, type ReactNode } from "react";
import { dayDiff, formatShort, MONTHS_SHORT, weekdayNames } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { RHYTHM_WEEKS, type Page, type Unit } from "./numbers";
import { Pointed, vars } from "./Pointed";
import { told } from "./words";

/** How many of the brightest stars twinkle, the latest ones: a few are a sky, all of them a flicker. */
const TWINKLE = 8;

/**
 * The rhythm of sixteen weeks, up to the end of the period (or today), as a patch of sky like Speak's: a star a day,
 * larger and stronger the more got done on it, a quiet point when nothing did. Days still ahead, and days before the
 * first one, are small empty rings; today is ringed. Pointing at a star says what its day held; opened, it shows the day.
 * Stepping to another period moves the sky along by as many weeks; one with nothing in common comes in anew.
 */
export function Rhythm({ page, todayKey, inside }: { page: Page; todayKey: string; inside: (u: Unit, close: () => void) => ReactNode }) {
  const { rhythm, current, end } = page;
  const stars = useMemo(() => rhythm.flatMap((w) => w.days), [rhythm]);
  const marks = useMemo(() => stars.map((s, i) => ({ ...told(s, todayKey), top: ((7 - (i % 7)) / 7) * 100, bare: s.when === "before" })), [stars, todayKey]);
  const bright = useMemo(() => new Set(stars.filter((s) => s.level === 4).slice(-TWINKLE)), [stars]);
  const now = stars.findIndex((s) => s.when === "now");
  const first = stars[0];
  const [sky, setSky] = useState({ first, weeks: 0 });
  if (sky.first.key !== first.key) setSky({ first, weeks: dayDiff(first.start, sky.first.start) / 7 });
  const drift = { "data-drift": sky.weeks !== 0 && Math.abs(sky.weeks) < RHYTHM_WEEKS, style: vars({ "--weeks": sky.weeks }) };
  return (
    <section aria-labelledby="an-rhythm" className="an-card an-rhythm">
      <h2 id="an-rhythm">{tr("Rhythm")}</h2>
      <p className="an-sub">{current ? tr("The last 16 weeks") : tr("16 weeks up to {date}", { date: formatShort(end) })}</p>
      <div className="an-sky">
        <div key={first.key} {...drift} aria-hidden="true" className="an-months">
          {rhythm.map((w, i) => (
            <span key={i}>{w.month !== null && MONTHS_SHORT[w.month]}</span>
          ))}
        </div>
        <div aria-hidden="true" className="an-dow">
          {weekdayNames("letter").map((letter, i) => (
            <span key={i}>{letter}</span>
          ))}
        </div>
        <Pointed label={tr("Tasks done each day over 16 weeks")} marks={marks} rows={7} start={now < 0 ? marks.length - 1 : now} inside={(i, close) => inside(stars[i], close)}>
          <div key={first.key} {...drift} aria-hidden="true" className="an-stars">
            {stars.map((s, i) => (
              <i
                key={s.key}
                className="an-star"
                data-level={s.level ?? "none"}
                data-now={s.when === "now"}
                // Each of the brightest twinkles at its own pace.
                style={bright.has(s) ? vars({ "--pace": `${4 + ((i * 7) % 5) * 0.7}s`, "--begin": `${-((i * 5) % 11) * 0.6}s` }) : undefined}
                data-twinkle={bright.has(s)}
              />
            ))}
          </div>
        </Pointed>
      </div>
    </section>
  );
}
