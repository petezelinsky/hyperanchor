import type { NextRequest } from "next/server";
import { originFrom, resourceOf, SCOPES_SUPPORTED } from "@/lib/oauth";
import { openJson, preflight } from "@/lib/oauthHttp";

export const dynamic = "force-dynamic";

/**
 * Protected resource metadata (RFC 9728) for the connector at /mcp: which authorization server issues its tokens.
 * Answered at /.well-known/oauth-protected-resource/mcp (the form for a resource with a path) and at the bare address.
 */
export function GET(req: NextRequest) {
  const origin = originFrom(req.headers);
  return openJson({
    resource: resourceOf(origin),
    authorization_servers: [origin],
    scopes_supported: SCOPES_SUPPORTED,
    bearer_methods_supported: ["header"],
    resource_name: "Hyperanchor",
    resource_documentation: `${origin}/support#claude`,
  });
}

export const OPTIONS = preflight;
