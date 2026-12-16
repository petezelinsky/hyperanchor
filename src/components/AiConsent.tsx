"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { rich, tr } from "@/lib/i18n";
import { Button, Modal } from "./ui";

/*
 * Before anything goes to an AI. Size guesses, Speak, "Plan with AI", the AI summary, the obstacles on the Roadmap and
 * the Agent send the person's words to Anthropic's Claude, and Speak's recording to OpenAI to be written down. Nothing
 * goes to either until the person allows it, in a window that says what goes where and why: asked once, when the app first opens with the AI on offer, and
 * again when one of those features is used while it is off. The answer is kept in this browser for this account, and
 * Settings → AI features changes it. The iPhone app asks the same, in the same words (App Store Review Guideline
 * 5.1.2(i) asks for it there).
 */

/** "yes": allowed; "no": not now; null: not asked yet. */
export type AiConsent = "yes" | "no" | null;

const storeKey = (account: string) => `hyperanchor:ai-consent:${account}`;

export function readAiConsent(account: string): AiConsent {
  try {
    const v = localStorage.getItem(storeKey(account));
    return v === "yes" || v === "no" ? v : null;
  } catch {
    return null;
  }
}

function saveAiConsent(account: string, v: "yes" | "no") {
  try {
    localStorage.setItem(storeKey(account), v);
  } catch {}
}

/**
 * What the AI features ask of the page: whether the person allowed the AI (and the server offers it), the question
 * when not (`then` runs once they allow it), and turning it off (Settings).
 */
export type AiGate = { allowed: boolean; ask: (then?: () => void) => void; decline: () => void };
const Gate = createContext<AiGate>({ allowed: false, ask: () => {}, decline: () => {} });
export const useAiGate = () => useContext(Gate);

/**
 * Keeps the person's answer for `account` and asks the question: once, when the app opens with the AI on offer
 * (`offered`: the server has the key) and nothing was answered yet; again whenever a feature asks. Another tab's answer
 * is followed at once.
 */
export function AiConsentProvider({ account, offered, children }: { account: string; offered: boolean; children: React.ReactNode }) {
  const [consent, setConsent] = useState<AiConsent>(() => readAiConsent(account));
  useEffect(() => {
    const follow = (e: StorageEvent) => {
      if (e.key === storeKey(account)) setConsent(readAiConsent(account));
    };
    window.addEventListener("storage", follow);
    return () => window.removeEventListener("storage", follow);
  }, [account]);
  // The question while it is up, and what to do once the person allows it.
  const [asking, setAsking] = useState<{ then?: () => void } | null>(null);
  useEffect(() => {
    if (offered && consent === null) setAsking((a) => a ?? {});
  }, [offered, consent]);
  const decide = useCallback(
    (yes: boolean) => {
      saveAiConsent(account, yes ? "yes" : "no");
      setConsent(yes ? "yes" : "no");
    },
    [account],
  );
  const allowed = offered && consent === "yes";
  const gate = useMemo((): AiGate => ({ allowed, ask: (then) => setAsking({ then }), decline: () => decide(false) }), [allowed, decide]);
  const phone = typeof window !== "undefined" && !window.matchMedia("(min-width: 768px)").matches;
  return (
    <Gate.Provider value={gate}>
      {children}
      {asking && (
        <AiConsentDialog
          phone={phone}
          onAllow={() => {
            decide(true);
            setAsking(null);
            asking.then?.();
          }}
          onNotNow={() => {
            decide(false);
            setAsking(null);
          }}
        />
      )}
    </Gate.Provider>
  );
}

/** The six features: what each sends, to whom, and why. */
function features() {
  return [
    { key: "sizes", title: tr("Size guesses"), what: tr("Task titles go to Claude, which guesses how big each task is.") },
    { key: "speak", title: tr("Speak"), what: tr("Your voice and a few recent task titles go to OpenAI to be written down; the text goes to Claude to become tasks.") },
    { key: "plan", title: rich("Plan with {ai}", { ai: "AI" }), what: tr("A goal’s name, note, deadline and steps go to Claude, which suggests next steps each week.") },
    { key: "summary", title: tr("AI summary"), what: tr("When you ask, a period’s numbers and task titles go to Claude, which writes a few lines about it.") },
    { key: "obstacles", title: tr("Obstacles on the Roadmap"), what: tr("Your goals, with their notes, deadlines and steps, go to Claude, which marks where the way may get hard.") },
    { key: "agent", title: tr("Agent"), what: tr("To plan your day, its task titles and notes go to Claude, which starts what it can and asks what it needs to know.") },
  ];
}

/**
 * The question: a note like the welcome (a title, a line, the features under each other between hairlines, two buttons).
 * At the foot of a phone's screen, where the thumb is; in the middle on a computer. Closing it (Escape, a click outside)
 * is Not now: nothing is sent, and the features ask again when used.
 */
function AiConsentDialog({ phone, onAllow, onNotNow }: { phone: boolean; onAllow: () => void; onNotNow: () => void }) {
  return (
    <Modal label={tr("Allow AI features?")} onClose={onNotNow} sheet className="max-w-[460px] px-5 pt-5 pb-4 md:px-6 md:pt-6 md:pb-5">
      <h2 className="font-display text-title-2 font-semibold tracking-[-0.02em]">{tr("Allow AI features?")}</h2>
      <p className="mt-1 text-body text-ink-2">{tr("These six send your words to Claude, by Anthropic, or to OpenAI. Nothing is sent until you allow it.")}</p>
      <dl className="mt-4 border-t border-line">
        {features().map((f) => (
          <div key={f.key} className="border-b border-line py-2.5">
            <dt className="text-body font-medium text-ink">{f.title}</dt>
            <dd className="mt-0.5 text-footnote text-ink-2">{f.what}</dd>
          </div>
        ))}
      </dl>
      <p className="mt-3 text-caption text-ink-3">
        {rich("They use it only to do this for you. Change your mind anytime in Settings. {policy}", {
          policy: (
            <a href="/privacy" target="_blank" rel="noopener" className="text-ink-2 underline decoration-ink-4 underline-offset-[3px] hover:text-ink hover:decoration-current">
              {tr("Privacy Policy")}
            </a>
          ),
        })}
      </p>
      <div className="mt-5 flex flex-wrap gap-2">
        <Button variant="primary" size={phone ? "lg" : "md"} onClick={onAllow} className="px-4 font-semibold">
          {tr("Allow")}
        </Button>
        <Button variant="plain" size={phone ? "lg" : "md"} onClick={onNotNow}>
          {tr("Not now")}
        </Button>
      </div>
    </Modal>
  );
}
