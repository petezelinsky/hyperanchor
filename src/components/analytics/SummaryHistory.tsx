"use client";

import { useEffect, useRef, useState } from "react";
import type { SavedSummary, SummaryPeriod } from "@/lib/summaries";
import { m, tr } from "@/lib/i18n";
import { ChevronLeft, TrashIcon, XIcon } from "../icons";
import { motion, reducedMotion } from "../motion";
import { IconButton, Modal, SegmentedControl } from "../ui";
import { SummaryBody, writtenAt } from "./SummaryBody";

const NAMES: Record<SummaryPeriod, string> = { day: m("Day"), week: m("Week"), month: m("Month"), year: m("Year") };
const FILTERS: ("all" | SummaryPeriod)[] = ["all", "day", "week", "month", "year"];

/**
 * Every summary written, newest first, in a window — each as little as it takes to find it again: the period it's
 * about and its headline. A click opens one to be read whole, with when it was written and the way to delete it (a
 * first press asks, a second one deletes). Deleting erases its words; the count of tasks it was written at stays, so
 * the period's next summary still waits for its turn. The iPhone app shows the same list and the same reading.
 */
export function SummaryHistory({ onClose, onDeleted }: { onClose: () => void; onDeleted: (id: string) => void }) {
  const [items, setItems] = useState<SavedSummary[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [filter, setFilter] = useState<"all" | SummaryPeriod>("all");
  const [open, setOpen] = useState<SavedSummary | null>(null);
  const [asking, setAsking] = useState(false);
  const list = useRef<HTMLUListElement>(null);

  useEffect(() => {
    let live = true;
    fetch("/api/summaries")
      .then((r) => (r.ok ? (r.json() as Promise<{ items: SavedSummary[] }>) : Promise.reject()))
      .then((b) => live && setItems(b.items))
      .catch(() => live && setFailed(true));
    return () => {
      live = false;
    };
  }, []);

  // A first press asks; the question goes away by itself after a few seconds.
  useEffect(() => {
    if (!asking) return;
    const t = setTimeout(() => setAsking(false), 3500);
    return () => clearTimeout(t);
  }, [asking]);

  const read = (s: SavedSummary | null) => {
    setAsking(false);
    setOpen(s);
  };

  // Back to the list first; there the summary folds away, then leaves it.
  const remove = async (s: SavedSummary) => {
    read(null);
    await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    const el = list.current?.querySelector<HTMLElement>(`[data-summary="${s.id}"]`);
    if (el && !reducedMotion()) {
      const h = el.offsetHeight;
      await el
        .animate([{ height: `${h}px`, opacity: 1 }, { height: "0px", opacity: 0 }], { duration: motion().base, easing: motion().in, fill: "forwards" })
        .finished.catch(() => {});
    }
    setItems((all) => all?.filter((x) => x.id !== s.id) ?? null);
    const res = await fetch(`/api/summaries/${s.id}`, { method: "DELETE" }).catch(() => null);
    if (res && (res.ok || res.status === 404)) onDeleted(s.id);
    else setItems((all) => (all ? [...all, s].sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1)) : all));
  };

  const present = new Set(items?.map((s) => s.period));
  // The period picked has no summaries left: all of them again.
  const active = filter !== "all" && !present.has(filter) ? "all" : filter;
  const shown = (items ?? []).filter((s) => active === "all" || s.period === active);
  const close = (
    <IconButton label={tr("Close")} onClick={onClose}>
      <XIcon size={15} />
    </IconButton>
  );

  return (
    <Modal label={tr("Summary history")} onClose={onClose} sheet top className="flex max-h-[min(720px,88dvh)] max-w-[640px] flex-col overflow-hidden">
      {open ? (
        <>
          <div className="flex h-14 flex-none items-center justify-between gap-2 border-b border-line px-3">
            <IconButton label={tr("Back")} onClick={() => read(null)}>
              <ChevronLeft size={15} />
            </IconButton>
            <div className="flex items-center gap-1">
              {asking ? (
                <button
                  type="button"
                  onClick={() => void remove(open)}
                  className="h-8 flex-none animate-[fade_var(--duration-fast)_var(--ease-out)_both] rounded-full bg-red-soft px-3.5 text-footnote font-medium text-red-ink"
                >
                  {tr("Delete")}
                </button>
              ) : (
                <IconButton label={tr("Delete the summary of {label}", { label: open.label })} tip={tr("Delete")} onClick={() => setAsking(true)} className="hover:text-red-ink!">
                  <TrashIcon size={15} />
                </IconButton>
              )}
              {close}
            </div>
          </div>
          <div className="min-h-0 flex-1 animate-[fade_var(--duration-base)_var(--ease-out)_both] overflow-y-auto overscroll-contain px-5 pt-4 pb-6">
            <p className="mb-2 text-footnote text-ink-3">
              {tr(NAMES[open.period])} · {open.label}
            </p>
            <SummaryBody s={open} noun={open.period} />
            <p className="mt-6 text-caption text-ink-3">{tr("Written {when}", { when: writtenAt(open.createdAt) })}</p>
          </div>
        </>
      ) : (
        <>
          <div className="flex h-14 flex-none items-center justify-between gap-3 border-b border-line pr-3 pl-5">
            <h2 className="text-body font-semibold text-ink">{tr("Summary history")}</h2>
            {close}
          </div>

          {items && items.length > 1 && present.size > 1 && (
            <div className="flex flex-none justify-center px-5 pt-3 pb-1">
              <SegmentedControl
                value={active}
                onChange={setFilter}
                label={tr("Show")}
                options={FILTERS.filter((f) => f === "all" || present.has(f)).map((f) => ({ value: f, label: f === "all" ? tr("All") : tr(NAMES[f]) }))}
              />
            </div>
          )}

          <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain py-1">
            {failed ? (
              <p className="px-5 py-10 text-center text-callout text-ink-2">{tr("The history didn’t load. Check your connection and try again.")}</p>
            ) : !items ? (
              <div aria-hidden="true" className="space-y-7 px-5 py-5">
                {[0, 1, 2].map((i) => (
                  <div key={i} className="space-y-2.5">
                    <div className="skeleton h-3 w-32 rounded-full" />
                    <div className="skeleton h-4 w-[80%] rounded-full" />
                  </div>
                ))}
              </div>
            ) : !shown.length ? (
              <p className="px-5 py-10 text-center text-callout text-ink-2">{tr("No summaries yet.")}</p>
            ) : (
              <ul ref={list}>
                {shown.map((s) => (
                  <li key={s.id} data-summary={s.id} className="group/row overflow-hidden">
                    <button type="button" onClick={() => read(s)} className="block w-full px-5 text-left transition-colors duration-(--duration-fast) hover:bg-surface-2">
                      <span className="block border-b border-line py-3.5 group-last/row:border-0">
                        <span className="block text-footnote text-ink-3">
                          {tr(NAMES[s.period])} · {s.label}
                        </span>
                        <span className="mt-1 line-clamp-2 block text-callout font-medium text-pretty text-ink">{s.summary.headline}</span>
                      </span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </>
      )}
    </Modal>
  );
}
