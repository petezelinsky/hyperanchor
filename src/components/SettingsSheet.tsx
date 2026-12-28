"use client";

import Link from "next/link";
import { useEffect, useId, useLayoutEffect, useRef, useState, useTransition } from "react";
import { signOutAction } from "@/app/actions";
import { formatShort, formatTime, ymd, type WeekStart } from "@/lib/dates";
import type { AppUser, Usage } from "@/lib/types";
import { LANGS, num, setLang, tr } from "@/lib/i18n";
import { NAME_MAX } from "@/lib/validate";
import { Avatar } from "./Avatar";
import { forgetAccount } from "./erase";
import { CheckIcon, ChevronUpDownIcon, DownloadIcon, OpenIcon } from "./icons";
import { useLang } from "./lang";
import { Menu, type MenuEntry } from "./Menu";
import { applyTheme, readObstacles, readSizeGuesses, readSounds, readTheme, saveObstacles, saveSizeGuesses, saveSounds, type Theme } from "./prefs";
import { goRow, Group, LINE, Row, SEP, SheetHead, Trail, useHuggingSheet } from "./sheet";
import { THEMES } from "./ThemeSwitch";
import { UsagePage } from "./UsageSheet";
import { Button, buttonClass, Kbd, Modal, SegmentedControl, Swap, Switch, useEscape } from "./ui";
import { canListen, guessLanguage, languageName, readLanguageChoice, saveLanguageChoice, spokenLanguages } from "./voice/dictation";
import { canRecord } from "./voice/recorder";
import { primeSound, soundTimer } from "./voice/sound";
import { canShowWords } from "./voice/VoiceScreen";

type Page = "settings" | "shortcuts" | "account" | "claude" | "usage";

export type SettingsTab = "general" | "shortcuts";

/** The shortcuts, with the modifiers spelled the way this keyboard labels them: keys pressed together make one cap. */
function shortcuts(voice: boolean): { title: string; items: [string, string][] }[] {
  const mac = /Mac|iPhone|iPad/.test(navigator.platform);
  const [mod, alt] = mac ? ["⌘", "⌥"] : ["Ctrl+", "Alt+"];
  return [
    {
      title: tr("Anywhere"),
      items: [
        ["N", tr("New task")],
        ...(voice ? ([["V", tr("Speak your tasks")]] as [string, string][]) : []),
        ["F", tr("Focus: one task at a time")],
        [`/ ${mod}K`, tr("Search all tasks")],
        ["T", tr("Go to today")],
        ["← →", tr("Previous / next")],
        ["D W M", tr("Day, week, month")],
        ["G", tr("Goals")],
        ["R", tr("Roadmap")],
        ["A", tr("Analytics")],
        ["[", tr("Show or hide the sidebar")],
        [`${mod}Z`, tr("Undo the last action")],
        ["?", tr("Keyboard shortcuts")],
        [",", tr("Settings")],
      ],
    },
    {
      // T comes back to where you are, as it does to today everywhere.
      title: tr("On the Roadmap"),
      items: [
        ["+ −", tr("Zoom")],
        ["↑ ↓", tr("From goal to goal")],
        ["↵", tr("Open a goal")],
        ["Esc", tr("Close")],
      ],
    },
    {
      title: tr("In a list"),
      items: [
        ["↑ ↓", tr("Select a task")],
        [`${alt}↑ ${alt}↓`, tr("Move it up or down")],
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
        ["← → ↑ ↓", tr("From card to card")],
        ["↵", tr("Open a goal")],
        ["↓", tr("What was done, in an open goal")],
        ["N", tr("New goal")],
        [`${mod}↵`, tr("Save")],
        ["Esc", tr("Close")],
      ],
    },
    ...(voice ? [{ title: tr("In Analytics"), items: [["]", tr("Show or hide the AI summary")]] as [string, string][] }] : []),
  ];
}

/**
 * Settings: one quiet sheet of plain rows under small names, every change applied at once. General (appearance, the
 * app's language and the one it listens in, the first day of the week, sounds), Claude (Usage and Hyperanchor in Claude,
 * one level down; the AI features, which ask first when turned on (AiConsent.tsx), then the size guesses, the obstacles on the
 * Roadmap and, where the browser can, the words shown while speaking) and the account, one level down too: the name, exporting the
 * tasks or erasing everything, signing out and, last, deleting it. The keyboard shortcuts open from the foot, or with ? from any page. One
 * margin all round: the cross, the arrows and every control end on the line the text keeps to. The sheet hugs its page and
 * moves its edge as the page changes; phones get the whole screen.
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
  // Which way the page came: one level down, or back (neither as the sheet opens: it comes in whole).
  const [turn, setTurn] = useState<"in" | "back" | null>(null);
  const [theme, setTheme] = useState<Theme>(readTheme);
  const [sounds, setSounds] = useState(readSounds);
  const [sizeGuesses, setSizeGuesses] = useState(readSizeGuesses);
  const [obstacles, setObstacles] = useState(readObstacles);
  const [language, setLanguage] = useState(readLanguageChoice);
  const lang = useLang();
  const [connections, setConnections] = useConnections();

  // Each page opens at its top, with focus on Back; Back returns to where the first page was left, focus on the row
  // that opened the page.
  const body = useRef<HTMLDivElement>(null);
  const backButton = useRef<HTMLButtonElement>(null);
  const firstScroll = useRef(0);
  // The page one level down that was open last (none yet as the sheet opens).
  const below = useRef<Page | null>(null);
  const go = (next: Page) => {
    if (page === "settings") firstScroll.current = body.current?.scrollTop ?? 0;
    below.current = next === "settings" ? page : next;
    setTurn(next === "settings" ? "back" : "in");
    setPage(next);
  };
  useLayoutEffect(() => {
    const panel = body.current;
    if (panel) panel.scrollTop = page === "settings" ? firstScroll.current : 0;
    if (!below.current) return;
    if (page === "settings") panel?.parentElement?.querySelector<HTMLElement>(`[data-to="${below.current}"]`)?.focus({ preventScroll: true });
    else backButton.current?.focus({ preventScroll: true });
  }, [page]);
  useHuggingSheet(body, page);

  // The second click of a double click lands on whatever the first one has just put under it (Disconnect, say), or beside
  // a sheet that has become shorter: it does nothing.
  const came = useRef(0);
  useEffect(() => {
    came.current = performance.now();
  }, [page]);
  const here = () => performance.now() - came.current; // how long this page has been on screen, in ms
  const twice = (clicks: number) => (clicks > 1 ? here() < 600 : clicks === 1 && here() < 250);

  // The key drawn beside Keyboard shortcuts opens them from any page (the app's own keys rest while a window is open).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const typing = e.target instanceof Element && e.target.closest("input, textarea");
      // With a list or a question open over the sheet, the keys are theirs.
      if (e.key !== "?" || e.metaKey || e.ctrlKey || e.defaultPrevented || page === "shortcuts" || typing || document.querySelectorAll("[data-floating]").length > 1) return;
      e.preventDefault();
      go("shortcuts");
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  });

  // Opened straight on the shortcuts (?), the cross is the way out; from Settings, Back goes back to Settings.
  const back = page === "settings" || (tab === "shortcuts" && page === "shortcuts") ? null : () => go("settings");
  const title = page === "shortcuts" ? tr("Keyboard shortcuts") : page === "account" ? tr("Account") : page === "claude" ? "Claude" : page === "usage" ? tr("Usage") : tr("Settings");
  // Heard on the server, the language needs no setting: the model hears it, and a mix of them.
  const spoken = voice && !(transcribe && canRecord()) && canListen();
  // The margin under a page: rows bring half their height of air, the Claude page ends in words and takes it whole.
  const bottom = page === "claude" || page === "usage" ? "pb-6" : page === "shortcuts" ? "pb-[18px]" : "pb-3";
  // The two-way choices are as wide as each other, in every language.
  const choices = [...THEMES.map((o) => tr(o.label)), tr("Monday"), tr("Sunday")];

  return (
    <Modal
      label={title}
      onClose={(e) => {
        if (e?.type !== "pointerdown" || here() > 500) onClose();
      }}
      fill
      // A line is 48px tall on computers. This page is 13 times that (its 11 lines and the two gaps between the groups, 20px
      // less each) and 172px more: in a window a little too low for it, between margins of 16px, the lines give up to 4px
      // each, and it still fits without scrolling.
      className="flex flex-col overflow-hidden md:max-w-[560px] md:[--row:clamp(2.75rem,(100vh-204px)/13,3rem)]"
    >
      <SheetHead title={title} onBack={back} backRef={backButton} onClose={onClose} />

      <div
        ref={body}
        key={page}
        onClickCapture={(e) => {
          if (!twice(e.detail)) return;
          e.preventDefault();
          e.stopPropagation();
        }}
        className={`min-h-0 flex-initial overflow-y-auto overscroll-contain px-4 md:px-6 ${bottom} ${
          turn === "in" ? "animate-[step-in_var(--duration-base)_var(--ease-out)]" : turn === "back" ? "animate-[step-back_var(--duration-base)_var(--ease-out)]" : ""
        }`}
      >
        <div className="flow-root">
          {page === "settings" ? (
            <>
              <Group label={tr("General")} className="mt-1">
                <Row title={tr("Appearance")} stacks>
                  <SegmentedControl
                    quiet
                    alike={choices}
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
                <PickRow
                  title={tr("Language")}
                  value={LANGS.find((l) => l.code === lang)?.name ?? "English"}
                  entries={LANGS.map((l) => ({ label: l.name, checked: l.code === lang, onSelect: () => setLang(l.code) }))}
                />
                {spoken && (
                  <PickRow
                    title={tr("Spoken language")}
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
                )}
                <Row title={tr("Week starts on")} sep stacks>
                  <SegmentedControl
                    quiet
                    alike={choices}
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
                <SwitchRow
                  title={tr("Sounds")}
                  on={sounds}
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
                {/* Those the plan itself shows, and, once AI is allowed, those Claude sees. */}
                <SwitchRow
                  title={tr("Mark obstacles on the Roadmap")}
                  on={obstacles}
                  onChange={(on) => {
                    saveObstacles(on);
                    setObstacles(on);
                  }}
                />
              </Group>

              <Group label="Claude">
                {/* What the AI has used, where the server offers it: a page of its own, with what's left of today. */}
                {voice && (
                  <Go to="usage" onClick={() => go("usage")}>
                    <span className="flex-[1_0_auto] text-body font-medium text-ink">{tr("Usage")}</span>
                    <Trail>{usage && <span className="truncate tabular">{tr("{n} left today", { n: num(usage.today.left) })}</span>}</Trail>
                  </Go>
                )}
                <Go to="claude" sep={voice} onClick={() => go("claude")}>
                  <span className="flex-[1_0_auto] text-body font-medium text-ink">{tr("Hyperanchor in Claude")}</span>
                  {/* In Claude itself: another app that uses the connector (Claude Code) is listed on the page. */}
                  <Trail>{connections?.some((c) => c.claude) && <span className="animate-[fade_var(--duration-base)_var(--ease-out)_both] truncate">{tr("Connected")}</span>}</Trail>
                </Go>
                {/* Only where the server offers the AI (it has the key); turning it on asks first (AiConsent.tsx), and the
                    guesses are listed only once it is allowed. */}
                {voice && <SwitchRow title={tr("AI features")} on={ai} onChange={onAi} />}
                {voice && ai && (
                  <>
                    <SwitchRow
                      title={tr("Guess task sizes")}
                      on={sizeGuesses}
                      onChange={(on) => {
                        saveSizeGuesses(on);
                        setSizeGuesses(on);
                      }}
                    />
                    {/* Only where the browser can show them (Speak, beside a recording). */}
                    {canShowWords(transcribe) && <SwitchRow title={tr("Show words as I speak")} on={words} onChange={onWords} />}
                  </>
                )}
              </Group>

              <Group label={tr("Account")}>
                <Go to="account" onClick={() => go("account")} label={tr("{name}: account", { name: user.name })}>
                  <span className="-mr-1 flex-none">
                    <Avatar name={user.name} image={user.image} size={28} />
                  </span>
                  {/* Phones: the email under the name; computers: at the end of the line. */}
                  <span className="min-w-[40%] flex-1">
                    <span className="block truncate text-body font-medium text-ink">{user.name}</span>
                    <span className="block truncate text-footnote text-ink-3 md:hidden">{user.email}</span>
                  </span>
                  <Trail>
                    <span className="hidden truncate md:block">{user.email}</span>
                  </Trail>
                </Go>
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
            className="-mr-3 inline-flex h-8 flex-none items-center gap-2 rounded-full px-3.5 text-footnote text-ink-3 transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line pointer-coarse:hidden"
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

/** A line (never the first of its group) with a switch: its name works the switch too. */
function SwitchRow({ title, on, onChange }: { title: string; on: boolean; onChange: (on: boolean) => void }) {
  const id = useId();
  return (
    <Row title={title} control={id} sep>
      <Switch id={id} labelledBy={`${id}-name`} on={on} onChange={onChange} />
    </Row>
  );
}

/** A line with a choice among several: the current one in plain words, which opens the list over it, as its name does. */
function PickRow({ title, value, entries }: { title: string; value: string; entries: MenuEntry[] }) {
  const id = useId();
  const [menu, setMenu] = useState<{ anchor: DOMRect; trigger: HTMLElement } | null>(null);
  return (
    <Row title={title} control={id} sep>
      <button
        id={id}
        type="button"
        aria-haspopup="menu"
        aria-expanded={!!menu}
        aria-label={tr("{label}: {value}. Change", { label: title, value })}
        onClick={(e) => {
          const trigger = e.currentTarget;
          setMenu((m) => (m ? null : { anchor: trigger.getBoundingClientRect(), trigger }));
        }}
        className={`tap relative -mr-3 inline-flex h-8 max-w-[60%] flex-none items-center gap-1.5 rounded-full pr-2.5 pl-3.5 text-body transition-colors duration-(--duration-fast) hover:bg-surface-3 hover:text-ink active:bg-line ${
          menu ? "bg-surface-3 text-ink" : "text-ink-2"
        }`}
      >
        <span className="truncate">{value}</span>
        <ChevronUpDownIcon size={14} className="flex-none text-ink-3" />
      </button>
      {menu && <Menu anchor={menu.anchor} trigger={menu.trigger} align="end" label={title} className="max-h-[min(60vh,420px)]! min-w-[200px]" entries={entries} onClose={() => setMenu(null)} />}
    </Row>
  );
}

/**
 * The keyboard shortcuts in two columns: what works anywhere (and the Roadmap's few keys under it, so the columns come
 * out even), and what works in a list, in focus, in Goals and in Analytics. The lines are 16px lower than the other
 * pages', so this one is never taller than the first.
 */
function Shortcuts({ voice }: { voice: boolean }) {
  const groups = shortcuts(voice);
  return (
    <div className="grid grid-cols-1 items-start gap-x-8 sm:grid-cols-2">
      {[groups.slice(0, 2), groups.slice(2)].map((column, c) => (
        <div key={c}>
          {column.map((g, i) => (
            // Side by side, each column starts at the top; one under the other, the second keeps its distance.
            <Group key={g.title} label={g.title} className={i ? "mt-6" : c ? "mt-6 sm:mt-1" : "mt-1"}>
              {g.items.map(([keys, what], j) => (
                <div key={what} className={`relative flex min-h-8 items-center justify-between gap-3 py-1 md:min-h-[calc(var(--row)-1rem)] ${j ? SEP : ""}`}>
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
 * The account, one level down: the name (yours to change) and the email; the tasks as a file, and erasing everything while
 * the account stays; signing out and, last, deleting the account with everything in it.
 */
function AccountPage({ user, account, onRename, onErase }: { user: AppUser; account: string; onRename: (name: string) => void; onErase: () => Promise<boolean> }) {
  const [, startSignOut] = useTransition();
  // One question at a time: asked from another row, the one that was open closes.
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
      <Group label={tr("Profile")} className="mt-1">
        <NameRow name={user.name} onRename={onRename} />
        <Row title={tr("Email")} sep>
          <span className="max-w-[65%] min-w-0 truncate text-body text-ink-3">{user.email}</span>
        </Row>
      </Group>
      <Group label={tr("Your data")}>
        <ExportRow />
        <Danger
          row={tr("Erase all data…")}
          title={tr("Erase all data?")}
          text={tr("Every task, goal and summary is deleted for good. Your account stays, and you stay signed in.")}
          confirm={tr("Erase everything")}
          working={tr("Erasing…")}
          problem={tr("Couldn’t erase the data. Check the connection and try again.")}
          asking={asking === "erase"}
          onAsk={(on) => setAsking(on ? "erase" : null)}
          run={onErase}
        />
      </Group>
      <Group label={tr("Sign out or delete the account")} hidden className="mt-3.5">
        <Go onClick={() => startSignOut(() => signOutAction())}>
          <span className="min-w-0 flex-1 truncate text-body font-medium text-ink">{tr("Sign out")}</span>
        </Go>
        <Danger
          row={tr("Delete account…")}
          title={tr("Delete your account?")}
          text={tr("Every task is erased right away, here and in the iPhone app, and you’re signed out. This can’t be undone, so export your tasks first if you might want them.")}
          confirm={tr("Delete for good")}
          working={tr("Deleting…")}
          problem={tr("Couldn’t delete your account. Check your connection and try again.")}
          asking={asking === "delete"}
          onAsk={(on) => setAsking(on ? "delete" : null)}
          run={deleteAccount}
        />
      </Group>
    </>
  );
}

/**
 * The name shown in the app, yours to change: saved as you leave the field (or press Return), and as the window closes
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
      <div className={`relative flex ${LINE} items-center gap-4 py-1.5`}>
        <label htmlFor={id} className="min-w-0 flex-1 text-body font-medium text-ink">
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
          className="h-8 w-[240px] max-w-[65%] min-w-0 flex-none rounded-sm bg-surface-2 px-2.5 text-[16px] text-ink shadow-[inset_0_0_0_1px_var(--line-2)] outline-none transition-[box-shadow,background-color] duration-(--duration-fast) hover:shadow-[inset_0_0_0_1px_var(--ink-4)] focus:bg-elevated focus:shadow-[inset_0_0_0_1.5px_var(--ink)] md:text-body"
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

/**
 * Every task as a CSV file. It's fetched first, so the row can say when the file is saved, or that it didn't come. One
 * button all along (it keeps the keyboard's place), as wide as the longer of its words.
 */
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

  return (
    <>
      <Row title={tr("Export tasks")}>
        <Button onClick={download} aria-disabled={state === "busy" || undefined} className="flex-none aria-disabled:opacity-40">
          <Swap
            on={state === "done"}
            was={
              <>
                <DownloadIcon size={14} className="text-ink-2" />
                {tr("Download CSV")}
              </>
            }
            now={
              <>
                <CheckIcon size={12} className="text-ink-2" />
                {tr("Downloaded")}
              </>
            }
          />
        </Button>
        <span aria-live="polite" className="sr-only">
          {state === "done" ? tr("Downloaded") : ""}
        </span>
      </Row>
      {state === "failed" && (
        <p role="alert" className="pb-2 text-footnote font-medium text-red-ink">
          {tr("The file didn’t download. Check your connection and try again.")}
        </p>
      )}
    </>
  );
}

/**
 * Something that can't be undone takes a second, deliberate step: the row (never the first of its group) turns into its
 * question, Escape or Cancel takes it back, and if it fails the question says so.
 */
function Danger({
  row,
  title,
  text,
  confirm,
  working,
  problem,
  asking,
  onAsk,
  run,
}: {
  row: string;
  title: string;
  text: string;
  /** The confirming button, what it says while it works, and what the question says if it failed. */
  confirm: string;
  working: string;
  problem: string;
  asking: boolean;
  onAsk: (on: boolean) => void;
  /** False: it didn't work. */
  run: () => Promise<boolean>;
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
  const leaveIt = () => {
    if (busy) return;
    answered.current = true;
    onAsk(false);
  };
  useEscape(leaveIt, asking);

  if (!asking)
    return (
      <button
        ref={ask}
        type="button"
        onClick={() => {
          setFailed(false);
          onAsk(true);
        }}
        className={goRow(true)}
      >
        <span className="min-w-0 flex-1 truncate text-body font-medium text-red-ink">{row}</span>
      </button>
    );
  return (
    <div role="group" aria-labelledby={titleId} className="mt-2 mb-3 animate-[fade_var(--duration-fast)_var(--ease-out)_both] rounded-lg bg-red-soft p-4">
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
        <Button ref={cancel} onClick={leaveIt} disabled={busy}>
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

/** An app connected through the connector; `claude`: it is Claude itself, and not Claude Code, Cursor or another. */
type Connection = { id: string; name: string; claude: boolean; connectedAt: string; usedAt: string | null };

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
 * Claude, one level down from Settings, in words only: whether Hyperanchor is in Claude, with Open Claude (or Add to
 * Claude, Claude's own dialog filled in, and the three steps while nothing is connected), things to ask (each opens a new
 * chat with it once Claude is connected), the apps connected now (each with Disconnect, which stops it at once), and the
 * address and Claude Code's command to connect by hand, each with what to do with it.
 */
function ClaudePage({ connections, onDisconnected }: { connections: Connection[] | null; onDisconnected: (id: string) => void }) {
  const [busy, setBusy] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const [news, setNews] = useState("");
  const top = useRef<HTMLDivElement>(null);
  const apps = useRef<HTMLElement>(null);
  const address = `${window.location.origin}/mcp`;
  const connected = !!connections?.length;
  const inClaude = !!connections?.some((c) => c.claude);
  // "today at 9:12 AM", else the day: "Dec 2".
  const today = ymd(new Date());
  const when = (iso: string) => (ymd(new Date(iso)) === today ? tr("today at {time}", { time: formatTime(new Date(iso)) }) : formatShort(new Date(iso)));
  const status = (c: Connection) =>
    Date.now() - Date.parse(c.connectedAt) < 120_000 ? tr("Connected just now") : c.usedAt ? tr("Last used {when}", { when: when(c.usedAt) }) : tr("Connected {when}", { when: when(c.connectedAt) });

  // An app that goes and Claude that comes (added in a tab of its own) are said, not only shown. The button that was
  // pressed is gone with its app: the keyboard stays with the apps that are left, or with the sheet.
  const last = useRef(connections);
  useEffect(() => {
    const before = last.current;
    last.current = connections;
    if (!before || !connections) return;
    const gone = before.find((c) => !connections.some((x) => x.id === c.id));
    if (connections.some((c) => c.claude) && !before.some((c) => c.claude)) setNews(tr("Claude connected"));
    else if (gone) setNews(tr("{app} disconnected", { app: gone.name }));
    if (gone && document.activeElement === document.body) (apps.current ?? top.current?.closest<HTMLElement>('[role="dialog"]'))?.focus({ preventScroll: true });
  }, [connections]);
  useEffect(() => {
    if (!news) return;
    const timer = setTimeout(() => setNews(""), 2000);
    return () => clearTimeout(timer);
  }, [news]);

  async function disconnect(id: string) {
    if (busy) return;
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
      {/* Phones: the button under the words, as wide as the page. */}
      <div ref={top} className="mt-1 flex min-h-16 flex-col justify-center gap-3.5 pt-0.5 pb-1.5 md:flex-row md:items-center md:gap-6">
        <div className="min-w-0 flex-1">
          <p className="text-callout font-semibold tracking-[-0.006em] text-pretty text-ink">{inClaude ? tr("Hyperanchor is connected to Claude") : tr("Use Hyperanchor in Claude")}</p>
          <p className="mt-0.5 text-footnote text-pretty text-ink-3">
            {inClaude ? tr("Ask Claude to plan your day, add tasks or say what’s left.") : tr("Plan your day and add tasks from a chat.")}
          </p>
        </div>
        <a
          href={inClaude ? "https://claude.ai/new" : addToClaude(address)}
          target="_blank"
          rel="noopener noreferrer"
          className={`${buttonClass(inClaude ? "secondary" : "primary")} flex-none no-underline max-md:h-11 max-md:text-callout`}
        >
          {inClaude ? tr("Open Claude") : tr("Add to Claude")}
          <OpenIcon size={14} className={inClaude ? "text-ink-2" : undefined} />
        </a>
      </div>
      <p aria-live="polite" className="sr-only">
        {news}
      </p>

      {connections !== null && !connected && (
        <Group label={tr("How to connect")}>
          <ol>
            {[
              [tr("Press Add to Claude"), tr("Claude opens with Hyperanchor filled in. Press Add there.")],
              [tr("Allow access"), tr("Sign in to Hyperanchor if asked, then press Allow.")],
              [tr("Ask Claude"), tr("In any chat, in your own words.")],
            ].map(([what, how], i) => (
              <li key={what} className={`relative flex min-h-14 items-start gap-3 py-2 ${i ? SEP : ""}`}>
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

      {/* Things to say: each opens a new chat with it, once Claude can do it. */}
      <Group label={tr("Try asking")}>
        {[tr("What’s on my plate today?"), tr("Move everything unfinished to tomorrow."), tr("Plan next week around my goals.")].map((q, i) =>
          inClaude ? (
            <a
              key={q}
              href={`https://claude.ai/new?q=${encodeURIComponent(q)}`}
              target="_blank"
              rel="noopener noreferrer"
              aria-label={tr("Ask Claude: {words}", { words: q })}
              className={goRow(i > 0)}
            >
              <span className="min-w-0 flex-1 text-body text-pretty text-ink-2 transition-colors duration-(--duration-fast) group-hover:text-ink">{tr("“{words}”", { words: q })}</span>
              <OpenIcon size={16} className="-mr-1 flex-none text-ink-3" />
            </a>
          ) : (
            <p key={q} className={`relative flex ${LINE} items-center py-1.5 text-body text-pretty text-ink-2 ${i ? SEP : ""}`}>
              {tr("“{words}”", { words: q })}
            </p>
          ),
        )}
      </Group>

      {connected && (
        <Group ref={apps} label={tr("Connected apps")}>
          {connections.map((c, i) => (
            <div key={c.id} className={`relative flex min-h-[62px] items-center gap-4 py-2.5 ${i ? SEP : ""}`}>
              <span className="min-w-0 flex-1">
                <span className="block truncate text-body font-medium text-ink">{c.name}</span>
                <span className="mt-0.5 block text-footnote text-pretty text-ink-3">{status(c)}</span>
              </span>
              <Button onClick={() => disconnect(c.id)} aria-disabled={busy === c.id || undefined} aria-label={tr("Disconnect {app}", { app: c.name })} className="flex-none aria-disabled:opacity-40">
                {tr("Disconnect")}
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
        <CopyRow title={tr("Address")} text={address} label={tr("Copy the address")}>
          {/* (an arrow stays with the word before it) */}
          <span className="block">{tr("Paste it in Claude: Customize → Connectors → Add → Add custom connector.").replaceAll(" →", "\u00a0→")}</span>
          <span className="block max-md:hidden">{tr("In Cursor, VS Code and others, add it as a remote MCP server.")}</span>
        </CopyRow>
        {/* A phone has neither a terminal nor those apps: the address alone is there, as in the iPhone app. */}
        <CopyRow title="Claude Code" text={`claude mcp add --transport http hyperanchor ${address}`} label={tr("Copy the command for Claude Code")} className={`relative mt-3 max-md:hidden ${SEP}`}>
          {tr("Run this in a terminal. Then type /mcp in Claude Code and sign in.")}
        </CopyRow>
      </Group>
    </>
  );
}

/**
 * Something to paste elsewhere (an address, a command) with Copy at its end, and under it what to do with it. It is shown
 * whole, on as many lines as it takes: what goes into a terminal should be readable first.
 */
function CopyRow({ title, text, label, className, children }: { title: string; text: string; label: string; className?: string; children: React.ReactNode }) {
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
    <div className={className}>
      <div className={`flex ${LINE} items-center gap-3 py-1.5`}>
        <span className="flex-none text-body font-medium text-ink max-md:sr-only md:w-[88px]">{title}</span>
        <code ref={code} className="min-w-0 flex-1 font-mono text-caption leading-[18px] wrap-anywhere text-ink-2">
          {text}
        </code>
        <Button onClick={copy} aria-label={label} className="flex-none">
          <Swap on={copied} was={tr("Copy")} now={tr("Copied")} />
        </Button>
        <span aria-live="polite" className="sr-only">
          {copied ? tr("Copied") : ""}
        </span>
      </div>
      <p className="-mt-0.5 text-footnote text-pretty text-ink-3">{children}</p>
    </div>
  );
}
