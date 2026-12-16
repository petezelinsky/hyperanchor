import type { NextRequest } from "next/server";
import { exchangeCode, originFrom, refreshTokens } from "@/lib/oauth";
import { formFields, openJson, preflight } from "@/lib/oauthHttp";

/** The client id from HTTP Basic, for an app that sends it there (its secret, if any, means nothing: every app here is public). */
function basicClientId(req: NextRequest) {
  const h = req.headers.get("authorization") ?? "";
  if (!h.toLowerCase().startsWith("basic ")) return undefined;
  try {
    const [id] = Buffer.from(h.slice(6).trim(), "base64").toString("utf8").split(":");
    return id ? decodeURIComponent(id) : undefined;
  } catch {
    return undefined;
  }
}

/** The token endpoint: a code from the person's yes, or a refresh token, traded for new tokens. */
export async function POST(req: NextRequest) {
  const f = await formFields(req);
  if (!f) return openJson({ error: "invalid_request", error_description: "Send the parameters form-encoded (application/x-www-form-urlencoded)." }, 400);
  const origin = originFrom(req.headers);
  const clientId = f.client_id ?? basicClientId(req);
  const answer =
    f.grant_type === "authorization_code"
      ? await exchangeCode({ code: f.code, clientId, redirectUri: f.redirect_uri, verifier: f.code_verifier, resource: f.resource }, origin)
      : f.grant_type === "refresh_token"
        ? await refreshTokens({ token: f.refresh_token, clientId }, origin)
        : { status: 400, body: { error: "unsupported_grant_type", error_description: "Use authorization_code or refresh_token." } };
  return openJson(answer.body, answer.status, { Pragma: "no-cache" });
}

export const OPTIONS = preflight;
