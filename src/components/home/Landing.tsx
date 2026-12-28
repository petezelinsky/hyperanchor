import Link from "next/link";
import type { CSSProperties, ReactNode } from "react";
import { LANGS, trIn, type Lang } from "@/lib/i18n";
import { APP_STORE } from "@/lib/site";
import { Wordmark } from "../Brand";
import { ThemeSwitch } from "../ThemeSwitch";
import { HeroPhone } from "./HeroPhone";
import { HoldStill } from "./HoldStill";
import { EnterLink, LangLink } from "./links";
import { QrCode } from "./QrCode";
import { AgentScene, DaysScene, EndFace, FocusScene, LockScene, RoadScene, SplitScene } from "./scenes";
import { Speak } from "./Speak";
import { TopBar } from "./TopBar";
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
        <img key={tone} src={`/app-store/${file}-${tone}.svg`} alt="" width={180} height={60} data-tone={tone} />
      ))}
    </a>
  );
}

/** A sentence whose words come one after another: as the page opens, or as it goes by (home.css). */
const Told = ({ children: text }: { children: string }) =>
  text.split(" ").map((word, i) => (
    <span key={i}>
      {i > 0 && " "}
      <span className="hp-word" style={{ "--i": i } as CSSProperties}>
        {word}
      </span>
    </span>
  ));

function Card({ area, night, title, text, children }: { area: string; night?: boolean; title: string; text: string; children: ReactNode }) {
  return (
    <article className={`hp-card hp-card-${area} ${night ? "hp-night" : ""}`} style={{ gridArea: area }}>
      <h3>{title}</h3>
      <p>{text}</p>
      {children}
    </article>
  );
}

/**
 * hyperanchor.app for whoever isn't signed in. Everything stands on one axis: the promise, the way to get it, the iPhone
 * app coming up from below with what it does around it; then why, in one breath; then its strongest pieces, each as
 * large as it deserves. Black and white take turns, as in the App Store.
 *
 * The page and the app on it speak the reader's language: the iPhone app is in the same four since version 1.1.
 */
export function Landing({ lang, inside = false }: { lang: Lang; inside?: boolean }) {
  const tr = trIn(lang);
  const w = wordsFor(lang);
  const enter = inside ? "/" : "/signin";
  const get = (
    <div className="hp-get">
      <StoreBadge lang={lang} label={tr("Download on the App Store")} />
      <p>
        {tr("Free for now. iPhone, iPad and the web.")}{" "}
        <EnterLink lang={lang} href={enter} className="hp-web">
          {inside ? tr("Open the app") : tr("Or open it in the browser")}
        </EnterLink>
      </p>
    </div>
  );
  const calm = [
    [tr("Nothing turns red"), tr("What you didn’t finish waits until you want it.")],
    [tr("No streak to lose"), tr("Miss a day, and it moves to the end.")],
    [tr("Nothing shouts"), tr("Every reminder is off until you turn it on.")],
  ];
  return (
    <div lang={lang} className="hp">
      <TopBar
        get={
          <a href={APP_STORE} className="hp-take">
            {tr("Get the app")}
          </a>
        }
      >
        <Wordmark href="/" size={22} />
        <EnterLink lang={lang} href={enter} className="hp-enter">
          {inside ? tr("Open the app") : tr("Sign in")}
        </EnterLink>
      </TopBar>

      <main>
        <section className="hp-hero">
          <h1>
            <Told>{tr("An anchor for your day")}</Told>
          </h1>
          <p className="hp-lead">{tr("A calm planner for people with ADHD, for anyone who wants to stick to a plan at last, and for days that keep drifting away.")}</p>
          {get}
          <HeroPhone w={w} label={tr("Hyperanchor on an iPhone")} />
        </section>

        <section className="hp-why">
          <h2>
            <Told>{tr("You make a plan. By noon it has drifted away. Hyperanchor holds the day in place: one list, one next step, and no guilt about yesterday.")}</Told>
          </h2>
          <p>{tr("Made for ADHD. Good for everyone.")}</p>
          <dl>
            {calm.map(([what, more]) => (
              <div key={what}>
                <dt>{what}</dt>
                <dd>{more}</dd>
              </div>
            ))}
          </dl>
        </section>

        <section className="hp-panel hp-night hp-speak">
          <h2>{tr("Just say it.")}</h2>
          <p>{tr("Talk the way you think. Your words turn into tasks, each one on its own day.")}</p>
          <Speak w={w} />
        </section>

        <section className="hp-bento">
          <Card area="agent" night title={tr("It notices for you.")} text={tr("The agent sees your days, and puts them right when you say yes.")}>
            <div className="hp-pic" role="img" aria-label={`${w.full[0]} ${w.full[1]}`}>
              <AgentScene w={w} />
            </div>
          </Card>
          <Card area="days" title={tr("One tick a day.")} text={tr("30 days, 100, or your own number. A day you miss moves to the end.")}>
            <DaysScene w={w} words={{ tick: tr("Tick the next day"), reached: tr("days. Reached!") }} />
          </Card>
          <Card area="road" title={tr("All goals. One road.")} text={tr("See what comes next, and when you get there.")}>
            <div className="hp-pic" aria-hidden="true">
              <RoadScene w={w} />
            </div>
          </Card>
          <Card area="split" title={tr("Too big? Split it.")} text={tr("A task you can’t begin becomes small steps, and the first one is easy.")}>
            <div className="hp-pic" aria-hidden="true">
              <SplitScene w={w} />
            </div>
          </Card>
          <Card area="focus" night title={tr("One thing at a time.")} text={tr("Focus hides everything else. The timer follows you to the Lock Screen.")}>
            <div className="hp-pic" aria-hidden="true">
              <FocusScene w={w} />
            </div>
          </Card>
          <Card area="lock" title={tr("It reminds you quietly.")} text={tr("In the morning, in the evening, and before what has a time. Silent until you turn it on.")}>
            <div className="hp-pic" aria-hidden="true" inert>
              <LockScene w={w} />
            </div>
          </Card>
        </section>

        <section className="hp-panel hp-night hp-end">
          <h2>{tr("Start with today.")}</h2>
          <p>{tr("Free for now. No ads, no tracking, no card.")}</p>
          <div className="hp-last">
            <StoreBadge lang={lang} label={tr("Download on the App Store")} />
            {/* From a computer the phone in one's hand is the way there. */}
            <figure className="hp-qr">
              <QrCode />
              <figcaption>{tr("Point your iPhone’s camera here")}</figcaption>
            </figure>
          </div>
          <EnterLink lang={lang} href={enter} className="hp-web">
            {inside ? tr("Open the app") : tr("Or open it in the browser")}
          </EnterLink>
          <EndFace />
        </section>
      </main>

      <footer className="hp-foot">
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
