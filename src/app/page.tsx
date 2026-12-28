import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Landing } from "@/components/home/Landing";
import { TaskAppLoader } from "@/components/TaskAppLoader";
import { LANGS, trIn } from "@/lib/i18n";
import { whoIs } from "@/lib/session";
import { langOf } from "@/lib/site";
import { touchUser } from "@/lib/users";

type Asked = { searchParams: Promise<{ error?: string; lang?: string }> };

/** The app is simply "Hyperanchor"; the page that shows it to the world says what it is, in the reader's language. */
export async function generateMetadata({ searchParams }: Asked): Promise<Metadata> {
  if (await whoIs()) return {};
  const tr = trIn(await langOf((await searchParams).lang));
  const title = `Hyperanchor — ${tr("An anchor for your day")}`;
  const description = tr("A calm planner for people with ADHD, for anyone who wants to stick to a plan at last, and for days that keep drifting away.");
  return {
    title,
    description,
    openGraph: { title, description, url: "https://hyperanchor.app", siteName: "Hyperanchor", type: "website" },
    alternates: { canonical: "/", languages: { ...Object.fromEntries(LANGS.map(({ code }) => [code, `/?lang=${code}`])), "x-default": "/" } },
  };
}

export default async function Home({ searchParams }: Asked) {
  const { error, lang } = await searchParams;
  const user = await whoIs();
  if (!user) {
    // (a sign-in that failed is answered where one signs in)
    if (error) redirect("/signin?error=1");
    return <Landing lang={await langOf(lang)} />;
  }
  // The name the person gave themselves in Settings wins over the one they signed in with; the email stands in for none.
  const { id, ...profile } = user;
  const shown = (await touchUser(id, profile)) || profile.name || profile.email;
  // The AI (speaking tasks, the summary in Analytics) needs the server's Anthropic key: without one the app simply
  // doesn't offer it. Speech is heard on the server when it has an OpenAI key, else by the browser itself.
  return (
    <TaskAppLoader
      user={{ ...profile, name: shown }}
      account={id}
      voice={!!process.env.ANTHROPIC_API_KEY}
      transcribe={!!process.env.ANTHROPIC_API_KEY && !!process.env.OPENAI_API_KEY}
      version={process.env.SITE_VERSION ?? ""}
    />
  );
}
