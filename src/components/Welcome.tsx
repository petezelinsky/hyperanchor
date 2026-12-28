"use client";

import { rich, tr } from "@/lib/i18n";
import { ArrowLeftIcon, ArrowRightIcon, CheckCircleIcon, FocusIcon, PlusIcon } from "./icons";
import { matches, PHONE, TOUCH } from "./media";
import { Button, Kbd } from "./ui";

/** First visit: a short welcome instead of an empty list. */
export type Welcome = { name: string; onExamples: () => void; onOwn: () => void } | null;

/** The moves that matter, said the way they are done here: a phone has New task and Focus at its foot, a tablet on top. */
function moves(): { icon: React.ReactNode; title: string; how: React.ReactNode }[] {
  const phone = matches(PHONE);
  const key = (name: string) => ({ key: <Kbd>{name}</Kbd> });
  return matches(TOUCH) || phone
    ? [
        { icon: <PlusIcon size={24} />, title: tr("Add what’s on your mind"), how: phone ? tr("Write it in New task, at the bottom.") : tr("Tap New task, at the top of the list.") },
        { icon: <CheckCircleIcon size={24} />, title: tr("Tick tasks off as you go"), how: tr("Tap the circle, or swipe the task right.") },
        { icon: <FocusIcon size={24} />, title: tr("Stuck? Do one thing at a time"), how: phone ? tr("Tap the focus button, at the bottom left.") : tr("Tap Focus, at the top right.") },
        { icon: <ArrowLeftIcon size={24} />, title: tr("Plans change"), how: tr("Swipe a task left to move it to tomorrow.") },
      ]
    : [
        { icon: <PlusIcon size={24} />, title: tr("Add what’s on your mind"), how: rich("Click New task, or press {key}", key("N")) },
        { icon: <CheckCircleIcon size={24} />, title: tr("Tick tasks off as you go"), how: rich("Click the circle, or press {key}", key(tr("Space"))) },
        { icon: <FocusIcon size={24} />, title: tr("Stuck? Do one thing at a time"), how: rich("Open Focus, or press {key}", key("F")) },
        { icon: <ArrowRightIcon size={24} />, title: tr("Plans change"), how: tr("Drag a task onto another day in Week") },
      ];
}

/** One after another, from the greeting down. */
const RISE = "animate-[rise_500ms_var(--ease-out)_backwards]";
const beat = (n: number) => ({ animationDelay: `${40 + n * 55}ms` });

/**
 * First visit: the greeting and one line on what Hyperanchor is for, in the middle; the four moves that matter, each with
 * the mark it has on screen; and the two ways in. (Phones have those two right above the bar at the foot, under the
 * thumb: WelcomeWays there, and here the rest, in the middle of the room that is left.) It comes in once, in order.
 */
export function WelcomeNote({ welcome }: { welcome: NonNullable<Welcome> }) {
  const list = moves();
  // What it is for, and how: each on a line of its own, where the language keeps both short enough for a phone.
  const line = tr("Hyperanchor keeps your day calm: one list, one clear next step.");
  const parts = line.split(/(?<=: )/);
  const halves = parts.every((half) => half.length <= 34) ? parts : [line];
  return (
    // (on a short phone it stands closer together)
    <div className="mx-auto flex max-w-[440px] flex-col items-center max-md:min-h-[calc(100dvh-164px-var(--foot,66px))] max-md:justify-center max-md:px-2 max-md:py-4 md:pt-14">
      <div className={`text-center ${RISE}`} style={beat(0)}>
        <h2 className="font-display text-[26px] leading-8 font-bold tracking-[-0.022em] text-balance text-ink md:text-[28px] md:leading-[34px]">
          {welcome.name ? tr("Welcome, {name}.", { name: welcome.name }) : tr("Welcome.")}
        </h2>
        <p className="mt-2 text-[16px] leading-[23px] text-balance text-ink-2">
          {halves.map((half) => (
            <span key={half} className="inline-block">
              {half}
            </span>
          ))}
        </p>
      </div>
      <ul className="mt-9 flex flex-col gap-[22px] max-md:[@media(height<740px)]:mt-5 max-md:[@media(height<740px)]:gap-3.5 md:mt-11">
        {list.map(({ icon, title, how }, i) => (
          <li key={title} className={`flex items-center gap-4 ${RISE}`} style={beat(i + 1)}>
            <span aria-hidden="true" className="flex w-8 flex-none justify-center text-ink [&_svg[data-icon]]:[stroke-width:1.5px]">
              {icon}
            </span>
            <span className="min-w-0">
              <span className="block text-callout leading-[21px] font-semibold text-ink">{title}</span>
              <span className="mt-0.5 flex flex-wrap items-center gap-x-[5px] text-footnote text-ink-2 [&>*]:flex-none">{how}</span>
            </span>
          </li>
        ))}
      </ul>
      <div className={`mt-12 flex gap-2.5 max-md:hidden ${RISE}`} style={beat(list.length + 1)}>
        <WelcomeWays welcome={welcome} />
      </div>
    </div>
  );
}

/** The two ways in: three tasks that teach the moves by themselves, or one's own. */
export function WelcomeWays({ welcome, tall = false }: { welcome: NonNullable<Welcome>; /** Phones: across the screen, as tall as the bar under them. */ tall?: boolean }) {
  const size = tall ? "h-[50px]! w-full text-callout! font-semibold!" : "h-11! px-[22px]! text-callout! font-semibold!";
  return (
    <>
      <Button variant="primary" onClick={welcome.onExamples} className={size}>
        {tr("Try it with three examples")}
      </Button>
      <Button onClick={welcome.onOwn} className={size}>
        {tr("Start with my own")}
      </Button>
    </>
  );
}
