import type { Metadata } from "next";
import { headers } from "next/headers";
import Link from "next/link";
import { redirect } from "next/navigation";
import { signInWithAppleToConnect, signInWithGoogleToConnect, signOutToConnect } from "@/app/actions";
import { appleWebEnabled, auth } from "@/auth";
import { Wordmark } from "@/components/Brand";
import { SignInButton } from "@/components/SignInButton";
import { signedInAt } from "@/lib/api";
import { backTo, destinationOf, getClient, isChallenge, knownDestination, originFrom, redirectMatches, resourceOf, sameResource, SCOPE, signConsent } from "@/lib/oauth";
import { stillValid } from "@/lib/revocations";
import { ConsentButtons } from "./ConsentButtons";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Connect an app — Hyperanchor", robots: { index: false, follow: false } };

type Query = Record<string, string | string[] | undefined>;

/**
 * Where an app (Claude, for one) asks a person to connect it (OAuth 2.1 authorization endpoint). Signed out, the person
 * signs in first and comes back here; signed in, they see what the app will be able to do and where they'll go next,
 * and allow it or not. Drawn by the server, in English, like the sign-in page.
 */
export default async function AuthorizePage({ searchParams }: { searchParams: Promise<Query> }) {
  const q = await searchParams;
  const one = (k: string) => (typeof q[k] === "string" ? (q[k] as string) : undefined);
  const origin = originFrom(await headers());

  const client = await getClient(one("client_id"));
  const redirectUri = one("redirect_uri");
  // Without a known app and an address it registered there is nowhere safe to send an answer, so it is said here.
  if (!client || !redirectUri || !redirectMatches(client.redirectUris, redirectUri)) return <Problem />;

  const state = one("state");
  const challenge = one("code_challenge");
  const resource = resourceOf(origin);
  const wrong: [string, string] | null =
    state !== undefined && state.length > 2000
      ? ["invalid_request", "state is too long."]
      : one("response_type") !== "code"
        ? ["unsupported_response_type", "Only response_type=code is supported."]
        : one("code_challenge_method") !== "S256" || !isChallenge(challenge)
          ? ["invalid_request", "PKCE is required: code_challenge with code_challenge_method=S256."]
          : one("resource") !== undefined && !sameResource(one("resource"), origin)
            ? ["invalid_target", `The resource must be ${resource}.`]
            : null;
  // A broken request goes back to the app only when it is one Hyperanchor knows; anywhere else, this page would be a
  // way to send people to any site, so it says so here instead.
  if (wrong) return knownDestination(redirectUri) ? redirect(backTo(redirectUri, { error: wrong[0], error_description: wrong[1], state })) : <Problem />;

  const returnTo = `/oauth/authorize?${new URLSearchParams(Object.entries(q).filter((e): e is [string, string] => typeof e[1] === "string"))}`;
  const session = await auth();
  const uid = session?.user?.id;
  const verified = knownDestination(redirectUri);
  const destination = destinationOf(redirectUri);
  if (!uid || !(await stillValid(uid, signedInAt(session)))) return <SignIn name={client.name} verified={verified} returnTo={returnTo} />;

  const ticket = await signConsent({ uid, clientId: client.id, redirectUri, challenge: challenge!, scope: SCOPE, resource, state }, origin);
  return <Consent name={client.name} verified={verified} destination={destination} email={session?.user?.email ?? ""} ticket={ticket} returnTo={returnTo} />;
}

function Frame({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex min-h-dvh justify-center px-5 pt-5 pb-10 sm:px-8 sm:pt-8">
      <div className="flex w-full max-w-[400px] flex-col">
        <header className="flex h-8 items-center">
          <Wordmark href="/" size={24} />
        </header>
        <main className="flex flex-1 flex-col justify-center py-10">{children}</main>
      </div>
    </div>
  );
}

/** What a connected app can do, said once for both steps. */
function Abilities() {
  return (
    <ul className="mt-5 flex flex-col gap-2 rounded-sm border border-line px-4 py-3.5 text-callout">
      <li className="flex gap-2.5">
        <span aria-hidden="true" className="text-ink-3">
          •
        </span>
        See your tasks and goals
      </li>
      <li className="flex gap-2.5">
        <span aria-hidden="true" className="text-ink-3">
          •
        </span>
        Add, change, complete and delete them
      </li>
    </ul>
  );
}

/** An app's name as the page says it: as is for a known app, in quotes for one that named itself. */
const called = (name: string, verified: boolean) => (verified ? name : `“${name}”`);

function SignIn({ name, verified, returnTo }: { name: string; verified: boolean; returnTo: string }) {
  return (
    <Frame>
      <h1 className="font-display text-[26px]/[32px] font-semibold tracking-[-0.02em] text-balance">Sign in to connect {called(name, verified)}</h1>
      <p className="mt-3 text-callout text-ink-2">
        {verified ? `${name} is asking` : `An app that calls itself “${name}” is asking`} to use your Hyperanchor. Sign in first, then choose whether to
        allow it.
      </p>
      <Abilities />
      <div className="mt-7 flex flex-col gap-2.5">
        {appleWebEnabled() && (
          <form action={signInWithAppleToConnect}>
            <input type="hidden" name="returnTo" value={returnTo} />
            <SignInButton provider="apple" />
          </form>
        )}
        <form action={signInWithGoogleToConnect}>
          <input type="hidden" name="returnTo" value={returnTo} />
          <SignInButton provider="google" />
        </form>
      </div>
      <p className="mt-5 text-caption text-ink-2">
        By continuing, you agree to the{" "}
        <Link href="/terms" className="whitespace-nowrap">
          Terms of Service
        </Link>{" "}
        and{" "}
        <Link href="/privacy" className="whitespace-nowrap">
          Privacy Policy
        </Link>
        .
      </p>
    </Frame>
  );
}

type ConsentProps = { name: string; verified: boolean; destination: string; email: string; ticket: string; returnTo: string };

function Consent({ name, verified, destination, email, ticket, returnTo }: ConsentProps) {
  const where = <strong className="inline-block max-w-full font-semibold break-words text-ink">{destination}</strong>;
  return (
    <Frame>
      <h1 className="font-display text-[26px]/[32px] font-semibold tracking-[-0.02em] text-balance">Allow {called(name, verified)} to use your Hyperanchor?</h1>
      {!verified && (
        <p className="mt-3 text-callout text-ink-2">
          Hyperanchor hasn’t verified this app: the name is the one it gave itself. If you allow it, you’ll go to {where}.
        </p>
      )}
      <p className="mt-3 text-callout text-ink-2">It will be able to:</p>
      <Abilities />
      <p className="mt-5 text-footnote text-ink-2">
        {verified ? <>After you allow it, you’ll go back to {where}. Only allow apps you trust.</> : <>Only allow it if you started connecting it yourself and you trust {where}.</>}{" "}
        You can disconnect it anytime in Settings.
      </p>
      <ConsentButtons ticket={ticket} />
      {email && (
        <form action={signOutToConnect} className="mt-6 flex flex-wrap items-center gap-x-1.5 text-caption text-ink-2">
          <input type="hidden" name="returnTo" value={returnTo} />
          <span>
            Signed in as <span className="text-ink">{email}</span>.
          </span>
          <button type="submit" className="cursor-pointer underline underline-offset-2 hover:text-ink">
            Use another account
          </button>
        </form>
      )}
    </Frame>
  );
}

function Problem() {
  return (
    <Frame>
      <h1 className="font-display text-[26px]/[32px] font-semibold tracking-[-0.02em] text-balance">This link can’t connect an app</h1>
      <p className="mt-3 text-callout text-ink-2">
        It is incomplete or no longer valid. Go back to the app you were connecting and start again. If it keeps happening, write to{" "}
        <a href="mailto:support@hyperanchor.app">support@hyperanchor.app</a>.
      </p>
      <Link href="/" className="mt-7 flex h-12 items-center justify-center rounded-full bg-primary text-callout font-medium text-on-primary no-underline hover:bg-primary-hover">
        Open Hyperanchor
      </Link>
    </Frame>
  );
}
