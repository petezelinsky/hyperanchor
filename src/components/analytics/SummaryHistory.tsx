"use client";

import { useEffect, useRef, useState } from "react";
import { parseYmd } from "@/lib/dates";
import { m, tr } from "@/lib/i18n";
import type { SavedSummary, SummaryPeriod } from "@/lib/summaries";
import { ChevronLeft, TrashIcon, XIcon } from "../icons";
import { IconButton, Modal, SegmentedControl } from "../ui";
import { SummaryBody, writtenAt } from "./SummaryBody";
import { forgetSummary } from "./summaryStore";
import { datesOf } from "./words";

const NAMES: Record<SummaryPeriod, string> = { day: m("Day"), week: m("Week"), month: m("Month"), year: m("Year") };
const FILTERS: ("all" | SummaryPeriod)[] = ["all", "day", "week", "month", "year"];
const about = (s: SavedSummary) => datesOf(s.period, parseYmd(s.start), parseYmd(s.end), new Date().getFullYear());

/**
 * Every summary written, newest first, in a window: the period each is about and its gist, as little as it takes to find
 * it again. One opens to be read whole, with when it was written and the way to delete it. Deleting erases its words; the
 * count of tasks it was written at stays, so the period's next summary still waits for its turn.
 */
export function SummaryHistory({ onClose }: { onClose: () => void }) {
  const [items, setItems] = useState<SavedSummary[] | null>(null);
  const [problem, setProblem] = useState<"load" | "delete" | null>(null);
  const [filter, setFilter] = useState<"all" | SummaryPeriod>("all");
  const [open, setOpen] = useState<SavedSummary | null>(null);
  const [leaving, setLeaving] = useState<string | null>(null);
  const list = useRef<HTMLUListElement>(null);
  // The row to come back to from a summary: its own, or the next one if it was deleted.
  const row = useRef<string | null>(null);

  useEffect(() => {
    let live = true;
    fetch("/api/summaries")
      .then((r) => (r.ok ? (r.json() as Promise<{ items: SavedSummary[] }>) : Promise.reject()))
      .then((b) => live && setItems(b.items))
      .catch(() => live && setProblem("load"));
    return () => {
      live = false;
    };
  }, []);
  useEffect(() => {
    if (!open && row.current) list.current?.querySelector<HTMLElement>(`[data-id="${row.current}"] button`)?.focus();
  }, [open]);

  const present = new Set(items?.map((s) => s.period));
  // The period picked has no summaries left: all of them again.
  const active = filter !== "all" && !present.has(filter) ? "all" : filter;
  const shown = (items ?? []).filter((s) => active === "all" || s.period === active);

  const read = (s: SavedSummary) => {
    row.current = s.id;
    setProblem(null);
    setOpen(s);
  };
  // Back in the list, its row folds away.
  const remove = async (s: SavedSummary) => {
    const i = shown.indexOf(s);
    row.current = (shown[i + 1] ?? shown[i - 1])?.id ?? null;
    setLeaving(s.id);
    setOpen(null);
    const res = await fetch(`/api/summaries/${s.id}`, { method: "DELETE" }).catch(() => null);
    if (res?.ok || res?.status === 404) return forgetSummary(s);
    setProblem("delete");
    setLeaving(null);
    setItems((all) => (!all || all.includes(s) ? all : [...all, s].sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1))));
  };

  const head = (left: React.ReactNode, right?: React.ReactNode) => (
    <div className="flex h-14 flex-none items-center gap-1 border-b border-line px-3">
      {left}
      <span className="flex-1" />
      {right}
      <IconButton label={tr("Close")} onClick={onClose}>
        <XIcon size={15} />
      </IconButton>
    </div>
  );
  const said = (words: string) => <p className="px-5 py-10 text-center text-callout text-ink-2">{words}</p>;

  return (
    // (On a phone the sheet keeps its height, whatever is in it.)
    <Modal label={tr("Summary history")} onClose={onClose} sheet top className="flex max-w-[640px] flex-col overflow-hidden max-md:h-[min(620px,88dvh)] md:max-h-[min(720px,88dvh)]">
      {open ? (
        <>
          {head(
            <IconButton autoFocus label={tr("Back")} onClick={() => setOpen(null)}>
              <ChevronLeft size={15} />
            </IconButton>,
            <Delete label={tr("Delete the summary of {label}", { label: about(open) })} onDelete={() => void remove(open)} />,
          )}
          <div className="min-h-0 flex-1 animate-[fade_var(--duration-base)_var(--ease-out)_both] overflow-y-auto overscroll-contain px-5 pt-5 pb-6">
            <p className="mb-2 text-footnote text-ink-3">{about(open)}</p>
            <SummaryBody of={open} />
            <p className="mt-6 text-footnote text-ink-3">{tr("Written {when}", { when: writtenAt(open.createdAt) })}</p>
          </div>
        </>
      ) : (
        <>
          {head(<h2 className="pl-2 text-body font-semibold text-ink">{tr("Summary history")}</h2>)}
          {present.size > 1 && (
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
            {problem === "delete" && (
              <p role="alert" className="px-5 pt-3 pb-1 text-footnote font-medium text-ink">
                {tr("The summary wasn’t deleted. Check your connection and try again.")}
              </p>
            )}
            {problem === "load" ? (
              said(tr("The history didn’t load. Check your connection and try again."))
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
              said(tr("No summaries yet."))
            ) : (
              <ul ref={list}>
                {shown.map((s) => (
                  <li
                    key={s.id}
                    data-id={s.id}
                    data-leaving={s.id === leaving}
                    onAnimationEnd={() => setItems((all) => all?.filter((x) => x !== s) ?? null)}
                    className="group/row grid data-[leaving=true]:animate-[an-fold_var(--duration-base)_var(--ease-fold)_forwards]"
                  >
                    <button
                      type="button"
                      onClick={() => read(s)}
                      className="min-h-0 overflow-hidden px-5 text-left -outline-offset-2 transition-colors duration-(--duration-fast) hover:bg-surface-3 active:bg-line"
                    >
                      <span className="block border-b border-line py-3.5 group-last/row:border-0">
                        <span className="block text-footnote text-ink-3">{about(s)}</span>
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

/**
 * Deletes on the second press: the first turns the trash into the word. A double click is still the first press, and
 * going anywhere else takes the question back (Safari leaves a button it clicks without the focus: it is given).
 */
function Delete({ label, onDelete }: { label: string; onDelete: () => void }) {
  const [asked, setAsked] = useState(false);
  return (
    <button
      type="button"
      aria-label={asked ? undefined : label}
      data-tip={asked ? undefined : tr("Delete")}
      onClick={(e) => {
        if (e.detail > 1) return;
        if (asked) return onDelete();
        e.currentTarget.focus();
        setAsked(true);
      }}
      onKeyDown={(e) => e.repeat && e.preventDefault()}
      onBlur={() => setAsked(false)}
      className={`tap relative flex h-8 min-w-8 flex-none items-center justify-center rounded-full text-footnote font-medium transition-colors duration-(--duration-fast) ${
        asked ? "bg-red-soft px-3.5 text-red-ink" : "text-ink-2 hover:bg-surface-3 hover:text-red-ink"
      }`}
    >
      {asked ? tr("Delete") : <TrashIcon size={15} />}
    </button>
  );
}
