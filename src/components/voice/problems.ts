import { allowanceResets } from "@/lib/allowance";
import { formatTime, ymd } from "@/lib/dates";
import { m, tr } from "@/lib/i18n";

/** What can stand in Speak's way, in words: said on its screen while it is open, in the list's message after that. */
export const PROBLEMS = {
  not_configured: m("Sorting into tasks isn’t set up on this server yet."),
  refused: m("That couldn’t be sorted into tasks. Try saying it another way."),
  busy: m("The sorter is busy right now."),
  failed: m("That couldn’t be sorted into tasks."),
  offline: m("You’re offline. What you said is kept: try again when you’re back."),
  none: m("No tasks in that. Say what you need to do, and when."),
  silent: m("Nothing was heard. Try again a little closer to the microphone."),
};

/** When speaking works again: the day's tokens start over at midnight UTC, which is later today or tomorrow here. */
export function backAgain(todayKey: string) {
  const at = allowanceResets();
  return { time: formatTime(at), tomorrow: ymd(at) !== todayKey };
}

/** Today's tokens ran out on the way. */
export function limitMessage(todayKey: string) {
  const { time, tomorrow } = backAgain(todayKey);
  return tomorrow
    ? tr("That’s all of today’s AI tokens. Speaking is back tomorrow at {time}.", { time })
    : tr("That’s all of today’s AI tokens. Speaking is back at {time}.", { time });
}
