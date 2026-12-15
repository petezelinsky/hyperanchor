import { ensureSchema, sql } from "./db";
import type { AppUser } from "./types";

/**
 * Records a signed-in visit: the first one adds the person, later ones refresh their profile and last visit
 * (a blank name or email never replaces a known one: Apple shares the name only once). Returns the name the person
 * gave themselves in Settings, if they did.
 */
export async function touchUser(id: string, user: AppUser): Promise<string | null> {
  try {
    await ensureSchema();
    const [row] = await sql<{ chosen: string | null }[]>`
      insert into users (id, email, name, image) values (${id}, ${user.email}, ${user.name}, ${user.image})
      on conflict (id) do update set
        email = coalesce(nullif(excluded.email, ''), users.email),
        name = coalesce(nullif(excluded.name, ''), users.name),
        image = coalesce(excluded.image, users.image),
        last_seen_at = now()
      returning chosen_name as chosen`;
    return row?.chosen || null;
  } catch (e) {
    // Never in the way of using the app.
    console.error("Couldn't record the visit", e);
    return null;
  }
}

/**
 * Saves the name the person typed in Settings → Account: from now on it's shown instead of the one they signed in with.
 * False when there is no such person (every visit adds them, so the account was just deleted, maybe on another device).
 */
export async function renameUser(id: string, name: string): Promise<boolean> {
  await ensureSchema();
  const rows = await sql`update users set chosen_name = ${name} where id = ${id} returning id`;
  return rows.length > 0;
}
