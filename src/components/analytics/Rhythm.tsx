"use client";

import { formatMedium, MONTHS_SHORT, relativeDay, weekdayNames } from "@/lib/dates";
import { tr, trn } from "@/lib/i18n";
import type { Page } from "./numbers";

/**
 * The rhythm of the last sixteen weeks up to the end of the period (or today): a square a day, darker for more done.
 * Days still ahead, and days before the first one, are only outlined; today is ringed. A square says its day and what got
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
      <p className="an-sub">{tr("The last 16 weeks, a square a day")}</p>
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
            {weeks.flatMap((w) =>
              w.cells.map((c) => {
                const name = c.today ? (relativeDay(todayKey, todayKey) ?? "") : formatMedium(c.date);
                const tip = c.key > todayKey ? name : c.ahead ? `${name} · ${tr("before you started")}` : `${name} · ${c.done ? trn(c.done, "{n} done", "{n} done") : tr("nothing done")}`;
                return <i key={c.key} data-s={c.level === null ? "x" : c.level} data-now={c.today} data-tip={tip} />;
              }),
            )}
          </div>
        </div>
      </div>
    </section>
  );
}
