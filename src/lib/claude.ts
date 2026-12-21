import Anthropic from "@anthropic-ai/sdk";

/** What went wrong with a call to Claude, in the words the routes answer with and the clients word for the person. */
export type AiFailure = "not_configured" | "refused" | "busy" | "failed";

export class AiError extends Error {
  constructor(readonly kind: AiFailure) {
    super(kind);
  }
}

/** The errors worth another try, by their type: an error in the middle of a streamed answer has a type, but no status. */
const PASSING = new Set(["overloaded_error", "rate_limit_error", "api_error", "timeout_error"]);

/** An error the Anthropic SDK threw, in the app's terms. Anything else isn't Anthropic's and is thrown on as it is. */
export function failureOf(e: unknown): AiFailure {
  if (e instanceof Anthropic.AuthenticationError || e instanceof Anthropic.PermissionDeniedError) {
    console.error("Anthropic rejected the API key:", e.message);
    return "not_configured";
  }
  if (e instanceof Anthropic.RateLimitError || e instanceof Anthropic.InternalServerError || e instanceof Anthropic.APIConnectionError) {
    console.error("Anthropic is unavailable:", e.message);
    return "busy";
  }
  if (e instanceof Anthropic.APIError) {
    // Overloaded (529) and the like are worth another try; anything else is ours to fix.
    console.error(`Anthropic error ${e.status ?? e.type}:`, e.message);
    return (e.status ? e.status >= 500 : PASSING.has(e.type ?? "")) ? "busy" : "failed";
  }
  throw e;
}

/** The HTTP status each failure answers with (`limit`: not enough of the day's allowance left). */
export const statusOf = (kind: AiFailure | "limit") => (kind === "limit" ? 429 : kind === "refused" ? 422 : kind === "failed" ? 502 : 503);

/**
 * Hands over each whole entry of a list as the answer streams in (`{"tasks":[{…},{…}`), parsed, so the first can be used
 * before the next one is written.
 */
export function entries() {
  let text = "";
  let at = 0;
  let depth = 0;
  let quoted = false;
  let escaped = false;
  let start = -1;
  return (delta: string) => {
    text += delta;
    const out: unknown[] = [];
    for (; at < text.length; at++) {
      const c = text[at];
      if (quoted) {
        if (escaped) escaped = false;
        else if (c === "\\") escaped = true;
        else if (c === '"') quoted = false;
      } else if (c === '"') quoted = true;
      else if (c === "{" || c === "[") {
        depth++;
        if (depth === 3 && c === "{") start = at;
      } else if (c === "}" || c === "]") {
        if (depth === 3 && c === "}" && start >= 0) {
          try {
            out.push(JSON.parse(text.slice(start, at + 1)));
          } catch {
            // A broken entry is passed over.
          }
          start = -1;
        }
        depth--;
      }
    }
    return out;
  };
}
