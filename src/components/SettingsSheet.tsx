"use client";

import Link from "next/link";
import { useEffect, useRef, useState, useTransition } from "react";
import { signOutAction } from "@/app/actions";
import { formatStamp, ymd, type WeekStart } from "@/lib/dates";
import type { AppUser } from "@/lib/types";
import { LANGS, setLang, tr } from "@/lib/i18n";
import { Avatar } from "./Avatar";
import { ArrowLeftIcon, ChevronDown, ChevronRight, DownloadIcon, XIcon } from "./icons";
import { useLang } from "./lang";
import { applyTheme, readObstacles, readSizeGuesses, readSounds, readTheme, saveObstacles, saveSizeGuesses, saveSounds, type Theme } from "./prefs";
import { THEMES } from "./ThemeSwitch";
import { Button, buttonClass, IconButton, Kbd, Menu, Modal, SegmentedControl, type MenuEntry } from "./ui";
import { canListen, guessLanguage, languageName, readLanguageChoice, saveLanguageChoice, spokenLanguages } from "./voice/dictation";
import { canRecord } from "./voice/recorder";
import { primeSound, soundTimer } from "./voice/sound";

type Page = "settings" | "shortcuts" | "account";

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
        ["← →", tr("Go through the cards")],
        ["↵", tr("Open a goal")],
        ["↓", tr("What was done")],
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
 * named here), your data, and the account, which opens one level down (where deleting it lives, at the very end).
 * Signing out is in the account's panel, not here. Every change applies at once.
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
  const guessed = languageName(guessLanguage(sample));
  // Opened straight on the shortcuts (?), Back closes; from Settings, it goes back to Settings.
  const back = tab === "shortcuts" && page === "shortcuts" ? null : () => setPage("settings");
  const title = page === "shortcuts" ? tr("Keyboard shortcuts") : page === "account" ? tr("Account") : tr("Settings");

  return (
    <Modal label={title} onClose={onClose} top sheet className="flex max-w-[560px] flex-col">
      <div className="flex h-[60px] flex-none items-center gap-2.5 border-b border-line px-4 md:px-6">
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
              <Go title={tr("Keyboard shortcuts")} onClick={() => setPage("shortcuts")} top />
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

            <ConnectedApps />

            <Band>{tr("Account")}</Band>
            <Go
              title={user.name}
              hint={user.email}
              lead={<Avatar name={user.name} image={user.image} size={36} />}
              onClick={() => setPage("account")}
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

/** A line that opens a page one level down. */
function Go({ title, hint, lead, onClick, top = false, last = false }: { title: string; hint?: string; lead?: React.ReactNode; onClick: () => void; top?: boolean; last?: boolean }) {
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
      <span aria-hidden="true" className="flex size-7 flex-none items-center justify-center rounded-[7px] text-ink-2 shadow-[inset_0_0_0_1px_var(--line-2)] transition-colors group-hover:text-ink">
        <ChevronRight size={14} />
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

/**
 * Apps connected to Hyperanchor through its connector (Claude, for one): each with Disconnect, which stops it at once.
 * Under them, how to connect Claude: the connector's address, to paste in Claude's settings.
 */
function ConnectedApps() {
  const [list, setList] = useState<Connection[]>([]);
  const [busy, setBusy] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const [copied, setCopied] = useState(false);
  const field = useRef<HTMLInputElement>(null);
  const address = `${window.location.origin}/mcp`;
  const today = ymd(new Date());

  useEffect(() => {
    let live = true;
    fetch("/api/connections")
      .then((r) => (r.ok ? r.json() : null))
      .then((b: { connections?: Connection[] } | null) => {
        if (live && Array.isArray(b?.connections)) setList(b.connections);
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, []);

  async function disconnect(id: string) {
    setBusy(id);
    setFailed(false);
    const res = await fetch(`/api/connections/${id}`, { method: "DELETE" }).catch(() => null);
    setBusy(null);
    // Already gone (disconnected elsewhere) counts as done.
    if (!res || (!res.ok && res.status !== 404)) return setFailed(true);
    setList((l) => l.filter((c) => c.id !== id));
  }

  async function copy() {
    try {
      await navigator.clipboard.writeText(address);
      setCopied(true);
      setTimeout(() => setCopied(false), 1600);
    } catch {
      // Where copying isn't allowed, the address is selected, ready to copy by hand.
      field.current?.select();
    }
  }

  return (
    <>
      <Band>{tr("Connected apps")}</Band>
      {list.map((c) => (
        <Row
          key={c.id}
          title={c.name}
          hint={c.usedAt ? tr("Last used {when}", { when: formatStamp(c.usedAt, today) }) : tr("Connected {when}", { when: formatStamp(c.connectedAt, today) })}
        >
          <Button onClick={() => disconnect(c.id)} disabled={busy === c.id}>
            {busy === c.id ? tr("Disconnecting…") : tr("Disconnect")}
          </Button>
        </Row>
      ))}
      {failed && (
        <p role="alert" className="border-b border-line px-4 py-2.5 text-footnote font-medium text-red-ink md:px-6">
          {tr("Couldn’t disconnect. Check your connection and try again.")}
        </p>
      )}
      <div className="px-4 py-2.5 md:px-6">
        <div className="text-body font-medium">{tr("Connect Claude")}</div>
        <div className="mt-0.5 text-caption text-ink-3">{tr("In Claude, open Customize → Connectors, choose Add → Add custom connector, and paste this address.")}</div>
        <div className="mt-2.5 mb-1 flex items-center gap-2">
          <input
            ref={field}
            readOnly
            value={address}
            aria-label={tr("Connector address")}
            onFocus={(e) => e.currentTarget.select()}
            className="h-9 min-w-0 flex-1 rounded-sm bg-surface-2 px-3 text-footnote text-ink shadow-[inset_0_0_0_1px_var(--line)] outline-none focus-visible:shadow-[inset_0_0_0_1.5px_var(--ink)]"
          />
          <Button onClick={copy} className="min-w-[88px] flex-none">
            {copied ? tr("Copied") : tr("Copy")}
          </Button>
        </div>
      </div>
    </>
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
