import { NextResponse, type NextRequest } from "next/server";
import { auth } from "@/auth";
import { isJson, signedInAt } from "@/lib/api";
import { backTo, createCode, getClient, originFrom, readConsent, redirectMatches } from "@/lib/oauth";
import { stillValid } from "@/lib/revocations";

const no = (error: string, status = 400) => NextResponse.json({ error }, { status, headers: { "Cache-Control": "no-store" } });

/**
 * The person's answer on the consent page: `{ ticket, allow }`. Only from this site's own page (Fetch Metadata and the
 * Origin header say so), only by the person the page was shown to, and only for exactly what it showed (the signed
 * ticket). Answers where to go next: back to the app, with a one-time code or with "access_denied".
 */
export async function POST(req: NextRequest) {
  const origin = originFrom(req.headers);
  const site = req.headers.get("sec-fetch-site");
  const from = req.headers.get("origin");
  if ((site && site !== "same-origin") || (from && from !== origin)) return no("Forbidden", 403);
  if (!isJson(req)) return no("JSON only");
  const body = await req.json().catch(() => null);
  const request = await readConsent(body?.ticket, origin);
  if (!request) return no("This page has expired. Reload it and try again.");

  const session = await auth();
  const uid = session?.user?.id;
  if (!uid || uid !== request.uid || !(await stillValid(uid, signedInAt(session)))) return no("Signed out", 401);
  const client = await getClient(request.clientId);
  if (!client || !redirectMatches(client.redirectUris, request.redirectUri)) return no("The app is no longer registered.");

  if (body.allow !== true) {
    return NextResponse.json({ redirect: backTo(request.redirectUri, { error: "access_denied", error_description: "The person did not allow access.", state: request.state }) });
  }
  const code = await createCode(request);
  if (!code) return no("This page was already answered. Go back to the app and connect again.", 409);
  return NextResponse.json({ redirect: backTo(request.redirectUri, { code, state: request.state }) }, { headers: { "Cache-Control": "no-store" } });
}
