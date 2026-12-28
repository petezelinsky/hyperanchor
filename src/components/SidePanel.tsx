"use client";

import { useCallback, useEffect, useLayoutEffect, useRef, useState, useTransition } from "react";
import { createPortal } from "react-dom";
import { signOutAction } from "@/app/actions";
import { tr } from "@/lib/i18n";
import type { AppUser } from "@/lib/types";
import { Avatar } from "./Avatar";
import { Wordmark } from "./Brand";
import { EllipsisVerticalIcon, NavSearchIcon } from "./icons";
import { reducedMotion } from "./motion";
import { AgentBadge, pageOf, PAGES, type AgentMark, type Page, type View } from "./Sidebar";
import { holdPage, useFocusBack } from "./ui";

/*
 * Phones: the pages, beside the page. The menu button moves the page aside, whole, to the right, and what lies under it
 * comes to light: the pages (as in the computer's sidebar), Search, and who is signed in at the foot, with Settings and
 * Sign out. The page is still there, dimmed, a corner of it in sight: a tap on it, or a finger that pushes it back, closes
 * the list. A finger opens it as well, moving right anywhere it has nothing else to do sideways. Everything that moves is
 * worked out from one number, how far out it is (0 to 1), so it moves as one thing and can be caught on its way.
 * (With reduced motion the page stays, and the list simply appears over it.)
 */

/** How round the page's corners are while it stands aside (px). */
const ROUND = 44;
/** A finger this far (px), or this fast (px a second), means it. */
const FAR = 56;
const FAST = 320;
/** The left edge of the screen belongs to the browser: a finger from there goes back a page (Safari). */
const EDGE = 28;
/** Under a finger that moves sideways, these do something of their own. */
const OWN = "[data-task-row], [data-offer-line], [data-month], [data-floating], [data-bar], input, textarea, select, [role='slider'], .an-cells, .rd-map, .rd-sheet";

const width = () => Math.min(312, Math.round(window.innerWidth * 0.82));

/** Something around `el` that scrolls sideways, and would take the finger. */
function scrollsAcross(el: Element | null) {
  for (let at = el; at && at !== document.body; at = at.parentElement)
    if (at.scrollWidth > at.clientWidth + 1 && /auto|scroll/.test(getComputedStyle(at).overflowX)) return true;
  return false;
}

export function SidePanel({
  open,
  onOpen,
  page,
  button,
  off,
  user,
  view,
  agent,
  onPage,
  onSearch,
  onSettings,
}: {
  open: boolean;
  onOpen: (open: boolean) => void;
  /** The page that moves aside. */
  page: React.RefObject<HTMLElement | null>;
  /** The menu button it was opened with: the keyboard goes back to it. */
  button: HTMLElement | null;
  /** Something else has the screen: no finger opens it. */
  off: boolean;
  user: AppUser;
  view: View;
  /** The agent's mark on its row; undefined where there is no agent. */
  agent?: AgentMark;
  onPage: (p: Page) => void;
  onSearch: () => void;
  onSettings: () => void;
}) {
  // There from the moment it starts to open until it has gone.
  const [there, setThere] = useState(false);
  if (open && !there) setThere(true);
  const veil = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  /** How far out it is, and how fast that changes (a second). */
  const at = useRef({ p: 0, v: 0 });
  const frame = useRef(0);
  const clip = useRef({ top: 0, below: 0, said: "" });
  const free = useRef<(() => void) | null>(null);

  /**
   * Which part of the long page is on the screen: that part gets the corners. (The page is held from before it moves until
   * it is back: a page wider than its window would have a phone's browser zoom out and lose its place.)
   */
  const measure = useCallback(() => {
    const el = page.current;
    if (!el) return;
    free.current ??= holdPage();
    const top = Math.max(0, window.scrollY);
    clip.current = { top, below: Math.max(0, el.offsetHeight - top - window.innerHeight), said: "" };
    // (what stands fixed on the page is laid out in it while it moves: it is told how far up its place is)
    el.style.setProperty("--below", `${clip.current.below}px`);
  }, [page]);

  const draw = useCallback(
    (p: number) => {
      const el = page.current;
      if (!el || reducedMotion()) return;
      const x = p ? `translate3d(${(p * width()).toFixed(2)}px, 0, 0)` : "";
      const round = Math.round(ROUND * Math.min(1, p * 8));
      const c = clip.current;
      const shape = p ? `inset(${c.top}px 0 ${c.below}px 0 round ${round}px)` : "";
      el.style.transform = x;
      if (shape !== c.said) el.style.clipPath = c.said = shape;
      // (the bar at the page's foot goes along, inside the same corners)
      const bar = document.querySelector<HTMLElement>("[data-bar]");
      if (bar) {
        bar.style.transform = x;
        bar.style.clipPath = p ? `inset(-100vh 0 0 0 round 0 0 ${round}px ${round}px)` : "";
      }
      if (veil.current) {
        veil.current.style.transform = x;
        veil.current.style.opacity = String(p);
        veil.current.style.borderRadius = `${round}px`;
      }
      if (list.current) list.current.style.transform = `translate3d(${(-22 * (1 - p)).toFixed(2)}%, 0, 0)`;
    },
    [page],
  );

  /** Goes all the way out, or back: a spring that never overshoots, from where it is and as fast as it moves. */
  const settle = useCallback(
    (to: 0 | 1, speed = at.current.v) => {
      cancelAnimationFrame(frame.current);
      const done = () => {
        at.current = { p: to, v: 0 };
        draw(to);
        if (!to) setThere(false);
      };
      if (reducedMotion() || document.hidden) return done();
      const from = at.current.p - to;
      const w = (2 * Math.PI) / 0.38;
      const a = speed + w * from;
      let start = 0;
      const step = (now: number) => {
        start ||= now;
        const t = (now - start) / 1000;
        const k = Math.exp(-w * t);
        const x = (from + a * t) * k;
        if (t > 0.6 || (t > 0.1 && Math.abs(x) < 0.0015)) return done();
        at.current = { p: to + x, v: (speed - w * a * t) * k };
        draw(to + x);
        frame.current = requestAnimationFrame(step);
      };
      frame.current = requestAnimationFrame(step);
    },
    [draw],
  );

  // While the list is there the page lies over it (globals.css), from before it is first seen until it has gone.
  useLayoutEffect(() => {
    const el = page.current;
    if (!there || !el) return;
    el.setAttribute("data-aside", "");
    return () => {
      el.style.transform = el.style.clipPath = "";
      el.style.removeProperty("--below");
      el.removeAttribute("data-aside");
      free.current?.();
      free.current = null;
    };
  }, [there, page]);
  // Opened or closed (the button, a page picked, a finger let go): it sets off from where it is.
  const held = useRef(false);
  useLayoutEffect(() => {
    if (!there || held.current) return;
    if (!at.current.p) measure();
    draw(at.current.p);
    settle(open ? 1 : 0);
  }, [open, there, measure, draw, settle]);
  useEffect(
    () => () => {
      cancelAnimationFrame(frame.current);
      const bar = document.querySelector<HTMLElement>("[data-bar]");
      if (bar) bar.style.transform = bar.style.clipPath = "";
    },
    [],
  );

  // ── The finger ──────────────────────────────────────────────────────────────
  const latest = useRef({ open, off });
  latest.current = { open, off };
  useEffect(() => {
    let g: { id: number; x: number; y: number; p: number; on: boolean; was: { x: number; t: number } } | null = null;
    const down = (e: PointerEvent) => {
      // (a second finger doesn't leave the page halfway: the first goes on with it)
      if (g?.on) return;
      if (e.pointerType !== "touch" || !e.isPrimary) return void (g = null);
      const { open, off } = latest.current;
      const from = e.target as Element;
      if (!open && (off || e.clientX < EDGE || from.closest?.(OWN) || scrollsAcross(from))) return;
      if (reducedMotion()) return;
      g = { id: e.pointerId, x: e.clientX, y: e.clientY, p: at.current.p, on: false, was: { x: e.clientX, t: e.timeStamp } };
    };
    const move = (e: PointerEvent) => {
      if (!g || e.pointerId !== g.id) return;
      const dx = e.clientX - g.x;
      const dy = e.clientY - g.y;
      if (!g.on) {
        if (document.documentElement.dataset.dragging !== undefined || (Math.abs(dy) > 10 && Math.abs(dy) >= Math.abs(dx))) return void (g = null);
        if (Math.abs(dx) < 10) return;
        if (!latest.current.open && dx < 0) return void (g = null);
        // Caught, wherever it is on its way. (The keyboard goes as it starts.)
        g.on = held.current = true;
        g.x += Math.sign(dx) * 10;
        g.p = at.current.p;
        cancelAnimationFrame(frame.current);
        if (document.activeElement instanceof HTMLElement && document.activeElement.matches("input, textarea")) document.activeElement.blur();
        if (!at.current.p) measure();
        setThere(true);
      }
      const p = Math.max(0, Math.min(1, g.p + (e.clientX - g.x) / width()));
      const dt = Math.max(1, e.timeStamp - g.was.t);
      at.current = { p, v: dt < 100 ? ((e.clientX - g.was.x) / width() / dt) * 1000 : 0 };
      g.was = { x: e.clientX, t: e.timeStamp };
      draw(p);
    };
    const up = (e: PointerEvent) => {
      if (!g || e.pointerId !== g.id) return;
      const { on, x, p: from, was } = g;
      g = null;
      if (!on) return;
      held.current = false;
      const still = e.timeStamp - was.t > 90;
      const speed = still ? 0 : at.current.v * width();
      const far = e.clientX - x;
      // Meant one way or the other; else, or if the system took the finger away, to whichever side is nearer.
      const to = e.type === "pointercancel" ? at.current.p > 0.5 : speed > FAST ? true : speed < -FAST ? false : far > FAR ? true : far < -FAR ? false : from > 0.5;
      // (what was under the finger isn't pressed)
      const stop = (c: Event) => {
        c.stopPropagation();
        c.preventDefault();
      };
      window.addEventListener("click", stop, { capture: true, once: true });
      setTimeout(() => window.removeEventListener("click", stop, { capture: true }), 60);
      if (still) at.current.v = 0;
      settle(to ? 1 : 0);
      onOpen(to);
    };
    window.addEventListener("pointerdown", down);
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", up);
    window.addEventListener("pointercancel", up);
    return () => {
      window.removeEventListener("pointerdown", down);
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", up);
      window.removeEventListener("pointercancel", up);
    };
  }, [draw, measure, settle, onOpen]);

  // ── What it holds ───────────────────────────────────────────────────────────
  if (!there) return null;
  const close = () => onOpen(false);
  return createPortal(
    <Pages
      veil={veil}
      list={list}
      open={open}
      button={button}
      user={user}
      view={view}
      agent={agent}
      onPage={(p) => {
        const same = p === pageOf(view) && p !== "tasks";
        if (!same) onPage(p);
        // The page beside is the new one at once; only when it has been drawn does it come back, all of it.
        requestAnimationFrame(() =>
          requestAnimationFrame(() => {
            measure();
            draw(at.current.p);
            close();
          }),
        );
      }}
      onSearch={() => {
        close();
        onSearch();
      }}
      onSettings={() => {
        close();
        onSettings();
      }}
      onClose={close}
    />,
    document.body,
  );
}

const ROW = "press flex h-[52px] w-full items-center gap-4 rounded-full pr-3.5 pl-3 text-left text-[17px] leading-6 text-ink [--give:0.98] focus-visible:-outline-offset-2";

function Pages({
  veil,
  list,
  open,
  button,
  user,
  view,
  agent,
  onPage,
  onSearch,
  onSettings,
  onClose,
}: {
  veil: React.RefObject<HTMLButtonElement | null>;
  list: React.RefObject<HTMLDivElement | null>;
  open: boolean;
  button: HTMLElement | null;
  user: AppUser;
  view: View;
  agent?: AgentMark;
  onPage: (p: Page) => void;
  onSearch: () => void;
  onSettings: () => void;
  onClose: () => void;
}) {
  const [still] = useState(reducedMotion);
  const [account, setAccount] = useState(false);
  const [, startSignOut] = useTransition();
  const byKeys = useFocusBack(button);
  const panel = useRef<HTMLDivElement>(null);
  const here = pageOf(view);
  // The keys go to it once it is open: to the page you are on, or, opened with a finger, to the panel itself (nothing lit).
  useEffect(() => {
    if (open) (byKeys ? panel.current?.querySelector<HTMLElement>("[aria-current]") : panel.current)?.focus({ preventScroll: true });
  }, [open, byKeys]);
  const row = (icon: React.ReactNode, words: string, on: boolean, run: () => void, mark?: React.ReactNode) => (
    <button key={words} type="button" onClick={run} aria-current={on ? "page" : undefined} className={`${ROW} ${on ? "bg-(--here) font-semibold" : "font-medium active:bg-(--here)"}`}>
      <span className={`mx-0.5 flex-none ${on ? "text-ink" : "text-ink-2"}`}>{icon}</span>
      <span className="min-w-0 flex-1 truncate">{words}</span>
      {mark}
    </button>
  );
  return (
    <div
      ref={panel}
      role="dialog"
      aria-modal="true"
      aria-label={tr("Menu")}
      tabIndex={-1}
      data-floating=""
      inert={!open}
      onKeyDown={(e) => {
        if (e.key !== "Escape") return;
        e.preventDefault();
        e.stopPropagation();
        if (account) setAccount(false);
        else onClose();
      }}
      className={`outline-none ${still ? `fixed inset-0 z-[60] transition-opacity ${open ? "" : "opacity-0"}` : ""}`}
    >
      {/* Under the page; nothing of it shows until the page has moved. */}
      <div className={`fixed inset-0 bg-canvas ${still ? "right-auto w-[min(312px,82vw)]" : "z-0"}`}>
        <div
          ref={list}
          onClick={() => account && setAccount(false)}
          className="flex h-full w-[min(312px,82vw)] touch-pan-y touch-pinch-zoom flex-col px-3 pt-[env(safe-area-inset-top)] pb-[max(8px,env(safe-area-inset-bottom))] pl-[max(12px,env(safe-area-inset-left))]"
        >
          <div className="flex h-[60px] flex-none items-center pl-3.5">
            <Wordmark size={22} />
          </div>
          <nav aria-label={tr("Pages")} className="flex min-h-0 flex-1 flex-col gap-0.5 overflow-y-auto">
            {PAGES.filter((p) => p.page !== "agent" || agent).map(({ page, label, Icon }) =>
              row(<Icon size={22} />, tr(label), here === page, () => onPage(page), page === "agent" && agent?.working ? <AgentBadge /> : undefined),
            )}
            {row(<NavSearchIcon size={22} />, tr("Search"), false, onSearch)}
          </nav>
          <div className="relative flex-none">
            {account && (
              <div role="menu" aria-label={tr("Account")} className="absolute inset-x-0 bottom-full mb-2 origin-bottom-left animate-pop-in rounded-card bg-elevated p-1.5 shadow-float">
                {[
                  { words: tr("Settings"), run: onSettings },
                  { words: tr("Sign out"), run: () => startSignOut(() => signOutAction()) },
                ].map(({ words, run }) => (
                  <button key={words} type="button" role="menuitem" onClick={run} className="flex h-[46px] w-full items-center rounded-[10px] px-3.5 text-left text-[16px] leading-6 font-medium text-ink active:bg-surface-3">
                    {words}
                  </button>
                ))}
              </div>
            )}
            <button
              type="button"
              aria-haspopup="menu"
              aria-expanded={account}
              aria-label={tr("{name}: account", { name: user.name })}
              onClick={(e) => {
                e.stopPropagation();
                setAccount(!account);
              }}
              className={`press flex h-[60px] w-full items-center gap-3 rounded-full pr-3.5 pl-2.5 text-left [--give:0.98] ${account ? "bg-(--here)" : "active:bg-(--here)"}`}
            >
              <Avatar name={user.name} image={user.image} size={40} />
              <span className="min-w-0 flex-1">
                <span className="block truncate text-callout leading-5 font-semibold text-ink">{user.name}</span>
                <span className="block truncate text-footnote text-ink-3">{user.email}</span>
              </span>
              <EllipsisVerticalIcon size={16} className="flex-none text-ink-2" />
            </button>
          </div>
        </div>
      </div>
      {/* Over the page: dimmed while it stands aside, and the way back to it. */}
      <button
        ref={veil}
        type="button"
        tabIndex={-1}
        aria-label={tr("Close the menu")}
        onClick={onClose}
        className={`fixed inset-0 z-50 touch-none bg-(--veil) outline-none ${still ? "left-[min(312px,82vw)]" : "opacity-0 shadow-[inset_0_0_0_1px_var(--page-edge)]"}`}
      />
    </div>
  );
}
