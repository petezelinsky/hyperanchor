"use client";

import { m, num, tr, trn } from "@/lib/i18n";
import type { Period } from "@/lib/stats";
import type { Page } from "./numbers";
import { often } from "./words";

/** The one comparison under the result: more, fewer or the same as the period before, or the person's first one. */
type Three = readonly [more: string, fewer: string, same: string];
const VERSUS: Record<Period, { first: string; whole: string; now: Three; before: Three }> = {
  week: {
    first: m("Your first week"),
    whole: m("Your first full week"),
    now: [m("{n} more than a week ago"), m("{n} fewer than a week ago"), m("The same as a week ago")],
    before: [m("{n} more than the week before"), m("{n} fewer than the week before"), m("The same as the week before")],
  },
  month: {
    first: m("Your first month"),
    whole: m("Your first full month"),
    now: [m("{n} more than a month ago"), m("{n} fewer than a month ago"), m("The same as a month ago")],
    before: [m("{n} more than the month before"), m("{n} fewer than the month before"), m("The same as the month before")],
  },
  year: {
    first: m("Your first year"),
    whole: m("Your first full year"),
    now: [m("{n} more than a year ago"), m("{n} fewer than a year ago"), m("The same as a year ago")],
    before: [m("{n} more than the year before"), m("{n} fewer than the year before"), m("The same as the year before")],
  },
};

function Versus({ page: { view, versus: v } }: { page: Page }) {
  const said = VERSUS[view];
  if (!("diff" in v)) return v.kind === "new" ? null : tr(v.kind === "early" ? "Before you started" : said[v.kind]);
  const [more, fewer, same] = said[v.kind];
  if (!v.diff) return tr(same);
  return (
    <>
      <svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" data-down={v.diff < 0}>
        <path d="M6 10V2M2.5 5.5 6 2l3.5 3.5" />
      </svg>
      {tr(v.diff > 0 ? more : fewer, { n: num(Math.abs(v.diff)) })}
    </>
  );
}

/** The period's result, how it compares, and four plain numbers beside it: one block, short lines between the numbers. */
export function Head({ page, name }: { page: Page; name: string }) {
  const { view, total, pace, leftOpen } = page;
  const numbers = [
    { v: pace === null ? "–" : often(pace), name: view === "year" ? tr("per month") : tr("per day"), tip: view === "year" ? tr("On average, over the months gone by") : tr("On average, over the days gone by") },
    { v: num(total.active), of: total.days || undefined, name: trn(total.active, "active day", "active days"), tip: tr("Days with something done, of the days gone by") },
    { v: total.done && !total.sized ? "–" : num(total.effort), name: tr("effort"), tip: tr("The sizes of the tasks done, added up: XS is 0, XXL is 5") },
    { v: num(leftOpen), name: tr("left open"), tip: tr("Not done on the days gone by") },
  ];
  return (
    <section aria-label={name} className="an-card an-head">
      <div className="an-result">
        <h2 className="an-sub">{name}</h2>
        <p className="an-big">
          <b key={total.done}>{num(total.done)}</b> {trn(total.done, "task done", "tasks done")}
        </p>
        <p className="an-versus">
          <Versus page={page} />
        </p>
      </div>
      <dl className="an-numbers">
        {numbers.map((n, i) => (
          <div key={i} data-tip={n.tip}>
            <dt>{n.name}</dt>
            <dd>
              <b key={n.v}>{n.v}</b>
              {n.of !== undefined && <span> {tr("of {n}", { n: num(n.of) })}</span>}
            </dd>
          </div>
        ))}
      </dl>
    </section>
  );
}
