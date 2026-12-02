import Anthropic from "@anthropic-ai/sdk";

/** What went wrong with a call to Claude, in the words the routes answer with and the clients word for the person. */
export type AiFailure = "not_configured" | "refused" | "busy" | "failed";

export class AiError extends Error {
  constructor(readonly kind: AiFailure) {
    super(kind);
  }
}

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
    console.error(`Anthropic error ${e.status}:`, e.message);
    return e.status && e.status >= 500 ? "busy" : "failed";
  }
  throw e;
}

/** The HTTP status each failure answers with (`limit`: not enough of the day's allowance left). */
export const statusOf = (kind: AiFailure | "limit") => (kind === "limit" ? 429 : kind === "refused" ? 422 : kind === "failed" ? 502 : 503);
