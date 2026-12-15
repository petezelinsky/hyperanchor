"use client";

import Link from "next/link";
import { useEffect, useLayoutEffect, useRef, useState, useTransition } from "react";
import { signOutAction } from "@/app/actions";
import { formatStamp, ymd, type WeekStart } from "@/lib/dates";
import type { AppUser } from "@/lib/types";
import { LANGS, setLang, tr } from "@/lib/i18n";
import { Avatar } from "./Avatar";
import { ArrowLeftIcon, CheckIcon, ChevronDown, ChevronRight, DownloadIcon, OpenIcon, SparkIcon, XIcon } from "./icons";
import { useLang } from "./lang";
import { applyTheme, readObstacles, readSizeGuesses, readSounds, readTheme, saveObstacles, saveSizeGuesses, saveSounds, type Theme } from "./prefs";
import { THEMES } from "./ThemeSwitch";
import { Button, buttonClass, IconButton, Kbd, Menu, Modal, SegmentedControl, type MenuEntry } from "./ui";
import { canListen, guessLanguage, languageName, readLanguageChoice, saveLanguageChoice, spokenLanguages } from "./voice/dictation";
import { canRecord } from "./voice/recorder";
import { primeSound, soundTimer } from "./voice/sound";

type Page = "settings" | "shortcuts" | "account" | "claude";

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
 * Settings: a window. Sections are named, not painted: General (appearance, the first day of the week, sounds, the
 * keyboard shortcuts on computers; the order of tasks is on the task pages themselves), Voice (the spoken language: worked out by itself unless one is
 * named here), your data, Connections (Claude: how to connect it, one level down) and the account, which opens one
 * level down too (where deleting it lives, at the very end). Signing out is in the account's panel, not here. Every
 * change applies at once.
 */
export function SettingsSheet({
  tab,
  user,
  weekStart,
  onWeekStart,
  voice,
  transcribe,
  sample,
  onClose,
}: {
  tab: SettingsTab;
  user: AppUser;
  weekStart: WeekStart;
  onWeekStart: (w: WeekStart) => void;
  /** Whether the Speak screen is offered (its settings and its shortcut are listed only then). */
  voice: boolean;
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
  const guessed = languageName(guessLanguage(sample));
  // Each page opens at its top; Back returns to where the first page was left. (The window itself scrolls, so a page
  // would otherwise open as far down as the first one was: past its own heading.)
  const head = useRef<HTMLDivElement>(null);
  const firstScroll = useRef(0);
  const go = (next: Page) => {
    const panel = head.current?.parentElement;
    if (page === "settings" && panel) firstScroll.current = panel.scrollTop;
    setPage(next);
  };
  useLayoutEffect(() => {
    const panel = head.current?.parentElement;
    if (panel) panel.scrollTop = page === "settings" ? firstScroll.current : 0;
  }, [page]);
  // Opened straight on the shortcuts (?), Back closes; from Settings, it goes back to Settings.
  const back = tab === "shortcuts" && page === "shortcuts" ? null : () => go("settings");
  const title = page === "shortcuts" ? tr("Keyboard shortcuts") : page === "account" ? tr("Account") : page === "claude" ? "Claude" : tr("Settings");

  return (
    <Modal label={title} onClose={onClose} top sheet className="flex max-w-[560px] flex-col">
      <div ref={head} className="flex h-[60px] flex-none items-center gap-2.5 border-b border-line px-4 md:px-6">
        {page !== "settings" && back && (
          <IconButton label={tr("Back")} onClick={back} className="-ml-1.5 shadow-[inset_0_0_0_1px_var(--line-2)]">
            <ArrowLeftIcon size={15} />
          </IconButton>
        )}
        <h2 className="min-w-0 flex-1 truncate text-headline font-semibold">{title}</h2>
        <IconButton label={tr("Close")} onClick={onClose} className="-mr-1.5 shadow-[inset_0_0_0_1px_var(--line-2)]">
          <XIcon size={14} />
        </IconButton>
      </div>

      {page === "settings" ? (
        <>
          <div className="pb-2">
            <Band>{tr("General")}</Band>
            <Row title={tr("Appearance")}>
              <SegmentedControl
                label={tr("Appearance")}
                value={theme}
                options={THEMES.map((o) => ({ ...o, label: tr(o.label) }))}
                onChange={(t) => {
                  applyTheme(t);
                  setTheme(t);
                }}
                className="min-w-[176px]"
              />
            </Row>
            <Row title={tr("Language")} hint={tr("The app, its dates and new AI summaries.")}>
              <Pick
                label={tr("Language")}
                value={LANGS.find((l) => l.code === lang)?.name ?? "English"}
                entries={LANGS.map((l) => ({ label: l.name, checked: l.code === lang, onSelect: () => setLang(l.code) }))}
              />
            </Row>
            <Row title={tr("Week starts on")} hint={tr("In Week, Month and Analytics.")}>
              <SegmentedControl
                label={tr("Week starts on")}
                value={weekStart === 0 ? "sunday" : "monday"}
                options={[
                  { value: "monday", label: tr("Monday") },
                  { value: "sunday", label: tr("Sunday") },
                ]}
                onChange={(v) => onWeekStart(v === "sunday" ? 0 : 1)}
                className="min-w-[176px]"
              />
            </Row>
            {/* Only where Claude can guess: the server has a key. */}
            {voice && (
              <Row title={tr("Size guesses")} hint={tr("Claude guesses how big tasks are from their titles. Your pick always wins.")}>
                <SegmentedControl
                  label={tr("Size guesses")}
                  value={sizeGuesses ? "on" : "off"}
                  options={[
                    { value: "on", label: tr("On") },
                    { value: "off", label: tr("Off") },
                  ]}
                  onChange={(v) => {
                    saveSizeGuesses(v === "on");
                    setSizeGuesses(v === "on");
                  }}
                  className="min-w-[176px]"
                />
              </Row>
            )}
            {voice && (
              <Row title={tr("Obstacles")} hint={tr("Claude looks ahead at your goals and marks on the Roadmap where they may get hard.")}>
                <SegmentedControl
                  label={tr("Obstacles")}
                  value={obstacles ? "on" : "off"}
                  options={[
                    { value: "on", label: tr("On") },
                    { value: "off", label: tr("Off") },
                  ]}
                  onChange={(v) => {
                    saveObstacles(v === "on");
                    setObstacles(v === "on");
                  }}
                  className="min-w-[176px]"
                />
              </Row>
            )}
            <Row title={tr("Sounds")} hint={tr("A soft chime when the focus timer is up.")} last>
              <SegmentedControl
                label={tr("Sounds")}
                value={sounds ? "on" : "off"}
                options={[
                  { value: "on", label: tr("On") },
                  { value: "off", label: tr("Off") },
                ]}
                onChange={(v) => {
                  saveSounds(v === "on");
                  setSounds(v === "on");
                  // Turning them on lets you hear what it is like.
                  if (v === "on") {
                    primeSound();
                    soundTimer();
                  }
                }}
                className="min-w-[176px]"
              />
            </Row>
            <div className="pointer-coarse:hidden">
              <Go title={tr("Keyboard shortcuts")} onClick={() => go("shortcuts")} top />
            </div>

            {/* Heard on the server, the language needs no setting: the model hears it, and a mix of them. */}
            {voice && !(transcribe && canRecord()) && canListen() && (
              <>
                <Band>{tr("Voice")}</Band>
                <Row
                  title={tr("Spoken language")}
                  hint={language ? tr("Always listens in this language.") : tr("Worked out from your tasks and your browser: {language} right now.", { language: guessed })}
                  last
                >
                  <Pick
                    label={tr("Spoken language")}
                    value={language ? languageName(language) : tr("Automatic")}
                    entries={[
                      {
                        label: tr("Automatic"),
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
              </>
            )}

            <Band>{tr("Your data")}</Band>
            <Row title={tr("Export tasks")} hint={tr("Every task, as a CSV file.")} last>
              <a href="/api/export" download className={`${buttonClass()} no-underline`}>
                <DownloadIcon size={14} />
                {tr("Download")}
              </a>
            </Row>

            <Band>{tr("Connections")}</Band>
            <Go
              title="Claude"
              hint={tr("Plan your day and add tasks from a chat.")}
              lead={<ClaudeTile />}
              trail={connections?.length ? tr("Connected") : undefined}
              onClick={() => go("claude")}
              last
            />

            <Band>{tr("Account")}</Band>
            <Go
              title={user.name}
              hint={user.email}
              lead={<Avatar name={user.name} image={user.image} size={36} />}
              onClick={() => go("account")}
              last
            />
          </div>
          <div className="flex flex-none items-center justify-between gap-3 border-t border-line px-4 py-3 md:px-6">
            <nav aria-label={tr("Help and legal")} className="flex gap-3.5 text-caption">
              {[
                ["/privacy", tr("Privacy")],
                ["/terms", tr("Terms")],
                ["/support", tr("Support")],
              ].map(([href, label]) => (
                <Link key={href} href={href} className="tap relative text-ink-3 no-underline hover:text-ink">
                  {label}
                </Link>
              ))}
            </nav>
          </div>
        </>
      ) : page === "claude" ? (
        <ClaudePage connections={connections} onDisconnected={(id) => setConnections((l) => l?.filter((c) => c.id !== id) ?? null)} />
      ) : page === "account" ? (
        <div className="pb-2">
          <div className="h-1.5" />
          <Row title={tr("Name")}>
            <span className="min-w-0 truncate text-body text-ink-3">{user.name}</span>
          </Row>
          <Row title={tr("Email")} last>
            <span className="min-w-0 truncate text-body text-ink-3">{user.email}</span>
          </Row>
          <p className="px-4 pt-1 pb-2 text-caption text-ink-3 md:px-6">{tr("Appearance and the first day of the week are saved on this device.")}</p>
          <Band>{tr("Delete account")}</Band>
          <DeleteAccount />
        </div>
      ) : (
        <div className="grid grid-cols-1 gap-x-8 gap-y-5 px-4 pt-4 pb-6 sm:grid-cols-2 md:px-6">
          {shortcuts(voice).map((g) => (
            <div key={g.title}>
              <div className="mb-1 text-caption-2 font-semibold tracking-[0.06em] text-ink-3 uppercase">{g.title}</div>
              {g.items.map(([keys, what]) => (
                <div key={what} className="flex h-9 items-center justify-between gap-4 border-b border-line text-footnote last:border-0">
                  <span className="text-ink-2">{what}</span>
                  <span className="flex gap-1">
                    {keys.split(" ").map((k) => (
                      <Kbd key={k}>{k}</Kbd>
                    ))}
                  </span>
                </div>
              ))}
            </div>
          ))}
        </div>
      )}
    </Modal>
  );
}

/** A choice among several: a button with the current one, which opens the list. */
function Pick({ label, value, entries }: { label: string; value: string; entries: MenuEntry[] }) {
  const [menu, setMenu] = useState<{ anchor: DOMRect; trigger: HTMLElement } | null>(null);
  return (
    <>
      <Button
        aria-haspopup="menu"
        aria-expanded={!!menu}
        aria-label={tr("{label}: {value}. Change", { label, value })}
        onClick={(e) => {
          const trigger = e.currentTarget;
          setMenu((m) => (m ? null : { anchor: trigger.getBoundingClientRect(), trigger }));
        }}
        className="min-w-[176px] flex-none justify-between gap-2 pr-2 pl-3"
      >
        <span className="truncate">{value}</span>
        <ChevronDown size={12} className="flex-none text-ink-3" />
      </Button>
      {menu && <Menu anchor={menu.anchor} trigger={menu.trigger} align="end" label={label} className="max-h-[min(60vh,420px)] min-w-[176px] overflow-y-auto" entries={entries} onClose={() => setMenu(null)} />}
    </>
  );
}

/** A section's name: small capitals, no color. */
function Band({ children }: { children: React.ReactNode }) {
  return <div className="px-4 pt-5 pb-1.5 text-caption-2 font-semibold tracking-[0.06em] text-ink-3 uppercase md:px-6">{children}</div>;
}

/** A line that opens a page one level down; `trail` is a word of state before the chevron ("Connected"). */
function Go({
  title,
  hint,
  lead,
  trail,
  onClick,
  top = false,
  last = false,
}: {
  title: string;
  hint?: string;
  lead?: React.ReactNode;
  trail?: string;
  onClick: () => void;
  top?: boolean;
  last?: boolean;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`group flex w-full items-center justify-between gap-4 px-4 py-2 text-left transition-colors duration-(--duration-fast) hover:bg-surface-2 md:px-6 ${hint ? "min-h-16" : "min-h-[52px]"} ${top ? "border-t border-line" : ""} ${last ? "" : "border-b border-line"}`}
    >
      <span className="flex min-w-0 items-center gap-3">
        {lead}
        <span className="min-w-0">
          <span className="block truncate text-body font-medium text-ink">{title}</span>
          {hint && <span className="block truncate text-caption text-ink-3">{hint}</span>}
        </span>
      </span>
      <span className="flex flex-none items-center gap-2.5">
        {trail && <span className="animate-[fade_var(--duration-base)_var(--ease-out)_both] text-caption text-ink-3">{trail}</span>}
        <span aria-hidden="true" className="flex size-7 flex-none items-center justify-center rounded-[7px] text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)] transition-colors group-hover:text-ink">
          <ChevronRight size={14} />
        </span>
      </span>
    </button>
  );
}

/** One setting: its name (and a hint) on the left, the control on the right. */
function Row({ title, hint, children, last = false }: { title: string; hint?: string; children: React.ReactNode; last?: boolean }) {
  return (
    <div
      className={`flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-4 py-2.5 md:px-6 ${hint ? "min-h-16" : "min-h-[52px]"} ${last ? "" : "border-b border-line"}`}
    >
      {/* The words keep a readable width: where the control doesn't fit beside them, it goes under them. */}
      <div className={`min-w-0 flex-1 ${hint ? "basis-[150px]" : "basis-auto"}`}>
        <div className="text-body font-medium">{title}</div>
        {hint && <div className="mt-0.5 text-caption text-ink-3">{hint}</div>}
      </div>
      {children}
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

/** Claude, as the row before its page shows it: the spark that marks anything the AI does, in a small tile. */
function ClaudeTile() {
  return (
    <span aria-hidden="true" className="flex size-9 flex-none items-center justify-center rounded-[10px] bg-surface text-ink shadow-[inset_0_0_0_1px_var(--line-2)]">
      <SparkIcon size={17} />
    </span>
  );
}

/** Claude's dialog for adding a connector, with Hyperanchor and its address filled in: one press of Add there. */
const addToClaude = (address: string) =>
  `https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=Hyperanchor&connectorUrl=${encodeURIComponent(address)}`;

/**
 * Claude, one level down from Settings: what connecting it gives (Hyperanchor and Claude side by side, a dashed line
 * between them until they're connected), Add to Claude (Claude's own dialog, filled in), the three steps, things to
 * ask, the apps connected now (each with Disconnect, which stops it at once), the address to paste by hand, and the
 * same connector in other apps (Claude Code's command; any app that takes a remote MCP server).
 */
function ClaudePage({ connections, onDisconnected }: { connections: Connection[] | null; onDisconnected: (id: string) => void }) {
  const [busy, setBusy] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const address = `${window.location.origin}/mcp`;
  const command = `claude mcp add --transport http hyperanchor ${address}`;
  const connected = !!connections?.length;
  const today = ymd(new Date());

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
    <div className="pb-4">
      <div className="px-4 pt-6 pb-6 md:px-6">
        <Bridge connected={connected} />
        <h3 className="mt-5 font-display text-title-2 font-semibold tracking-[-0.02em]">
          {connected ? tr("Hyperanchor is connected to Claude") : tr("Use Hyperanchor in Claude")}
        </h3>
        <p className="mt-1.5 max-w-[440px] text-body text-ink-2">
          {tr("Ask Claude to plan your day, add tasks or say what’s left. It works with your real tasks and goals.")}
        </p>
        <a
          href={connected ? "https://claude.ai/new" : addToClaude(address)}
          target="_blank"
          rel="noopener noreferrer"
          className={`${buttonClass(connected ? "secondary" : "primary", "lg")} mt-5 no-underline`}
        >
          {connected ? tr("Open Claude") : tr("Add to Claude")}
          <OpenIcon size={15} />
        </a>
      </div>

      {connections !== null && !connected && (
        <>
          <Band>{tr("How to connect")}</Band>
          <ol>
            <Step n={1} title={tr("Press Add to Claude")} hint={tr("Claude opens with Hyperanchor filled in. Press Add there.")} />
            <Step n={2} title={tr("Allow access")} hint={tr("Sign in to Hyperanchor if asked, then press Allow.")} />
            <Step n={3} title={tr("Ask Claude")} hint={tr("In any chat, in your own words.")} last />
          </ol>
        </>
      )}

      <Band>{tr("Try asking")}</Band>
      <ul className="flex flex-col items-start gap-2 px-4 pt-1 pb-3 md:px-6">
        {[tr("What’s on my plate today?"), tr("Move everything unfinished to tomorrow."), tr("Plan next week around my goals.")].map((q) => (
          <li key={q} className="max-w-full rounded-[16px] rounded-bl-[6px] bg-surface-2 px-3.5 py-2 text-footnote text-ink shadow-[inset_0_0_0_1px_var(--line)]">
            {tr("“{words}”", { words: q })}
          </li>
        ))}
      </ul>

      {connected && (
        <>
          <Band>{tr("Connected apps")}</Band>
          {connections.map((c, i) => (
            <Row
              key={c.id}
              title={c.name}
              hint={c.usedAt ? tr("Last used {when}", { when: formatStamp(c.usedAt, today) }) : tr("Connected {when}", { when: formatStamp(c.connectedAt, today) })}
              last={i === connections.length - 1 && !failed}
            >
              <Button onClick={() => disconnect(c.id)} disabled={busy === c.id} aria-label={tr("Disconnect {app}", { app: c.name })}>
                {busy === c.id ? tr("Disconnecting…") : tr("Disconnect")}
              </Button>
            </Row>
          ))}
          {failed && (
            <p role="alert" className="px-4 py-2.5 text-footnote font-medium text-red-ink md:px-6">
              {tr("Couldn’t disconnect. Check your connection and try again.")}
            </p>
          )}
          <p className="px-4 pt-1 pb-2 text-caption text-ink-3 md:px-6">{tr("Disconnect any time: the app loses access at once.")}</p>
        </>
      )}

      <Band>{tr("Add it by hand")}</Band>
      <div className="px-4 pt-1 pb-3 md:px-6">
        <div className="text-caption text-ink-3">{tr("In Claude, open Customize → Connectors, choose Add → Add custom connector, and paste this address.")}</div>
        <Copyable text={address} label={tr("Connector address")} />
      </div>

      <Band>{tr("Other apps")}</Band>
      <div className="px-4 pt-1 pb-3 md:px-6">
        <div className="text-body font-medium">Claude Code</div>
        <div className="mt-0.5 text-caption text-ink-3">{tr("Run this in a terminal, then sign in when the browser opens.")}</div>
        <Copyable text={command} label={tr("Command for Claude Code")} mono />
      </div>
      <div className="px-4 pt-2 pb-2 md:px-6">
        <div className="text-body font-medium">{tr("Cursor, VS Code and others")}</div>
        <div className="mt-0.5 text-caption text-ink-3">{tr("Add a remote MCP server with the address above. Sign-in opens in the browser.")}</div>
      </div>
    </div>
  );
}

/**
 * Hyperanchor and Claude side by side: Hyperanchor's icon, Claude's spark, and between them a dashed line while they
 * aren't connected, a solid one with a tick once they are (it draws itself across when the page opens).
 */
function Bridge({ connected }: { connected: boolean }) {
  return (
    <div aria-hidden="true" className="flex items-center">
      {/* The app's own icon, as on a home screen (white in dark mode too), its ring drawn over it. */}
      <span className="relative size-12 flex-none overflow-hidden rounded-[13px] bg-white">
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src="/icon-192.png" alt="" width={48} height={48} className="size-12" />
        <span className="absolute inset-0 rounded-[13px] shadow-[inset_0_0_0_1px_var(--line-2)]" />
      </span>
      <span className="relative mx-2 flex h-5 w-[72px] items-center">
        {connected ? (
          <>
            <span className="h-px w-full origin-left animate-[grow-x_var(--duration-data)_var(--ease-out)_both] bg-ink" />
            <span className="absolute top-1/2 left-1/2 flex size-5 -translate-1/2 animate-[check-pop_var(--duration-base)_var(--ease-out)_both] items-center justify-center rounded-full bg-primary text-on-primary [animation-delay:var(--duration-data)]">
              <CheckIcon size={9} />
            </span>
          </>
        ) : (
          <span className="h-px w-full bg-[repeating-linear-gradient(90deg,var(--ink-4)_0_4px,transparent_4px_8px)]" />
        )}
      </span>
      <span className="flex size-12 flex-none items-center justify-center rounded-[13px] bg-surface text-ink shadow-[inset_0_0_0_1px_var(--line-2)]">
        <SparkIcon size={22} />
      </span>
    </div>
  );
}

/** One step of connecting: its number in a ring, what to do, and a line on it. */
function Step({ n, title, hint, last = false }: { n: number; title: string; hint: string; last?: boolean }) {
  return (
    <li className={`flex gap-3.5 px-4 py-3 md:px-6 ${last ? "" : "border-b border-line"}`}>
      <span aria-hidden="true" className="mt-px flex size-6 flex-none items-center justify-center rounded-full text-caption font-semibold text-ink tabular-nums shadow-[inset_0_0_0_1px_var(--line-2)]">
        {n}
      </span>
      <span className="min-w-0">
        <span className="block text-body font-medium">{title}</span>
        <span className="mt-0.5 block text-caption text-ink-3">{hint}</span>
      </span>
    </li>
  );
}

/** A line of text to copy (an address, a command): shown whole, selected on focus, with Copy beside it. */
function Copyable({ text, label, mono = false }: { text: string; label: string; mono?: boolean }) {
  const [copied, setCopied] = useState(false);
  const field = useRef<HTMLInputElement>(null);
  async function copy() {
    try {
      await navigator.clipboard.writeText(text);
      setCopied(true);
      setTimeout(() => setCopied(false), 1600);
    } catch {
      // Where copying isn't allowed, the text is selected, ready to copy by hand.
      field.current?.select();
    }
  }
  return (
    <div className="mt-2.5 flex items-center gap-2">
      <input
        ref={field}
        readOnly
        value={text}
        aria-label={label}
        onFocus={(e) => e.currentTarget.select()}
        className={`h-9 min-w-0 flex-1 rounded-sm bg-surface-2 px-3 text-ink shadow-[inset_0_0_0_1px_var(--line)] outline-none focus-visible:shadow-[inset_0_0_0_1.5px_var(--ink)] ${mono ? "font-mono text-caption" : "text-footnote"}`}
      />
      <Button onClick={copy} className="min-w-[88px] flex-none">
        {copied ? tr("Copied") : tr("Copy")}
      </Button>
    </div>
  );
}

/** Deleting the account takes a second, deliberate step; then everything goes and you're signed out. */
function DeleteAccount() {
  const [asking, setAsking] = useState(false);
  const [failed, setFailed] = useState(false);
  const [busy, startDelete] = useTransition();
  const cancel = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (asking) cancel.current?.focus();
  }, [asking]);

  const erase = () =>
    startDelete(async () => {
      setFailed(false);
      const res = await fetch("/api/account", { method: "DELETE" }).catch(() => null);
      if (!res?.ok) return setFailed(true);
      // Nothing of the account stays in this browser either: changes waiting to be sent (tasks, goals), and summaries
      // kept here.
      try {
        const own = ["hyperanchor:outbox:", "hyperanchor:goals-outbox:", "hyperanchor:goals-plan:", "hyperanchor:summary:"];
        for (const key of Object.keys(localStorage)) if (own.some((prefix) => key.startsWith(prefix))) localStorage.removeItem(key);
      } catch {}
      await signOutAction();
    });

  if (!asking)
    return (
      <div className="flex flex-col items-start gap-3.5 px-4 pt-1 pb-5 md:px-6">
        <p className="max-w-[440px] text-body text-ink-2">
          {tr("This erases every task and the account itself, for good. Nothing can bring them back, so export your tasks first if you might want them.")}
        </p>
        <Button variant="danger-quiet" onClick={() => setAsking(true)}>
          {tr("Delete account…")}
        </Button>
      </div>
    );
  return (
    <div role="group" aria-labelledby="delete-title" className="mx-4 mt-1 mb-5 animate-[fade_var(--duration-fast)_var(--ease-out)_both] rounded-lg bg-red-soft p-4 md:mx-6">
      <div id="delete-title" className="text-body font-semibold text-red-ink">
        {tr("Delete your account?")}
      </div>
      <p className="mt-1 text-footnote text-ink-2">
        {tr("Every task is erased right away, here and in the iPhone app, and you’re signed out. This can’t be undone, so export your tasks first if you might want them.")}
      </p>
      {failed && (
        <p role="alert" className="mt-2 text-footnote font-medium text-red-ink">
          {tr("Couldn’t delete your account. Check your connection and try again.")}
        </p>
      )}
      <div className="mt-3.5 flex justify-end gap-2">
        <Button ref={cancel} onClick={() => setAsking(false)} disabled={busy}>
          {tr("Cancel")}
        </Button>
        <Button variant="danger" onClick={erase} disabled={busy}>
          {busy ? tr("Deleting…") : tr("Delete for good")}
        </Button>
      </div>
    </div>
  );
}
