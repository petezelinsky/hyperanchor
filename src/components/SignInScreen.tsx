import Link from "next/link";
import { signInWithApple, signInWithGoogle } from "@/app/actions";
import { appleWebEnabled } from "@/auth";
import { trIn, type Lang } from "@/lib/i18n";
import { Wordmark } from "./Brand";
import { RotatingWord } from "./landing/RotatingWord";
import { Showcase } from "./landing/Showcase";
import { SignInButton } from "./SignInButton";
import { ThemeSwitch } from "./ThemeSwitch";

/**
 * hyperanchor.app/signin, one tap from the main page: sign-in on the left (logo, headline, Google and Apple buttons, legal),
 * the animated showcase on the right. On phones and tablets they stack — sign-in fills the first screen with the showcase
 * peeking below — and the footer goes last. It goes on in the language the main page was read in; the showcase is a
 * picture of the app, in English.
 */
export function SignInScreen({ error, lang = "en" }: { error?: boolean; lang?: Lang }) {
  const tr = trIn(lang);
  return (
    <div lang={lang} className="grid min-h-dvh grid-cols-1 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] lg:grid-rows-[minmax(0,1fr)_auto]">
      <section className="flex min-h-[min(calc(100svh_-_12rem),640px)] min-w-0 justify-center px-5 pt-5 sm:px-8 sm:pt-8 lg:col-start-1 lg:row-start-1 lg:min-h-0 lg:pt-10">
        <div className="flex w-full max-w-[380px] flex-col">
          <header className="arrive flex h-8 items-center">
            <Wordmark href="/" size={24} />
          </header>

          <main className="flex flex-1 flex-col justify-center py-10 lg:py-14">
            <h1 className="arrive font-display text-[30px]/[36px] font-semibold tracking-[-0.025em] [--at:60ms]">
              <span className="sr-only">{tr("Own your day, week and month.")}</span>
              <span aria-hidden="true">
                {tr("Own your")} <RotatingWord words={[tr("day."), tr("week."), tr("month.")]} />
              </span>
            </h1>
            <p className="arrive mt-3 text-callout text-ink-2 [--at:130ms]">
              {tr("Hyperanchor is a calm, fast planner.")}
              <br />
              {tr("Sign in to get started.")}
            </p>

            <div className="arrive-sharp mt-8 flex flex-col gap-2.5 [--at:200ms]">
              {appleWebEnabled() && (
                <form action={signInWithApple}>
                  <SignInButton provider="apple" label={tr("Continue with Apple")} busy={tr("Signing in…")} />
                </form>
              )}
              <form action={signInWithGoogle}>
                <SignInButton provider="google" label={tr("Continue with Google")} busy={tr("Signing in…")} />
              </form>
            </div>
            {error && (
              <p role="alert" className="arrive-sharp mt-4 rounded-sm bg-red-soft px-3 py-2 text-footnote font-medium text-red-ink [--at:260ms]">
                {tr("Sign-in didn’t work. Please try again.")}
              </p>
            )}
            {/* Two set lines: the documents always sit together on the second, and neither name ever breaks. */}
            <p className="arrive mt-5 text-caption text-ink-2 [--at:270ms]">
              <span className="block text-balance">{tr("By continuing, you agree to the")}</span>
              <span className="block">
                <Link href="/terms" className="whitespace-nowrap">
                  {tr("Terms of Service|agree")}
                </Link>{" "}
                {tr("and|agree")}{" "}
                <Link href="/privacy" className="whitespace-nowrap">
                  {tr("Privacy Policy|agree")}
                </Link>
                .
              </span>
            </p>
          </main>
        </div>
      </section>

      <aside className="flex min-w-0 px-3 lg:col-start-2 lg:row-span-2 lg:row-start-1 lg:p-4">
        <Showcase />
      </aside>

      <footer className="flex min-w-0 justify-center px-5 pt-7 pb-9 sm:px-8 lg:col-start-1 lg:row-start-2 lg:pt-0 lg:pb-11">
        {/* One line on computers, level with the carousel dots; it wraps on phones, and in the languages whose words are
            longer. The switch ends where the buttons do. */}
        <div
          className={`arrive flex w-full max-w-[380px] flex-wrap items-center justify-between gap-x-4 gap-y-3 text-caption whitespace-nowrap text-ink-2 [--at:340ms] ${lang === "en" ? "lg:flex-nowrap" : ""}`}
        >
          <span>© 2026 Hyperanchor</span>
          <div className="flex grow items-center justify-between gap-4 lg:grow-0">
            <nav aria-label={tr("Help and legal")} className="flex gap-4">
              {[
                ["/privacy", tr("Privacy")],
                ["/terms", tr("Terms")],
                ["/support", tr("Support")],
              ].map(([href, name]) => (
                <Link
                  key={href}
                  href={href}
                  className="tap relative underline decoration-transparent transition-[text-decoration-color] duration-(--duration-fast) ease-out hover:decoration-current"
                >
                  {name}
                </Link>
              ))}
            </nav>
            <ThemeSwitch />
          </div>
        </div>
      </footer>
    </div>
  );
}
