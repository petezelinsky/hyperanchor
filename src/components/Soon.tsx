"use client";

import { tr } from "@/lib/i18n";

/** "Soon": something that isn't open yet. */
export const SoonTag = () => (
  <span className="inline-flex h-[18px] flex-none items-center rounded-full px-2 text-caption-2 font-medium text-ink-3 shadow-[inset_0_0_0_1px_var(--line-2)]">{tr("Soon")}</span>
);
