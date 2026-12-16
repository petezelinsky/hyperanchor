"use client";

import { num, tr, trn } from "@/lib/i18n";
import { SIZES, SIZE_WORDS } from "@/lib/sizes";
import { SIZE_TAG, sizeTagInk, sizeTip } from "../SizeTag";
import type { Tally } from "./numbers";

/**
 * The effort of the period: its done tasks by size, XS to XXL, a bar each, the count on top and the size with its word
 * under it. Only done tasks that have a size count; the line under the title, short enough for one line, says how many
 * those are and who sized them.
 */
export function Effort({ total, current }: { total: Tally; current: boolean }) {
  const { done, sized, byAi, levels } = total;
  const most = Math.max(1, ...levels);
  const sub = !done
    ? current
      ? tr("Nothing done yet")
      : tr("Nothing done then")
    : !sized
      ? trn(done, "The task done has no size yet", "None of the {n} tasks done has a size yet")
      : sized < done
        ? trn(sized, "{n} of {total} tasks done has a size", "{n} of {total} tasks done have a size", { total: num(done) })
        : byAi === sized
          ? trn(done, "{n} task done, sized by Claude", "{n} tasks done, sized by Claude")
          : !byAi
            ? trn(done, "{n} task done, sized by you", "{n} tasks done, sized by you")
            : trn(done, "{n} task done, sized by you and Claude", "{n} tasks done, sized by you and Claude");
  return (
    <section aria-labelledby="an-effort" className="an-card an-mix">
      <h2 id="an-effort">{tr("Effort")}</h2>
      <p className="an-sub">{sub}</p>
      <div className="an-mix-bars">
        {SIZES.map((name, i) => {
          const n = levels[i];
          const count = trn(n, "{n} task", "{n} tasks");
          return (
            <span
              key={name}
              tabIndex={0}
              className="an-lv"
              data-zero={!n}
              data-tip={`${sizeTip(i)} · ${count}`}
              aria-label={`${tr("Size: {size}", { size: `${name}, ${sizeTip(i)}` })}: ${count}`}
            >
              <span aria-hidden="true" className="an-lv-col">
                <em>{num(n)}</em>
                {n > 0 && <i style={{ "--h": n / most } as React.CSSProperties} />}
              </span>
              <span aria-hidden="true" className="an-lv-l">
                <b className={`${SIZE_TAG} ${sizeTagInk(i, false)}`}>{name}</b>
                <span>{tr(SIZE_WORDS[i])}</span>
              </span>
            </span>
          );
        })}
      </div>
    </section>
  );
}
