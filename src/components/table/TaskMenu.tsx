"use client";

import { useCallback, useState } from "react";
import { addDays, parseYmd, startOfWeek, ymd } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { PARTS_MAX } from "@/lib/parts";
import { SIZES, sizeOf } from "@/lib/sizes";
import type { Task } from "@/lib/types";
import { sizeChoices } from "../SizeTag";
import { Menu, type Anchor, type MenuEntry } from "../ui";
import type { TableActions, TableState } from "./types";

/** The task whose menu is open, and where from: the ⋯ button, or the point of a right click. */
export type MenuState = { task: Task; anchor: Anchor; trigger?: HTMLElement } | null;

export function useTaskMenu() {
  const [menu, setMenu] = useState<MenuState>(null);
  const openMenu = useCallback((task: Task, anchor: Anchor, trigger?: HTMLElement) => setMenu({ task, anchor, trigger }), []);
  const closeMenu = useCallback(() => setMenu(null), []);
  return { menu, openMenu, closeMenu };
}

/** What can be done to a task, the most usual first: where it could go, what it is, what it's for. */
function entriesFor(task: Task, { todayKey, goals }: TableState, actions: TableActions): MenuEntry[] {
  const today = parseYmd(todayKey);
  // Where it can go: only days it isn't on, each once (on a Sunday next week begins tomorrow).
  const days = [
    { label: tr("Move to today"), date: todayKey },
    { label: tr("Move to tomorrow"), date: ymd(addDays(today, 1)) },
    { label: tr("Move to next week"), date: ymd(addDays(startOfWeek(today), 7)) },
  ].filter((day, i, all) => day.date !== task.date && all.findIndex((x) => x.date === day.date) === i);
  // A task can be a step of one of the open goals (the one it already belongs to stays listed, reached or not).
  const open = goals.filter((g) => !g.reachedAt || g.id === task.goalId);
  const goal = open.find((g) => g.id === task.goalId);
  const size = sizeOf(task);
  return [
    ...days.map(({ label, date }) => ({ label, onSelect: () => actions.move(task, date) })),
    { separator: true },
    { label: task.done ? tr("Mark as open") : tr("Mark as done"), shortcut: tr("Space"), onSelect: () => actions.toggle(task) },
    { label: tr("Edit"), shortcut: "↵", onSelect: () => actions.startEdit(task.id) },
    // By hand any open task can be split: the line for its first part (or the next one) opens inside it.
    ...(task.done
      ? []
      : [
          {
            label: task.parts?.length ? tr("Add a part") : tr("Split into parts"),
            disabled: (task.parts?.length ?? 0) >= PARTS_MAX,
            onSelect: () => {
              actions.select(task.id);
              actions.writePart(task.id);
            },
          },
        ]),
    { separator: true },
    // The two choices open on the menu's second page.
    { label: tr("Size"), hint: size === null ? undefined : SIZES[size], opens: { title: tr("How big is it?"), entries: sizeChoices(size, (picked) => actions.size(task, picked)) } },
    ...(open.length
      ? [
          {
            label: tr("Goal"),
            hint: goal?.title,
            opens: {
              title: tr("A step towards"),
              entries: [
                { label: tr("No goal"), checked: !goal, onSelect: () => actions.goal(task, null) },
                ...open.map((g) => ({ label: g.title, checked: g === goal, onSelect: () => actions.goal(task, g.id) })),
              ],
            },
          },
        ]
      : []),
    { separator: true },
    { label: tr("Delete"), shortcut: "⌫", destructive: true, onSelect: () => actions.remove(task) },
  ];
}

/** A task's menu, under its ⋯ or where it was right-clicked. */
export function TaskMenu({ menu, state, actions, onClose }: { menu: NonNullable<MenuState>; state: TableState; actions: TableActions; onClose: () => void }) {
  return (
    <Menu
      anchor={menu.anchor}
      trigger={menu.trigger}
      align="end"
      label={tr("Actions for {title}", { title: menu.task.title })}
      entries={entriesFor(menu.task, state, actions)}
      onClose={onClose}
    />
  );
}
