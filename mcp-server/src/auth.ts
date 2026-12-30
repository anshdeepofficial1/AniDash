import {
  ALL_SUPPORTED_SCOPES,
  AiScope,
  AuthContext,
  DEFAULT_READ_SCOPES,
  Env,
  OAuthClientRecord,
  isWriteScope,
} from './types';
import {
  generateOpaqueToken,
  isValidRedirectUri,
  sha256Hex,
  verifyPkceS256,
} from './security';
import { DataStore, inferPlatform } from './store';

const ACCESS_TOKEN_TTL_SEC = 3600; // 1 hour short-lived access tokens
const REFRESH_TOKEN_TTL_SEC = 60 * 60 * 24 * 30; // 30 days rotating refresh tokens
const AUTH_CODE_TTL_SEC = 300; // 5 minutes

function stripTrailingSlashes(value: string): string {
  let end = value.length;
  while (end > 0 && value.charCodeAt(end - 1) === 47) end--;
  return value.slice(0, end);
}

export function getPublicBaseUrl(env: Env): string {
  return stripTrailingSlashes(env.PUBLIC_BASE_URL || 'https://mcp.anshdeepofficial1.tech');
}

export function getMcpPath(env: Env): string {
  const raw = env.MCP_PATH || '/anidash';
  return raw.startsWith('/') ? raw : `/${raw}`;
}

export function getMcpResourceUrl(env: Env): string {
  return `${getPublicBaseUrl(env)}${getMcpPath(env)}`;
}

export function protectedResourceMetadata(env: Env): Record<string, unknown> {
  const base = getPublicBaseUrl(env);
  return {
    resource: getMcpResourceUrl(env),
    authorization_servers: [base],
    bearer_methods_supported: ['header'],
    scopes_supported: [...ALL_SUPPORTED_SCOPES],
    resource_name: 'AniDash AI Connect',
  };
}

export function authorizationServerMetadata(env: Env): Record<string, unknown> {
  const base = getPublicBaseUrl(env);
  return {
    issuer: base,
    authorization_endpoint: `${base}/oauth/authorize`,
    token_endpoint: `${base}/oauth/token`,
    registration_endpoint: `${base}/oauth/register`,
    revocation_endpoint: `${base}/oauth/revoke`,
    response_types_supported: ['code'],
    grant_types_supported: ['authorization_code', 'refresh_token'],
    code_challenge_methods_supported: ['S256'],
    token_endpoint_auth_methods_supported: ['none'],
    scopes_supported: [...ALL_SUPPORTED_SCOPES],
  };
}

/**
 * Parses requested OAuth scopes against the supported server allowlist.
 *
 * Least-privilege default when a client omits `scope`:
 * grants all 6 read-only scopes (fixing live `insufficient_scope` errors on
 * `read_watch_history` and `read_preferences`), while keeping all 5 write scopes
 * strictly opt-in!
 */
export function parseValidScopes(raw: string | null | undefined): AiScope[] {
  if (!raw || raw.trim().length === 0) {
    return [...DEFAULT_READ_SCOPES];
  }
  const allowed = new Set<string>(ALL_SUPPORTED_SCOPES);
  const parsed = raw
    .split(/\s+/)
    .map((s) => s.trim())
    .filter((s): s is AiScope => allowed.has(s));
  return parsed.length > 0 ? [...new Set(parsed)] : [...DEFAULT_READ_SCOPES];
}

/** A missing registration scope means the client can request any supported scope.
 * This is an advertisement, not a grant. A missing authorization scope offers the
 * registered capabilities; only the user-selected scopes are issued as tokens.
 */
export function registeredClientScopes(raw: string | null | undefined): AiScope[] | null {
  if (!raw?.trim()) return [...ALL_SUPPORTED_SCOPES];
  const requested = [...new Set(raw.trim().split(/\s+/))];
  return requested.every(s => (ALL_SUPPORTED_SCOPES as readonly string[]).includes(s))
    ? requested as AiScope[] : null;
}

export function requestedAuthorizationScopes(raw: string | null | undefined, registered: string): AiScope[] | null {
  const allowed = registered.trim() ? registeredClientScopes(registered) : [...DEFAULT_READ_SCOPES];
  if (!allowed) return null;
  if (!raw?.trim()) return allowed;
  const requested = registeredClientScopes(raw);
  return requested && requested.every(s => allowed.includes(s)) ? requested : null;
}

/** The app preferences are a ceiling, never an automatic grant of write access. */
export function scopeEnabledInApp(scope: AiScope, permissions?: Record<string, boolean>): boolean {
  if (scope === 'offline_access') return true;
  return isWriteScope(scope) ? permissions?.[scope] === true : permissions?.[scope] !== false;
}

/**
 * Resolves the exact scopes granted on POST /oauth/authorize.
 * Never grants scopes outside `requestedScopes` and never auto-grants write scopes.
 */
export function resolveApprovedScopes(params: {
  requestedScopes: AiScope[];
  approvedScopesInput?: unknown;
  userDefaultPermissions?: Record<string, boolean>;
}): AiScope[] {
  const requestedSet = new Set<AiScope>(params.requestedScopes);
  const rawList = Array.isArray(params.approvedScopesInput)
    ? params.approvedScopesInput.filter((s): s is string => typeof s === 'string')
    : null;

  if (rawList !== null) {
    const out = rawList
      .map((s) => s.trim() as AiScope)
      .filter((s) => requestedSet.has(s) && (!params.userDefaultPermissions || scopeEnabledInApp(s, params.userDefaultPermissions)));
    return [...new Set(out)];
  }

  // Fallback when caller does not enumerate checkboxes: honor server-stored user prefs,
  // and NEVER implicitly enable write scopes.
  const prefs = params.userDefaultPermissions;
  return params.requestedScopes.filter((scope) => {
    if (scope === 'offline_access') return true;
    if (isWriteScope(scope)) return false;
    if (prefs && scope in prefs) return prefs[scope] === true;
    return true;
  });
}

export async function registerOAuthClient(
  store: DataStore,
  body: Record<string, unknown>,
): Promise<{ status: number; payload: Record<string, unknown> }> {
  const clientName =
    typeof body.client_name === 'string' && body.client_name.trim().length > 0
      ? body.client_name.trim().slice(0, 100)
      : 'MCP Client';
  const rawRedirects = Array.isArray(body.redirect_uris) ? body.redirect_uris : [];
  const redirectUris = rawRedirects.filter(
    (u): u is string => typeof u === 'string' && isValidRedirectUri(u),
  );
  if (redirectUris.length === 0) {
    return {
      status: 400,
      payload: {
        error: 'invalid_redirect_uri',
        error_description: 'At least one valid HTTPS, localhost, or native redirect URI is required.',
      },
    };
  }

  const clientId = `anidash_${generateOpaqueToken(16)}`;
  const scopeList = registeredClientScopes(typeof body.scope === 'string' ? body.scope : undefined);
  if (!scopeList) return { status: 400, payload: { error: 'invalid_scope', error_description: 'Registration requested unsupported scopes.' } };
  const record: OAuthClientRecord = {
    client_id: clientId,
    client_name: clientName,
    redirect_uris: redirectUris,
    grant_types: ['authorization_code', 'refresh_token'],
    scope: scopeList.join(' '),
    client_uri: typeof body.client_uri === 'string' ? body.client_uri : null,
    token_endpoint_auth_method: 'none',
    created_at: new Date().toISOString(),
  };
  await store.createOAuthClient(record);

  return {
    status: 201,
    payload: {
      client_id: record.client_id,
      client_name: record.client_name,
      redirect_uris: record.redirect_uris,
      grant_types: record.grant_types,
      response_types: ['code'],
      token_endpoint_auth_method: 'none',
      scope: record.scope,
    },
  };
}

export async function issueAuthorizationCode(params: {
  store: DataStore;
  env: Env;
  userId: string;
  clientId: string;
  redirectUri: string;
  codeChallenge: string;
  codeChallengeMethod: string;
  scope?: string;
  resource?: string;
}): Promise<{ ok: true; code: string; resource: string } | { ok: false; error: string; description: string }> {
  const { store, env, userId, clientId, redirectUri, codeChallenge, codeChallengeMethod } = params;
  if (codeChallengeMethod !== 'S256' || codeChallenge.trim().length < 43) {
    return {
      ok: false,
      error: 'invalid_request',
      description: 'PKCE code_challenge_method=S256 is required.',
    };
  }
  const client = await store.getOAuthClient(clientId);
  if (!client) {
    return { ok: false, error: 'invalid_client', description: 'Unknown client_id.' };
  }
  if (!client.redirect_uris.includes(redirectUri)) {
    return { ok: false, error: 'invalid_request', description: 'redirect_uri is not registered.' };
  }
  const canonicalResource = getMcpResourceUrl(env);
  const requestedResource = stripTrailingSlashes(params.resource ?? canonicalResource);
  if (requestedResource !== canonicalResource) {
    return { ok: false, error: 'invalid_target', description: 'Unsupported resource parameter.' };
  }

  const rawCode = generateOpaqueToken(32);
  const codeHash = await sha256Hex(rawCode);
  const scopes = params.scope?.trim() ? requestedAuthorizationScopes(params.scope, client.scope) : DEFAULT_READ_SCOPES.filter(s => requestedAuthorizationScopes(undefined, client.scope)?.includes(s));
  if (!scopes?.length) return { ok: false, error: 'invalid_scope', description: 'No approved registered scopes.' };
  await store.saveAuthCode({
    code_hash: codeHash,
    user_id: userId,
    client_id: clientId,
    redirect_uri: redirectUri,
    code_challenge: codeChallenge,
    code_challenge_method: 'S256',
    resource: canonicalResource,
    scopes,
    expires_at: new Date(Date.now() + AUTH_CODE_TTL_SEC * 1000).toISOString(),
    consumed_at: null,
  });

  return { ok: true, code: rawCode, resource: canonicalResource };
}

export async function handleTokenRequest(
  store: DataStore,
  env: Env,
  params: URLSearchParams,
): Promise<{ status: number; payload: Record<string, unknown> }> {
  const grantType = params.get('grant_type');
  const clientId = params.get('client_id') ?? '';
  const canonicalResource = getMcpResourceUrl(env);

  if (grantType === 'authorization_code') {
    const code = params.get('code') ?? '';
    const redirectUri = params.get('redirect_uri') ?? '';
    const codeVerifier = params.get('code_verifier') ?? '';
    if (!code || !redirectUri || !codeVerifier || !clientId) {
      return {
        status: 400,
        payload: { error: 'invalid_request', error_description: 'Missing required token parameters.' },
      };
    }

    const codeHash = await sha256Hex(code);
    const record = await store.consumeAuthCode(codeHash);
    if (!record) {
      return {
        status: 400,
        payload: { error: 'invalid_grant', error_description: 'Authorization code invalid, expired, or reused.' },
      };
    }
    if (record.client_id !== clientId || record.redirect_uri !== redirectUri) {
      return {
        status: 400,
        payload: { error: 'invalid_grant', error_description: 'Client or redirect_uri mismatch.' },
      };
    }
    const pkceOk = await verifyPkceS256(codeVerifier, record.code_challenge);
    if (!pkceOk) {
      return {
        status: 400,
        payload: { error: 'invalid_grant', error_description: 'PKCE verification failed.' },
      };
    }

    const client = await store.getOAuthClient(clientId);
    const connectionId = crypto.randomUUID();
    await store.createConnection({
      id: connectionId,
      user_id: record.user_id,
      client_id: record.client_id,
      client_name: client?.client_name ?? 'MCP Client',
      platform: inferPlatform(client?.client_name ?? ''),
      scopes: record.scopes,
      last_used_at: null,
      created_at: new Date().toISOString(),
      revoked_at: null,
    });

    const familyId = crypto.randomUUID();
    const accessToken = generateOpaqueToken(32);
    const accessHash = await sha256Hex(accessToken);
    await store.saveToken({
      id: crypto.randomUUID(),
      connection_id: connectionId,
      user_id: record.user_id,
      client_id: record.client_id,
      token_type: 'access',
      token_hash: accessHash,
      resource: record.resource,
      scopes: record.scopes,
      family_id: familyId,
      replaced_by: null,
      expires_at: new Date(Date.now() + ACCESS_TOKEN_TTL_SEC * 1000).toISOString(),
      revoked_at: null,
    });

    const payload: Record<string, unknown> = {
      access_token: accessToken,
      token_type: 'Bearer',
      expires_in: ACCESS_TOKEN_TTL_SEC,
      scope: record.scopes.join(' '),
      resource: record.resource || canonicalResource,
    };

    if (record.scopes.includes('offline_access')) {
      const refreshToken = generateOpaqueToken(32);
      const refreshHash = await sha256Hex(refreshToken);
      await store.saveToken({
        id: crypto.randomUUID(),
        connection_id: connectionId,
        user_id: record.user_id,
        client_id: record.client_id,
        token_type: 'refresh',
        token_hash: refreshHash,
        resource: record.resource,
        scopes: record.scopes,
        family_id: familyId,
        replaced_by: null,
        expires_at: new Date(Date.now() + REFRESH_TOKEN_TTL_SEC * 1000).toISOString(),
        revoked_at: null,
      });
      payload.refresh_token = refreshToken;
    }

    return { status: 200, payload };
  }

  if (grantType === 'refresh_token') {
    const refreshToken = params.get('refresh_token') ?? '';
    if (!refreshToken || !clientId) {
      return {
        status: 400,
        payload: { error: 'invalid_request', error_description: 'Missing refresh_token or client_id.' },
      };
    }

    const hash = await sha256Hex(refreshToken);
    const existing = await store.getTokenByHash(hash);
    if (!existing || existing.token_type !== 'refresh' || existing.client_id !== clientId) {
      return {
        status: 400,
        payload: { error: 'invalid_grant', error_description: 'Invalid refresh token.' },
      };
    }

    if (existing.replaced_by !== null || existing.revoked_at !== null) {
      await store.revokeTokenFamily(existing.family_id, new Date().toISOString());
      return {
        status: 400,
        payload: { error: 'invalid_grant', error_description: 'Refresh token revoked or already used.' },
      };
    }

    if (Date.parse(existing.expires_at) <= Date.now()) {
      return {
        status: 400,
        payload: { error: 'invalid_grant', error_description: 'Refresh token expired.' },
      };
    }

    const conn = await store.getConnection(existing.connection_id);
    const prefs = await store.getUserPreferences(existing.user_id);
    if (!conn || conn.revoked_at !== null || prefs?.ai_connect_enabled !== true) {
      return {
        status: 400,
        payload: { error: 'invalid_grant', error_description: 'Connection has been revoked.' },
      };
    }

    const nowIso = new Date().toISOString();
    const newAccessToken = generateOpaqueToken(32);
    const newRefreshToken = generateOpaqueToken(32);
    const newRefreshId = crypto.randomUUID();

    await store.markTokenRotated(existing.id, newRefreshId, nowIso);
    await store.saveToken({
      id: crypto.randomUUID(),
      connection_id: existing.connection_id,
      user_id: existing.user_id,
      client_id: existing.client_id,
      token_type: 'access',
      token_hash: await sha256Hex(newAccessToken),
      resource: existing.resource,
      scopes: existing.scopes,
      family_id: existing.family_id,
      replaced_by: null,
      expires_at: new Date(Date.now() + ACCESS_TOKEN_TTL_SEC * 1000).toISOString(),
      revoked_at: null,
    });
    await store.saveToken({
      id: newRefreshId,
      connection_id: existing.connection_id,
      user_id: existing.user_id,
      client_id: existing.client_id,
      token_type: 'refresh',
      token_hash: await sha256Hex(newRefreshToken),
      resource: existing.resource,
      scopes: existing.scopes,
      family_id: existing.family_id,
      replaced_by: null,
      expires_at: new Date(Date.now() + REFRESH_TOKEN_TTL_SEC * 1000).toISOString(),
      revoked_at: null,
    });

    return {
      status: 200,
      payload: {
        access_token: newAccessToken,
        refresh_token: newRefreshToken,
        token_type: 'Bearer',
        expires_in: ACCESS_TOKEN_TTL_SEC,
        scope: existing.scopes.join(' '),
        resource: existing.resource || canonicalResource,
      },
    };
  }

  return {
    status: 400,
    payload: { error: 'unsupported_grant_type', error_description: 'Use authorization_code or refresh_token.' },
  };
}

export async function authenticateBearerToken(
  store: DataStore,
  env: Env,
  request: Request,
): Promise<AuthContext | null> {
  const header = request.headers.get('authorization');
  if (!header || !header.startsWith('Bearer ')) return null;
  const rawToken = header.slice(7).trim();
  if (!rawToken) return null;

  const hash = await sha256Hex(rawToken);
  const token = await store.getTokenByHash(hash);
  if (!token || token.token_type !== 'access' || token.revoked_at !== null) {
    return null;
  }
  if (Date.parse(token.expires_at) <= Date.now()) {
    return null;
  }

  const canonicalResource = getMcpResourceUrl(env);
  if (token.resource && stripTrailingSlashes(token.resource) !== canonicalResource) {
    return null;
  }

  const conn = await store.getConnection(token.connection_id);
  if (!conn || conn.revoked_at !== null) {
    return null;
  }

  const prefs = await store.getUserPreferences(token.user_id);
  if (prefs?.ai_connect_enabled !== true) return null;
  const scopes = token.scopes.filter(s => conn.scopes.includes(s) && scopeEnabledInApp(s, prefs.default_ai_permissions));
  if (!scopes.length) return null;
  await store.touchConnection(conn.id, new Date().toISOString());

  return {
    userId: token.user_id,
    connectionId: token.connection_id,
    clientId: token.client_id,
    scopes,
    resource: token.resource,
  };
}

export const SCOPE_LABELS: Record<AiScope, string> = {
  read_watch_progress: 'Read your watch progress, last completed episodes, and resume positions',
  read_watch_history: 'Read your watch history, streaks, and completed anime/movies',
  read_watchlists: 'Read your library, watchlists, and custom collections',
  read_favorites: 'Read your favorite anime, movies, and ratings',
  read_statistics: 'Read your viewing statistics and total watch time',
  read_preferences: 'Read your profile, audio, subtitle, Story Mode, and Spoiler Shield settings',
  write_watch_progress: 'Update episode progress, mark episodes watched/completed, or skip fillers',
  write_watch_history: 'Preview and bulk-import watch history from Crunchyroll, MAL, AniList, or Netflix',
  write_watchlists: 'Add/update watchlist entries and manage custom collections',
  write_favorites: 'Add/remove favorites and update anime ratings (0–10)',
  write_preferences: 'Update supported audio, subtitle, Story Mode, genre, and Spoiler Shield preferences',
  offline_access: 'Stay connected with rotating refresh tokens',
};

export async function verifySupabaseUserJwt(env: Env, userJwt: string): Promise<string | null> {
  const publicKey = env.SUPABASE_PUBLISHABLE_KEY || env.SUPABASE_ANON_KEY || '';
  if (!env.SUPABASE_URL || !publicKey || !userJwt) return null;
  try {
    const res = await fetch(`${stripTrailingSlashes(env.SUPABASE_URL)}/auth/v1/user`, {
      headers: {
        apikey: publicKey,
        Authorization: `Bearer ${userJwt}`,
      },
    });
    if (!res.ok) return null;
    const data = (await res.json()) as { id?: string };
    return typeof data.id === 'string' ? data.id : null;
  } catch {
    return null;
  }
}
