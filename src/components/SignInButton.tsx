"use client";

import { useFormStatus } from "react-dom";
import { AppleLogo, GoogleG } from "./icons";

const LABELS = { google: "Continue with Google", apple: "Continue with Apple" };

/**
 * "Continue with Google / Apple": a full-width button in the primary color (black, or white in dark mode) with the
 * provider's mark. Google's mark keeps its colors; Apple's logo takes the text color, as Apple's guidelines ask.
 * Pressed, it says what it is doing in the same place: the mark stays where it is and only the words change.
 */
export function SignInButton({ provider, label = LABELS[provider], busy = "Signing in…" }: { provider: "google" | "apple"; label?: string; busy?: string }) {
  const { pending } = useFormStatus();
  return (
    <button
      type="submit"
      disabled={pending}
      className="flex h-12 w-full items-center justify-center gap-2.5 rounded-full bg-primary text-callout font-medium text-on-primary transition-[background-color,scale,opacity] duration-(--duration-fast) ease-out hover:bg-primary-hover active:scale-[0.985] active:duration-(--duration-press) disabled:cursor-wait disabled:opacity-80"
    >
      {provider === "google" ? <GoogleG size={18} /> : <AppleLogo size={19} />}
      <span className="grid text-left">
        <span aria-hidden={pending || undefined} className={`[grid-area:1/1] ${pending ? "opacity-0 transition-opacity duration-(--duration-press) ease-in" : ""}`}>
          {label}
        </span>
        {pending && <span className="animate-[word-in_420ms_cubic-bezier(.2,.7,.2,1)_90ms_both] [grid-area:1/1]">{busy}</span>}
      </span>
    </button>
  );
}
