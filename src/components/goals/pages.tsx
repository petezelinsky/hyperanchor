"use client";

import { useEffect, useId, useRef, useState, type CSSProperties, type Ref } from "react";
import { formatShort, MONTHS_SHORT, parseYmd, addDays, weekdayNames, ymd, startOfWeek } from "@/lib/dates";
import { dueStops, GOAL_WEEKS, stopOf, weekMarks, WEEK_STEPS, type GoalProgress } from "@/lib/goals";
import { num, rich, tr, trn } from "@/lib/i18n";
import type { GoalStep, Task } from "@/lib/types";
import { GOAL_NOTE_MAX, TITLE_MAX } from "@/lib/validate";
import { useAiGate } from "../AiConsent";
import { ArrowRightIcon, CalendarIcon, CheckIcon, EllipsisIcon, PlusIcon, SparkIcon, TrashIcon, XIcon } from "../icons";
import { Menu } from "../Menu";
import { Button, IconButton, Modal, Popover } from "../ui";
import { DueCalendar } from "./DueCalendar";
import type { GoalDraft, Planning } from "./useGoals";
import { doneDay, dueLong, minutes, stepDay, weekKey, weekName } from "./words";

type Floating = { rect: DOMRect; trigger: HTMLElement } | null;
/** A button that opens something beside it (a menu, the calendar), and closes it when pressed again. */
const beside = (el: HTMLElement) => (open: Floating): Floating => (open ? null : { rect: el.getBoundingClientRect(), trigger: el });

// ── The sheet's tools: its menu (delete; a goal reached can be opened again) and Close ──

export function GoalTools({
  existing,
  onReopen,
  onAskDelete,
  onClose,
}: {
  /** A goal that is already kept (a new one has nothing to delete yet). */
  existing: boolean;
  /** A goal reached: marks it as not reached after all. (Reaching one is the ring at the head of its card.) */
  onReopen?: () => void;
  onAskDelete: () => void;
  onClose: () => void;
}) {
  const [menu, setMenu] = useState<Floating>(null);
  return (
    <>
      {existing && (
        <IconButton label={tr("More actions")} size="sm" aria-haspopup="menu" aria-expanded={!!menu} onClick={(e) => setMenu(beside(e.currentTarget))} className={menu ? "bg-surface-3 text-ink!" : ""}>
          <EllipsisIcon size={16} />
        </IconButton>
      )}
      <IconButton label={tr("Close")} tip={`${tr("Close")} (Esc)`} size="sm" onClick={onClose}>
        <XIcon size={14} />
      </IconButton>
      {menu && (
        <Menu
          anchor={menu.rect}
          trigger={menu.trigger}
          align="end"
          label={tr("Goal")}
          className="min-w-[200px]"
          onClose={() => setMenu(null)}
          entries={[
            ...(onReopen ? [{ label: tr("Mark as not reached"), icon: <CheckIcon size={12} />, onSelect: onReopen }, { separator: true as const }] : []),
            { label: tr("Delete goal"), icon: <TrashIcon size={15} />, destructive: true, onSelect: onAskDelete },
          ]}
        />
      )}
    </>
  );
}

// ── The details: why, by when, whether the AI plans its weeks; Save in the corner ──

export function DetailsPage({
  draft,
  onDraft,
  todayKey,
  aiOffered,
  foot,
  onFoot,
  onSave,
  onDelete,
  tools,
  notesRef,
  phone = false,
}: {
  draft: GoalDraft;
  onDraft: (change: Partial<GoalDraft>) => void;
  todayKey: string;
  /** Whether this server can plan steps. */
  aiOffered: boolean;
  /** What the foot of the page holds: Save, or the question about deleting. */
  foot: "save" | "delete";
  onFoot: (foot: "save" | "delete") => void;
  onSave: () => void;
  onDelete: () => void;
  /** The sheet's tools, in the page's corner (a phone's page has them in its own bar instead). */
  tools?: React.ReactNode;
  notesRef?: Ref<HTMLTextAreaElement>;
  /** A page of its own on a phone: bigger fields and buttons, and a foot that stays on screen. */
  phone?: boolean;
}) {
  const [cal, setCal] = useState<Floating>(null);
  const label = useId();
  const stops = dueStops(todayKey);
  const stop = stopOf(draft, todayKey);
  const exact = draft.dueKind === "day";
  const calendar = cal && (
    <DueCalendar
      value={exact ? draft.due : null}
      around={draft.due ?? todayKey}
      todayKey={todayKey}
      large={phone}
      onPick={(day) => {
        onDraft({ due: day, dueKind: "day" });
        setTimeout(() => setCal(null), 180);
      }}
      // Without its day the deadline is rough again: the stop the slider stands on.
      onClear={() => onDraft(stops[stop])}
    />
  );
  return (
    <>
      {tools && <div className="gl-in -mr-1.5 flex h-7 flex-none items-center justify-end gap-0.5">{tools}</div>}
      <textarea
        ref={notesRef}
        dir="auto"
        maxLength={GOAL_NOTE_MAX}
        value={draft.description}
        onChange={(e) => onDraft({ description: e.target.value })}
        placeholder={tr("Describe the goal: what it looks like when it’s done, and why it matters to you.")}
        aria-label={tr("About the goal")}
        className={`gl-in block w-full resize-none bg-transparent p-0 text-ink outline-none placeholder:text-ink-3 ${phone ? "min-h-[132px] text-[16px] leading-6" : "mt-2.5 min-h-0 flex-1 text-callout leading-[23px]"}`}
      />
      <div className={`gl-in flex-none ${phone ? "mt-5" : "mt-3"}`}>
        <div className="flex h-5 items-center justify-between text-caption font-medium text-ink-2">
          <span id={label}>{tr("By when")}</span>
          <span className="inline-flex items-center gap-0.5">
            <b className="text-footnote font-medium text-ink">{dueLong(draft, todayKey)}</b>
            <IconButton
              label={tr("Pick a day")}
              size="sm"
              aria-haspopup="dialog"
              aria-expanded={!!cal}
              onClick={(e) => setCal(beside(e.currentTarget))}
              className={`-my-1 -mr-1.5 ml-0.5 text-ink-2 ${cal ? "bg-surface-3 text-ink!" : ""}`}
            >
              <CalendarIcon size={15} />
            </IconButton>
          </span>
        </div>
        <input
          type="range"
          className={`gl-range${exact ? " exact" : ""}`}
          min={0}
          max={stops.length - 1}
          step={1}
          value={stop}
          aria-labelledby={label}
          aria-valuetext={dueLong(draft, todayKey)}
          onChange={(e) => onDraft(stops[Number(e.target.value)])}
        />
        <div className="gl-ticks" aria-hidden="true">
          {stops.map((_, i) => (
            <i key={i} />
          ))}
        </div>
      </div>
      {!phone && <GoalFoot draft={draft} onDraft={onDraft} aiOffered={aiOffered} foot={foot} onFoot={onFoot} onSave={onSave} onDelete={onDelete} />}

      {cal &&
        (phone ? (
          <Modal label={tr("Pick a day")} sheet onClose={() => setCal(null)} className="max-w-[400px] p-3 pt-3.5">
            {calendar}
          </Modal>
        ) : (
          <Popover anchor={cal.rect} trigger={cal.trigger} align="end" label={tr("Pick a day")} onClose={() => setCal(null)} className="w-[268px] p-2.5 pb-2">
            {calendar}
          </Popover>
        ))}
    </>
  );
}

/** The foot of the details: "Plan with AI" and Save; the question about deleting takes their place when asked. */
export function GoalFoot({
  draft,
  onDraft,
  aiOffered,
  foot,
  onFoot,
  onSave,
  onDelete,
  phone = false,
}: {
  draft: GoalDraft;
  onDraft: (change: Partial<GoalDraft>) => void;
  aiOffered: boolean;
  foot: "save" | "delete";
  onFoot: (foot: "save" | "delete") => void;
  onSave: () => void;
  onDelete: () => void;
  phone?: boolean;
}) {
  // Turning "Plan with AI" on, before the person has allowed the AI, asks first (AiConsent.tsx).
  const gate = useAiGate();
  return (
    <div
      className={`gl-foot flex-none border-t border-line ${
        phone ? "bg-surface px-5 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))]" : "gl-in -mr-[22px] -ml-[26px] mt-4 pt-3.5 pr-[22px] pl-[26px]"
      }`}
    >
      <div className={`gl-fs${foot === "save" ? " on" : ""}`} inert={foot !== "save"}>
        {aiOffered ? (
          <label className="gl-ai tap relative inline-flex min-w-0 cursor-pointer items-center gap-[9px] select-none" data-tip={tr("Each week, AI suggests small steps for this goal in Tasks.")}>
            <input
              type="checkbox"
              className="pointer-events-none absolute size-px opacity-0"
              checked={draft.ai}
              onChange={(e) => (e.target.checked && !gate.allowed ? gate.ask(() => onDraft({ ai: true })) : onDraft({ ai: e.target.checked }))}
            />
            <span className="gl-box flex size-[18px] flex-none items-center justify-center rounded-full border-[1.5px] border-check-ring text-transparent transition-[background-color,border-color,color] duration-(--duration-fast)">
              <svg width="11" height="11" viewBox="0 0 12 12" fill="none" aria-hidden="true">
                <path d="M2.5 6.2 5 8.6l4.5-5" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
            </span>
            <span className="gl-ait text-footnote font-medium whitespace-nowrap text-ink-2 transition-colors duration-(--duration-base)">
              {rich("Plan with {ai}", {
                ai: (
                  <b className="inline-flex items-center gap-[3px] font-semibold">
                    <SparkIcon size={12} />
                    AI
                  </b>
                ),
              })}
            </span>
          </label>
        ) : (
          <span />
        )}
        <Button variant="primary" size={phone ? "lg" : "md"} onClick={onSave} aria-disabled={!draft.title.trim()} className={`flex-none px-4 font-semibold ${draft.title.trim() ? "" : "opacity-40"}`}>
          {tr("Save")}
        </Button>
      </div>
      <div className={`gl-fs ask${foot === "delete" ? " on" : ""}`} inert={foot !== "delete"}>
        <span className="flex min-w-0 flex-col">
          <b className="text-footnote font-semibold text-ink">{tr("Delete this goal?")}</b>
          <span className="text-caption-2 text-ink-3">{tr("Its tasks stay.")}</span>
        </span>
        <span className="flex flex-none gap-1.5">
          <Button size={phone ? "lg" : "sm"} onClick={() => onFoot("save")}>
            {tr("Cancel")}
          </Button>
          <Button variant="danger" size={phone ? "lg" : "sm"} onClick={onDelete} className="font-semibold">
            {tr("Delete")}
          </Button>
        </span>
      </div>
    </div>
  );
}

// ── What was done: the count, the pace, a column a week (a block a step), and the steps, newest first ──

const BLOCKS = 6; // the most blocks a column draws
const ROW = 24;
const HEAD = 26;
const MORE = 30;

export function HistoryPage({ progress, todayKey, flow = false }: { progress: GoalProgress; todayKey: string; flow?: boolean }) {
  const { weeks, inWeeks, total, done } = progress;
  const n = weeks.length;
  const best = Math.max(...weeks.map((w) => w.done));
  const colsHeight = Math.max(3, Math.min(BLOCKS, best)) * 12 - 3;
  const now = ymd(startOfWeek(parseYmd(todayKey)));

  if (!total)
    return (
      <>
        <PageHead left={tr("Done")} right="" />
        <div className="gl-in mt-[18px]">
          <p className="text-callout text-ink">{tr("Nothing done yet.")}</p>
          <p className="mt-1 text-footnote text-ink-2">{tr("Steps you tick off for this goal gather here, week by week.")}</p>
        </div>
      </>
    );

  // As many steps as fit, whole weeks first; then one line for the rest. The list never ends cut off.
  const groups: { week: string; steps: Task[] }[] = [];
  for (const t of done) {
    const w = weekKey(t.date) > now ? now : weekKey(t.date);
    const g = groups[groups.length - 1];
    if (g?.week === w) g.steps.push(t);
    else groups.push({ week: w, steps: [t] });
  }
  const room = flow ? 12 * ROW : 267 - colsHeight;
  const rows: ({ head: string } | { step: Task })[] = [];
  let used = 0;
  let listed = 0;
  fill: for (const g of groups) {
    const head = rows.length ? HEAD : HEAD - 6;
    if (used + head + ROW + MORE > room) break;
    rows.push({ head: weekName(g.week, todayKey) });
    used += head;
    for (const t of g.steps) {
      if (used + ROW + MORE > room) break fill;
      rows.push({ step: t });
      used += ROW;
      listed++;
    }
  }
  const more = total - listed;
  const avg = inWeeks / n;

  return (
    <>
      <PageHead left={tr("Done")} right={n > 1 ? tr("since {date}", { date: formatShort(parseYmd(weeks[0].start)) }) : tr("this week")} />
      <div className="gl-in mt-2 flex items-center gap-3">
        <b className="tabular font-display text-[30px] leading-8 font-light tracking-[-0.04em] text-ink-2">{num(inWeeks)}</b>
        <span className="flex flex-col text-caption-2 leading-[15px] text-ink-3">
          <span>{trn(n, "in {n} week", "in {n} weeks")}</span>
          {inWeeks > 0 && (
            <span>
              {tr("about {n} a week", { n: num(avg >= 1 ? Math.round(avg) : Math.round(avg * 10) / 10) })} · {tr("best {n}", { n: num(best) })}
            </span>
          )}
        </span>
      </div>
      <div className="gl-in mt-4">
        <div className="gl-cols" style={{ height: colsHeight }}>
          {Array.from({ length: GOAL_WEEKS }, (_, c) => {
            const k = c - (GOAL_WEEKS - n);
            if (k < 0) return <span key={c} className="gl-col invisible" />;
            const w = weeks[k];
            return (
              <span
                key={c}
                className={`gl-col${w.done ? "" : " empty"}${k === n - 1 ? " now" : ""}`}
                style={{ "--c": c } as CSSProperties}
                data-tip={`${weekName(w.start, todayKey)} · ${w.done ? trn(w.done, "{n} done", "{n} done") : tr("nothing done")}`}
              >
                {Array.from({ length: Math.min(w.done, BLOCKS) }, (_, j) => (
                  <i key={j} style={{ "--r": j } as CSSProperties} />
                ))}
              </span>
            );
          })}
        </div>
        <div className="mt-[7px] flex h-3.5 gap-[5px]" aria-hidden="true">
          {Array.from({ length: GOAL_WEEKS }, (_, c) => {
            const k = c - (GOAL_WEEKS - n);
            let text = "";
            if (k >= 0) {
              const a = parseYmd(weeks[k].start);
              const b = addDays(a, 6);
              // A month is named where it begins (and at the first column); the last column is now.
              if (k === 0) text = MONTHS_SHORT[a.getMonth()];
              else if (a.getMonth() !== b.getMonth() || a.getDate() === 1) text = MONTHS_SHORT[b.getMonth()];
              if (k === n - 1 && !text) text = tr("now");
            }
            return (
              <span key={c} className={`w-4 flex-none overflow-visible text-caption-2 leading-[14px] whitespace-nowrap ${k === n - 1 && text === tr("now") ? "font-medium text-ink" : "text-ink-3"}`}>
                {text}
              </span>
            );
          })}
        </div>
      </div>
      <div className={`gl-in mt-4 flex flex-col ${flow ? "" : "min-h-0 flex-1 overflow-hidden"}`}>
        {rows.map((r, i) =>
          "head" in r ? (
            <div key={`h${i}`} className={`gl-row flex flex-none items-end text-caption-2 font-medium text-ink-3 ${i ? "h-[26px]" : "h-5"}`} style={{ "--i": i } as CSSProperties}>
              {r.head}
            </div>
          ) : (
            <div key={r.step.id} className="gl-row flex h-6 flex-none items-center gap-2 text-footnote" style={{ "--i": i } as CSSProperties}>
              <span className="flex h-4 w-3.5 flex-none items-center justify-center text-ink-3">
                <CheckIcon size={11} />
              </span>
              <span dir="auto" className="min-w-0 flex-1 truncate text-ink-2">
                {r.step.title}
              </span>
              <span className="flex-none text-caption text-ink-3">{doneDay(r.step.date)}</span>
            </div>
          ),
        )}
        {more > 0 && (
          <div className="gl-row flex h-[30px] flex-none items-end text-caption text-ink-3" style={{ "--i": rows.length } as CSSProperties}>
            {trn(more, "{n} more before that", "{n} more before that")}
          </div>
        )}
      </div>
    </>
  );
}

const PageHead = ({ left, right }: { left: string; right: string }) => (
  <div className="gl-in flex h-[22px] flex-none items-center justify-between text-caption font-medium tracking-[0.2px] text-ink-3">
    <span>{left}</span>
    <span>{right}</span>
  </div>
);

// ── What is next: this week day by day, the steps the AI suggests (+ puts one in Tasks), the goal's tasks already there ──

export function NextPage({
  ai,
  aiOffered,
  planning,
  progress,
  suggested,
  todayKey,
  onAdd,
  onTurnOn,
  onNewStep,
  onOpenTasks,
  flow = false,
}: {
  /** Whether the goal has "Plan with AI" on. */
  ai: boolean;
  aiOffered: boolean;
  planning: Planning;
  progress: GoalProgress;
  /** The steps the AI suggests for this goal this week, still on offer. */
  suggested: GoalStep[];
  todayKey: string;
  /** A suggested step goes into Tasks. */
  onAdd: (step: GoalStep) => void;
  onTurnOn: () => void;
  /** A step of the person's own, for today. */
  onNewStep: (title: string) => void;
  onOpenTasks: () => void;
  flow?: boolean;
}) {
  // "Turn it on", before the person has allowed the AI, asks first (AiConsent.tsx).
  const gate = useAiGate();
  const [title, setTitle] = useState("");
  // A step just added shows its tick for a moment before it turns into a task of the list.
  const [adding, setAdding] = useState<string[]>([]);
  const pending = useRef(new Map<string, { step: GoalStep; timer: ReturnType<typeof setTimeout> }>());
  const add = useRef(onAdd);
  add.current = onAdd;
  useEffect(() => {
    const waiting = pending.current;
    return () => {
      // Closing the sheet mid-way doesn't lose the step.
      for (const { step, timer } of waiting.values()) {
        clearTimeout(timer);
        add.current(step);
      }
      waiting.clear();
    };
  }, []);
  const take = (step: GoalStep) => {
    if (pending.current.has(step.id)) return;
    setAdding((a) => [...a, step.id]);
    const timer = setTimeout(() => {
      pending.current.delete(step.id);
      setAdding((a) => a.filter((id) => id !== step.id));
      add.current(step);
    }, 480);
    pending.current.set(step.id, { step, timer });
  };

  const offered = ai ? suggested : [];
  const marks = weekMarks([...progress.done, ...progress.open], offered, todayKey);
  const end = marks[6].day;
  const doneNow = progress.weeks[progress.weeks.length - 1].done;
  const planned = progress.open.filter((t) => t.date <= end).length;
  type Item = { key: string; day: string; step?: GoalStep; task?: Task };
  // Soonest first; on the same day, what is already in the list comes before what is only suggested.
  const items: Item[] = [...progress.open.map((t): Item => ({ key: t.id, day: t.date, task: t })), ...offered.map((s): Item => ({ key: s.id, day: s.day, step: s }))].sort((a, b) =>
    a.day !== b.day ? (a.day < b.day ? -1 : 1) : a.task && !b.task ? -1 : !a.task && b.task ? 1 : 0,
  );
  const max = flow ? 8 : 5;
  const rows = items.length > max ? items.slice(0, max - 1) : items;
  const hidden = items.length - rows.length;
  // A few steps have room for two lines each; a full list keeps to one.
  const roomy = flow || rows.length <= 3;
  const note =
    !ai && aiOffered && rows.length <= 2
      ? "off"
      : ai && !offered.length && planning === "busy"
        ? "busy"
        : ai && !offered.length && planning === "limit"
          ? "limit"
          : !rows.length
            ? "empty"
            : null;

  return (
    <>
      <PageHead left={tr("Next")} right={tr("this week")} />
      <div className="gl-in mt-3.5 flex flex-none justify-between" role="img" aria-label={`${doneNow >= WEEK_STEPS ? num(doneNow) : tr("{done} of {total}", { done: num(doneNow), total: num(WEEK_STEPS) })} ${tr("done")}`}>
        {marks.map((m, i) => (
          <span key={m.day} className={`gl-day flex w-6 flex-col items-center gap-[7px] ${m.mark}${m.today ? " today" : ""}`} style={{ "--d": i } as CSSProperties}>
            <em className={`text-caption-2 leading-[13px] not-italic ${m.today ? "font-semibold text-ink" : "font-medium text-ink-3"}`}>{weekdayNames("letter")[i]}</em>
            <i />
          </span>
        ))}
      </div>
      <p className="gl-in mt-4 flex-none text-caption text-ink-3">
        <b className="font-semibold text-ink-2">{doneNow >= WEEK_STEPS ? num(doneNow) : tr("{done} of {total}", { done: num(doneNow), total: num(WEEK_STEPS) })}</b> {tr("done")}
        {planned > 0 && ` · ${trn(planned, "{n} more planned", "{n} more planned")}`}
        {doneNow >= WEEK_STEPS && ` · ${tr("a full week")}`}
      </p>
      <div className={`gl-in mt-2.5 flex flex-col ${flow ? "" : "min-h-0 flex-1 overflow-hidden"}`}>
        {rows.map((it) => {
          const added = !!it.step && adding.includes(it.step.id);
          return (
            <div key={it.key} className="flex min-h-10 flex-none items-center gap-2.5 py-[3px]">
              <span className="flex size-[18px] flex-none items-center justify-center text-ink-3">{it.step ? <SparkIcon size={13} /> : <span className="size-[5px] rounded-full bg-ink-3" />}</span>
              <span className="min-w-0 flex-1">
                <b dir="auto" className={`text-footnote leading-[17px] font-normal text-ink ${roomy ? "line-clamp-2" : "block truncate"}`} data-tip={(it.step ?? it.task)!.title.length > (roomy ? 60 : 30) ? (it.step ?? it.task)!.title : undefined}>
                  {(it.step ?? it.task)!.title}
                </b>
                <span className="block truncate text-caption-2 leading-[15px] text-ink-3">
                  {it.step ? `${stepDay(it.step.day < todayKey ? todayKey : it.step.day, todayKey)} · ${minutes(it.step.minutes)}` : `${tr("in Tasks")} · ${stepDay(it.task!.date, todayKey)}`}
                </span>
              </span>
              {it.step && (
                <button
                  type="button"
                  onClick={() => take(it.step!)}
                  disabled={added}
                  aria-label={tr("Add “{title}” to Tasks", { title: it.step.title })}
                  data-tip={added ? undefined : tr("Add to Tasks")}
                  className={`gl-plus tap relative grid size-[26px] flex-none place-items-center rounded-full transition-[background-color,color,box-shadow] duration-(--duration-base) ${
                    added ? "added text-ink-3" : "bg-elevated text-ink-2 shadow-ring-line-2 hover:text-ink hover:shadow-[0_0_0_1px_var(--ink-3)]"
                  }`}
                >
                  <span className="a">
                    <PlusIcon size={12} />
                  </span>
                  <span className="b">
                    <CheckIcon size={11} />
                  </span>
                </button>
              )}
            </div>
          );
        })}
        {hidden > 0 && <p className="flex h-8 flex-none items-center pl-7 text-caption text-ink-3">{trn(hidden, "{n} more in Tasks", "{n} more in Tasks")}</p>}
        {note === "off" && (
          <div className="mt-2">
            <p className="text-caption leading-[17px] text-ink-2">{tr("AI planning is off. Turn it on, and small steps for this goal show up here and in Tasks.")}</p>
            <button type="button" onClick={() => (gate.allowed ? onTurnOn() : gate.ask(onTurnOn))} className="tap relative mt-2 inline-flex items-center gap-1 text-caption font-medium text-ink underline decoration-ink-4 underline-offset-[3px] hover:decoration-current">
              <SparkIcon size={12} />
              {tr("Turn it on")}
            </button>
          </div>
        )}
        {note === "busy" && (
          <p className="mt-2 flex items-center gap-1.5 text-caption text-ink-2">
            <SparkIcon size={12} className="animate-[breathe_1.6s_ease-in-out_infinite]" />
            {tr("Planning this week’s steps…")}
          </p>
        )}
        {note === "limit" && <p className="mt-2 text-caption leading-[17px] text-ink-2">{tr("Today’s AI tokens are used up. This week’s steps will come tomorrow.")}</p>}
        {note === "empty" && <p className="mt-2 text-caption leading-[17px] text-ink-2">{doneNow >= WEEK_STEPS ? tr("A full week. Nothing more is needed.") : tr("Nothing planned yet. Add a step below, or from Tasks.")}</p>}
      </div>
      <div className="gl-in mt-auto flex flex-none items-center gap-3 pt-2">
        <form
          className="flex min-w-0 flex-1 items-center gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            const t = title.replace(/\s+/g, " ").trim();
            if (!t) return;
            onNewStep(t);
            setTitle("");
          }}
        >
          <span aria-hidden="true" className="flex size-[18px] flex-none items-center justify-center rounded-full bg-elevated text-ink-2 shadow-ring-line-2">
            <PlusIcon size={12} />
          </span>
          <input
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            maxLength={TITLE_MAX}
            dir="auto"
            enterKeyHint="done"
            placeholder={tr("Add a step for today")}
            aria-label={tr("Add a step for today")}
            className={`h-8 min-w-0 flex-1 bg-transparent p-0 text-ink outline-none placeholder:text-ink-3 ${flow ? "text-[16px]" : "text-footnote"}`}
          />
        </form>
        <button type="button" onClick={onOpenTasks} className="tap relative inline-flex flex-none items-center gap-1 text-caption font-medium text-ink-2 transition-colors duration-(--duration-fast) hover:text-ink">
          {tr("Open Tasks")}
          <ArrowRightIcon size={12} />
        </button>
      </div>
    </>
  );
}
