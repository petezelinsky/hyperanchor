import type { Metadata } from "next";
import { Landing } from "@/components/home/Landing";
import { whoIs } from "@/lib/session";
import { langOf } from "@/lib/site";

export const metadata: Metadata = { title: "Hyperanchor", alternates: { canonical: "/" } };

/** The main page at an address of its own, for whoever is signed in and gets the app at hyperanchor.app. */
export default async function About({ searchParams }: { searchParams: Promise<{ lang?: string }> }) {
  return <Landing lang={await langOf((await searchParams).lang)} inside={!!(await whoIs())} />;
}
