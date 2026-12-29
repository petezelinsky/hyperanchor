import { headers } from "next/headers";
import Link from "next/link";
import { Fragment, type ReactNode } from "react";
import { LANGS, trIn, type Lang } from "@/lib/i18n";
import { APP_STORE } from "@/lib/site";
import { Mark } from "../Brand";
import { ThemeSwitch } from "../ThemeSwitch";
import { HeroPhones } from "./HeroPhones";
import { HoldStill } from "./HoldStill";
import { EnterLink, LangLink } from "./links";
import { QrCode } from "./QrCode";
import { AgentScene, DaysScene, FocusScene, RemindScene, RoadScene, SplitScene } from "./scenes";
import { Speak } from "./Speak";
import { TopBar } from "./TopBar";
import { Wall } from "./Wall";
import { wordsFor } from "./words";
import "./home.css";
import "./ios.css";
import "./scenes.css";

/** The languages Apple draws its badge in, of the four here. */
const BADGE: Partial<Record<Lang, string>> = { ru: "ru", pl: "pl" };

/** "Download on the App Store": Apple's own badge, black on paper and white on black. */
function StoreBadge({ lang, label }: { lang: Lang; label: string }) {
  const file = BADGE[lang] ?? "en";
  return (
    <a href={APP_STORE} aria-label={label} className="hp-badge">
      {["black", "white"].map((tone) => (
        // eslint-disable-next-line @next/next/no-img-element -- a small drawing, nothing to resize
        <img key={tone} src={`/app-store/${file}-${tone}.svg`} alt="" width={156} height={52} data-tone={tone} />
      ))}
    </a>
  );
}

/** Words whose lines end where a sentence does, if they need more than one. */
const Sentences = ({ children }: { children: string }) =>
  children.split(/(?<=\.) /).map((sentence) => (
    <Fragment key={sentence}>
      <span className="hp-whole">{sentence}</span>{" "}
    </Fragment>
  ));

/** One thing the app does: its name, a line about it, and over them the thing itself (a picture, unless it can be `tried`). */
const Card = ({ title, text, tried, children }: { title: string; text: string; tried?: boolean; children: ReactNode }) => (
  <article className="hp-card">
    <h3>{title}</h3>
    <p>
      <Sentences>{text}</Sentences>
    </p>
    <div className="hp-pic" aria-hidden={!tried || undefined}>
      {children}
    </div>
  </article>
);

/**
 * hyperanchor.app for whoever isn't signed in. One column, one axis, and as little as says it: the promise, the way to get it
 * and the iPhone app at work on three phones; why, in one breath; speaking, a night of its own; six small things it does; and
 * the icon to look for, in the night the page ends in.
 *
 * The page and the app on it speak the reader's language: the iPhone app is in the same four since version 1.1.
 */
export async function Landing({ lang, inside = false }: { lang: Lang; inside?: boolean }) {
  // On Apple's devices the page is set in their own San Francisco, which stands closer by itself (home.css, --sf).
  return <Page lang={lang} inside={inside} apple={/Mac OS X|iPhone|iPad/.test((await headers()).get("user-agent") ?? "")} />;
}

export function Page({ lang, inside, apple }: { lang: Lang; inside: boolean; apple: boolean }) {
  const tr = trIn(lang);
  const w = wordsFor(lang);
  const enter = inside ? "/" : "/signin";
  const badge = <StoreBadge lang={lang} label={tr("Download on the App Store")} />;
  return (
    <div lang={lang} className={`hp ${apple ? "hp-sf" : ""}`}>
      <TopBar
        name={
          <Link href="/" aria-label="Hyperanchor" className="hp-name">
            <Mark size={24} />
            <span>hyperanchor</span>
          </Link>
        }
        get={
          <a href={APP_STORE} className="hp-take">
            {tr("Get the app")}
          </a>
        }
        enter={
          <EnterLink lang={lang} href={enter} className="hp-enter">
            {inside ? tr("Open the app") : tr("Sign in")}
          </EnterLink>
        }
      />

      <main>
        <section className="hp-hero">
          <h1>{tr("An anchor for your day")}</h1>
          <p>{tr("A calm planner for people with ADHD, and for anyone who needs a plan.")}</p>
          {badge}
          <small>{tr("Free for now")}</small>
          <HeroPhones w={w} label={tr("Hyperanchor on an iPhone")} />
        </section>

        <section className="hp-why">
          <h2>
            <span>
              <Sentences>{tr("You make a plan. By noon it has drifted away.")}</Sentences>
            </span>
            <span>{tr("Hyperanchor holds the day in place.")}</span>
          </h2>
        </section>

        <section className="hp-speak hp-night">
          <h2>{tr("Just say it.")}</h2>
          <p>{tr("Your words turn into tasks, each one on its own day.")}</p>
          <Speak w={{ ...w, ...w.again }} />
        </section>

        <section className="hp-cards">
          <Card title={tr("It notices for you.")} text={tr("The agent finds a better day. You just say yes.")}>
            <AgentScene w={w} />
          </Card>
          <Card title={tr("One tick a day.")} text={tr("Miss a day, and it moves to the end.")} tried>
            <DaysScene w={w} words={{ tick: tr("Tick the next day"), reached: tr("days. Reached!") }} />
          </Card>
          <Card title={tr("All goals. One road.")} text={tr("See what comes next, and when you get there.")}>
            <RoadScene w={w} />
          </Card>
          <Card title={tr("Too big? Split it.")} text={tr("Small steps, and the first one is easy.")}>
            <SplitScene w={w} />
          </Card>
          <Card title={tr("One thing at a time.")} text={tr("Focus hides everything else.")}>
            <FocusScene w={w} />
          </Card>
          <Card title={tr("It reminds you quietly.")} text={tr("And only if you turn it on.")}>
            <RemindScene w={w} />
          </Card>
        </section>

        <section className="hp-end hp-night">
          <Wall />
          <h2>{tr("Everything falls into place.")}</h2>
          {badge}
          <small>{tr("Free for now. No ads, no tracking.")}</small>
          {/* From a computer the phone in one's hand is the way there. */}
          <span className="hp-qr" role="img" aria-label={tr("Point your iPhone’s camera here")} title={tr("Point your iPhone’s camera here")}>
            <QrCode />
          </span>
        </section>
      </main>

      <footer className="hp-foot hp-night">
        <div>
          <nav aria-label={tr("Help and legal")}>
            <Link href="/privacy">{tr("Privacy")}</Link>
            <Link href="/terms">{tr("Terms")}</Link>
            <Link href="/support">{tr("Support")}</Link>
          </nav>
          <nav aria-label={tr("Language")}>
            {LANGS.map(({ code, name }) => (
              <LangLink key={code} lang={code} on={code === lang}>
                {name}
              </LangLink>
            ))}
          </nav>
          <HoldStill stop={tr("Pause motion")} go={tr("Play motion")} />
          <ThemeSwitch />
        </div>
        <p>
          © 2026 Hyperanchor. {tr("Hyperanchor is a planner, not a medical product.")}{" "}
          <span lang="en">Apple, the Apple logo, iPhone and iPad are trademarks of Apple Inc., registered in the U.S. and other countries. App Store is a service mark of Apple Inc.</span>
        </p>
      </footer>
    </div>
  );
}
