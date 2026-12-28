"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { tr } from "@/lib/i18n";
import { CheckIcon, ChevronLeft, ChevronRight } from "./icons";
import { matches, PHONE } from "./media";
import { motion, reducedMotion } from "./motion";
import { SHEET_IN, useDismiss, useFloating, useFocusBack, useLeaveGently, usePageHeld, usePullDown, type Anchor } from "./ui";

/** One of a few places side by side that a thing can go to. `name`: what it does in full, where its own words are few. */
export type MenuTile = { label: string; name?: string; icon: React.ReactNode; disabled?: boolean; onSelect: () => void };

export type MenuEntry =
  /**
   * `checked` makes the item one of a set of choices; a tick marks the current one (or its icon does, where it has one).
   * `hint`: a word at its end; `detail`: a quiet second line under it.
   */
  | {
      label: string;
      onSelect: () => void;
      destructive?: boolean;
      disabled?: boolean;
      shortcut?: string;
      hint?: string;
      detail?: string;
      icon?: React.ReactNode;
      checked?: boolean;
    }
  /** Turns the menu to a second page: a set of choices under a title of its own, which leads back. `hint`: the one it has now. */
  | { label: string; hint?: string; opens: { title: string; entries: MenuEntry[]; className?: string } }
  /** The most usual of what the menu can do, side by side in one row (a task's days). `label` names the row. */
  | { label: string; tiles: MenuTile[] }
  | { separator: true }
  /** Names the items under it, up to the next separator: a screen reader meets them as a group of that name. */
  | { heading: string };

type MenuItem = Exclude<Extract<MenuEntry, { label: string }>, { tiles: MenuTile[] }>;
/** An item and its place among the entries. */
type ItemAt = { at: number; item: MenuItem };
/** What a menu holds, in order: items, a row of tiles, separators, and groups (a heading and the items under it). */
type MenuPart = ItemAt | { at: number; label: string; tiles: MenuTile[] } | { at: number; separator: true } | { at: number; heading: string; items: ItemAt[] };

function menuParts(entries: MenuEntry[]): MenuPart[] {
  const parts: MenuPart[] = [];
  let group: ItemAt[] | null = null;
  for (const [at, e] of entries.entries()) {
    if ("heading" in e) {
      group = [];
      parts.push({ at, heading: e.heading, items: group });
    } else if ("separator" in e) {
      group = null;
      parts.push({ at, separator: true });
    } else if ("tiles" in e) parts.push({ at, ...e });
    else if (group) group.push({ at, item: e });
    else parts.push({ at, item: e });
  }
  return parts;
}

/** What the light is on: an item by its place among the entries, a tile by its place in the row as well, or the way back. */
type Lit = string | null;
const BACK = "back";

const alone = (e: React.SyntheticEvent) => e.stopPropagation();

/** The items the keys go through: the ones that can be picked, in order. */
const menuItems = (menu: HTMLElement | null) => [...(menu?.querySelectorAll<HTMLElement>('[role^="menuitem"]:not(:disabled)') ?? [])];
/** Among choices, the one it has now. */
const chosen = (menu: HTMLElement | null) => menu?.querySelector<HTMLElement>('[aria-checked="true"]') ?? undefined;
/** The row of tiles an item stands in, if it does. */
const rowOf = (item: HTMLElement | undefined) => item?.closest("[data-tiles]") ?? null;

/**
 * Gives an item the focus (and with it the light); a long menu scrolls a line at a time to keep it in view. Says whether
 * it scrolled.
 */
function reach(list: HTMLElement | null, item: HTMLElement | undefined) {
  const top = list?.scrollTop;
  item?.focus({ preventScroll: true });
  item?.scrollIntoView({ block: "nearest" });
  return list?.scrollTop !== top;
}

/** Where a menu stands and how large it is, as styles to move from or to. */
const frameOf = (el: HTMLElement, sheet: boolean) => ({
  height: `${el.offsetHeight}px`,
  ...(sheet ? {} : { left: el.style.left, top: el.style.top, width: `${el.offsetWidth}px` }),
});

/** How long after the page was turned the menu may still go to its new place and size (ms): it is known by the next frame. */
const TURNING = 120;

/**
 * A menu of actions or choices (the WAI-ARIA menu pattern): a small window by what opened it or, on a phone, if it has a
 * `title`, a sheet from the bottom of the screen with that title at its head.
 *
 * The focus moves with the light, so a screen reader names the item the keys are on: ↑ ↓ go round the lines that can be
 * picked (a row of tiles is one, ← → go along it), Home and End go to the first and the last, Enter or Space picks one, a
 * letter goes to the next item that begins with it. Escape closes the menu and gives the focus back to the button that
 * opened it; Tab closes it and moves on from that button. Opened from the keyboard it starts on its first item (a list of
 * choices, on the one that is on); opened with a pointer, on itself, with nothing lit. A long list of choices opens with
 * the one that is on in view. An item under the pointer is lit and takes the focus, so the keys go on from there. The menu
 * holds only its items, groups and separators: a heading names the group under it, and `note` is read as the menu's
 * description.
 *
 * An item that `opens` a second page turns the menu to it, in the same place (→ does it too); ← and Escape come back,
 * with the light on the item it was opened from. There the choices may take two lines (a goal's name can be long).
 */
export function Menu({
  anchor,
  entries,
  onClose,
  align = "start",
  label = tr("Menu"),
  title,
  trigger,
  note,
  className = "min-w-[220px]",
}: {
  anchor: Anchor;
  entries: MenuEntry[];
  onClose: () => void;
  align?: "start" | "end";
  label?: string;
  /** What it is about (the task's own words, or the question it asks): on a phone it is then a sheet, under this title. */
  title?: string;
  trigger?: HTMLElement | null;
  /** A quiet line under the items, set apart, about the menu as a whole (how the order it sets works, say). */
  note?: string;
  className?: string;
}) {
  const [sheet] = useState(() => !!title && matches(PHONE));
  // The second page the menu is on, by the entry that opened it (null: the first page).
  const [page, setPage] = useState<number | null>(null);
  const opener = page === null ? undefined : entries[page];
  const second = opener && "opens" in opener ? opener.opens : null;
  // Turned to another page, the menu goes from the place and size it had to the ones it needs now. It is measured standing
  // still, so whatever is left of an earlier turn stops first.
  const way = useRef<Animation | null>(null);
  useLayoutEffect(() => way.current?.cancel(), [page]);
  const { ref, style, ready } = useFloating(anchor, align, page);
  const cover = useRef<HTMLDivElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const [active, setActive] = useState<Lit>(null);
  // The keys lead until the pointer really moves. A menu the keyboard opens, or the keys scroll, can come or slide under
  // a pointer resting there, and the browser then reports the pointer as coming onto that row: that mustn't take the
  // light from the keys.
  const keysLead = useRef(false);
  const id = useId();
  const turned = useRef<{ from: number | null; byKeys: boolean } | null>(null);
  const was = useRef<{ frame: Keyframe; at: number } | null>(null);
  const [turns, setTurns] = useState(0);
  const turn = (to: number | null, byKeys: boolean) => {
    turned.current = { from: page, byKeys };
    if (ref.current) was.current = { frame: frameOf(ref.current, sheet), at: performance.now() };
    setActive(null);
    setTurns((n) => n + 1);
    setPage(to);
  };
  useDismiss(ref, onClose, true, sheet ? null : trigger, !sheet, second ? () => turn(null, true) : onClose);
  useLeaveGently(sheet ? cover : ref, sheet ? "sheet" : undefined);
  usePageHeld(sheet);
  usePullDown(ref, onClose, sheet);
  const byKeys = useFocusBack(trigger);

  // Take the focus once visible, so the keys work right away: the first item (or the choice that is on) when the keyboard
  // opened the menu, else the menu itself.
  const shown = sheet || ready;
  /** A long list of choices has the one that is on in the middle. */
  const centre = (on: HTMLElement | undefined) => {
    const box = list.current;
    if (box && on) box.scrollTop = on.offsetTop - (box.clientHeight - on.offsetHeight) / 2;
  };
  useEffect(() => {
    if (!shown) return;
    const menu = ref.current;
    const items = menuItems(menu);
    const on = items.every((el) => el.hasAttribute("aria-checked")) ? chosen(menu) : undefined;
    centre(on);
    const first = byKeys ? (on ?? items[0]) : undefined;
    if (first) {
      reach(list.current, first);
      keysLead.current = true;
    } else menu?.focus({ preventScroll: true });
  }, [shown, ref, byKeys]);
  // The page has turned: turned with the keys, the light goes to the choice it has now or, back, to the item it was opened
  // from; with the pointer, to whatever is under it once it moves.
  useLayoutEffect(() => {
    const menu = ref.current;
    const t = turned.current;
    if (!t || !menu) return;
    turned.current = null;
    if (page !== null) centre(chosen(menu));
    if (!t.byKeys) return menu.focus({ preventScroll: true });
    keysLead.current = true;
    reach(list.current, page === null ? (menu.querySelector<HTMLElement>(`[data-at="${t.from}"]`) ?? undefined) : (chosen(menu) ?? menuItems(menu)[1]));
  }, [page, ref]);
  // … and its frame goes along (once more when the place for the new page is known, before anything is drawn).
  useLayoutEffect(() => {
    const [el, box, from] = [ref.current, list.current, was.current];
    if (!el || !box || !from || performance.now() - from.at > TURNING || reducedMotion()) return;
    way.current?.cancel();
    // (no scroll bar comes and goes on the way)
    if (box.scrollHeight <= box.clientHeight) box.style.overflowY = "hidden";
    const run = (way.current = el.animate([from.frame, frameOf(el, sheet)], { duration: motion().base, easing: motion().out }));
    const free = () => {
      if (way.current === run) box.style.overflowY = "";
    };
    run.finished.then(free, free);
  }, [page, ref, sheet, style.left, style.top]);

  const onKeyDown = (ev: React.KeyboardEvent) => {
    if (ev.key === "Tab") return onClose();
    const all = menuItems(ref.current);
    const at = all.indexOf(document.activeElement as HTMLElement);
    const row = rowOf(all[at]);
    const beside = row ? all.filter((el) => rowOf(el) === row) : [];
    // The lines ↑ ↓ go through: a row of tiles is one of them, by its first tile.
    const lines = all.filter((el, i) => !rowOf(el) || rowOf(el) !== rowOf(all[i - 1]));
    const line = row ? lines.indexOf(beside[0]) : lines.indexOf(all[at]);
    const down = (line + 1) % lines.length;
    const up = line < 0 ? lines.length - 1 : (line - 1 + lines.length) % lines.length;
    const to = { ArrowDown: down, ArrowUp: up, Home: 0, End: lines.length - 1 }[ev.key];
    if (to !== undefined) {
      ev.preventDefault();
      if (reach(list.current, lines[to])) keysLead.current = true;
    } else if (ev.key === "Enter" || ev.key === " ") {
      // The focused item answers them itself (a button: one click). With nothing lit there's nothing to pick.
      if (at < 0) ev.preventDefault();
    } else if (ev.key === "ArrowRight" || ev.key === "ArrowLeft") {
      ev.preventDefault();
      if (row) reach(list.current, beside.at((beside.indexOf(all[at]) + (ev.key === "ArrowRight" ? 1 : -1)) % beside.length));
      // (with nothing lit yet, → goes into the row on top: the days)
      else if (at < 0 && ev.key === "ArrowRight" && all[0]?.closest("[data-tiles]")) reach(list.current, all[0]);
      else if (ev.key === "ArrowRight") all[at]?.matches("[aria-haspopup]") && all[at].click();
      else if (second) turn(null, true);
    } else if (ev.metaKey || ev.ctrlKey) return;
    else if (ev.key.length === 1 && !ev.altKey) {
      const letter = ev.key.toLowerCase();
      const next = [...all.slice(at + 1), ...all.slice(0, at + 1)].find((el) => el.textContent?.trim().toLowerCase().startsWith(letter));
      ev.preventDefault();
      if (next && reach(list.current, next)) keysLead.current = true;
    }
    // While the menu is open the keys are its own: neither the page nor what it was opened from acts on them too (⌫
    // would take a task's part out).
    ev.stopPropagation();
  };

  /** The light follows the focus, and the focus the pointer. */
  const lit = (at: string) => ({
    "data-at": at,
    tabIndex: -1,
    onFocus: () => setActive(at),
    onMouseEnter: (ev: React.MouseEvent<HTMLElement>) => {
      if (!keysLead.current) ev.currentTarget.focus({ preventScroll: true });
    },
    onMouseLeave: () => {
      if (keysLead.current) return;
      setActive(null);
      ref.current?.focus({ preventScroll: true });
    },
  });
  const pick = (run: () => void) => () => {
    // (opened with the keys, it gives the focus back first: a window that opens now knows where to return it)
    if (byKeys) trigger?.focus({ preventScroll: true });
    onClose();
    run();
  };

  // A sheet's lines go from edge to edge, as tall as a finger needs; a window's are lit as rows of their own.
  const line = sheet
    ? "flex min-h-12 w-full items-center gap-3 px-5 text-left text-[16px] leading-[22px] outline-none disabled:opacity-35 max-[339px]:gap-2.5 max-[339px]:px-4 max-[339px]:text-callout"
    : "flex min-h-8 w-full items-center gap-2.5 rounded-sm px-2.5 text-left outline-none disabled:opacity-35 pointer-coarse:min-h-11";
  const shade = (at: string) => `active:bg-line ${at === active ? "bg-surface-3" : ""}`;
  const rule = `h-px flex-none bg-line ${sheet ? "mx-5 my-1.5" : "mx-2.5 my-1.5"}`;
  const quiet = sheet ? "px-5 pt-2 pb-1 text-footnote text-ink-3 max-[339px]:px-4" : "px-2.5 pt-1.5 pb-1 text-caption font-medium text-ink-3";
  const value = sheet ? "text-callout" : "text-footnote";

  const item = ({ at: place, item: e }: ItemAt) => {
    const at = String(place);
    if ("opens" in e)
      return (
        // (e.detail: how many clicks; none, when a key pressed it)
        <button key={at} type="button" role="menuitem" aria-haspopup="menu" {...lit(at)} onClick={(ev) => turn(place, !ev.detail)} className={`${line} ${shade(at)}`}>
          <span className="flex-1 whitespace-nowrap">{e.label}</span>
          {e.hint && (
            <span dir="auto" className={`min-w-0 truncate pl-6 text-ink-3 ${value} ${sheet ? "max-w-[234px]" : "max-w-[174px]"}`}>
              {e.hint}
            </span>
          )}
          <ChevronRight size={sheet ? 14 : 12} className={`flex-none text-ink-3 ${e.hint ? "-ml-1" : ""} ${sheet ? "-mr-0.5" : ""}`} />
        </button>
      );
    return (
      <button
        key={at}
        type="button"
        role={e.checked === undefined ? "menuitem" : "menuitemradio"}
        aria-checked={e.checked}
        disabled={e.disabled}
        {...lit(at)}
        onClick={pick(e.onSelect)}
        className={`${line} ${second ? "py-1.5" : ""} ${e.detail ? (sheet ? "min-h-[60px]!" : "min-h-12!") : ""} ${
          e.destructive ? `text-red-ink active:bg-red-soft ${at === active ? "bg-red-soft active:opacity-80" : ""}` : `text-ink ${shade(at)}`
        }`}
      >
        {e.icon && <span className={`flex flex-none justify-center ${sheet ? "min-w-[22px] [&>svg]:size-5" : "min-w-5"} ${e.destructive ? "text-red-ink" : "text-ink-2"}`}>{e.icon}</span>}
        <span className="min-w-0 flex-1">
          <span dir={second ? "auto" : undefined} className={`block ${second ? "line-clamp-2! break-words" : "truncate"} ${e.checked ? "font-semibold" : ""}`}>
            {e.label}
          </span>
          {e.detail && <span className={`block truncate text-ink-3 ${sheet ? "text-footnote" : "text-caption"}`}>{e.detail}</span>}
        </span>
        {e.hint ? (
          <span className={`flex-none text-footnote text-ink-3 ${sheet ? "max-[339px]:text-caption-2" : "pl-3"}`}>{e.hint}</span>
        ) : e.checked ? (
          <CheckIcon size={sheet ? 15 : 12} className="ml-6 flex-none text-ink" />
        ) : (
          // (for the eye: the item's name is its words; the keys are listed in Settings → Shortcuts)
          e.shortcut && (
            <span aria-hidden="true" className="pl-6 text-footnote text-ink-3 max-md:hidden pointer-coarse:hidden">
              {e.shortcut}
            </span>
          )
        )}
      </button>
    );
  };

  const tiles = ({ at: place, label, tiles }: Extract<MenuPart, { tiles: MenuTile[] }>) => (
    <div
      key={place}
      role="group"
      aria-label={label}
      data-tiles=""
      style={{ gridTemplateColumns: `repeat(${tiles.length}, minmax(0, 1fr))` }}
      className={`grid ${sheet ? "gap-2 px-3 pb-2" : "mb-1.5 gap-1.5"}`}
    >
      {tiles.map((t, i) => {
        const at = `${place}-${i}`;
        return (
          <button
            key={i}
            type="button"
            role="menuitem"
            aria-label={t.name}
            disabled={t.disabled}
            {...lit(at)}
            onClick={pick(t.onSelect)}
            className={`press flex flex-col items-center justify-center font-medium text-ink outline-none [--give:0.95] active:bg-(--lit) disabled:opacity-40 ${
              sheet ? "h-[74px] gap-2 rounded-lg text-footnote max-[339px]:text-caption [&_svg]:size-5" : "h-[58px] gap-1.5 rounded-sm text-caption pointer-coarse:h-16 [&_svg]:size-[17px]"
            } ${at === active ? "bg-(--lit)" : "bg-surface-3"}`}
          >
            {t.icon}
            <span className="max-w-full truncate px-0.5">{t.label}</span>
          </button>
        );
      })}
    </div>
  );

  // (React sends its events on to what it was opened from: a press here isn't one on a task's row)
  const own = {
    onPointerDown: alone,
    onClick: alone,
    onDoubleClick: alone,
    onContextMenu: (ev: React.MouseEvent) => {
      ev.preventDefault();
      alone(ev);
    },
  };
  // Headings and the note stay on screen but out of the menu's own content: each is read as the name of its group or as
  // the menu's description.
  const menu = (
    <div
      ref={ref}
      role="menu"
      aria-label={second?.title ?? label}
      aria-describedby={note ? `${id}-note` : undefined}
      tabIndex={-1}
      data-floating=""
      {...own}
      onKeyDown={onKeyDown}
      onMouseMove={(ev) => {
        // The pointer really moved: the light is its again, on the row under it.
        if (!keysLead.current || !(ev.movementX || ev.movementY)) return;
        keysLead.current = false;
        (ev.target as Element).closest<HTMLElement>('[role^="menuitem"]:not(:disabled)')?.focus({ preventScroll: true });
      }}
      style={sheet ? undefined : style}
      className={`flex flex-col overflow-hidden bg-elevated shadow-float outline-none ${
        sheet
          ? `max-h-[calc(100%-40px)] w-full max-w-[440px] rounded-card ${SHEET_IN}`
          : `fixed z-[140] max-w-[min(340px,calc(100vw-16px))] animate-pop-in rounded-[14px] text-body pointer-coarse:text-callout ${
              second ? `max-h-[min(70dvh,440px)] ${second.className ?? "w-[300px]"}` : `max-h-[calc(100dvh-16px)] ${className}`
            }`
      }`}
    >
      <div
        key={turns}
        role="none"
        style={{ "--from": page === null ? "-24px" : "24px" } as React.CSSProperties}
        className={`flex min-h-0 flex-col ${turns ? "animate-[menu-turn_280ms_var(--ease-out)]" : ""}`}
      >
        {second ? (
          <div role="none" className={sheet ? "flex-none" : "flex-none px-1.5 pt-1.5"}>
            <button
              type="button"
              role="menuitem"
              aria-label={`${tr("Back")}: ${second.title}`}
              {...lit(BACK)}
              onClick={(ev) => turn(null, !ev.detail)}
              className={`${line} font-semibold text-ink ${shade(BACK)} ${sheet ? "min-h-[60px]! gap-2! pl-4! text-headline!" : "min-h-9! gap-2! pl-2!"}`}
            >
              <ChevronLeft size={sheet ? 18 : 15} className="flex-none" />
              <span className="min-w-0 truncate">{second.title}</span>
            </button>
          </div>
        ) : (
          sheet && (
            <div aria-hidden="true" className="flex-none px-5 pt-5 pb-3.5 max-[339px]:px-4">
              <div dir="auto" className="line-clamp-2 text-headline font-semibold break-words text-ink">
                {title}
              </div>
            </div>
          )
        )}
        <div ref={list} role="none" className={`relative min-h-0 overflow-y-auto overscroll-contain ${sheet ? "pb-3" : `scroll-py-1.5 ${second ? "px-1.5 pt-0.5 pb-1.5" : "p-1.5"}`}`}>
          {menuParts(second?.entries ?? entries).map((p) =>
            "item" in p ? (
              item(p)
            ) : "tiles" in p ? (
              tiles(p)
            ) : "separator" in p ? (
              <div key={p.at} role="separator" className={rule} />
            ) : (
              <div key={p.at} role="group" aria-labelledby={`${id}-${p.at}`}>
                {/* (a sheet has said it already, as its title) */}
                <div id={`${id}-${p.at}`} aria-hidden="true" className={sheet && p.heading === title ? "hidden" : quiet}>
                  {p.heading}
                </div>
                {p.items.map(item)}
              </div>
            ),
          )}
          {note && !second && (
            <>
              <div aria-hidden="true" className={rule} />
              <p id={`${id}-note`} aria-hidden="true" className={quiet}>
                {note}
              </p>
            </>
          )}
        </div>
      </div>
    </div>
  );
  return createPortal(
    sheet ? (
      <div
        ref={cover}
        data-floating=""
        {...own}
        className="fixed inset-0 z-[140] flex animate-[fade_260ms_var(--ease-out)] items-end justify-center bg-[var(--scrim)] p-2 pb-[max(0.5rem,env(safe-area-inset-bottom))]"
      >
        {menu}
      </div>
    ) : (
      menu
    ),
    document.body,
  );
}
