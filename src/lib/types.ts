/** Who gave a task its size: the person, or Claude's guess. */
export type SizeBy = "me" | "ai";

export type Task = {
  id: string;
  date: string; // YYYY-MM-DD, local
  title: string;
  description: string;
  done: boolean;
  /** Manual order within the day; null sorts by creation time (see sortTasks). */
  position: number | null;
  /** The goal this task is a step towards, if any: done, it counts in the goal's week. */
  goalId?: string | null;
  /** How big it is, 0 to 5 (XS to XXL, see sizes.ts); null until someone says. */
  size?: number | null;
  /** Who said: the person ("me") or Claude's guess from the title ("ai"). A size the person picked is never guessed over. */
  sizeBy?: SizeBy | null;
  /** A big task's parts, in order (parts.ts); null for a task in one piece. The task is done when its last part is. */
  parts?: Part[] | null;
  /** The parts Claude offers for a big task, once: null after they are taken (as `parts`) or waved away. */
  split?: SplitPart[] | null;
  createdAt: string;
  updatedAt: string;
};

/**
 * One part of a task: its own words, its own size (0 to 5, or null) and its own box. Parts never have parts. `withTask`
 * marks a part ticked along with its whole task rather than on its own: opening the task again opens it again (parts.ts).
 */
export type Part = { id: string; title: string; size: number | null; done: boolean; withTask?: true };

/** A part as Claude offers it: words that start with a verb, and a size, L at most. */
export type SplitPart = { title: string; size: number };

/** How exact a goal's deadline is: a day ("by March 14"), a month ("around March") or a year ("sometime in 2027"). */
export type DueKind = "day" | "month" | "year";

/**
 * Something a person wants to reach. Its steps are tasks that carry its id. `due` is null for "no rush"; for a month or a
 * year it is that month's or year's last day. `doneBefore` counts the steps done before the day the page asked for its
 * steps from, so the card can say how many were done in all.
 */
export type Goal = {
  id: string;
  title: string;
  description: string;
  due: string | null;
  dueKind: DueKind | null;
  /** Each week the AI suggests a few small steps for it (they show in Tasks). */
  ai: boolean;
  /** The week (its first day) the AI last suggested steps for. */
  plannedWeek: string | null;
  reachedAt: string | null;
  createdAt: string;
  updatedAt: string;
  doneBefore?: number;
};

/** A step the AI suggested for a goal this week: it becomes a task when the person adds it. */
export type GoalStep = {
  id: string;
  goalId: string;
  title: string;
  /** The day it is suggested for, YYYY-MM-DD. */
  day: string;
  minutes: number;
  state: "new" | "added" | "dismissed";
};

/**
 * A hard part on the way to a goal that Claude sees coming (the Roadmap shows it on the line): the day it is likely to
 * start, what it is, why it comes then, and one thing to do about it, worded as a task.
 */
export type Obstacle = {
  id: string;
  goalId: string;
  /** YYYY-MM-DD. */
  day: string;
  title: string;
  why: string;
  step: string;
};

/**
 * What the agent made for a task (the Agent page), one for each task it went through: a question for the person
 * ("ask"), a letter, parts for a big task, things to ask on a call ("questions"), a prompt for Claude when the task
 * needs the web, or nothing it can do ("none": left to the person).
 */
export type AgentKind = "ask" | "letter" | "parts" | "questions" | "web" | "none";

/** The result itself: a letter or a web prompt is `text`, a big task's `parts` are as Claude offers them, a call `items`. */
export type AgentBody = { text?: string; parts?: SplitPart[]; items?: string[] };

export type AgentItem = {
  taskId: string;
  kind: AgentKind;
  /** What the agent asked, when it knew too little: kept with the answer once the task is done. */
  question: string | null;
  body: AgentBody;
  /** The person's answer to the question; while the kind is still "ask", it waits for tokens. */
  answer: string | null;
  /** The call's questions already asked, by their words: a line stays ticked while its words stay. */
  ticks: string[];
  /** When the web prompt was opened in Claude. */
  openedAt: string | null;
  /** How many earlier results Undo can bring back after a change, and Redo after an Undo. */
  undo: number;
  redo: number;
  createdAt: string;
  /** A request is on it right now (an answer, a change, a task given), from this page or another: what it makes comes. */
  working: boolean;
  /**
   * The tokens one more request about it needs right now: its answer (the one waiting, or the longest), or a change.
   * 0 when there is nothing to ask of it.
   */
  need: number;
};

/**
 * The agent's morning: when it began and finished (null until it has), whether it is going through the tasks right now,
 * how many tasks it went through and how many it started, and what it took in tokens.
 */
export type AgentRun = {
  day: string;
  startedAt: string;
  endedAt: string | null;
  working: boolean;
  seen: number;
  started: number;
  tokens: number;
};

/** The Agent page for a day: the settings, the morning, what the agent made for the day's tasks, and today's tokens. */
export type AgentDay = {
  /** This server can reach Claude. */
  ready: boolean;
  /** It goes through the day every morning. */
  auto: boolean;
  /** What the agent should know, read with every task. */
  notes: string;
  run: AgentRun | null;
  items: AgentItem[];
  left: number;
  limit: number;
  /**
   * The tokens the agent needs right now for the morning (its next task, at the least: it goes through as many as there
   * are tokens for; 0 when no task waits for it) and for a task given to it. With fewer left, it isn't offered.
   */
  need: { morning: number; task: number };
  /**
   * The person's answers that wait for tokens, on whatever day their task is (the oldest few): each is sent to the agent
   * once today's tokens cover what it needs.
   */
  waiting: { taskId: string; answer: string; need: number }[];
};

/** A task understood from what was said or typed: shown for review, and saved only when the person adds it. */
export type TaskDraft = Pick<Task, "title" | "description" | "date">;

export type AppUser = {
  name: string;
  email: string;
  image: string | null;
};

/**
 * Today's AI allowance (UTC day), in tokens: how much has been used, how much is left, and the whole of it. `features`
 * says what this server offers (the iOS app reads it; the web gets the same from the page): sorting speech or text into
 * tasks and the Analytics summary need the Anthropic key, hearing speech on the server the OpenAI key too.
 */
export type Usage = {
  today: { used: number; left: number; limit: number };
  features?: { voice: boolean; transcribe: boolean; summary: boolean; goals?: boolean };
  /** With `?history=N`: each of the last N days (UTC, oldest first, today last). */
  history?: { day: string; tokens: number; requests: number }[];
};
