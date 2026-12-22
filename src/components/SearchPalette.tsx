"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { formatMedium, midSentence, otherYear, parseYmd, relativeDay } from "@/lib/dates";
import type { Task } from "@/lib/types";
import { tr } from "@/lib/i18n";
import { SearchIcon } from "./icons";
import { BoxShape } from "./marks";
import { Kbd, Modal } from "./ui";

/** Sets each match of `q` in bold. */
function Highlight({ text, q }: { text: string; q: string }) {
  if (!q) return text;
  const parts: React.ReactNode[] = [];
  const lower = text.toLowerCase();
  const needle = q.toLowerCase();
  let at = 0;
  for (let i = lower.indexOf(needle); i >= 0; i = lower.indexOf(needle, i + needle.length)) {
    if (i > at) parts.push(text.slice(at, i));
    parts.push(
      <mark key={i} className="bg-transparent font-semibold text-ink">
        {text.slice(i, i + needle.length)}
      </mark>,
    );
    at = i + needle.length;
  }
  if (at < text.length) parts.push(text.slice(at));
  return <>{parts}</>;
}

/** What the server found for some words; `tasks` null: it couldn't be asked. */
type Found = { query: string; tasks: Task[] | null };

/**
 * Search across every task, on any date (press / or ⌘K). Results come grouped by day: today and the days ahead first,
 * then the past; ↑ ↓ pick one, Enter opens its day with the task selected. Pressed before the answer to the words in
 * the field is in, Enter opens the first one as it comes. A search that failed is made again with Enter, and by itself
 * once the network is back.
 */
export function SearchPalette({ todayKey, onOpen, onClose }: { todayKey: string; onOpen: (task: Task) => void; onClose: () => void }) {
  const [q, setQ] = useState("");
  const [found, setFound] = useState<Found | null>(null);
  const [active, setActive] = useState(0);
  const [tries, setTries] = useState(0);
  const list = useRef<HTMLDivElement>(null);
  const wanted = useRef(false);
  const query = q.trim();
  const loading = !!query && found?.query !== query;
  const failed = !!found && !found.tasks;

  const open = (t: Task | undefined) => {
    if (!t) return;
    onOpen(t);
    onClose();
  };
  const answer = (next: Found) => {
    if (wanted.current && next.tasks?.length) return open(next.tasks[0]);
    wanted.current = false;
    setFound(next);
    setActive(0);
    if (list.current) list.current.scrollTop = 0;
  };
  const latest = useRef(answer);
  latest.current = answer;
  useEffect(() => {
    wanted.current = false;
    if (!query) return setFound(null);
    const ctrl = new AbortController();
    const id = setTimeout(() => {
      fetch(`/api/tasks/search?q=${encodeURIComponent(query)}&today=${todayKey}`, { signal: ctrl.signal })
        .then((r) => {
          if (!r.ok) throw new Error(String(r.status));
          return r.json();
        })
        .then(({ tasks }: { tasks: Task[] }) => latest.current({ query, tasks }))
        .catch(() => {
          if (!ctrl.signal.aborted) latest.current({ query, tasks: null });
        });
    }, 140);
    return () => {
      clearTimeout(id);
      ctrl.abort();
    };
  }, [query, todayKey, tries]);
  const retry = () => {
    setFound((f) => f && { ...f, query: "" }); // (what it says stays until the answer)
    setTries((n) => n + 1);
  };
  useEffect(() => {
    if (!failed) return;
    window.addEventListener("online", retry);
    return () => window.removeEventListener("online", retry);
  }, [failed]);

  const flat = found?.tasks ?? [];
  /** The results day by day; `from`: how many stand before the day's first. */
  const groups = useMemo(() => {
    const out: { date: string; from: number; tasks: Task[] }[] = [];
    (found?.tasks ?? []).forEach((t, i) => {
      if (out.at(-1)?.date === t.date) out.at(-1)!.tasks.push(t);
      else out.push({ date: t.date, from: i, tasks: [t] });
    });
    return out;
  }, [found]);

  const go = (step: 1 | -1) => {
    if (!flat.length) return;
    const next = (active + step + flat.length) % flat.length;
    setActive(next);
    // (the first one with its day's name above it)
    if (!next) list.current?.scrollTo({ top: 0 });
    else list.current?.querySelector(`[data-index="${next}"]`)?.scrollIntoView({ block: "nearest" });
  };
  const label = (date: string) => {
    const d = parseYmd(date);
    const rel = relativeDay(date, todayKey);
    return rel ? `${rel} · ${midSentence(formatMedium(d))}` : formatMedium(d) + otherYear(d, todayKey);
  };

  return (
    <Modal label={tr("Search")} onClose={onClose} top className="max-w-[640px]">
      <div className="flex items-center gap-3 border-b border-line px-4">
        <SearchIcon size={16} className="flex-none text-ink-3" />
        <input
          autoFocus
          value={q}
          onChange={(e) => setQ(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "ArrowDown" || e.key === "ArrowUp") {
              e.preventDefault();
              go(e.key === "ArrowDown" ? 1 : -1);
            } else if (e.key === "Enter" && !e.nativeEvent.isComposing) {
              e.preventDefault();
              if (loading) wanted.current = true;
              else if (failed) retry();
              else open(flat[active]);
            }
          }}
          placeholder={tr("Search all tasks")}
          aria-label={tr("Search all tasks")}
          role="combobox"
          aria-expanded={flat.length > 0}
          aria-controls="search-results"
          aria-activedescendant={flat.length ? `search-result-${active}` : undefined}
          maxLength={200}
          className="h-14 min-w-0 flex-1 bg-transparent text-headline text-ink outline-none placeholder:text-ink-3"
        />
        {loading ? (
          <span role="status" aria-label={tr("Searching")} className="size-4 flex-none animate-spin rounded-full border-2 border-line-2 border-t-accent" />
        ) : (
          <span className="pointer-coarse:hidden">
            <Kbd>{tr("Esc")}</Kbd>
          </span>
        )}
      </div>
      <div ref={list} id="search-results" role={flat.length ? "listbox" : undefined} aria-label={flat.length ? tr("Results") : undefined} className="max-h-[min(60vh,480px)] overflow-y-auto overscroll-contain p-2">
        {!found ? (
          <p className="px-3 py-6 text-center text-footnote text-ink-3">{tr("Find any task by its title or parts, on any day.")}</p>
        ) : !flat.length ? (
          <p role="status" className="px-3 py-6 text-center text-footnote text-ink-3">
            {found.tasks
              ? tr("No tasks match “{query}”.", { query: found.query })
              : navigator.onLine
                ? tr("Couldn’t search just now. Try again in a moment.")
                : tr("You’re offline. Search works when you’re back.")}
          </p>
        ) : (
          groups.map((g) => (
            <div key={g.date} role="group" aria-label={label(g.date)}>
              <div className="px-3 pt-2.5 pb-1 text-caption font-medium text-ink-3">{label(g.date)}</div>
              {g.tasks.map((t, n) => {
                const i = g.from + n;
                // A task found by its parts says which.
                const parts = t.parts?.filter((p) => p.title.toLowerCase().includes(found.query.toLowerCase())) ?? [];
                return (
                  <div
                    key={t.id}
                    id={`search-result-${i}`}
                    data-index={i}
                    role="option"
                    aria-selected={i === active}
                    onMouseMove={() => setActive(i)}
                    onClick={() => open(t)}
                    className={`flex items-start gap-3 rounded-sm px-3 py-2 active:bg-line ${i === active ? "bg-surface-3" : ""}`}
                  >
                    <BoxShape done={t.done} className="mt-px" />
                    <span className="min-w-0 flex-1">
                      <span dir="auto" className={`block truncate text-body ${t.done ? "text-ink-3" : "text-ink"}`}>
                        <Highlight text={t.title} q={found.query} />
                      </span>
                      {t.description && (
                        <span dir="auto" className="block truncate text-caption text-ink-3">
                          <Highlight text={t.description.replace(/\s*\n\s*/g, " · ")} q={found.query} />
                        </span>
                      )}
                      {parts.length > 0 && (
                        <span dir="auto" className="block truncate text-caption text-ink-3">
                          <Highlight text={parts.map((p) => p.title).join(" · ")} q={found.query} />
                        </span>
                      )}
                    </span>
                  </div>
                );
              })}
            </div>
          ))
        )}
      </div>
    </Modal>
  );
}
