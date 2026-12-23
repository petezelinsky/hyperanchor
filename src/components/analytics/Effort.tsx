"use client";

import type { ReactNode } from "react";
import { num, tr, trn } from "@/lib/i18n";
import { SIZES, SIZE_WORDS } from "@/lib/sizes";
import { SIZE_TAG, sizeTagInk } from "../SizeTag";
import { Bar } from "./Bar";
import type { Tally } from "./numbers";
import { Pointed } from "./Pointed";

/** The effort of the period: its done tasks by size, XS to XXL, a bar each with its number on top. Opened, a bar lists them. */
export function Effort({ total, inside }: { total: Tally; inside: (size: number, close: () => void) => ReactNode }) {
  const { done, sized, levels } = total;
  const most = Math.max(1, ...levels);
  const counts = levels.map((n) => trn(n, "{n} task done", "{n} tasks done"));
  const marks = SIZE_WORDS.map((word, i) => ({ name: tr(word), lines: [counts[i]], top: (levels[i] / most) * 100, bare: !levels[i] }));
  const sub = done && !sized ? tr("The tasks done have no sizes yet") : tr("Done tasks by size");
  return (
    <section aria-labelledby="an-effort" className="an-card an-effort">
      <h2 id="an-effort">{tr("Effort")}</h2>
      <p className="an-sub">{sub}</p>
      <div className="an-plot">
        <Pointed label={`${sub}: ${SIZES.map((size, i) => `${size} – ${counts[i]}`).join(", ")}`} marks={marks} start={levels.indexOf(most)} inside={inside}>
          <div aria-hidden="true" className="an-bars">
            {levels.map((n, i) => (
              <Bar key={i} at={i / levels.length} done={(n / most) * 100}>
                {n > 0 && num(n)}
              </Bar>
            ))}
          </div>
        </Pointed>
        <div aria-hidden="true" className="an-x">
          {SIZES.map((size, i) => (
            <span key={size}>
              <span className={`${SIZE_TAG} ${sizeTagInk(i, false)}`}>{size}</span>
            </span>
          ))}
        </div>
      </div>
    </section>
  );
}
