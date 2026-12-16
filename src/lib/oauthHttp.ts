import { NextResponse } from "next/server";

/**
 * Answers from the connector's OAuth and MCP addresses. Apps call them from their own servers, and some from a browser
 * page (an MCP inspector), so any origin may read them: nothing here rides on a cookie, every call carries its own token.
 * Nothing is kept by a browser or a proxy.
 */
export const OPEN_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, Accept, Mcp-Protocol-Version, Mcp-Session-Id, Last-Event-ID",
  "Access-Control-Expose-Headers": "WWW-Authenticate, Mcp-Session-Id, Mcp-Protocol-Version",
  "Access-Control-Max-Age": "86400",
  "Cache-Control": "no-store",
};

export const openJson = (body: unknown, status = 200, headers: Record<string, string> = {}) =>
  NextResponse.json(body, { status, headers: { ...OPEN_HEADERS, ...headers } });

export const preflight = () => new NextResponse(null, { status: 204, headers: OPEN_HEADERS });

/** The fields of a form-encoded body (how OAuth clients send them), or of a JSON one, which some send instead. */
export async function formFields(req: Request): Promise<Record<string, string> | null> {
  const type = (req.headers.get("content-type") ?? "").toLowerCase();
  try {
    if (type.includes("application/x-www-form-urlencoded")) return Object.fromEntries(new URLSearchParams(await req.text()));
    if (type.includes("application/json")) {
      const body = await req.json();
      if (!body || typeof body !== "object" || Array.isArray(body)) return null;
      return Object.fromEntries(Object.entries(body).filter(([, v]) => typeof v === "string")) as Record<string, string>;
    }
  } catch {
    return null;
  }
  return null;
}
