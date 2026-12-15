import { isSize } from "./sizes";

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export const TITLE_MAX = 500;
export const DESCRIPTION_MAX = 5000;
/** The most text sorted into tasks in one go: about seven minutes of speech. Longer text is refused rather than cut. */
export const DRAFT_TEXT_MAX = 6000;

export function isDate(v: unknown): v is string {
  if (typeof v !== "string" || !DATE_RE.test(v)) return false;
  const [y, m, d] = v.split("-").map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d;
}

export function isUuid(v: unknown): v is string {
  return typeof v === "string" && UUID_RE.test(v);
}

/**
 * Text without the control characters nobody types (tabs and line breaks stay): Postgres refuses a NUL outright, and a
 * change the server answers with an error would be sent again and again.
 */
export const plain = (s: string) => s.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "");

export const NAME_MAX = 100;

/** The name a person gives themselves: one line, never blank. Returns an error message or the cleaned name. */
export function parseName(body: unknown): { name: string } | { error: string } {
  const raw = body && typeof body === "object" ? (body as Record<string, unknown>).name : undefined;
  if (typeof raw !== "string") return { error: "Invalid name" };
  const name = plain(raw).replace(/\s+/g, " ").trim();
  if (!name || name.length > NAME_MAX) return { error: "Invalid name" };
  return { name };
}

export type TaskPatch = {
  title?: string;
  description?: string;
  date?: string;
  done?: boolean;
  position?: number | null;
  goalId?: string | null;
  /** 0 to 5 (XS to XXL) or null, always with who said so (null with it). */
  size?: number | null;
  sizeBy?: "me" | "ai" | null;
};

/** Validates the editable task fields. Returns an error message or the cleaned patch. */
export function parsePatch(body: unknown): { patch: TaskPatch; restore: boolean } | { error: string } {
  if (!body || typeof body !== "object") return { error: "Invalid body" };
  const b = body as Record<string, unknown>;
  const patch: TaskPatch = {};
  if ("title" in b) {
    if (typeof b.title !== "string") return { error: "Invalid title" };
    const title = plain(b.title).trim();
    if (!title || title.length > TITLE_MAX) return { error: "Invalid title" };
    patch.title = title;
  }
  if ("description" in b) {
    if (typeof b.description !== "string") return { error: "Invalid description" };
    const description = plain(b.description).trim();
    if (description.length > DESCRIPTION_MAX) return { error: "Description is too long" };
    patch.description = description;
  }
  if ("date" in b) {
    if (!isDate(b.date)) return { error: "Invalid date" };
    patch.date = b.date;
  }
  if ("done" in b) {
    if (typeof b.done !== "boolean") return { error: "Invalid done" };
    patch.done = b.done;
  }
  if ("position" in b) {
    if (b.position !== null && (typeof b.position !== "number" || !Number.isFinite(b.position) || Math.abs(b.position) > 1e15))
      return { error: "Invalid position" };
    patch.position = b.position;
  }
  if ("goalId" in b) {
    if (b.goalId !== null && !isUuid(b.goalId)) return { error: "Invalid goal" };
    patch.goalId = b.goalId;
  }
  // A size comes with who gave it: the person unless it says it was Claude's guess. Who, on its own, means nothing (an
  // empty one is let pass; a named one without a size is a mistake).
  if ("size" in b && b.size !== undefined) {
    if (b.size !== null && !isSize(b.size)) return { error: "Invalid size" };
    if ("sizeBy" in b && b.sizeBy != null && b.sizeBy !== "me" && b.sizeBy !== "ai") return { error: "Invalid size" };
    patch.size = b.size as number | null;
    patch.sizeBy = b.size === null ? null : b.sizeBy === "ai" ? "ai" : "me";
  } else if (b.sizeBy != null) {
    return { error: "Invalid size" };
  }
  // `restore: true` with Claude's guess: the guess is being put back (Undo of the person's pick), so it may replace it.
  return { patch, restore: b.restore === true && patch.sizeBy === "ai" };
}

/** A task's fields as the table names them (`goalId` is the column `goal_id`, `sizeBy` is `size_by`). */
export function taskColumns(patch: TaskPatch): Record<string, string | number | boolean | null | undefined> {
  const { goalId, sizeBy, ...rest } = patch;
  return {
    ...rest,
    ...(goalId === undefined ? {} : { goal_id: goalId }),
    ...(sizeBy === undefined ? {} : { size_by: sizeBy }),
  };
}

// ── Goals ──

export const GOAL_TITLE_MAX = 140;
export const GOAL_NOTE_MAX = 500;
/**
 * As many goals as a person needs: none is turned away for being one too many. Only a guard against runaway scripts
 * stays, far past what anyone keeps (reached ones count too).
 */
export const GOALS_MAX = 1000;

export type GoalPatch = {
  title?: string;
  description?: string;
  /** With its kind; null (and a null kind) for "no rush". */
  due?: string | null;
  dueKind?: "day" | "month" | "year" | null;
  ai?: boolean;
  reached?: boolean;
};

/** Validates what can be said about a goal. Returns an error message or the cleaned patch. */
export function parseGoal(body: unknown): { patch: GoalPatch } | { error: string } {
  if (!body || typeof body !== "object") return { error: "Invalid body" };
  const b = body as Record<string, unknown>;
  const patch: GoalPatch = {};
  if ("title" in b) {
    if (typeof b.title !== "string") return { error: "Invalid title" };
    const title = plain(b.title.replace(/\s+/g, " ")).trim();
    if (!title || title.length > GOAL_TITLE_MAX) return { error: "Invalid title" };
    patch.title = title;
  }
  if ("description" in b) {
    if (typeof b.description !== "string") return { error: "Invalid description" };
    const description = plain(b.description).trim();
    if (description.length > GOAL_NOTE_MAX) return { error: "Description is too long" };
    patch.description = description;
  }
  if ("due" in b || "dueKind" in b) {
    // A deadline comes whole (the date and how exact it is), or not at all.
    if (b.due === null || b.due === undefined) {
      if (b.dueKind !== null && b.dueKind !== undefined) return { error: "Invalid deadline" };
      patch.due = null;
      patch.dueKind = null;
    } else {
      if (!isDate(b.due) || (b.dueKind !== "day" && b.dueKind !== "month" && b.dueKind !== "year")) return { error: "Invalid deadline" };
      patch.due = b.due;
      patch.dueKind = b.dueKind;
    }
  }
  if ("ai" in b) {
    if (typeof b.ai !== "boolean") return { error: "Invalid ai" };
    patch.ai = b.ai;
  }
  if ("reached" in b) {
    if (typeof b.reached !== "boolean") return { error: "Invalid reached" };
    patch.reached = b.reached;
  }
  return { patch };
}
