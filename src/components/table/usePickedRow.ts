"use client";

import { useEffect } from "react";
import { isLayered } from "../ui";

const typing = (el: Element | null) => !!el?.matches("input, textarea, select, [contenteditable='true']");
const find = (root: HTMLElement | null, id: string) => root?.querySelector<HTMLElement>(`[data-task-row="${id}"]`) ?? null;

/**
 * The button in `row` that does what the one the keys were on did in the row they come from: its box, its way to today,
 * its bin. So a list is gone through from the keyboard with the same button, press after press.
 */
function twin(row: HTMLElement, from: Element | null) {
  if (!(from instanceof HTMLElement) || !from.matches(":focus-visible")) return null;
  const does = from.matches("[role=checkbox]") ? "[role=checkbox]" : from.dataset.does && `[data-does="${from.dataset.does}"]`;
  return does ? row.querySelector<HTMLElement>(does) : null;
}

/**
 * The picked task has the keys. As the pick comes to a task (the arrows, a click, a drop, a search) its row takes the
 * focus and stays in view, so Space, Enter and Tab go on from there, whatever was pressed before, and a screen reader
 * reads the row. (The page goes along with the keys; under the pointer, which is on the row already, it stays put.) A row
 * drawn anew (ticked, it moved to Done; its editor closed; its menu went) takes the focus back, if nothing else has it,
 * and no window is over the page. The other way round, a control reached with Tab picks its row (`TaskRow`).
 */
export function usePickedRow(root: React.RefObject<HTMLElement | null>, id: string | null) {
  useEffect(() => {
    const row = id ? find(root.current, id) : null;
    const at = document.activeElement;
    // Let go of: the row under the last pick doesn't keep the keys either.
    if (!row) return void (at?.matches("[data-task-row]") && (at as HTMLElement).blur());
    const pressed = row.contains(at) && !at!.matches(":focus-visible");
    if (!pressed) row.scrollIntoView({ block: "nearest" });
    if (!row.contains(at) && !typing(at) && !isLayered()) (twin(row, at) ?? row).focus({ preventScroll: true });
  }, [root, id]);
  useEffect(() => {
    if (!id || (document.activeElement && document.activeElement !== document.body) || isLayered()) return;
    const row = find(root.current, id);
    if (!row) return;
    row.focus({ preventScroll: true });
    if (row.matches(":focus-visible")) row.scrollIntoView({ block: "nearest" });
  });
}
