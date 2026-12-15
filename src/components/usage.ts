// The Usage window's sums, apart from how they're drawn.

export type UsageDay = { day: string; tokens: number; requests: number };

/** How tall the chart of the last days is, in px. */
export const PLOT = 132;

/**
 * The chart's scale. It is the day's allowance, or the busiest day when that went past it: the busiest bar is then the
 * full height and none is taller, and the allowance's dashed line moves down instead. Bars are whole pixels, at least 2
 * for a day that used anything.
 */
export function chartScale(days: UsageDay[], limit: number) {
  const max = Math.max(limit, ...days.map((d) => d.tokens));
  return {
    bar: (tokens: number) => (tokens > 0 ? Math.min(PLOT, Math.max(2, Math.round((tokens / max) * PLOT))) : 0),
    /** The allowance's line, in px from the top of the chart. */
    line: PLOT - Math.round((limit / max) * PLOT),
  };
}

/** The figures under the chart: a day on average, the last 7 days, the busiest day, the days with any use, and requests. */
export function usageFigures(days: UsageDay[]) {
  let total = 0;
  let requests = 0;
  let active = 0;
  let busiest: UsageDay | null = null;
  for (const d of days) {
    total += d.tokens;
    requests += d.requests;
    if (d.tokens > 0) active++;
    if (d.tokens > (busiest?.tokens ?? 0)) busiest = d;
  }
  return {
    average: days.length ? Math.round(total / days.length) : 0,
    week: days.slice(-7).reduce((n, d) => n + d.tokens, 0),
    busiest,
    active,
    requests,
  };
}
