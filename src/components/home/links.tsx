"use client";

import Link from "next/link";
import { useEffect } from "react";
import type { Lang } from "@/lib/i18n";

/** Where the app keeps the language on this device (lib/i18n.ts). */
const KEPT = "hyperanchor:lang";
const kept = () => {
  try {
    return localStorage.getItem(KEPT);
  } catch {
    return null;
  }
};
const keep = (lang: Lang) => {
  try {
    localStorage.setItem(KEPT, lang);
  } catch {}
};

/** Into the app (or to sign in first): whoever has read the page in their language goes on in it, unless they chose another before. */
export function EnterLink({ lang, href, className, children }: { lang: Lang; href: string; className: string; children: React.ReactNode }) {
  return (
    <Link href={href === "/signin" && lang !== "en" ? `/signin?lang=${lang}` : href} prefetch={false} onClick={() => kept() ?? keep(lang)} className={className}>
      {children}
    </Link>
  );
}

/**
 * The page in another language. The choice stays on this device, for the page and the app alike: a page that comes in
 * another one next time (the browser asks for its own) goes on to the one chosen.
 */
export function LangLink({ lang, on, children }: { lang: Lang; on: boolean; children: React.ReactNode }) {
  useEffect(() => {
    if (!on && kept() === lang && !new URLSearchParams(location.search).has("lang")) location.replace(`?lang=${lang}`);
  }, [lang, on]);
  return (
    <a href={`?lang=${lang}`} lang={lang} hrefLang={lang} aria-current={on ? "true" : undefined} onClick={() => keep(lang)}>
      {children}
    </a>
  );
}
