import { OFFER_MAX, OFFER_MIN, PART_SIZE_MAX, PART_TITLE_MAX, PARTS_MAX } from "./parts";
import { isSize } from "./sizes";
import type { Part, SplitPart } from "./types";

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
 * Text without the control characters nobody types (tabs and line breaks stay), and whole characters only (half of an
 * emoji's pair becomes �, as `toWellFormed()` does, which not every browser the page runs in has): Postgres refuses a NUL
 * outright and half a character in JSON, and a change the server answers with an error would be sent again and again.
 */
export const plain = (s: string) =>
  s
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "")
    .replace(/([\uD800-\uDBFF][\uDC00-\uDFFF])|[\uD800-\uDFFF]/g, (_, pair: string | undefined) => pair ?? "�");

/**
 * The start of `s`, at most `max` long, cut between characters: an emoji is a pair of code units, and a cut between them
 * leaves half a character (which Postgres refuses in JSON, and shows as � anywhere else).
 */
export const clip = (s: string, max: number) =>
  s.length <= max ? s : s.slice(0, max > 0 && /[\uD800-\uDBFF]/.test(s[max - 1]) ? max - 1 : max);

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
  /**
   * The whole list of the task's parts (null: none). Whether the task is done follows them (parts.ts). With `partsBase`,
   * the list they were made from: only what changed from it is changed (another device may have changed the rest).
   */
  parts?: Part[] | null;
  partsBase?: Part[] | null;
  /** Claude's offer: null waves it away for good; a list puts it back (Undo). */
  split?: SplitPart[] | null;
};

/** A part's words: one line, at most PART_TITLE_MAX characters; null when there are none or too many. */
function partTitle(v: unknown) {
  if (typeof v !== "string") return null;
  const title = plain(v).replace(/\s+/g, " ").trim();
  return title && title.length <= PART_TITLE_MAX ? title : null;
}

const PART_ID_RE = /^[\w-]{1,32}$/;

/**
 * A task's parts: each with an id of its own, its words, a size (0 to 5, or none), its box, and whether it was ticked
 * along with its task; a part never has parts of its own. An empty list is no parts (null). Undefined when the list isn't
 * one.
 */
export function parseParts(v: unknown): Part[] | null | undefined {
  if (v === null) return null;
  if (!Array.isArray(v) || v.length > PARTS_MAX) return undefined;
  const ids = new Set<string>();
  const parts: Part[] = [];
  for (const item of v) {
    if (!item || typeof item !== "object" || "parts" in item) return undefined;
    const { id, title, size = null, done, withTask } = item as Record<string, unknown>;
    const words = partTitle(title);
    if (typeof id !== "string" || !PART_ID_RE.test(id) || ids.has(id) || !words || (size !== null && !isSize(size)) || typeof done !== "boolean")
      return undefined;
    ids.add(id);
    parts.push({ id, title: words, size: size as number | null, done, ...(done && withTask === true ? { withTask } : {}) });
  }
  return parts.length ? parts : null;
}

/** Claude's offer: 3 to 5 parts, each with its words and a size, L at most; null for none. Undefined when it isn't one. */
export function parseSplit(v: unknown): SplitPart[] | null | undefined {
  if (v === null) return null;
  if (!Array.isArray(v) || v.length < OFFER_MIN || v.length > OFFER_MAX) return undefined;
  const split: SplitPart[] = [];
  for (const item of v) {
    if (!item || typeof item !== "object") return undefined;
    const { title, size } = item as Record<string, unknown>;
    const words = partTitle(title);
    if (!words || !isSize(size) || size > PART_SIZE_MAX) return undefined;
    split.push({ title: words, size });
  }
  return split;
}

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
  if ("parts" in b) {
    const parts = parseParts(b.parts);
    if (parts === undefined) return { error: "Invalid parts" };
    patch.parts = parts;
  }
  if ("partsBase" in b) {
    const base = parseParts(b.partsBase);
    if (base === undefined || patch.parts === undefined) return { error: "Invalid parts" };
    patch.partsBase = base;
  }
  if ("split" in b) {
    const split = parseSplit(b.split);
    if (split === undefined) return { error: "Invalid split" };
    patch.split = split;
  }
  // `restore: true` with Claude's guess: the guess is being put back (Undo of the person's pick), so it may replace it.
  return { patch, restore: b.restore === true && patch.sizeBy === "ai" };
}

/**
 * A task's plain fields as the table names them (`goalId` is the column `goal_id`, `sizeBy` is `size_by`). The parts and
 * the offer are JSON, which the server writes itself (taskUpdate.ts).
 */
export function taskColumns(patch: TaskPatch): Record<string, string | number | boolean | null | undefined> {
  const { goalId, sizeBy, parts: _parts, partsBase: _base, split: _split, ...rest } = patch;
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
