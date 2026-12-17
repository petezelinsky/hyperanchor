"use client";

import { useEffect, useRef, useState } from "react";

/** How long the page must have been showing, and its window in front, before Allow counts a click. */
const ARM_MS = 600;

/**
 * Allow and Cancel. The answer goes to the server by fetch, and the page then goes where the server says (back to the
 * app): a form couldn't, since this site's forms may only lead to its own pages and the sign-in pages.
 */
export function ConsentButtons({ ticket }: { ticket: string }) {
  const [busy, setBusy] = useState<"allow" | "deny" | null>(null);
  const [failed, setFailed] = useState(false);
  const armed = useArmed();

  async function answer(allow: boolean) {
    if (allow && !armed.current) return;
    setBusy(allow ? "allow" : "deny");
    setFailed(false);
    try {
      const res = await fetch("/oauth/authorize/decide", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ticket, allow }),
      });
      const body = (await res.json().catch(() => null)) as { redirect?: string } | null;
      if (!res.ok || typeof body?.redirect !== "string") throw new Error(String(res.status));
      window.location.assign(body.redirect);
    } catch {
      setBusy(null);
      setFailed(true);
    }
  }

  return (
    <div className="mt-7">
      <div className="flex flex-col gap-2.5">
        <button
          type="button"
          disabled={busy !== null}
          onClick={() => answer(true)}
          className="flex h-12 w-full items-center justify-center rounded-full bg-primary text-callout font-medium text-on-primary transition-[background-color,transform] duration-(--duration-fast) ease-out hover:bg-primary-hover active:scale-[0.985] disabled:cursor-wait disabled:opacity-80"
        >
          {busy === "allow" ? "Connecting…" : "Allow"}
        </button>
        <button
          type="button"
          disabled={busy !== null}
          onClick={() => answer(false)}
          className="flex h-12 w-full items-center justify-center rounded-full bg-surface text-callout font-medium text-ink shadow-[inset_0_0_0_1px_var(--line-2)] transition-[background-color,transform] duration-(--duration-fast) ease-out hover:bg-surface-3 active:scale-[0.985] disabled:cursor-wait disabled:opacity-80"
        >
          Cancel
        </button>
      </div>
      {failed && (
        <p role="alert" className="mt-4 rounded-sm bg-red-soft px-3 py-2 text-footnote font-medium text-red-ink">
          That didn’t work. Reload the page and try again.
        </p>
      )}
    </div>
  );
}

/**
 * Whether Allow may count a click yet. Another site can put this page in front of someone just as they double-click
 * something of its own, so the second click lands on Allow ("double-clickjacking"): a click only counts once the page
 * has been showing for a moment, and leaving it (another window, another tab) starts that over.
 */
function useArmed() {
  const armed = useRef(false);
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const disarm = () => {
      clearTimeout(timer);
      armed.current = false;
    };
    // Counting starts when the page shows, and again whenever its window comes back to the front (the moment such a
    // trick would land); it never waits for a focus the browser might not report, so Allow always comes alive.
    const arm = () => {
      disarm();
      if (document.visibilityState === "visible") timer = setTimeout(() => (armed.current = true), ARM_MS);
    };
    const onVisibility = () => (document.visibilityState === "visible" ? arm() : disarm());
    arm();
    window.addEventListener("focus", arm);
    window.addEventListener("blur", disarm);
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      disarm();
      window.removeEventListener("focus", arm);
      window.removeEventListener("blur", disarm);
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, []);
  return armed;
}
