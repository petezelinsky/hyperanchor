"use client";

import { useEffect, useState } from "react";
import { num, tr, trn } from "@/lib/i18n";
import { Button } from "./ui";
import type { Trouble } from "./useTasks";

/** Saving, as the sidebar and the phone header show it. */
export type Sync = { saving: boolean; waiting: number; trouble: Trouble };

/**
 * Quiet unless it matters: "Saving…" when a save takes a while, "Offline · 3 changes waiting" without a network, and
 * "3 changes waiting" while the server can't take them (they go out by themselves once it can). In the bar, until it is
 * wide, it takes little room, so the day's name keeps its own: a dot, "Offline", "3 waiting" (a screen reader still
 * gets it whole).
 */
export function SyncStatus({ sync, className = "" }: { sync: Sync; className?: string }) {
  const [online, setOnline] = useState(true);
  const [slow, setSlow] = useState(false);
  useEffect(() => {
    const update = () => setOnline(navigator.onLine);
    update();
    window.addEventListener("online", update);
    window.addEventListener("offline", update);
    return () => {
      window.removeEventListener("online", update);
      window.removeEventListener("offline", update);
    };
  }, []);
  useEffect(() => {
    if (!sync.saving) {
      setSlow(false);
      return;
    }
    const id = setTimeout(() => setSlow(true), 700);
    return () => clearTimeout(id);
  }, [sync.saving]);

  const n = sync.waiting;
  const waiting = n ? trn(n, "{n} change waiting", "{n} changes waiting") : null;
  const offline = !online || sync.trouble === "offline";
  const saving = !offline && slow && !(sync.trouble === "error" && waiting);
  const whole = offline ? [tr("Offline"), waiting].filter(Boolean).join(" · ") : sync.trouble === "error" && waiting ? waiting : saving ? tr("Saving…") : null;
  const short = offline ? tr("Offline") : saving || !whole ? null : tr("{n} waiting", { n: num(n) });
  return (
    <span role="status" className={`flex items-center gap-1.5 text-caption whitespace-nowrap text-ink-3 ${className}`}>
      {saving && <span aria-hidden="true" className="size-1.5 animate-pulse rounded-full bg-accent" />}
      {whole && <span className="@max-[1100px]/appbar:sr-only">{whole}</span>}
      {short && (
        <span aria-hidden="true" className="hidden @max-[1100px]/appbar:inline">
          {short}
        </span>
      )}
    </span>
  );
}

/** The days on screen couldn't be read: a line under the bar says so, with the way to try again. */
export function NotLoaded({ why, onRetry }: { why: Exclude<Trouble, null>; onRetry: () => void }) {
  return (
    <div role="alert" className="flex min-h-11 flex-none flex-wrap items-center justify-center border-b border-line bg-surface-2 px-4 py-1.5 text-center text-footnote text-ink-2 max-md:border-t">
      {why === "offline" ? tr("You’re offline. Your tasks will show up when you’re back.") : tr("Couldn’t load your tasks.")}
      <Button size="sm" variant="plain" onClick={onRetry}>
        {tr("Try again")}
      </Button>
    </div>
  );
}
