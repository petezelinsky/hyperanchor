"use client";

import { useCallback, useState } from "react";
import { addDays, parseYmd, startOfWeek, ymd } from "@/lib/dates";
import { tr } from "@/lib/i18n";
import { PARTS_MAX } from "@/lib/parts";
import { SIZES, sizeOf } from "@/lib/sizes";
import type { Task } from "@/lib/types";
import { dueLong, reachedOn } from "../goals/words";
import { ArrowRightIcon, CalendarIcon, GoalIcon, RingIcon, SunIcon } from "../icons";
import { Menu, type MenuEntry } from "../Menu";
import { sizeChoices } from "../SizeTag";
import type { Anchor } from "../ui";
import type { TableActions, TableState } from "./types";

/** The task whose menu is open, and where from: the ⋯ button, or the point of a right click. */
export type MenuState = { task: Task; anchor: Anchor; trigger?: HTMLElement } | null;

export function useTaskMenu() {
  const [menu, setMenu] = useState<MenuState>(null);
  const openMenu = useCallback((task: Task, anchor: Anchor, trigger?: HTMLElement) => setMenu({ task, anchor, trigger }), []);
  const closeMenu = useCallback(() => setMenu(null), []);
  return { menu, openMenu, closeMenu };
}

/**
 * What can be done to a task, the most usual first: the days it is moved to most, side by side (the one it is on has
 * nowhere to take it), then what it is and what it's for, each with the size and the goal it has now.
 */
function entriesFor(task: Task, { todayKey, goals }: TableState, actions: TableActions): MenuEntry[] {
  const today = parseYmd(todayKey);
  const day = (date: string, label: string, name: string, icon: React.ReactNode) => ({ label, name, icon, disabled: date === task.date, onSelect: () => actions.move(task, date) });
  // A task can be a step of one of the open goals (the one it already belongs to stays listed, reached or not).
  const open = goals.filter((g) => !g.reachedAt || g.id === task.goalId);
  const goal = open.find((g) => g.id === task.goalId);
  const size = sizeOf(task);
  return [
    {
      label: tr("Move to another day"),
      tiles: [
        day(todayKey, tr("Today"), tr("Move to today"), <SunIcon />),
        day(ymd(addDays(today, 1)), tr("Tomorrow"), tr("Move to tomorrow"), <ArrowRightIcon />),
        day(ymd(addDays(startOfWeek(today), 7)), tr("Next week|short"), tr("Move to next week"), <CalendarIcon />),
      ],
    },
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
    {
      label: tr("Size"),
      hint: size === null ? tr("None") : SIZES[size],
      opens: { title: tr("How big is it?"), entries: sizeChoices(size, (picked) => actions.size(task, picked)), className: "w-max min-w-[272px]" },
    },
    ...(open.length
      ? [
          {
            label: tr("Goal"),
            hint: goal?.title ?? tr("None"),
            opens: {
              title: tr("A step towards"),
              className: "w-[308px]",
              entries: [
                { label: tr("No goal"), icon: <RingIcon className="text-ink-4" />, checked: !goal, onSelect: () => actions.goal(task, null) },
                ...open.map((g) => ({
                  label: g.title,
                  detail: g.reachedAt ? tr("Reached · {date}", { date: reachedOn(g.reachedAt, todayKey) }) : dueLong(g, todayKey),
                  icon: <GoalIcon />,
                  checked: g === goal,
                  onSelect: () => actions.goal(task, g.id),
                })),
              ],
            },
          },
        ]
      : []),
    { separator: true },
    { label: tr("Delete"), shortcut: "⌫", destructive: true, onSelect: () => actions.remove(task) },
  ];
}

/** A task's menu, under its ⋯ or where it was right-clicked; on a phone, a sheet from the bottom with its title. */
export function TaskMenu({ menu, state, actions, onClose }: { menu: NonNullable<MenuState>; state: TableState; actions: TableActions; onClose: () => void }) {
  return (
    <Menu
      anchor={menu.anchor}
      trigger={menu.trigger}
      align="end"
      label={tr("Actions for {title}", { title: menu.task.title })}
      title={menu.task.title}
      entries={entriesFor(menu.task, state, actions)}
      className="w-max min-w-[272px]"
      onClose={onClose}
    />
  );
}
