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
 * 5.1.2(i) asks for it there), but for the line about browsers below, which is the web's alone.
 *
 * One listener more is asked about apart: the browser's own speech service, which shows the words while the person
 * speaks (Speak, in Chrome and Edge on a computer) and hears the voice to do it. The window above says so, and allowing
 * the AI there allows that too. Whoever allowed the AI before the window said so is asked once, in a smaller window, the
 * first time they speak; Settings → "Show words as I speak" changes it (on asks first, like the AI itself). Until the
 * person says yes, the browser's recognition isn't started at all.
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

const wordsKey = (account: string) => `hyperanchor:live-words:${account}`;

/** Whether the words may show while the person speaks: yes, no, or null — not asked (the AI was allowed before its window spoke of it). */
export function readLiveWords(account: string): boolean | null {
  try {
    const v = localStorage.getItem(wordsKey(account));
    return v === "yes" ? true : v === "no" ? false : null;
  } catch {
    return null;
  }
}

function saveLiveWords(account: string, on: boolean) {
  try {
    localStorage.setItem(wordsKey(account), on ? "yes" : "no");
  } catch {}
}

/**
 * What the AI features ask of the page: whether the person allowed the AI (and the server offers it), the question
 * when not (`then` runs once they allow it), and turning it off (Settings). And the same for the words shown while
 * speaking: `words` (null: not asked yet), the question (`then` runs once it is answered, either way), and turning them
 * off.
 */
export type AiGate = {
  allowed: boolean;
  ask: (then?: () => void) => void;
  decline: () => void;
  words: boolean | null;
  askWords: (then?: () => void) => void;
  declineWords: () => void;
};
const Gate = createContext<AiGate>({ allowed: false, ask: () => {}, decline: () => {}, words: null, askWords: () => {}, declineWords: () => {} });
export const useAiGate = () => useContext(Gate);

/**
 * Keeps the person's answer for `account` and asks the question: once, when the app opens with the AI on offer
 * (`offered`: the server has the key) and nothing was answered yet; again whenever a feature asks. Another tab's answer
 * is followed at once.
 */
export function AiConsentProvider({ account, offered, children }: { account: string; offered: boolean; children: React.ReactNode }) {
  const [consent, setConsent] = useState<AiConsent>(() => readAiConsent(account));
  const [words, setWords] = useState<boolean | null>(() => readLiveWords(account));
  useEffect(() => {
    const follow = (e: StorageEvent) => {
      if (e.key === storeKey(account)) setConsent(readAiConsent(account));
      if (e.key === wordsKey(account)) setWords(readLiveWords(account));
    };
    window.addEventListener("storage", follow);
    return () => window.removeEventListener("storage", follow);
  }, [account]);
  // The question while it is up, and what to do once the person allows it.
  const [asking, setAsking] = useState<{ then?: () => void } | null>(null);
  useEffect(() => {
    if (offered && consent === null) setAsking((a) => a ?? {});
  }, [offered, consent]);
  // The smaller question (the words shown while speaking) while it is up, and what to do once it is answered.
  const [askingWords, setAskingWords] = useState<{ then?: () => void } | null>(null);
  const decideWords = useCallback(
    (on: boolean) => {
      saveLiveWords(account, on);
      setWords(on);
    },
    [account],
  );
  const decide = useCallback(
    (yes: boolean) => {
      saveAiConsent(account, yes ? "yes" : "no");
      setConsent(yes ? "yes" : "no");
      // The window names the browser's speech service among the listeners: allowing it allows the words too, unless
      // the person has already said what they want there.
      if (yes && readLiveWords(account) === null) decideWords(true);
    },
    [account, decideWords],
  );
  const allowed = offered && consent === "yes";
  const gate = useMemo(
    (): AiGate => ({
      allowed,
      ask: (then) => setAsking({ then }),
      decline: () => decide(false),
      words,
      askWords: (then) => setAskingWords({ then }),
      declineWords: () => decideWords(false),
    }),
    [allowed, decide, words, decideWords],
  );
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
      {askingWords && (
        <LiveWordsDialog
          phone={phone}
          onAnswer={(on) => {
            decideWords(on);
            setAskingWords(null);
            askingWords.then?.();
          }}
          onClose={() => setAskingWords(null)}
        />
      )}
    </Gate.Provider>
  );
}

/** The six features: what each sends, to whom, and why. */
function features() {
  return [
    { key: "sizes", title: tr("Size guesses"), what: tr("Task titles go to Claude, which guesses how big each task is.") },
    { key: "speak", title: tr("Speak"), what: tr("Your voice and a few recent task titles go to OpenAI to be written down; the text goes to Claude to become tasks. In Chrome and Edge the browser’s own speech service also shows your words as you say them.") },
    { key: "plan", title: rich("Plan with {ai}", { ai: "AI" }), what: tr("A goal’s name, note, deadline and steps go to Claude, which suggests next steps each week.") },
    { key: "summary", title: tr("AI summary"), what: tr("When you ask, a period’s numbers and task titles go to Claude, which writes a few lines about it.") },
    { key: "obstacles", title: tr("Obstacles on the Roadmap"), what: tr("Your goals, with their notes, deadlines and steps, and how many tasks your weeks hold go to Claude, which marks where the way may get hard.") },
    { key: "agent", title: tr("Agent"), what: tr("When you ask it to plan, your tasks, your goals and what it remembers go to Claude, which writes the tasks.") },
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

/**
 * The smaller question, for whoever allowed the AI before its window spoke of this: may the words show while they
 * speak? It says who hears the voice then, and what happens without. Either button is an answer, kept like the other
 * one, and what the person was about to do goes on. Closing the window (Escape, a click outside) answers nothing: it
 * asks again the next time.
 */
function LiveWordsDialog({ phone, onAnswer, onClose }: { phone: boolean; onAnswer: (on: boolean) => void; onClose: () => void }) {
  return (
    <Modal label={tr("See your words as you speak?")} onClose={onClose} sheet className="max-w-[420px] px-5 pt-5 pb-4 md:px-6 md:pt-6 md:pb-5">
      <h2 className="font-display text-title-2 font-semibold tracking-[-0.02em]">{tr("See your words as you speak?")}</h2>
      <p className="mt-1 text-body text-pretty text-ink-2">
        {tr("Your words can appear on the screen as you say them. Your browser’s own speech service writes them, so your voice goes to it too (Google’s in Chrome, Microsoft’s in Edge). Without it, each phrase appears a moment after you say it.")}
      </p>
      <p className="mt-3 text-caption text-ink-3">{tr("Change it anytime in Settings.")}</p>
      <div className="mt-5 flex flex-wrap gap-2">
        <Button variant="primary" size={phone ? "lg" : "md"} onClick={() => onAnswer(true)} className="px-4 font-semibold">
          {tr("Show my words")}
        </Button>
        <Button variant="plain" size={phone ? "lg" : "md"} onClick={() => onAnswer(false)}>
          {tr("Not now")}
        </Button>
      </div>
    </Modal>
  );
}
