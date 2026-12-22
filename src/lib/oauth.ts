import { createHash, createHmac, hkdfSync, randomBytes, randomUUID, timingSafeEqual } from "node:crypto";
import { jwtVerify, SignJWT } from "jose";
import { ensureSchema, sql } from "./db";
import { stillValid } from "./revocations";

/**
 * The OAuth 2.1 authorization server behind the connector (/mcp), so apps such as Claude can work with a person's tasks
 * and goals once that person says yes:
 * - an app registers itself (dynamic client registration, RFC 7591) as a public client: no secret, PKCE (S256) instead;
 * - the person signs in and allows it on /oauth/authorize, which sends them back to the app with a one-time code;
 * - the app trades the code (with its PKCE verifier) for an access token and a refresh token on /oauth/token.
 *
 * Access tokens are hour-long JWTs signed with a key of their own (derived from AUTH_SECRET, like the iOS token's), for
 * the connector only (their audience is its address), and every use checks the grant they belong to, so disconnecting
 * an app in Settings or deleting the account stops it at once. Refresh tokens and codes are random and kept as hashes;
 * a refresh token works once (each use gives a new one).
 */

/** What a connected app may do: read and change the person's tasks and goals. One permission, said plainly on the consent page. */
export const SCOPE = "tasks";
export const SCOPES_SUPPORTED = [SCOPE, "offline_access"];

export const ACCESS_SECONDS = 3600;
const REFRESH_DAYS = 90;
const CODE_SECONDS = 600;
const CONSENT_SECONDS = 900;
/** A refresh token used again this soon after it was replaced is taken for the app retrying, not for a stolen copy. */
const REUSE_GRACE_SECONDS = 60;
/** Registrations accepted per hour from one address, and from everyone together: far above real use, a guard against a script. */
const REGISTRATIONS_PER_ADDRESS = 20;
const REGISTRATIONS_PER_HOUR = 5000;

export const MCP_PATH = "/mcp";
export const resourceOf = (origin: string) => `${origin}${MCP_PATH}`;
export const resourceMetadataUrl = (origin: string) => `${origin}/.well-known/oauth-protected-resource${MCP_PATH}`;
/** Whether an app means this connector: its address, with or without a slash at the end. */
export const sameResource = (v: unknown, origin: string) => v === resourceOf(origin) || v === `${resourceOf(origin)}/`;

const HOST_RE = /^[a-z0-9.-]+(:\d{1,5})?$/i;
const LOOPBACK = new Set(["localhost", "127.0.0.1", "[::1]"]);

/** This site's address as the request reached it (hyperanchor.app in production, a preview's own, localhost in development). */
export function originFrom(h: Headers): string {
  const host = (h.get("x-forwarded-host") ?? h.get("host") ?? "").split(",")[0].trim();
  if (!HOST_RE.test(host)) return "https://hyperanchor.app";
  const local = LOOPBACK.has(host.replace(/:\d+$/, ""));
  const proto = (h.get("x-forwarded-proto") ?? "").split(",")[0].trim();
  return `${proto === "http" || (!proto && local) ? "http" : "https"}://${host}`;
}

export const newSecret = () => randomBytes(32).toString("base64url");
const digest = (s: string) => createHash("sha256").update(s).digest("hex");

// ── Keys ──

const keys = new Map<string, { secret: string; key: Uint8Array }>();

/** An HMAC key of its own for each use, derived from AUTH_SECRET (never the key Auth.js or the iOS token uses). */
function keyFor(use: "access" | "consent" | "address") {
  const secret = process.env.AUTH_SECRET;
  if (!secret) throw new Error("AUTH_SECRET is not set");
  const hit = keys.get(use);
  if (hit?.secret === secret) return hit.key;
  const key = new Uint8Array(hkdfSync("sha256", secret, "", `hyperanchor connector ${use} v1`, 32));
  keys.set(use, { secret, key });
  return key;
}

// ── Checks ──

const VERIFIER_RE = /^[A-Za-z0-9\-._~]{43,128}$/;
const CHALLENGE_RE = /^[A-Za-z0-9\-_]{43}$/;

export const isChallenge = (v: unknown): v is string => typeof v === "string" && CHALLENGE_RE.test(v);

/** Whether the verifier the app sends now is the one it made the challenge from (PKCE, S256). */
export function pkceMatches(verifier: unknown, challenge: string) {
  if (typeof verifier !== "string" || !VERIFIER_RE.test(verifier)) return false;
  const made = Buffer.from(createHash("sha256").update(verifier).digest("base64url"));
  const want = Buffer.from(challenge);
  return made.length === want.length && timingSafeEqual(made, want);
}

/** Addresses no app may be sent back to: they would run code here or read local files instead of opening an app. */
const BLOCKED_SCHEMES = new Set(["javascript:", "data:", "file:", "vbscript:", "blob:", "about:", "filesystem:", "view-source:", "ftp:", "ws:", "wss:", "mailto:", "tel:", "sms:"]);

/** Code editors with MCP that open their own plain scheme (cursor://…), which only that editor answers. */
const EDITOR_SCHEMES = new Set(["cursor:", "vscode:", "vscode-insiders:"]);

/**
 * Whether an app may register this address to be sent back to: https anywhere, http only on this computer (loopback,
 * for apps on the desktop such as Claude Code), or an app's own reverse-domain scheme such as com.example.app:
 * (RFC 8252 §7.1; a scheme without a dot could be one the system itself answers, like a browser's, so only a few code
 * editors' own are let through); never a fragment.
 */
export function redirectUriAllowed(v: unknown): v is string {
  if (typeof v !== "string" || v.length > 2000 || /\s/.test(v)) return false;
  let u: URL;
  try {
    u = new URL(v);
  } catch {
    return false;
  }
  if (u.hash || v.includes("#") || u.username || u.password) return false;
  if (u.protocol === "https:") return !!u.hostname;
  if (u.protocol === "http:") return LOOPBACK.has(u.hostname);
  return (/^[a-z][a-z0-9+-]*(\.[a-z0-9+-]+)+:$/.test(u.protocol) || EDITOR_SCHEMES.has(u.protocol)) && !BLOCKED_SCHEMES.has(u.protocol);
}

/**
 * Whether the address an authorization asks to go back to is one the app registered: exactly, or (an app on this
 * computer, which gets a new port each time) the same loopback address on any port (RFC 8252 §7.3).
 */
export function redirectMatches(registered: string[], given: string) {
  if (registered.includes(given)) return true;
  let g: URL;
  try {
    g = new URL(given);
  } catch {
    return false;
  }
  if (g.protocol !== "http:" || !LOOPBACK.has(g.hostname)) return false;
  return registered.some((r) => {
    try {
      const u = new URL(r);
      return u.protocol === "http:" && u.hostname === g.hostname && u.pathname === g.pathname && u.search === g.search;
    } catch {
      return false;
    }
  });
}

/** How the consent page names where the person goes after they say yes: the site, or an app on their device. */
export function destinationOf(redirectUri: string) {
  const u = new URL(redirectUri);
  if (u.protocol === "https:") return u.host;
  return u.protocol === "http:" ? "an app on this computer" : "an app on this device";
}

/** Sites whose apps may call themselves what they like: a code sent there can only reach that company's own app. */
const KNOWN_HOSTS = new Set(["claude.ai", "claude.com"]);

/** Whether the answer goes to Claude itself: its site, and with it its apps. (Claude Code answers on this computer.) */
const toClaude = (u: URL) => u.protocol === "https:" && KNOWN_HOSTS.has(u.hostname);

/**
 * Whether the answer goes somewhere Hyperanchor knows: Claude's own sites, or an app on this computer (Claude Code).
 * Anyone can register an app and call it anything, so for every other destination the consent page says the app is
 * unverified and names where it will send the person, and a broken link stops here instead of leading away.
 */
export function knownDestination(redirectUri: string) {
  const u = new URL(redirectUri);
  return toClaude(u) || (u.protocol === "http:" && LOOPBACK.has(u.hostname));
}

/** The address an authorization sends the person back to, with the answer added to it (and any query it had kept). */
export function backTo(redirectUri: string, params: Record<string, string | undefined>) {
  const u = new URL(redirectUri);
  for (const [k, v] of Object.entries(params)) if (v !== undefined) u.searchParams.set(k, v);
  return u.toString();
}

// ── Apps ──

export type Client = { id: string; name: string; redirectUris: string[] };

export async function getClient(id: unknown): Promise<Client | null> {
  if (typeof id !== "string" || !id || id.length > 100) return null;
  await ensureSchema();
  const [row] = await sql<Client[]>`select id, name, redirect_uris as "redirectUris" from oauth_clients where id = ${id}`;
  return row ?? null;
}

/** A plain one-line name for the consent page and Settings: what the app calls itself, trimmed. */
export function clientName(v: unknown) {
  const name = typeof v === "string" ? v.replace(/[\u0000-\u001F\u007F-\u009F​-‏‪-‮⁦-⁩]/g, "").replace(/\s+/g, " ").trim() : "";
  return name.slice(0, 100) || "An app";
}

/** The address a request came from (Vercel sets these itself), as an HMAC: enough to count by, not to read back. */
export function addressHash(h: Headers) {
  const ip = (h.get("x-real-ip") ?? h.get("x-forwarded-for")?.split(",")[0] ?? "").trim() || "unknown";
  return createHmac("sha256", keyFor("address")).update(ip).digest("hex");
}

/** Registers an app (RFC 7591); null when registrations are coming in faster than any real use would send them. */
export async function registerClient(name: string, redirectUris: string[], ipHash: string): Promise<Client | null> {
  await ensureSchema();
  // Housekeeping first, a little at a time: codes long expired, and apps registered more than a day ago that nobody
  // ever connected (each fresh connection registers a new app).
  await sql`delete from oauth_codes where expires_at < now() - interval '1 day'`;
  await sql`
    delete from oauth_clients c
    where c.created_at < now() - interval '1 day'
      and not exists (select 1 from oauth_grants g where g.client_id = c.id)
      and not exists (select 1 from oauth_codes k where k.client_id = c.id)`;
  const [{ recent, mine }] = await sql<{ recent: number; mine: number }[]>`
    select count(*)::int as recent, count(*) filter (where ip_hash = ${ipHash})::int as mine
    from oauth_clients where created_at > now() - interval '1 hour'`;
  if (recent >= REGISTRATIONS_PER_HOUR || mine >= REGISTRATIONS_PER_ADDRESS) return null;
  const id = randomUUID();
  await sql`insert into oauth_clients (id, name, redirect_uris, ip_hash) values (${id}, ${name}, ${redirectUris}, ${ipHash})`;
  return { id, name, redirectUris };
}

// ── The person's yes ──

/** What the consent page was shown for, signed, so the yes can only be for exactly that and only by that person. */
export type ConsentRequest = { uid: string; clientId: string; redirectUri: string; challenge: string; scope: string; resource: string; state?: string };
/** A ticket read back: what it was signed for, and its own id (one yes, one code). */
export type ConsentTicket = ConsentRequest & { id: string };

export async function signConsent(r: ConsentRequest, origin: string) {
  return new SignJWT({ cid: r.clientId, ru: r.redirectUri, cc: r.challenge, sc: r.scope, rs: r.resource, ...(r.state === undefined ? {} : { st: r.state }) })
    .setProtectedHeader({ alg: "HS256", typ: "JWT" })
    .setSubject(r.uid)
    .setIssuer(origin)
    .setAudience("hyperanchor-consent")
    .setJti(randomUUID())
    .setIssuedAt()
    .setExpirationTime(`${CONSENT_SECONDS}s`)
    .sign(keyFor("consent"));
}

export async function readConsent(ticket: unknown, origin: string): Promise<ConsentTicket | null> {
  if (typeof ticket !== "string" || ticket.length > 8000) return null;
  try {
    const { payload: p } = await jwtVerify(ticket, keyFor("consent"), { issuer: origin, audience: "hyperanchor-consent", algorithms: ["HS256"] });
    if (typeof p.sub !== "string" || typeof p.cid !== "string" || typeof p.ru !== "string" || typeof p.cc !== "string" || typeof p.sc !== "string" || typeof p.rs !== "string")
      return null;
    if (typeof p.jti !== "string" || !p.jti) return null;
    return { id: p.jti, uid: p.sub, clientId: p.cid, redirectUri: p.ru, challenge: p.cc, scope: p.sc, resource: p.rs, state: typeof p.st === "string" ? p.st : undefined };
  } catch {
    return null;
  }
}

/** The one-time code for a yes, good for ten minutes; null when this consent page was already answered with a yes. */
export async function createCode(r: ConsentTicket) {
  const code = newSecret();
  const rows = await sql`
    insert into oauth_codes (hash, client_id, user_id, redirect_uri, challenge, scope, resource, expires_at, ticket)
    values (${digest(code)}, ${r.clientId}, ${r.uid}, ${r.redirectUri}, ${r.challenge}, ${r.scope}, ${r.resource}, now() + make_interval(secs => ${CODE_SECONDS}), ${r.id})
    on conflict (ticket) do nothing
    returning hash`;
  return rows.length ? code : null;
}

// ── Tokens ──

export type TokenAnswer = { status: number; body: Record<string, unknown> };

const fail = (error: string, description: string, status = 400): TokenAnswer => ({ status, body: { error, error_description: description } });

async function issue(grantId: string, userId: string, clientId: string, scope: string, origin: string): Promise<Record<string, unknown>> {
  const refresh = newSecret();
  await sql`insert into oauth_refresh (hash, grant_id, expires_at) values (${digest(refresh)}, ${grantId}, now() + make_interval(days => ${REFRESH_DAYS}))`;
  const access = await new SignJWT({ gid: grantId, client_id: clientId, scope })
    .setProtectedHeader({ alg: "HS256", typ: "at+jwt" })
    .setSubject(userId)
    .setIssuer(origin)
    .setAudience(resourceOf(origin))
    .setIssuedAt()
    .setExpirationTime(`${ACCESS_SECONDS}s`)
    .sign(keyFor("access"));
  return { access_token: access, token_type: "Bearer", expires_in: ACCESS_SECONDS, refresh_token: refresh, scope };
}

type CodeRow = { clientId: string; userId: string; redirectUri: string; challenge: string; scope: string; resource: string; live: boolean; made: number };

/** The code a yes gave, traded for tokens (grant_type=authorization_code). A code works once; used again, it ends what it gave. */
export async function exchangeCode(p: { code: unknown; clientId: unknown; redirectUri: unknown; verifier: unknown; resource: unknown }, origin: string): Promise<TokenAnswer> {
  if (typeof p.code !== "string" || !p.code || p.code.length > 200) return fail("invalid_request", "code is missing.");
  if (typeof p.clientId !== "string" || !p.clientId) return fail("invalid_request", "client_id is missing.");
  if (typeof p.redirectUri !== "string" || !p.redirectUri) return fail("invalid_request", "redirect_uri is missing.");
  if (typeof p.verifier !== "string" || !p.verifier) return fail("invalid_request", "code_verifier is missing (PKCE is required).");
  await ensureSchema();
  const hash = digest(p.code);
  const [row] = await sql<CodeRow[]>`
    update oauth_codes set used_at = now() where hash = ${hash} and used_at is null
    returning client_id as "clientId", user_id as "userId", redirect_uri as "redirectUri", challenge, scope, resource, expires_at > now() as live,
      extract(epoch from expires_at)::float8 - ${CODE_SECONDS} as made`;
  if (!row) {
    // Used before: whatever it gave stops working too (RFC 6749 §4.1.2), in case the first use wasn't the app's.
    await sql`update oauth_grants set revoked_at = now() where revoked_at is null and id = (select grant_id from oauth_codes where hash = ${hash})`;
    return fail("invalid_grant", "The code is not valid or was already used.");
  }
  if (!row.live) return fail("invalid_grant", "The code has expired. Connect again.");
  if (row.clientId !== p.clientId) return fail("invalid_grant", "The code was issued to another client.");
  if (row.redirectUri !== p.redirectUri) return fail("invalid_grant", "redirect_uri does not match the authorization request.");
  if (!pkceMatches(p.verifier, row.challenge)) return fail("invalid_grant", "code_verifier does not match the code_challenge.");
  if ((p.resource !== undefined && !sameResource(p.resource, origin)) || row.resource !== resourceOf(origin)) return fail("invalid_target", `The resource must be ${resourceOf(origin)}.`);
  // The account was deleted after the yes: nothing it said counts any more.
  if (!(await stillValid(row.userId, Math.floor(row.made)))) return fail("invalid_grant", "The connection has ended. Connect again.");

  const grantId = randomUUID();
  await sql.begin(async (tx) => {
    // One connection per app and person: a new yes replaces the one before it.
    await tx`update oauth_grants set revoked_at = now() where user_id = ${row.userId} and client_id = ${row.clientId} and revoked_at is null`;
    await tx`insert into oauth_grants (id, user_id, client_id, scope, resource, used_at) values (${grantId}, ${row.userId}, ${row.clientId}, ${row.scope}, ${row.resource}, now())`;
    await tx`update oauth_codes set grant_id = ${grantId} where hash = ${hash}`;
  });
  return { status: 200, body: await issue(grantId, row.userId, row.clientId, row.scope, origin) };
}

type GrantRow = { id: string; userId: string; clientId: string; scope: string; created: number };

/** A refresh token traded for new tokens (grant_type=refresh_token): the old one stops working, the answer carries the new one. */
export async function refreshTokens(p: { token: unknown; clientId: unknown }, origin: string): Promise<TokenAnswer> {
  if (typeof p.token !== "string" || !p.token || p.token.length > 200) return fail("invalid_request", "refresh_token is missing.");
  if (p.clientId !== undefined && typeof p.clientId !== "string") return fail("invalid_request", "client_id is not valid.");
  await ensureSchema();
  const hash = digest(p.token);
  const [row] = await sql<GrantRow[]>`
    update oauth_refresh r set replaced_at = now()
    from oauth_grants g
    where r.hash = ${hash} and r.replaced_at is null and r.expires_at > now()
      and g.id = r.grant_id and g.revoked_at is null and g.resource = ${resourceOf(origin)}
      ${typeof p.clientId === "string" ? sql`and g.client_id = ${p.clientId}` : sql``}
    returning g.id, g.user_id as "userId", g.client_id as "clientId", g.scope, extract(epoch from g.created_at)::float8 as created`;
  if (!row) {
    // A token used again well after it was replaced was copied: the connection it belongs to ends.
    await sql`
      update oauth_grants set revoked_at = now()
      where revoked_at is null and id = (
        select grant_id from oauth_refresh
        where hash = ${hash} and replaced_at < now() - make_interval(secs => ${REUSE_GRACE_SECONDS}))`;
    return fail("invalid_grant", "The refresh token is not valid. Connect again.");
  }
  if (!(await stillValid(row.userId, Math.floor(row.created)))) {
    await sql`update oauth_grants set revoked_at = now() where id = ${row.id}`;
    return fail("invalid_grant", "The connection has ended. Connect again.");
  }
  // Replaced tokens are kept a day (to notice one used again), then let go.
  await sql`delete from oauth_refresh where grant_id = ${row.id} and replaced_at < now() - interval '1 day'`;
  await sql`update oauth_grants set used_at = now() where id = ${row.id}`;
  return { status: 200, body: await issue(row.id, row.userId, row.clientId, row.scope, origin) };
}

/** Ends the connection a token belongs to (RFC 7009): an access token or a refresh token, whichever it is. Unknown tokens are let be. */
export async function revokeToken(token: unknown, origin: string) {
  if (typeof token !== "string" || !token || token.length > 8000) return;
  await ensureSchema();
  const access = await readAccessToken(token, origin);
  const grantId = access?.gid ?? (await sql<{ grantId: string }[]>`select grant_id as "grantId" from oauth_refresh where hash = ${digest(token)}`)[0]?.grantId;
  if (grantId) await endGrant(grantId);
}

/** Ends a connection: its tokens, and any code the same person gave the same app that it hasn't traded yet. */
async function endGrant(grantId: string) {
  await sql.begin(async (tx) => {
    const [grant] = await tx<{ userId: string; clientId: string }[]>`
      update oauth_grants set revoked_at = now() where id = ${grantId} and revoked_at is null
      returning user_id as "userId", client_id as "clientId"`;
    await tx`delete from oauth_refresh where grant_id = ${grantId}`;
    if (grant) await tx`update oauth_codes set used_at = now() where user_id = ${grant.userId} and client_id = ${grant.clientId} and used_at is null`;
  });
}

async function readAccessToken(token: string, origin: string): Promise<{ sub: string; gid: string; iat: number } | null> {
  try {
    const { payload: p } = await jwtVerify(token, keyFor("access"), { issuer: origin, audience: resourceOf(origin), algorithms: ["HS256"], typ: "at+jwt" });
    if (typeof p.sub !== "string" || !p.sub || typeof p.gid !== "string" || p.scope !== SCOPE) return null;
    return { sub: p.sub, gid: p.gid, iat: typeof p.iat === "number" ? p.iat : 0 };
  } catch {
    return null;
  }
}

/**
 * The person an access token acts for, or null: the token must be valid for this connector, its connection still on
 * (not disconnected), and the person's sign-ins still counting (not ended by deleting the account).
 */
export async function connectorUser(authorization: string | null, origin: string): Promise<string | null> {
  if (!authorization?.toLowerCase().startsWith("bearer ")) return null;
  const token = await readAccessToken(authorization.slice(7).trim(), origin);
  if (!token) return null;
  await ensureSchema();
  const [grant] = await sql<{ userId: string; fresh: boolean }[]>`
    select user_id as "userId", coalesce(used_at > now() - interval '10 minutes', false) as fresh
    from oauth_grants where id = ${token.gid} and revoked_at is null`;
  if (!grant || grant.userId !== token.sub) return null;
  if (!(await stillValid(token.sub, token.iat))) return null;
  // When it was last used, for Settings: written at most every ten minutes.
  if (!grant.fresh) await sql`update oauth_grants set used_at = now() where id = ${token.gid}`;
  return token.sub;
}

// ── Settings ──

/** `claude`: it is Claude itself, and not another app that uses the connector (Claude Code, Cursor). */
export type Connection = { id: string; name: string; claude: boolean; connectedAt: string; usedAt: string | null };

/** The apps a person has connected and not disconnected (one whose refresh token ran out has ended by itself). */
export async function connectionsOf(userId: string): Promise<Connection[]> {
  await ensureSchema();
  const rows = await sql<(Omit<Connection, "claude"> & Pick<Client, "redirectUris">)[]>`
    select g.id, c.name, c.redirect_uris as "redirectUris", g.created_at as "connectedAt", g.used_at as "usedAt"
    from oauth_grants g join oauth_clients c on c.id = g.client_id
    where g.user_id = ${userId} and g.revoked_at is null
      and exists (select 1 from oauth_refresh r where r.grant_id = g.id and r.replaced_at is null and r.expires_at > now())
    order by g.created_at desc`;
  return rows.map(({ redirectUris, ...c }) => ({ ...c, claude: redirectUris.some((r) => toClaude(new URL(r))) }));
}

/** Disconnects an app: its tokens stop working at once. False when there was no such connection. */
export async function disconnect(userId: string, grantId: string) {
  await ensureSchema();
  const [row] = await sql`select id from oauth_grants where id = ${grantId} and user_id = ${userId} and revoked_at is null`;
  if (!row) return false;
  await endGrant(grantId);
  return true;
}
