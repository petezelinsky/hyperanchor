import { NextResponse, type NextRequest } from "next/server";
import { getToken } from "next-auth/jwt";
import { badRequest, currentUserId, isJson, notFound, unauthorized } from "@/lib/api";
import { sql } from "@/lib/db";
import { exchangeAppleCode, revokeAppleToken, appleBundleId } from "@/lib/identity";
import { revokeAll } from "@/lib/revocations";
import { renameUser } from "@/lib/users";
import { parseName } from "@/lib/validate";

/** Renames the account: `{ name }` → `{ name }`, the name shown from now on instead of the one from Google or Apple. */
export async function PATCH(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  if (!isJson(req)) return badRequest("JSON only");
  const parsed = parseName(await req.json().catch(() => null));
  if ("error" in parsed) return badRequest(parsed.error);
  if (!(await renameUser(userId, parsed.name))) return notFound();
  return NextResponse.json({ name: parsed.name });
}

/**
 * Deletes the account: every task and goal of the signed-in user, their profile (with what the agent remembers), their AI
 * usage counts and summaries, and every session and app token they signed in with until now (on every device). For Sign
 * in with Apple the token is revoked too (App Store guideline 5.1.1(v)): the iOS app sends a fresh `authorizationCode`,
 * the web keeps Apple's refresh token in its session. Data is deleted even if Apple can't be reached; `revoked` says how that went.
 */
export async function DELETE(req: NextRequest) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const body = await req.json().catch(() => null);

  let revoked: boolean | null = null; // null: nothing to revoke (Google)
  if (userId.startsWith("apple:")) {
    revoked = false;
    try {
      if (typeof body?.authorizationCode === "string" && body.authorizationCode) {
        await revokeAppleToken(await exchangeAppleCode(body.authorizationCode), appleBundleId());
        revoked = true;
      } else {
        const secureCookie = req.nextUrl.protocol === "https:" || req.headers.get("x-forwarded-proto") === "https";
        const session = await getToken({ req, secret: process.env.AUTH_SECRET, secureCookie });
        if (typeof session?.appleRefreshToken === "string" && process.env.AUTH_APPLE_ID) {
          await revokeAppleToken(session.appleRefreshToken, process.env.AUTH_APPLE_ID);
          revoked = true;
        }
      }
    } catch (e) {
      console.error("Apple token revocation failed:", e instanceof Error ? e.message : e);
    }
  }

  const deleted = await sql.begin(async (tx) => {
    const rows = await tx`delete from tasks where user_id = ${userId} returning id`;
    await tx`delete from ai_usage where user_id = ${userId}`;
    await tx`delete from ai_summaries where user_id = ${userId}`;
    // What the first agent kept, where there still is any (its letters and lists go with the tasks: db/schema.sql).
    const [first] = await tx`select to_regclass('agent_runs') is not null as there`;
    if (first.there) await tx`delete from agent_runs where user_id = ${userId}`;
    await tx`delete from goal_steps where user_id = ${userId}`;
    await tx`delete from goal_obstacles where user_id = ${userId}`;
    await tx`delete from goals where user_id = ${userId}`;
    // Apps connected through the connector (their refresh tokens go with them).
    await tx`delete from oauth_grants where user_id = ${userId}`;
    await tx`delete from oauth_codes where user_id = ${userId}`;
    // Every session and app token signed in until now stops working, on every device.
    await revokeAll(tx, userId);
    await tx`delete from users where id = ${userId}`;
    return rows.length;
  });
  return NextResponse.json({ deleted, revoked });
}
