import Link from "next/link";
import { LANGS, trIn, type Lang } from "@/lib/i18n";
import { APP_STORE } from "@/lib/site";
import { Wordmark } from "../Brand";
import { ThemeSwitch } from "../ThemeSwitch";
import { EnterLink, LangLink } from "./links";
import { Phone, type PhoneWords } from "./Phone";
import { QrCode } from "./QrCode";
import "./home.css";

/** The languages Apple draws its badge in, of the four here. */
const BADGE: Partial<Record<Lang, string>> = { ru: "ru", pl: "pl" };

/** "Download on the App Store": Apple's own badge, black on paper and white in the dark. */
function StoreBadge({ lang, label }: { lang: Lang; label: string }) {
  const file = BADGE[lang] ?? "en";
  return (
    <a href={APP_STORE} aria-label={label} className="hp-badge">
      {["black", "white"].map((tone) => (
        // eslint-disable-next-line @next/next/no-img-element -- a small drawing, nothing to resize
        <img key={tone} src={`/app-store/${file}-${tone}.svg`} alt="" width={162} height={54} data-tone={tone} />
      ))}
    </a>
  );
}

/**
 * hyperanchor.app for whoever isn't signed in: what Hyperanchor is, who it is for, and where to get it. One phone stands
 * still while the page goes by, as an anchor does, and plays on its screen what the words beside it say (Phone.tsx): a
 * calm day, tasks said out loud, a big one taken apart, one thing at a time, a quiet number on the icon, a missed day
 * brought along. On computers it stands beside the words; on phones they rise from behind it.
 *
 * The words are in the language of whoever reads them. On the phone's screen the app speaks English, as it does on an
 * iPhone; the tasks in it are in the reader's own language, as theirs would be.
 */
export function Landing({ lang, inside = false }: { lang: Lang; inside?: boolean }) {
  const tr = trIn(lang);
  const words: PhoneWords = {
    reply: tr("Reply to Anna"),
    parcel: tr("Pick up the parcel"),
    internet: tr("Pay for the internet"),
    plants: tr("Water the plants"),
    papers: tr("Sort out the papers"),
    parts: [tr("Find the folder"), tr("Throw out the old ones"), tr("Scan the important ones"), tr("Put the rest away")],
    said: tr("Buy oat milk today, call the dentist tomorrow, and on Friday book the tickets."),
    milk: tr("Buy oat milk"),
    dentist: tr("Call the dentist"),
    tickets: tr("Book the tickets"),
    tap: tr("Fix the tap"),
    book: tr("Return the book"),
  };
  const get = (
    <>
      <div className="hp-get">
        <StoreBadge lang={lang} label={tr("Download on the App Store")} />
        <EnterLink lang={lang} href={inside ? "/" : "/signin"} className="hp-web">
          {inside ? tr("Open the app") : tr("Or open it in the browser")}
        </EnterLink>
      </div>
      <p className="hp-free">{tr("Free for now. iPhone, iPad and the web.")}</p>
    </>
  );
  const beats = [
    { title: tr("Say it before it slips away"), text: tr("Talk the way you think. Your words turn into tasks, each one on its own day.") },
    { title: tr("Start with the smallest piece"), text: tr("Is a task too big to begin? Hyperanchor offers to split it, and the first part is easy to do right now.") },
    { title: tr("One thing on the screen"), text: tr("Focus shows a single task and a timer. Everything else waits behind it.") },
    { title: tr("It reminds you quietly"), text: tr("A number on the icon and a widget on the Home Screen show what is left today. No stream of notifications.") },
    { title: tr("Missed a day? That’s okay"), text: tr("Nothing turns red and nothing piles up on you. What was left waits, and one tap brings it to today.") },
  ];
  const facts = [
    [tr("Free for now"), tr("No card needed")],
    [tr("No ads"), tr("And no tracking")],
    [tr("Works offline"), tr("Nothing gets lost")],
    [tr("On every screen"), tr("iPhone, iPad and the web")],
  ];
  return (
    <div lang={lang} className="hp">
      <header className="hp-head">
        <Wordmark href="/" size={24} />
        <EnterLink lang={lang} href={inside ? "/" : "/signin"} className="hp-enter">
          {inside ? tr("Open the app") : tr("Sign in")}
        </EnterLink>
      </header>

      <main className="hp-stage">
        <section className="hp-hero" data-beat="">
          <div data-copy="">
            <h1 className="arrive">{tr("An anchor for your day")}</h1>
            <p className="hp-lead arrive [--at:90ms]">{tr("A calm planner for people with ADHD, for anyone who wants to stick to a plan at last, and for days that keep drifting away.")}</p>
            <div className="arrive-sharp [--at:180ms]">{get}</div>
          </div>
        </section>

        <div className="hp-beats">
          {beats.map(({ title, text }, i) => (
            <section key={title} className="hp-beat" data-beat="">
              <div data-copy="">
                <h2>{title}</h2>
                <p>{text}</p>
                {i === beats.length - 1 && (
                  // (on phones the way there comes under the phone: `hp-again`)
                  <div className="hp-last">
                    <div>{get}</div>
                    {/* From a computer the phone in one's hand is the way there. */}
                    <figure className="hp-qr">
                      <QrCode />
                      <figcaption>{tr("Point your iPhone’s camera here")}</figcaption>
                    </figure>
                  </div>
                )}
              </div>
            </section>
          ))}
        </div>

        <div className="hp-hold">
          <div className="hp-stick">
            <Phone words={words} label={tr("Hyperanchor on an iPhone")} />
          </div>
        </div>
      </main>

      <div className="hp-foot">
        <div className="hp-again">{get}</div>
        <dl className="hp-facts">
          {facts.map(([what, more]) => (
            <div key={what}>
              <dt>{what}</dt>
              <dd>{more}</dd>
            </div>
          ))}
        </dl>
        <footer>
          <div className="hp-links">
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
            <ThemeSwitch />
          </div>
          <p>
            © 2026 Hyperanchor. {tr("Hyperanchor is a planner, not a medical product.")}
            <br />
            <span lang="en">Apple, the Apple logo, iPhone and iPad are trademarks of Apple Inc., registered in the U.S. and other countries. App Store is a service mark of Apple Inc.</span>
          </p>
        </footer>
      </div>
    </div>
  );
}
