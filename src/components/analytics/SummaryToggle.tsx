"use client";

import { tr } from "@/lib/i18n";
import { SparkIcon } from "../icons";
import { barCircle } from "../Toolbar";
import { useSummary } from "./summaryStore";

/**
 * The button in the bar that opens the summary: a small circle framed like the arrows beside the title, with Claude's
 * spark in it. The spark is an outline until the period on screen (`of`) has a summary, and filled once it does; while
 * Claude writes, it breathes and a short arc runs round the frame.
 */
export function SummaryToggle({ of, open, onOpen }: { of: string; open: boolean; onOpen: () => void }) {
  const { state, writing } = useSummary(of);
  const mark = writing ? "writing" : state?.current ? "written" : "none";
  return (
    <button
      type="button"
      data-summary-toggle=""
      data-mark={mark}
      onClick={onOpen}
      aria-expanded={open}
      aria-controls="ai-summary-panel"
      aria-label={mark === "writing" ? tr("AI summary: Claude is writing it") : mark === "written" ? tr("AI summary: one is written for this period") : tr("AI summary")}
      data-tip={tr("Show AI summary (])")}
      className={barCircle}
    >
      <SparkIcon size={15} />
    </button>
  );
}
