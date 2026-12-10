import type { NextRequest } from "next/server";
import { originFrom, revokeToken } from "@/lib/oauth";
import { formFields, openJson, preflight } from "@/lib/oauthHttp";

/** Token revocation (RFC 7009): an app disconnecting itself. Always 200, known token or not. */
export async function POST(req: NextRequest) {
  const f = await formFields(req);
  if (!f) return openJson({ error: "invalid_request", error_description: "Send the token form-encoded." }, 400);
  await revokeToken(f.token, originFrom(req.headers));
  return openJson({});
}

export const OPTIONS = preflight;
