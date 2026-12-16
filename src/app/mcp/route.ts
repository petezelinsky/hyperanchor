import type { NextRequest } from "next/server";
import { INSTRUCTIONS, ToolError, TOOLS, toolByName } from "@/lib/mcp";
import { connectorUser, originFrom, resourceMetadataUrl } from "@/lib/oauth";
import { OPEN_HEADERS, openJson, preflight } from "@/lib/oauthHttp";

/**
 * The connector: a remote MCP server (Streamable HTTP, stateless, JSON answers) that apps such as Claude call with the
 * access token a person's yes gave them (/oauth/authorize). Without a valid token it answers 401 and points to its
 * metadata, which is how an app finds out where to ask.
 */

const VERSIONS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];
const BODY_MAX = 1_000_000;

type Message = { jsonrpc?: unknown; id?: unknown; method?: unknown; params?: unknown };

function challenge(origin: string, tokenGiven: boolean) {
  const error = tokenGiven ? `, error="invalid_token", error_description="The access token is not valid or has expired"` : "";
  return openJson(
    { error: tokenGiven ? "invalid_token" : "unauthorized", error_description: "Connect Hyperanchor first: a Bearer access token is required." },
    401,
    { "WWW-Authenticate": `Bearer resource_metadata="${resourceMetadataUrl(origin)}"${error}` },
  );
}

const rpcError = (id: unknown, code: number, message: string) => ({ jsonrpc: "2.0", id: id ?? null, error: { code, message } });
const rpcResult = (id: unknown, result: unknown) => ({ jsonrpc: "2.0", id, result });

async function answer(userId: string, m: Message) {
  const params = m.params && typeof m.params === "object" && !Array.isArray(m.params) ? (m.params as Record<string, unknown>) : {};
  switch (m.method) {
    case "initialize": {
      const asked = params.protocolVersion;
      return rpcResult(m.id, {
        protocolVersion: typeof asked === "string" && VERSIONS.includes(asked) ? asked : VERSIONS[0],
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: "hyperanchor", title: "Hyperanchor", version: "1.0.0", websiteUrl: "https://hyperanchor.app" },
        instructions: INSTRUCTIONS,
      });
    }
    case "ping":
      return rpcResult(m.id, {});
    case "tools/list":
      return rpcResult(m.id, {
        tools: TOOLS.map(({ name, title, description, inputSchema, annotations }) => ({ name, title, description, inputSchema, annotations })),
      });
    case "tools/call": {
      const tool = typeof params.name === "string" ? toolByName.get(params.name) : undefined;
      if (!tool) return rpcError(m.id, -32602, `Unknown tool: ${String(params.name).slice(0, 100)}. Tools: ${TOOLS.map((t) => t.name).join(", ")}.`);
      const args = params.arguments ?? {};
      if (!args || typeof args !== "object" || Array.isArray(args)) return rpcError(m.id, -32602, "arguments must be an object.");
      try {
        const out = await tool.run(userId, args as Record<string, unknown>);
        return rpcResult(m.id, { content: [{ type: "text", text: JSON.stringify(out) }], isError: false });
      } catch (e) {
        if (e instanceof ToolError) return rpcResult(m.id, { content: [{ type: "text", text: e.message }], isError: true });
        console.error(`Connector tool ${tool.name} failed`, e);
        return rpcResult(m.id, { content: [{ type: "text", text: "Hyperanchor couldn't do that just now (a problem on its side). Try again in a moment." }], isError: true });
      }
    }
    default:
      return rpcError(m.id, -32601, `Method not found: ${String(m.method).slice(0, 100)}`);
  }
}

export async function POST(req: NextRequest) {
  const origin = originFrom(req.headers);
  const authorization = req.headers.get("authorization");
  const userId = await connectorUser(authorization, origin);
  if (!userId) return challenge(origin, !!authorization);

  if (Number(req.headers.get("content-length") ?? 0) > BODY_MAX) return openJson(rpcError(null, -32600, "The request is too large."), 413);
  const raw = await req.text();
  if (raw.length > BODY_MAX) return openJson(rpcError(null, -32600, "The request is too large."), 413);
  let body: unknown;
  try {
    body = JSON.parse(raw);
  } catch {
    return openJson(rpcError(null, -32700, "Parse error: the body must be JSON-RPC 2.0."), 400);
  }

  // One message, or a batch of them (2025-03-26). Notifications and responses need no answer.
  const batch = Array.isArray(body);
  const messages = (batch ? body : [body]) as unknown[];
  if (!messages.length || messages.length > 50) return openJson(rpcError(null, -32600, "Invalid request."), 400);
  const answers = [];
  for (const m of messages) {
    if (!m || typeof m !== "object" || (m as Message).jsonrpc !== "2.0") {
      answers.push(rpcError((m as Message | null)?.id, -32600, "Invalid request: not JSON-RPC 2.0."));
      continue;
    }
    const msg = m as Message;
    if (typeof msg.method !== "string" || msg.id === undefined || msg.id === null) continue;
    answers.push(await answer(userId, msg));
  }
  if (!answers.length) return new Response(null, { status: 202, headers: OPEN_HEADERS });
  return openJson(batch ? answers : answers[0]);
}

/** No stream to listen to and no session to end: this server answers each POST on its own. */
async function notHere(req: NextRequest) {
  const origin = originFrom(req.headers);
  const authorization = req.headers.get("authorization");
  if (!(await connectorUser(authorization, origin))) return challenge(origin, !!authorization);
  return openJson(rpcError(null, -32000, "Method not allowed: send JSON-RPC messages with POST."), 405, { Allow: "POST, OPTIONS" });
}

export const GET = notHere;
export const DELETE = notHere;
export const OPTIONS = preflight;
