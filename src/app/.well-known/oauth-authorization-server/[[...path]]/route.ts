import type { NextRequest } from "next/server";
import { originFrom, SCOPES_SUPPORTED } from "@/lib/oauth";
import { openJson, preflight } from "@/lib/oauthHttp";

export const dynamic = "force-dynamic";

/** Authorization server metadata (RFC 8414): where an app registers, asks the person, and gets its tokens. */
export function GET(req: NextRequest) {
  const origin = originFrom(req.headers);
  return openJson({
    issuer: origin,
    authorization_endpoint: `${origin}/oauth/authorize`,
    token_endpoint: `${origin}/oauth/token`,
    registration_endpoint: `${origin}/oauth/register`,
    revocation_endpoint: `${origin}/oauth/revoke`,
    scopes_supported: SCOPES_SUPPORTED,
    response_types_supported: ["code"],
    response_modes_supported: ["query"],
    grant_types_supported: ["authorization_code", "refresh_token"],
    token_endpoint_auth_methods_supported: ["none"],
    revocation_endpoint_auth_methods_supported: ["none"],
    code_challenge_methods_supported: ["S256"],
    service_documentation: `${origin}/support#claude`,
  });
}

export const OPTIONS = preflight;
