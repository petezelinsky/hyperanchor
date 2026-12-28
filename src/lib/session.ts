import { cache } from "react";
import { auth } from "@/auth";
import { signedInAt } from "./api";
import { ensureSchema } from "./db";
import { stillValid } from "./revocations";

/** A session from before the account was deleted is no session: it signs in afresh (and never brings the account back). */
async function live(id: string, session: unknown) {
  try {
    await ensureSchema();
    return await stillValid(id, signedInAt(session));
  } catch {
    return true; // the database being slow never locks anyone out of the page; the API checks again
  }
}

/** Who is signed in, for a page the server draws (null: nobody). Asked once however many parts of the page want to know. */
export const whoIs = cache(async () => {
  const session = await auth();
  const id = session?.user?.id;
  if (!id || !(await live(id, session))) return null;
  const { name, email, image } = session.user!;
  return { id, name: name ?? "", email: email ?? "", image: image ?? null };
});
