"use client";

import Link from "next/link";
import { useEffect, useId, useLayoutEffect, useRef, useState, useTransition } from "react";
import { signOutAction } from "@/app/actions";
import { formatShort, formatTime, ymd, type WeekStart } from "@/lib/dates";
import type { AppUser, Usage } from "@/lib/types";
import { LANGS, num, setLang, tr } from "@/lib/i18n";
import { NAME_MAX } from "@/lib/validate";
import { Avatar } from "./Avatar";
import { CheckIcon, ChevronUpDownIcon, DownloadIcon, OpenIcon } from "./icons";
import { forgetAccount } from "./erase";
import { useLang } from "./lang";
import { applyTheme, readObstacles, readSizeGuesses, readSounds, readTheme, saveObstacles, saveSizeGuesses, saveSounds, type Theme } from "./prefs";
import { Chevron, goRow, Group, Row, SEP, SheetHead } from "./sheet";
import { THEMES } from "./ThemeSwitch";
import { UsagePage } from "./UsageSheet";
import { Button, buttonClass, Kbd, Menu, Modal, SegmentedControl, Switch, type MenuEntry } from "./ui";
import { canListen, guessLanguage, languageName, readLanguageChoice, saveLanguageChoice, spokenLanguages } from "./voice/dictation";
import { canRecord } from "./voice/recorder";
import { primeSound, soundTimer } from "./voice/sound";
import { canShowWords } from "./voice/VoiceScreen";

type Page = "settings" | "shortcuts" | "account" | "claude" | "usage";

export type SettingsTab = "general" | "shortcuts";

/** The shortcuts, with the modifier spelled the way this keyboard labels it. */
function shortcuts(voice: boolean): { title: string; items: [string, string][] }[] {
  const mac = /Mac|iPhone|iPad/.test(navigator.platform);
  return [
    {
      title: tr("Anywhere"),
      items: [
        ["N", tr("New task")],
        ...(voice ? ([["V", tr("Speak your tasks")]] as [string, string][]) : []),
        ["F", tr("Focus: one task at a time")],
        ["/", tr("Search all tasks")],
        ["T", tr("Go to today")],
        ["← →", tr("Previous / next")],
        ["D W M", tr("Day, week, month")],
        ["G", tr("Goals")],
        ["R", tr("Roadmap")],
        ["A", tr("Analytics")],
        ["[", tr("Show or hide the sidebar")],
        ...(voice ? ([["]", tr("Show or hide the AI summary")]] as [string, string][]) : []),
        [`${mac ? "⌘" : "Ctrl"} Z`, tr("Undo the last action")],
        ["?", tr("Keyboard shortcuts")],
        [",", tr("Settings")],
      ],
    },
    {
      // The map's own keys, once it has the keyboard (a click on it, or Tab); Esc closes what is open, as everywhere.
      title: tr("On the Roadmap"),
      items: [
        ["↑ ↓", tr("Later / earlier")],
        ["+ −", tr("Zoom in or out")],
        ["← →", tr("From goal to goal")],
      ],
    },
    {
      title: tr("In a list"),
      items: [
        ["↑ ↓", tr("Select a task")],
        [`${mac ? "⌥" : "Alt"} ↑ ↓`, tr("Move it up or down")],
        [tr("Space"), tr("Complete")],
        ["↵", tr("Edit the title")],
        ["⌫", tr("Delete")],
        ["Esc", tr("Cancel or deselect")],
      ],
    },
    {
      title: tr("In focus"),
      items: [
        [tr("Space"), tr("Done")],
        ["→", tr("Later")],
        ["N", tr("Jot something down")],
        ["Esc", tr("Leave focus")],
      ],
    },
    {
      title: tr("In Goals"),
      items: [
        ["← → ↑ ↓", tr("Go through the cards")],
        ["↵", tr("Open a goal")],
        ["↓", tr("What was done, in an open goal")],
        ["N", tr("New goal")],
        [`${mac ? "⌘" : "Ctrl"} ↵`, tr("Save")],
        ["Esc", tr("Close")],
      ],
    },
  ];
}

/**
 * Settings: one quiet sheet of plain rows under small names, every change applied at once. First the account (one level
 * down: the name, exporting the tasks, erasing them, deleting it) and signing out, then General (appearance, the
 * app's language and the one it listens in, the first day of the week, sounds), Claude (Hyperanchor in Claude, one level
 * down; the AI features, which ask first when turned on (AiConsent.tsx), then the size guesses, the obstacles on the
 * Roadmap and, where the browser can, the words shown while speaking). Privacy, Terms and Support come last, at the foot,
 * beside the keyboard shortcuts. One margin all round: the
 * cross, the arrows and every control end on the line the text keeps to. Phones get the whole screen.
 */
export function SettingsSheet({
  tab,
  user,
  account,
  weekStart,
  onWeekStart,
  onRename,
  onErase,
  voice,
  usage,
  ai,
  onAi,
  words,
  onWords,
  transcribe,
  sample,
  onClose,
}: {
  tab: SettingsTab;
  user: AppUser;
  /** Whose data this browser keeps (changes waiting to be sent, what was waved away). */
  account: string;
  weekStart: WeekStart;
  onWeekStart: (w: WeekStart) => void;
  /** The name the person gave themselves, shown everywhere at once (or the one before, if saving it failed). */
  onRename: (name: string) => void;
  /** Erases every task, goal and summary; the app then starts afresh and this window goes with it. False: it didn't work. */
  onErase: () => Promise<boolean>;
  /** Whether the AI is offered (the size guesses, the obstacles and the Speak shortcut are listed only then). */
  voice: boolean;
  /** What's left of today's AI tokens, on the Usage line (null while it loads). */
  usage: Usage | null;
  /** Whether the person allowed the AI features (AiConsent.tsx). */
  ai: boolean;
  /** On asks first (the question says what goes where); Off applies at once. */
  onAi: (on: boolean) => void;
  /** Whether the words show while the person speaks (the browser's own speech service hears them then). */
  words: boolean;
  /** On asks first (who hears the voice then); Off applies at once. */
  onWords: (on: boolean) => void;
  /** Whether speech is written down on the server (any language, worked out from the voice itself). */
  transcribe: boolean;
  /** The person's latest task titles: what the spoken language is guessed from. */
  sample: string[];
  onClose: () => void;
}) {
  const [page, setPage] = useState<Page>(tab === "shortcuts" ? "shortcuts" : "settings");
  const [theme, setTheme] = useState<Theme>(readTheme);
  const [sounds, setSounds] = useState(readSounds);
  const [sizeGuesses, setSizeGuesses] = useState(readSizeGuesses);
  const [obstacles, setObstacles] = useState(readObstacles);
  const [language, setLanguage] = useState(readLanguageChoice);
  const lang = useLang();
  const [connections, setConnections] = useConnections();
  const ids = useId();
  const [, startSignOut] = useTransition();

  // Each page opens at its top, with focus on Back; Back returns to where the first page was left, focus on the row
  // that opened the page.
  const body = useRef<HTMLDivElement>(null);
  const backButton = useRef<HTMLButtonElement>(null);
  const firstScroll = useRef(0);
  // The page one level down that was open last (none yet as the sheet opens).
  const below = useRef<Page | null>(null);
  const go = (next: Page) => {
    if (page === "settings") firstScroll.current = body.current?.scrollTop ?? 0;
    below.current = page === "settings" ? next : page;
    setPage(next);
  };
  useLayoutEffect(() => {
    const panel = body.current;
    if (panel) panel.scrollTop = page === "settings" ? firstScroll.current : 0;
    if (!below.current) return;
    if (page === "settings") panel?.parentElement?.querySelector<HTMLElement>(`[data-to="${below.current}"]`)?.focus({ preventScroll: true });
    else backButton.current?.focus({ preventScroll: true });
  }, [page]);
  // Opened straight on the shortcuts (?), the cross is the way out; from Settings, Back goes back to Settings.
  const back = page === "settings" || (tab === "shortcuts" && page === "shortcuts") ? null : () => go("settings");
  const title = page === "shortcuts" ? tr("Keyboard shortcuts") : page === "account" ? tr("Account") : page === "claude" ? "Claude" : page === "usage" ? tr("Usage") : tr("Settings");
  // Heard on the server, the language needs no setting: the model hears it, and a mix of them.
  const spoken = voice && !(transcribe && canRecord()) && canListen();
  // The margin under a page: rows bring half their height of air, the Claude page ends in words and takes it whole.
  const bottom = page === "claude" || page === "usage" ? "pb-6" : page === "shortcuts" ? "pb-[17px]" : "pb-3";

  return (
    <Modal label={title} onClose={onClose} fill className="flex flex-col overflow-hidden md:max-w-[560px]">
      <SheetHead title={title} onBack={back} backRef={backButton} onClose={onClose} />

      <div
        ref={body}
        key={page}
        className={`min-h-0 flex-initial animate-[fade_var(--duration-base)_var(--ease-out)_both] overflow-y-auto overscroll-contain px-4 md:px-6 ${bottom}`}
      >
        {page === "settings" ? (
          <>
            {/* Who is signed in, and the way out right under it. */}
            <Group label={tr("Account")} hidden className="">
              <Go to="account" onClick={() => go("account")} label={tr("{name}: account", { name: user.name })}>
                <span className="my-1.5 flex-none">
                  <Avatar name={user.name} image={user.image} size={44} />
                </span>
                <span className="-ml-0.5 min-w-0 flex-1">
                  <span dir="auto" className="block truncate text-callout font-semibold text-ink">
                    {user.name}
                  </span>
                  <span className="block truncate text-footnote text-ink-3">{user.email}</span>
                </span>
                <Chevron />
              </Go>
              <Go sep onClick={() => startSignOut(() => signOutAction())}>
                <span className="min-w-0 flex-1 truncate text-body font-medium text-ink">{tr("Sign out")}</span>
              </Go>
            </Group>

            <Group label={tr("General")}>
              <Row title={tr("Appearance")}>
                <SegmentedControl
                  quiet
                  label={tr("Appearance")}
                  value={theme}
                  options={THEMES.map((o) => ({ value: o.value, label: tr(o.label) }))}
                  onChange={(t) => {
                    applyTheme(t);
                    setTheme(t);
                  }}
                  className="min-w-[168px] flex-none"
                />
              </Row>
              <Row title={tr("Language")} sep>
                <Pick
                  label={tr("Language")}
                  value={LANGS.find((l) => l.code === lang)?.name ?? "English"}
                  entries={LANGS.map((l) => ({ label: l.name, checked: l.code === lang, onSelect: () => setLang(l.code) }))}
                />
              </Row>
              {spoken && (
                <Row title={tr("Spoken language")} sep>
                  <Pick
                    label={tr("Spoken language")}
                    value={language ? languageName(language) : tr("Automatic")}
                    entries={[
                      {
                        // What "automatic" means right now: the language worked out from the tasks and the browser.
                        label: tr("Automatic ({language})", { language: languageName(guessLanguage(sample)) }),
                        checked: !language,
                        onSelect: () => {
                          saveLanguageChoice(null);
                          setLanguage(null);
                        },
                      },
                      { separator: true },
                      ...spokenLanguages().map((l) => ({
                        label: l.name,
                        checked: l.tag === language,
                        onSelect: () => {
                          saveLanguageChoice(l.tag);
                          setLanguage(l.tag);
                        },
                      })),
                    ]}
                  />
                </Row>
              )}
              <Row title={tr("Week starts on")} sep>
                <SegmentedControl
                  quiet
                  label={tr("Week starts on")}
                  value={weekStart === 0 ? "sunday" : "monday"}
                  options={[
                    { value: "monday", label: tr("Monday") },
                    { value: "sunday", label: tr("Sunday") },
                  ]}
                  onChange={(v) => onWeekStart(v === "sunday" ? 0 : 1)}
                  className="min-w-[168px] flex-none"
                />
              </Row>
              <Row title={tr("Sounds")} id={`${ids}sounds`} sep>
                <Switch
                  on={sounds}
                  labelledBy={`${ids}sounds`}
                  onChange={(on) => {
                    saveSounds(on);
                    setSounds(on);
                    // Turning them on lets you hear what it is like.
                    if (on) {
                      primeSound();
                      soundTimer();
                    }
                  }}
                />
              </Row>
            </Group>

            <Group label="Claude">
              {/* What the AI has used, where the server offers it: a page of its own, with what's left of today. */}
              {voice && (
                <Go to="usage" onClick={() => go("usage")}>
                  <span className="min-w-0 flex-1 truncate text-body font-medium text-ink">{tr("Usage")}</span>
                  {usage && <span className="flex-none tabular text-body text-ink-3">{tr("{n} left today", { n: num(usage.today.left) })}</span>}
                  <Chevron />
                </Go>
              )}
              <Go to="claude" sep={voice} onClick={() => go("claude")}>
                <span className="min-w-0 flex-1 truncate text-body font-medium text-ink">{tr("Hyperanchor in Claude")}</span>
                {!!connections?.length && <span className="flex-none animate-[fade_var(--duration-base)_var(--ease-out)_both] text-body text-ink-3">{tr("Connected")}</span>}
                <Chevron />
              </Go>
              {/* Only where the server offers the AI (it has the key); turning it on asks first (AiConsent.tsx), and the
                  guesses and the obstacles are listed only once it is allowed. */}
              {voice && (
                <Row title={tr("AI features")} id={`${ids}ai`} sep>
                  <Switch on={ai} labelledBy={`${ids}ai`} onChange={onAi} />
                </Row>
              )}
              {voice && ai && (
                <>
                  <Row title={tr("Guess task sizes")} id={`${ids}sizes`} sep>
                    <Switch
                      on={sizeGuesses}
                      labelledBy={`${ids}sizes`}
                      onChange={(on) => {
                        saveSizeGuesses(on);
                        setSizeGuesses(on);
                      }}
                    />
                  </Row>
                  <Row title={tr("Mark obstacles on the Roadmap")} id={`${ids}obstacles`} sep>
                    <Switch
                      on={obstacles}
                      labelledBy={`${ids}obstacles`}
                      onChange={(on) => {
                        saveObstacles(on);
                        setObstacles(on);
                      }}
                    />
                  </Row>
                  {/* Only where the browser can show them (Speak, beside a recording). */}
                  {canShowWords(transcribe) && (
                    <Row title={tr("Show words as I speak")} id={`${ids}words`} sep>
                      <Switch on={words} labelledBy={`${ids}words`} onChange={onWords} />
                    </Row>
                  )}
                </>
              )}
            </Group>
          </>
        ) : page === "claude" ? (
          <ClaudePage connections={connections} onDisconnected={(id) => setConnections((l) => l?.filter((c) => c.id !== id) ?? null)} />
        ) : page === "usage" ? (
          <UsagePage />
        ) : page === "account" ? (
          <AccountPage user={user} account={account} onRename={onRename} onErase={onErase} />
        ) : (
          <Shortcuts voice={voice} />
        )}
      </div>

      {page === "settings" && (
        <div className="flex h-[68px] flex-none items-center justify-between gap-4 px-4 md:px-6">
          <nav aria-label={tr("Help and legal")} className="flex gap-4 text-footnote">
            {[
              ["/privacy", tr("Privacy")],
              ["/terms", tr("Terms")],
              ["/support", tr("Support")],
            ].map(([href, label]) => (
              <Link key={href} href={href} className="tap relative text-ink-3 no-underline transition-colors duration-(--duration-fast) hover:text-ink">
                {label}
              </Link>
            ))}
          </nav>
          {/* Touch screens have no keys to learn. */}
          <button
            type="button"
            data-to="shortcuts"
            onClick={() => go("shortcuts")}
            className="-mr-3 inline-flex h-8 flex-none items-center gap-2 rounded-full px-3.5 text-footnote text-ink-3 transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink pointer-coarse:hidden"
          >
            {tr("Keyboard shortcuts")}
            <Kbd>?</Kbd>
          </button>
        </div>
      )}
    </Modal>
  );
}

/** A line that opens a page one level down (`to`, so focus can find it again on the way back) or does something. */
function Go({ to, label, sep = false, onClick, children }: { to?: Page; label?: string; sep?: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button type="button" data-to={to} aria-label={label} onClick={onClick} className={goRow(sep)}>
      {children}
    </button>
  );
}

/** A choice among several: the current one in plain words, which opens the list over it. */
function Pick({ label, value, entries }: { label: string; value: string; entries: MenuEntry[] }) {
  const [menu, setMenu] = useState<{ anchor: DOMRect; trigger: HTMLElement } | null>(null);
  return (
    <>
      <button
        type="button"
        aria-haspopup="menu"
        aria-expanded={!!menu}
        aria-label={tr("{label}: {value}. Change", { label, value })}
        onClick={(e) => {
          const trigger = e.currentTarget;
          setMenu((m) => (m ? null : { anchor: trigger.getBoundingClientRect(), trigger }));
        }}
        className={`tap relative -mr-3 inline-flex h-8 max-w-[60%] flex-none items-center gap-1.5 rounded-full pr-2.5 pl-3.5 text-body transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink ${
          menu ? "bg-surface-3 text-ink" : "text-ink-2"
        }`}
      >
        <span className="truncate">{value}</span>
        <ChevronUpDownIcon size={14} className="flex-none text-ink-3" />
      </button>
      {menu && <Menu anchor={menu.anchor} trigger={menu.trigger} align="end" label={label} className="max-h-[min(60vh,420px)] min-w-[200px] overflow-y-auto" entries={entries} onClose={() => setMenu(null)} />}
    </>
  );
}

/**
 * The keyboard shortcuts in two columns: what works anywhere (and the Roadmap's few keys under it, so the columns come
 * out even), and what works in a list, in focus and in Goals.
 */
function Shortcuts({ voice }: { voice: boolean }) {
  const groups = shortcuts(voice);
  return (
    <div className="grid grid-cols-1 items-start gap-x-8 sm:grid-cols-2">
      {[groups.slice(0, 2), groups.slice(2)].map((column, c) => (
        <div key={c}>
          {column.map((g, i) => (
            // Side by side, each column starts at the top; one under the other, the second keeps its distance.
            <Group key={g.title} label={g.title} className={i ? "mt-7" : c ? "mt-7 sm:mt-1" : "mt-1"}>
              {g.items.map(([keys, what], j) => (
                <div key={what} className={`relative flex min-h-[34px] items-center justify-between gap-3 ${j ? SEP : ""}`}>
                  <span className="min-w-0 text-footnote text-ink-2">{what}</span>
                  <span className="flex flex-none gap-1">
                    {keys.split(" ").map((k) => (
                      <Kbd key={k}>{k}</Kbd>
                    ))}
                  </span>
                </div>
              ))}
            </Group>
          ))}
        </div>
      ))}
    </div>
  );
}

/**
 * The account, one level down: who you are at its head; then the name (yours to change), the tasks as a file and signing
 * out; and, apart, what can't be undone: erasing everything and keeping the account, or deleting it with everything in it.
 */
function AccountPage({ user, account, onRename, onErase }: { user: AppUser; account: string; onRename: (name: string) => void; onErase: () => Promise<boolean> }) {
  const [, startSignOut] = useTransition();
  // One question at a time: the row it was asked from makes room for it.
  const [asking, setAsking] = useState<"erase" | "delete" | null>(null);

  const deleteAccount = async () => {
    const res = await fetch("/api/account", { method: "DELETE" }).catch(() => null);
    if (!res?.ok) return false;
    // Nothing of the account stays in this browser either.
    forgetAccount(account);
    await signOutAction();
    return true;
  };

  return (
    <>
      <div className="flex flex-col items-center pt-1 pb-6 text-center">
        <Avatar name={user.name} image={user.image} size={72} />
        <div dir="auto" className="mt-3 max-w-full truncate font-display text-headline font-semibold text-ink">
          {user.name}
        </div>
        <div className="mt-0.5 max-w-full truncate text-footnote text-ink-3">{user.email}</div>
      </div>
      <Group label={tr("Account")} hidden className="">
        <NameRow name={user.name} onRename={onRename} />
        <ExportRow />
        <Go sep onClick={() => startSignOut(() => signOutAction())}>
          <span className="min-w-0 flex-1 truncate text-body font-medium text-ink">{tr("Sign out")}</span>
        </Go>
      </Group>
      <Group label={tr("Erase or delete")} hidden>
        <Danger
          row={tr("Erase all data…")}
          title={tr("Erase all data?")}
          text={tr("Every task, goal and summary is deleted for good. Your account stays, and you stay signed in.")}
          confirm={tr("Erase everything")}
          busy={tr("Erasing…")}
          failed={tr("Couldn’t erase the data. Check the connection and try again.")}
          asking={asking === "erase"}
          onAsk={(on) => setAsking(on ? "erase" : null)}
          run={onErase}
        />
        <Danger
          row={tr("Delete account…")}
          title={tr("Delete your account?")}
          text={tr("Every task is erased right away, here and in the iPhone app, and you’re signed out. This can’t be undone, so export your tasks first if you might want them.")}
          confirm={tr("Delete for good")}
          busy={tr("Deleting…")}
          failed={tr("Couldn’t delete your account. Check your connection and try again.")}
          asking={asking === "delete"}
          onAsk={(on) => setAsking(on ? "delete" : null)}
          run={deleteAccount}
          sep={asking !== "erase"}
        />
        <p className="mt-2 mb-3 text-footnote text-pretty text-ink-3">{tr("Erasing keeps your account. Deleting removes it with everything in it.")}</p>
      </Group>
    </>
  );
}

/**
 * The name shown in the app, yours to change, written right at the end of its line: saved as you leave the field (or press Return), and as the window closes
 * if it's still in it. It shows everywhere at once; if the server can't keep it, the one before comes back and the
 * field says so. An empty field isn't a name: the name comes back.
 */
function NameRow({ name, onRename }: { name: string; onRename: (name: string) => void }) {
  const id = useId();
  const [draft, setDraft] = useState(name);
  const [failed, setFailed] = useState(false);
  const saved = useRef(name);

  async function save(value: string, closing = false) {
    const next = value.replace(/\s+/g, " ").trim();
    if (!next) {
      if (!closing) setDraft(saved.current);
      return;
    }
    if (next === saved.current) return;
    const before = saved.current;
    saved.current = next;
    setFailed(false);
    onRename(next);
    const res = await fetch("/api/account", {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ name: next }),
      keepalive: closing,
    }).catch(() => null);
    if (res?.ok) return;
    saved.current = before;
    onRename(before);
    setFailed(true);
  }

  // Closing the window (or going Back) with the field still being typed in saves it too.
  const last = useRef({ draft, save });
  useEffect(() => {
    last.current = { draft, save };
  });
  useEffect(() => () => void last.current.save(last.current.draft, true), []);

  return (
    <>
      <div className="relative flex min-h-[52px] items-center gap-4 py-1.5 md:min-h-12">
        <label htmlFor={id} className="flex-none text-body font-medium text-ink">
          {tr("Name")}
        </label>
        <input
          id={id}
          type="text"
          autoComplete="name"
          maxLength={NAME_MAX}
          value={draft}
          aria-invalid={failed || undefined}
          onChange={(e) => setDraft(e.target.value)}
          onBlur={() => save(draft)}
          onKeyDown={(e) => {
            if (e.key === "Enter") e.currentTarget.blur();
          }}
          className="-mr-2.5 h-9 min-w-0 flex-1 text-ellipsis rounded-sm bg-transparent px-2.5 text-right text-[16px] text-ink-2 outline-none transition-[box-shadow,background-color,color] duration-(--duration-fast) hover:bg-surface-3 focus:bg-elevated focus:text-ink focus:shadow-[inset_0_0_0_1.5px_var(--ink)] md:h-8 md:text-body"
        />
      </div>
      {failed && (
        <p role="alert" className="pb-2 text-footnote font-medium text-red-ink">
          {tr("Your name wasn’t saved. Check your connection and try again.")}
        </p>
      )}
    </>
  );
}

/** Every task as a CSV file. It's fetched first, so the row can say when the file is saved, or that it didn't come. */
function ExportRow() {
  const [state, setState] = useState<"idle" | "busy" | "done" | "failed">("idle");
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);

  async function download() {
    if (state === "busy") return;
    clearTimeout(timer.current);
    setState("busy");
    const res = await fetch("/api/export").catch(() => null);
    const file = res?.ok ? await res.blob().catch(() => null) : null;
    if (!res || !file) return setState("failed");
    const url = URL.createObjectURL(file);
    const a = Object.assign(document.createElement("a"), {
      href: url,
      download: /filename="([^"]+)"/.exec(res.headers.get("Content-Disposition") ?? "")?.[1] ?? "hyperanchor-tasks.csv",
    });
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 10_000); // once the browser has the file
    setState("done");
    timer.current = setTimeout(() => setState("idle"), 1800);
  }

  const said = state === "busy" ? tr("Downloading…") : state === "done" ? tr("Downloaded") : "";
  return (
    <>
      <Go sep onClick={download}>
        <span className="min-w-0 flex-1 truncate text-body font-medium text-ink">{tr("Export tasks")}</span>
        <span className="flex flex-none items-center gap-2 text-body text-ink-3">
          {said || "CSV"}
          {state === "done" ? <CheckIcon size={12} className="mx-px" /> : <DownloadIcon size={14} />}
        </span>
      </Go>
      <span aria-live="polite" className="sr-only">
        {said}
      </span>
      {state === "failed" && (
        <p role="alert" className="pb-2 text-footnote font-medium text-red-ink">
          {tr("The file didn’t download. Check your connection and try again.")}
        </p>
      )}
    </>
  );
}

/** Something that can't be undone takes a second, deliberate step: the row turns into its question, which says it there if it fails. */
function Danger({
  row,
  title,
  text,
  confirm,
  busy: working,
  failed: problem,
  asking,
  onAsk,
  run,
  sep = false,
}: {
  row: string;
  title: string;
  text: string;
  /** The confirming button, and what it says while it works. */
  confirm: string;
  busy: string;
  failed: string;
  asking: boolean;
  onAsk: (on: boolean) => void;
  /** False: it didn't work. */
  run: () => Promise<boolean>;
  sep?: boolean;
}) {
  const [failed, setFailed] = useState(false);
  const [busy, start] = useTransition();
  const ask = useRef<HTMLButtonElement>(null);
  const cancel = useRef<HTMLButtonElement>(null);
  const answered = useRef(false);
  const titleId = useId();
  // The question takes the focus (on Cancel, the safe answer); Cancel hands it back to the row.
  useEffect(() => {
    if (asking) cancel.current?.focus();
    else if (answered.current) ask.current?.focus();
    answered.current = false;
  }, [asking]);

  if (!asking)
    return (
      <button
        ref={ask}
        type="button"
        onClick={() => {
          setFailed(false);
          onAsk(true);
        }}
        className={goRow(sep)}
      >
        <span className="min-w-0 flex-1 truncate text-body font-medium text-red-ink">{row}</span>
      </button>
    );
  return (
    <div role="group" aria-labelledby={titleId} className="my-2 animate-[fade_var(--duration-fast)_var(--ease-out)_both] rounded-lg bg-red-soft p-4">
      <div id={titleId} className="text-body font-semibold text-red-ink">
        {title}
      </div>
      <p className="mt-1 text-footnote text-pretty text-ink-2">{text}</p>
      {failed && (
        <p role="alert" className="mt-2 text-footnote font-medium text-red-ink">
          {problem}
        </p>
      )}
      <div className="mt-4 flex justify-end gap-2">
        <Button
          ref={cancel}
          onClick={() => {
            answered.current = true;
            onAsk(false);
          }}
          disabled={busy}
        >
          {tr("Cancel")}
        </Button>
        <Button
          variant="danger"
          onClick={() =>
            start(async () => {
              setFailed(false);
              if (!(await run())) setFailed(true);
            })
          }
          disabled={busy}
        >
          {busy ? working : confirm}
        </Button>
      </div>
    </div>
  );
}

type Connection = { id: string; name: string; connectedAt: string; usedAt: string | null };

/** The apps connected through Hyperanchor's connector (Claude, for one): asked when Settings opens and again when the
 *  tab comes back to the front (from adding Hyperanchor in Claude, say). null until the server has answered; an ask that
 *  fails keeps what was there. */
function useConnections() {
  const [list, setList] = useState<Connection[] | null>(null);
  useEffect(() => {
    let live = true;
    const load = () =>
      fetch("/api/connections")
        .then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status)))))
        .then((b: { connections?: Connection[] }) => {
          if (live) setList(Array.isArray(b?.connections) ? b.connections : []);
        })
        .catch(() => {
          if (live) setList((l) => l ?? []);
        });
    const back = () => {
      if (document.visibilityState === "visible") load();
    };
    load();
    document.addEventListener("visibilitychange", back);
    return () => {
      live = false;
      document.removeEventListener("visibilitychange", back);
    };
  }, []);
  return [list, setList] as const;
}

/** Claude's dialog for adding a connector, with Hyperanchor and its address filled in: one press of Add there. */
const addToClaude = (address: string) =>
  `https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=Hyperanchor&connectorUrl=${encodeURIComponent(address)}`;

/**
 * Claude, one level down from Settings, in words only: whether Hyperanchor is connected, with Open Claude (or Add to
 * Claude, Claude's own dialog filled in, and the three steps), things to ask (each opens a new chat with it), the apps
 * connected now (each with Disconnect, which stops it at once), and the address and Claude Code's command to connect
 * by hand.
 */
function ClaudePage({ connections, onDisconnected }: { connections: Connection[] | null; onDisconnected: (id: string) => void }) {
  const [busy, setBusy] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const address = `${window.location.origin}/mcp`;
  const connected = !!connections?.length;
  // "today at 9:12 AM", else the day: "Dec 2".
  const today = ymd(new Date());
  const when = (iso: string) => (ymd(new Date(iso)) === today ? tr("today at {time}", { time: formatTime(new Date(iso)) }) : formatShort(new Date(iso)));

  async function disconnect(id: string) {
    setBusy(id);
    setFailed(false);
    const res = await fetch(`/api/connections/${id}`, { method: "DELETE" }).catch(() => null);
    setBusy(null);
    // Already gone (disconnected elsewhere) counts as done.
    if (!res || (!res.ok && res.status !== 404)) return setFailed(true);
    onDisconnected(id);
  }

  return (
    <>
      <div className="mt-1 flex min-h-16 items-center gap-6 pt-0.5 pb-1.5">
        <div className="min-w-0 flex-1">
          <p className="text-callout font-semibold tracking-[-0.006em] text-ink">{connected ? tr("Hyperanchor is connected") : tr("Use Hyperanchor in Claude")}</p>
          <p className="mt-0.5 text-footnote text-pretty text-ink-3">
            {connected ? tr("Ask Claude to plan your day, add tasks or say what’s left.") : tr("Plan your day and add tasks from any chat.")}
          </p>
        </div>
        <a
          href={connected ? "https://claude.ai/new" : addToClaude(address)}
          target="_blank"
          rel="noopener noreferrer"
          className={`${buttonClass("primary")} flex-none no-underline`}
        >
          {connected ? tr("Open Claude") : tr("Add to Claude")}
          <OpenIcon size={14} />
        </a>
      </div>

      {connections !== null && !connected && (
        <Group label={tr("How to connect")}>
          <ol>
            {[
              [tr("Press Add to Claude"), tr("Claude opens with Hyperanchor filled in. Press Add there.")],
              [tr("Allow access"), tr("Sign in to Hyperanchor if asked, then press Allow.")],
              [tr("Ask Claude"), tr("In any chat, in your own words.")],
            ].map(([what, how], i) => (
              <li key={what} className={`relative flex min-h-[62px] items-start gap-3 py-2.5 ${i ? SEP : ""}`}>
                <span aria-hidden="true" className="w-4 flex-none text-body font-medium text-ink-3 tabular-nums">
                  {i + 1}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block text-body font-medium text-ink">{what}</span>
                  <span className="mt-0.5 block text-footnote text-pretty text-ink-3">{how}</span>
                </span>
              </li>
            ))}
          </ol>
        </Group>
      )}

      <Group label={tr("Try asking")}>
        {[tr("What’s on my plate today?"), tr("Move everything unfinished to tomorrow."), tr("Plan next week around my goals.")].map((q, i) => (
          <a
            key={q}
            href={`https://claude.ai/new?q=${encodeURIComponent(q)}`}
            target="_blank"
            rel="noopener noreferrer"
            aria-label={tr("Ask Claude: {words}", { words: q })}
            className={`group ${goRow(i > 0)}`}
          >
            <span className="min-w-0 flex-1 truncate text-body text-ink-2 transition-colors duration-(--duration-fast) group-hover:text-ink">{tr("“{words}”", { words: q })}</span>
            <OpenIcon size={16} className="-mr-1 flex-none text-ink-3" />
          </a>
        ))}
      </Group>

      {connected && (
        <Group label={tr("Connected apps")}>
          {connections.map((c, i) => (
            <div key={c.id} className={`relative flex min-h-[62px] items-center gap-4 py-2.5 ${i ? SEP : ""}`}>
              <span className="min-w-0 flex-1">
                <span className="block truncate text-body font-medium text-ink">{c.name}</span>
                <span className="mt-0.5 block truncate text-footnote text-ink-3">
                  {c.usedAt ? tr("Last used {when}", { when: when(c.usedAt) }) : tr("Connected {when}", { when: when(c.connectedAt) })}
                </span>
              </span>
              <Button onClick={() => disconnect(c.id)} disabled={busy === c.id} aria-label={tr("Disconnect {app}", { app: c.name })} className="flex-none">
                {busy === c.id ? tr("Disconnecting…") : tr("Disconnect")}
              </Button>
            </div>
          ))}
          {failed && (
            <p role="alert" className="pt-1 pb-2 text-footnote font-medium text-red-ink">
              {tr("Couldn’t disconnect. Check your connection and try again.")}
            </p>
          )}
        </Group>
      )}

      <Group label={tr("Connect by hand")}>
        <CopyRow title={tr("Address")} text={address} label={tr("Copy the address")} />
        <CopyRow title="Claude Code" text={`claude mcp add --transport http hyperanchor ${address}`} label={tr("Copy the command for Claude Code")} sep />
        <p className="mt-1.5 text-footnote text-pretty text-ink-3">
          {tr("In Claude: Customize → Connectors → Add custom connector. In Cursor, VS Code and others, add it as a remote MCP server.")}
        </p>
      </Group>
    </>
  );
}

/** Something to paste elsewhere (an address, a command), on one line with Copy at its end. */
function CopyRow({ title, text, label, sep = false }: { title: string; text: string; label: string; sep?: boolean }) {
  const [copied, setCopied] = useState(false);
  const code = useRef<HTMLElement>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);
  async function copy() {
    try {
      await navigator.clipboard.writeText(text);
      setCopied(true);
      clearTimeout(timer.current);
      timer.current = setTimeout(() => setCopied(false), 1600);
    } catch {
      // Where copying isn't allowed, the text is selected, ready to copy by hand.
      if (code.current) window.getSelection()?.selectAllChildren(code.current);
    }
  }
  return (
    <div className={`relative flex min-h-[52px] items-center gap-4 py-1.5 md:min-h-12 ${sep ? SEP : ""}`}>
      <span className="flex-none text-body font-medium text-ink md:w-[104px]">{title}</span>
      <code ref={code} title={text} className="min-w-0 flex-1 truncate font-mono text-[12.5px] leading-[18px] text-ink-2">
        {text}
      </code>
      <Button size="sm" onClick={copy} aria-label={label} className="flex-none">
        {copied ? tr("Copied") : tr("Copy")}
      </Button>
      <span aria-live="polite" className="sr-only">
        {copied ? tr("Copied") : ""}
      </span>
    </div>
  );
}
