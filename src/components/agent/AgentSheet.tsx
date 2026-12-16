"use client";

import { useEffect, useId, useRef, useState } from "react";
import { MORNING_ABOUT, NOTES_MAX, REQUEST_ABOUT } from "@/lib/agent";
import { num, tr } from "@/lib/i18n";
import { AutoTextarea } from "../AutoTextarea";
import { Group, Row, SheetHead } from "../sheet";
import { Modal, Switch } from "../ui";
import { backAt, type Agent } from "./useAgent";

/**
 * The agent's settings, from the bar of its page: whether it goes through the day every morning, what it should know
 * about the person (it reads that with every task), and today's tokens. The notes are kept as the field is left and as
 * the window closes; every morning switched on here starts with today, once the window closes. Closing hands the focus
 * back to the button that opened it.
 */
export function AgentSheet({ agent, opener, onClose }: { agent: Agent; opener: HTMLElement | null; onClose: () => void }) {
  const { page } = agent;
  const ids = useId();
  const [notes, setNotes] = useState(page?.notes ?? "");
  const kept = useRef(page?.notes ?? "");
  const area = useRef<HTMLTextAreaElement>(null);
  const [wasAuto] = useState(!!page?.auto);
  useEffect(
    () => () => {
      if (opener?.isConnected && (!document.activeElement || document.activeElement === document.body)) opener.focus({ preventScroll: true });
    },
    [opener],
  );
  if (!page) return null;

  const keepNotes = () => {
    const n = notes.trim();
    if (n === kept.current) return;
    kept.current = n;
    void agent.settings({ notes: n });
  };
  const close = () => {
    keepNotes();
    onClose();
    if (!wasAuto && page.auto && !page.run && !agent.working && page.left >= page.need.morning) void agent.run();
  };

  return (
    <Modal label={tr("Agent")} onClose={close} fill className="flex flex-col overflow-hidden md:max-w-[560px]">
      <SheetHead title={tr("Agent")} onClose={close} />
      <div className="min-h-0 flex-initial overflow-y-auto overscroll-contain px-4 pb-6 md:px-6">
        <div className="mt-1 flex min-h-[62px] items-center gap-4 py-2.5">
          <div className="min-w-0 flex-1">
            <div id={`${ids}auto`} className="text-body font-medium text-pretty text-ink">
              {tr("Go through my day every morning")}
            </div>
            <p className="mt-0.5 max-w-[400px] text-footnote text-pretty text-ink-3">{tr("When you first open Hyperanchor. It never sends, buys or books anything.")}</p>
          </div>
          {/* Level with the words' first line or two, not with a long hint's middle. */}
          <span className="mt-2 flex self-start">
            <Switch on={page.auto} onChange={(auto) => void agent.settings({ auto })} labelledBy={`${ids}auto`} />
          </span>
        </div>

        <section aria-labelledby={`${ids}notes`} className="mt-7">
          <div className="mb-1 flex items-baseline justify-between gap-4">
            <h3 id={`${ids}notes`} className="text-caption font-semibold text-ink-3">
              {tr("What the agent should know")}
            </h3>
            <span aria-hidden="true" className="text-caption text-ink-3 tabular">
              {tr("{done} of {total}", { done: num(notes.length), total: num(NOTES_MAX) })}
            </span>
          </div>
          <div
            onClick={() => area.current?.focus()}
            className="mt-1.5 min-h-[92px] cursor-text rounded-sm bg-surface-2 px-[11px] py-[9px] shadow-[inset_0_0_0_1px_var(--line-2)] transition-[box-shadow,background-color] duration-(--duration-fast) focus-within:bg-elevated focus-within:shadow-[inset_0_0_0_1.5px_var(--ink)] hover:not-focus-within:shadow-[inset_0_0_0_1px_var(--ink-4)]"
          >
            <AutoTextarea
              ref={area}
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              onBlur={keepNotes}
              maxLength={NOTES_MAX}
              aria-labelledby={`${ids}notes`}
              aria-describedby={`${ids}why`}
              placeholder={tr("What you do, who you write to and how")}
              dir="auto"
              className="text-[16px] leading-6 text-ink placeholder:text-ink-3 md:text-body md:leading-5"
            />
          </div>
          <p id={`${ids}why`} className="mt-2 text-footnote text-pretty text-ink-3">
            {tr("It reads this with every task. The more it knows, the less it asks.")}
          </p>
        </section>

        <Group label={tr("Tokens")}>
          <Row title={tr("Left today")}>
            <span className="flex-none text-body text-ink-3 tabular">{tr("{done} of {total}", { done: num(page.left), total: num(page.limit) })}</span>
          </Row>
          <p className="mt-2 text-footnote text-pretty text-ink-3">
            {tr(
              "A morning takes about {morning} tokens; an answer, a change or a new task, about {need}. The agent draws on the same {limit} tokens a day as Speak and the rest of the AI. They start over at {time}.",
              { morning: num(MORNING_ABOUT), need: num(REQUEST_ABOUT), limit: num(page.limit), time: backAt().time },
            )}
          </p>
        </Group>
      </div>
    </Modal>
  );
}
