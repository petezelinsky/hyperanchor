import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { SignInScreen } from "@/components/SignInScreen";
import { whoIs } from "@/lib/session";
import { langOf } from "@/lib/site";

export const metadata: Metadata = { title: "Sign in — Hyperanchor", robots: { index: false } };

/** hyperanchor.app/signin: where "Sign in" on the main page leads, and where a sign-in that failed comes back to. */
export default async function SignIn({ searchParams }: { searchParams: Promise<{ error?: string; lang?: string }> }) {
  if (await whoIs()) redirect("/");
  const { error, lang } = await searchParams;
  return <SignInScreen error={!!error} lang={await langOf(lang)} />;
}
