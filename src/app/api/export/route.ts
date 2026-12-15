import { NextResponse } from "next/server";
import { sql } from "@/lib/db";
import { currentUserId, unauthorized } from "@/lib/api";
import { isSize, SIZES } from "@/lib/sizes";
import type { Part } from "@/lib/types";

type Row = { date: string; title: string; description: string; done: boolean; createdAt: Date; updatedAt: Date; goal: string | null; size: number | null; parts: Part[] | null };

/** A task's parts in one cell, in order, each with its box and its size: "[x] Write the draft (L); [ ] Publish it (M)". */
const partsOf = (parts: Part[] | null) => (parts ?? []).map((p) => `[${p.done ? "x" : " "}] ${p.title}${isSize(p.size) ? ` (${SIZES[p.size]})` : ""}`).join("; ");

/**
 * One cell. A value a spreadsheet would read as a formula (=, +, -, @, a tab or a return first) gets a leading quote, so
 * a task title pasted from somewhere can never run as one when the file is opened.
 */
const cell = (v: string) => {
  const s = /^[=+\-@\t\r]/.test(v) ? `'${v}` : v;
  return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
};

/**
 * All of the person's tasks as a CSV file (opens in any spreadsheet). A task that is a step of a goal names the goal; a
 * task with a size has it, XS to XXL; a task in parts lists them.
 */
export async function GET() {
  const userId = await currentUserId();
  if (!userId) return unauthorized();

  const rows = await sql<Row[]>`
    select t.date::text as date, t.title, t.description, t.done, t.created_at as "createdAt", t.updated_at as "updatedAt", g.title as goal, t.size, t.parts
    from tasks t left join goals g on g.id = t.goal_id and g.user_id = t.user_id
    where t.user_id = ${userId}
    order by t.date, t.created_at`;
  const lines = [
    "date,title,notes,done,created,updated,goal,size,parts",
    ...rows.map((r) =>
      [
        r.date,
        cell(r.title),
        cell(r.description),
        r.done ? "yes" : "no",
        r.createdAt.toISOString(),
        r.updatedAt.toISOString(),
        cell(r.goal ?? ""),
        isSize(r.size) ? SIZES[r.size] : "",
        cell(partsOf(r.parts)),
      ].join(","),
    ),
  ];
  const stamp = new Date().toISOString().slice(0, 10);
  // The byte-order mark makes Excel read the file as UTF-8.
  return new NextResponse(`﻿${lines.join("\r\n")}\r\n`, {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="hyperanchor-tasks-${stamp}.csv"`,
      "Cache-Control": "no-store",
    },
  });
}
