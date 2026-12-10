import type { NextRequest } from "next/server";
import { addressHash, clientName, redirectUriAllowed, registerClient, SCOPE } from "@/lib/oauth";
import { openJson, preflight } from "@/lib/oauthHttp";

const fail = (error: string, description: string, status = 400) => openJson({ error, error_description: description }, status);

/**
 * Dynamic client registration (RFC 7591): an app (Claude, for one) registers itself before asking a person to connect.
 * Every app is a public client: it gets no secret and proves itself with PKCE instead.
 */
export async function POST(req: NextRequest) {
  if (!(req.headers.get("content-type") ?? "").toLowerCase().includes("application/json")) return fail("invalid_client_metadata", "Send the client metadata as JSON.");
  if (Number(req.headers.get("content-length") ?? 0) > 20_000) return fail("invalid_client_metadata", "The client metadata is too large.");
  const body = await req.json().catch(() => null);
  if (!body || typeof body !== "object" || Array.isArray(body)) return fail("invalid_client_metadata", "The client metadata must be a JSON object.");

  const uris = body.redirect_uris;
  if (!Array.isArray(uris) || uris.length < 1 || uris.length > 10) return fail("invalid_redirect_uri", "redirect_uris must list 1 to 10 addresses.");
  const bad = uris.find((u: unknown) => !redirectUriAllowed(u));
  if (bad !== undefined)
    return fail("invalid_redirect_uri", `Not an allowed redirect URI: ${String(bad).slice(0, 200)}. Use https, http on localhost or 127.0.0.1, or an app's own reverse-domain scheme (com.example.app:), without a fragment.`);
  const grants = body.grant_types ?? ["authorization_code", "refresh_token"];
  if (!Array.isArray(grants) || !grants.includes("authorization_code") || grants.some((g: unknown) => g !== "authorization_code" && g !== "refresh_token"))
    return fail("invalid_client_metadata", "grant_types may only be authorization_code and refresh_token.");
  const responses = body.response_types ?? ["code"];
  if (!Array.isArray(responses) || responses.some((r: unknown) => r !== "code")) return fail("invalid_client_metadata", "response_types may only be code.");

  const name = clientName(body.client_name);
  const client = await registerClient(name, [...new Set(uris as string[])], addressHash(req.headers));
  if (!client) return fail("temporarily_unavailable", "Too many registrations right now. Try again in a few minutes.", 429);
  return openJson(
    {
      client_id: client.id,
      client_id_issued_at: Math.floor(Date.now() / 1000),
      client_name: client.name,
      redirect_uris: client.redirectUris,
      grant_types: ["authorization_code", "refresh_token"],
      response_types: ["code"],
      token_endpoint_auth_method: "none",
      scope: SCOPE,
    },
    201,
  );
}

export const OPTIONS = preflight;
