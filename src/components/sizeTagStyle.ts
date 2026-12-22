/*
 * The size tag's look, on its own: the tag, the list of sizes and the size buttons use it (SizeTag.tsx), and so do the
 * sign-in page's scenes, which draw the tag without needing any of that code.
 */

/** The tag's shape: a small outlined chip, the letters in the middle (a button that changes the size uses it too). */
export const SIZE_TAG = "grid h-[18px] w-8 flex-none place-items-center rounded-[5px] text-[10.5px] leading-none font-semibold tracking-[0.02em] tabular-nums";

/** Its ink: a step quieter once the task is done, or while nobody has said how big it is (still a button, still read). */
export const sizeTagInk = (size: number | null, done: boolean) => `shadow-[inset_0_0_0_1px_var(--line-2)] ${done || size === null ? "text-ink-3" : "text-ink-2"}`;
