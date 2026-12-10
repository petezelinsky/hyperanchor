"use server";

import { signIn, signOut } from "@/auth";

export async function signInWithGoogle() {
  await signIn("google", { redirectTo: "/" });
}

export async function signInWithApple() {
  await signIn("apple", { redirectTo: "/" });
}

export async function signOutAction() {
  await signOut({ redirectTo: "/" });
}

/**
 * Where signing in returns to while an app (such as Claude) is being connected: only back to the consent page that
 * asked, never anywhere else.
 */
function connectReturn(form: FormData) {
  const to = form.get("returnTo");
  return typeof to === "string" && to.length <= 6000 && /^\/oauth\/authorize\?[\x21\x22\x24-\x5b\x5d-\x7e]*$/.test(to) ? to : "/";
}

export async function signInWithGoogleToConnect(form: FormData) {
  await signIn("google", { redirectTo: connectReturn(form) });
}

export async function signInWithAppleToConnect(form: FormData) {
  await signIn("apple", { redirectTo: connectReturn(form) });
}

/** "Use another account" on the consent page: signs out and comes back to it, to sign in again. */
export async function signOutToConnect(form: FormData) {
  await signOut({ redirectTo: connectReturn(form) });
}
