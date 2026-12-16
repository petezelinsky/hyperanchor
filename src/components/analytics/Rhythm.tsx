"use client";

import { formatMedium, MONTHS_SHORT, relativeDay, weekdayNames } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import type { Page } from "./numbers";

/**
 * The rhythm of the last sixteen weeks up to the end of the period (or today), as a patch of sky like Speak's: a star
 * a day, larger and stronger the more got done on it, in five steps of gray (a quiet point when nothing did). Days
 * still ahead, and days before the first one, are small empty rings; today is ringed. A star says its day and what got
 * done on it under the pointer.
 */
export function Rhythm({ weeks, todayKey }: { weeks: Page["rhythm"]["weeks"]; todayKey: string }) {
  const letters = weekdayNames("letter");
  return (
    <section aria-labelledby="an-rhythm" className="an-card an-rh-card">
      <div className="an-rh-h">
        <h2 id="an-rhythm">{tr("Rhythm")}</h2>
        <div aria-hidden="true" className="an-rh-k">
          <span>{tr("Less")}</span>
          <i />
          <i />
          <i />
          <i />
          <i />
          <span>{tr("More")}</span>
        </div>
      </div>
      <p className="an-sub">{tr("The last 16 weeks, a star a day")}</p>
      <div role="img" aria-label={tr("Tasks done each day over the last 16 weeks")} className="an-rh">
        <div aria-hidden="true" className="an-rh-dow">
          {letters.map((l, i) => (
            <span key={i}>{l}</span>
          ))}
        </div>
        <div aria-hidden="true">
          <div className="an-rh-m">
            {weeks.map((w, i) => (
              <span key={i}>{w.month === null ? "" : MONTHS_SHORT[w.month]}</span>
            ))}
          </div>
          <div className="an-rh-g">
            {weeks.flatMap((w, wi) =>
              w.cells.map((c, ri) => {
                const name = c.today ? (relativeDay(todayKey, todayKey) ?? "") : formatMedium(c.date);
                const tip = c.key > todayKey ? name : c.ahead ? `${name} · ${tr("before you started")}` : `${name} · ${c.done ? trn(c.done, "{n} done", "{n} done") : tr("nothing done")}`;
                // Where it stands (the stars come out week by week), and for the brightest, its own pace of twinkling.
                const at = { "--w": wi, "--r": ri, ...(c.level === 4 ? { "--tw": `${4.2 + ((wi * 7 + ri) % 5) * 0.7}s`, "--td": `${-((wi * 13 + ri * 5) % 11) * 0.6}s` } : null) } as React.CSSProperties;
                return <i key={c.key} data-s={c.level === null ? "x" : c.level} data-now={c.today} data-tip={tip} style={at} />;
              }),
            )}
          </div>
        </div>
      </div>
    </section>
  );
}
