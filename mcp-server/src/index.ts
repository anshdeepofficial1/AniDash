import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { WebStandardStreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js';
import {
  SCOPE_LABELS,
  authenticateBearerToken,
  authorizationServerMetadata,
  getMcpPath,
  getMcpResourceUrl,
  getPublicBaseUrl,
  handleTokenRequest,
  issueAuthorizationCode,
  requestedAuthorizationScopes,
  scopeEnabledInApp,
  protectedResourceMetadata,
  registerOAuthClient,
  resolveApprovedScopes,
  verifySupabaseUserJwt,
} from './auth';
import { consentPage } from './consent.mjs';
import { MetadataProvider, PublicAnimeMetadataProvider } from './providers';
import {
  generateOpaqueToken,
  sha256Hex,
  withTimeout,
} from './security';
import { DataStore, SupabaseDataStore } from './store';
import { registerAniDashTools } from './tools/registerTools';
import { ALL_SUPPORTED_SCOPES, Env, isWriteScope } from './types';

function corsHeaders(origin: string | null): Record<string, string> {
  return {
    'Access-Control-Allow-Origin': origin ?? '*',
    'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type, Accept, Mcp-Session-Id',
    'Access-Control-Expose-Headers': 'WWW-Authenticate, Mcp-Session-Id',
    'X-Content-Type-Options': 'nosniff',
    'Cache-Control': 'no-store',
  };
}

function jsonResponse(
  payload: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      ...extraHeaders,
    },
  });
}

export interface ServerDeps {
  store: DataStore;
  metadata: MetadataProvider;
  rateLimiter: { allow(key: string): { allowed: boolean; retryAfterSec: number } | Promise<{ allowed: boolean; retryAfterSec: number }> };
}

export function createWorkerHandler(depsFactory?: (env: Env) => ServerDeps) {

  return {
    async fetch(request: Request, env: Env): Promise<Response> {
      const url = new URL(request.url);
      let pathEnd = url.pathname.length;
      while (pathEnd > 0 && url.pathname.charCodeAt(pathEnd - 1) === 47) pathEnd--;
      const path = url.pathname.slice(0, pathEnd) || '/';
      const origin = request.headers.get('origin');
      const baseCors = corsHeaders(origin);

      if (request.method === 'OPTIONS') {
        return new Response(null, { status: 204, headers: baseCors });
      }

      const mcpPath = getMcpPath(env);
      const publicBase = getPublicBaseUrl(env);
      const timeoutMs = Math.max(15_000, Math.min(20_000, Number(env.REQUEST_TIMEOUT_MS ?? 10_000) || 10_000));

      if (request.method === 'GET' && (path === '/privacy' || path === '/terms')) {
        return Response.redirect(`https://anidashweb.vercel.app${path}`, 302);
      }
      // Public discovery endpoints (RFC 9728 + RFC 8414)
      if (
        request.method === 'GET' &&
        (path === '/.well-known/oauth-protected-resource' ||
          path === `/.well-known/oauth-protected-resource${mcpPath}`)
      ) {
        return jsonResponse(protectedResourceMetadata(env), 200, baseCors);
      }
      if (request.method === 'GET' && path === '/.well-known/oauth-authorization-server') {
        return jsonResponse(authorizationServerMetadata(env), 200, baseCors);
      }
      if (request.method === 'GET' && path === '/health') {
        return jsonResponse(
          {
            status: depsFactory || (env.ANIDASH_GUARD && env.SUPABASE_URL && env.SUPABASE_SERVICE_ROLE_KEY && (env.SUPABASE_PUBLISHABLE_KEY || env.SUPABASE_ANON_KEY)) ? 'ok' : 'not_configured',
            service: 'anidash-mcp-server',
            version: '2.1.0',
            transport: 'streamable-http',
            mcp_endpoint: `${publicBase}${mcpPath}`,
          },
          200,
          baseCors,
        );
      }

      let deps: ServerDeps;
      try {
        if (depsFactory) {
          deps = depsFactory(env);
        } else {
          const namespace = env.ANIDASH_GUARD;
          if (!namespace || !(env.SUPABASE_PUBLISHABLE_KEY || env.SUPABASE_ANON_KEY)) throw new Error('Missing Worker bindings');
          deps = {
            store: new SupabaseDataStore(env),
            metadata: new PublicAnimeMetadataProvider(env),
            rateLimiter: { async allow(key) {
              const digest = await sha256Hex(`rate:${key}`);
              const shard = namespace.get(namespace.idFromName(`anidash-v1-${digest.slice(0,2)}`));
              const rate = await shard.checkRate(digest, Number(env.RATE_LIMIT_PER_MINUTE ?? 60), 60_000);
              return { allowed: rate.allowed, retryAfterSec: rate.retryAfter };
            }},
          };
        }
      } catch {
        return jsonResponse(
          { error: 'server_not_configured', message: 'Supabase credentials are not configured on this worker.' },
          503,
          baseCors,
        );
      }

      // Rate-limit OAuth entry points across isolates; fail closed when the guard is unavailable.
      if (['/oauth/register', '/oauth/authorize', '/oauth/token', '/oauth/revoke'].includes(path)) {
        const ip = request.headers.get('cf-connecting-ip') ?? 'local';
        const limit = await Promise.resolve().then(() => deps.rateLimiter.allow(`oauth:${ip}`)).catch(() => ({ allowed: false, retryAfterSec: 5 }));
        if (!limit.allowed) {
          return jsonResponse(
            { error: 'rate_limit_exceeded', retry_after: limit.retryAfterSec },
            429,
            { ...baseCors, 'Retry-After': String(limit.retryAfterSec) },
          );
        }
      }
      if (request.method === 'POST' && path === '/oauth/register') {
        const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
        const result = await registerOAuthClient(deps.store, body);
        return jsonResponse(result.payload, result.status, baseCors);
      }

      // OAuth 2.1 GET Consent Screen (browser flow using handoff consent.mjs)
      if (request.method === 'GET' && path === '/oauth/authorize') {
        const responseType = url.searchParams.get('response_type');
        const clientId = url.searchParams.get('client_id') ?? '';
        const redirectUri = url.searchParams.get('redirect_uri') ?? '';
        const rawResource = url.searchParams.get('resource') ?? getMcpResourceUrl(env);
        let resEnd = rawResource.length;
        while (resEnd > 0 && rawResource.charCodeAt(resEnd - 1) === 47) resEnd--;
        const resource = rawResource.slice(0, resEnd);
        const codeChallenge = url.searchParams.get('code_challenge') ?? '';
        const codeChallengeMethod = url.searchParams.get('code_challenge_method') ?? '';
        const state = url.searchParams.get('state') ?? '';
        const requestedScope = url.searchParams.get('scope') ?? '';

        if (responseType !== 'code' || !clientId || !redirectUri || !state) {
          return jsonResponse({ error: 'invalid_request' }, 400, baseCors);
        }
        if (codeChallengeMethod !== 'S256' || codeChallenge.trim().length < 43) {
          return jsonResponse({ error: 'invalid_request', error_description: 'PKCE S256 required.' }, 400, baseCors);
        }
        if (resource !== getMcpResourceUrl(env)) {
          return jsonResponse({ error: 'invalid_target' }, 400, baseCors);
        }
        let parsedDest: URL;
        try {
          parsedDest = new URL(redirectUri);
        } catch {
          return jsonResponse({ error: 'invalid_redirect_uri' }, 400, baseCors);
        }
        if (
          parsedDest.protocol !== 'https:' ||
          parsedDest.username ||
          parsedDest.password ||
          parsedDest.hash ||
          ['code', 'error', 'state', 'iss'].some((k) => parsedDest.searchParams.has(k))
        ) {
          return jsonResponse({ error: 'invalid_redirect_uri' }, 400, baseCors);
        }

        const client = await deps.store.getOAuthClient(clientId);
        if (!client || !client.redirect_uris.includes(redirectUri)) {
          return jsonResponse({ error: 'invalid_client' }, 400, baseCors);
        }

        const scopes = requestedAuthorizationScopes(requestedScope, client.scope);
        if (!scopes?.length) return jsonResponse({ error: 'invalid_scope', error_description: 'The client requested scopes outside its registration. Reconnect to request updated permissions.' }, 400, baseCors);
        const scopeItems = ALL_SUPPORTED_SCOPES.map((s) => ({
          scope: s,
          label: SCOPE_LABELS[s],
          isWrite: isWriteScope(s),
          requested: scopes.includes(s),
        }));
        const scopeLabels = scopeItems.map((i) => i.label);
        const ticket = generateOpaqueToken(36);
        const cookieNonce = generateOpaqueToken(32);

        await deps.store.saveConsentTicket({
          ticket_hash: await sha256Hex(ticket),
          cookie_hash: await sha256Hex(cookieNonce),
          client_id: client.client_id,
          client_name: client.client_name,
          redirect_uri: redirectUri,
          resource,
          scopes,
          code_challenge: codeChallenge,
          code_challenge_method: 'S256',
          state,
          expires_at: new Date(Date.now() + 300_000).toISOString(),
          consumed_at: null,
        });

        const page = consentPage(
          { clientName: client.client_name, redirectUri, scopeItems, scopeLabels, ticket },
          env,
        );
        const headers = new Headers(page.headers);
        headers.set(
          'Set-Cookie',
          `anidash_oauth_tx=${cookieNonce}; Path=/oauth/authorize; HttpOnly; Secure; SameSite=Lax; Max-Age=300`,
        );
        return new Response(page.body, { status: page.status, headers });
      }

      // OAuth 2.1 POST Consent Decision (validates origin, cookie, ticket, JWT, ai_connect_enabled)
      if (request.method === 'POST' && path === '/oauth/authorize') {
        const expectedOrigin = new URL(publicBase).origin;
        const reqOrigin = request.headers.get('origin');
        if (!reqOrigin || reqOrigin !== expectedOrigin) {
          return jsonResponse({ error: 'invalid_origin' }, 403, baseCors);
        }

        const cookieHeader = request.headers.get('cookie') ?? '';
        const cookieMatch = cookieHeader.match(/(?:^|;\s*)anidash_oauth_tx=([^;]+)/);
        const cookieNonce = cookieMatch?.[1]?.trim() ?? '';
        if (!cookieNonce) {
          return jsonResponse({ error: 'invalid_request' }, 400, baseCors);
        }

        const body = (await request.json().catch(() => ({}))) as {
          ticket?: unknown;
          approve?: unknown;
          approved_scopes?: unknown;
          action?: unknown;
        };
        const rawTicket = typeof body.ticket === 'string' ? body.ticket : '';
        if (!rawTicket || (body.action !== 'review' && typeof body.approve !== 'boolean')) {
          return jsonResponse({ error: 'invalid_request' }, 400, baseCors);
        }

        if (body.action === 'review') {
          const ticket = await deps.store.peekConsentTicket(await sha256Hex(rawTicket), await sha256Hex(cookieNonce));
          if (!ticket) return jsonResponse({ error: 'invalid_grant' }, 400, baseCors);
          const userId = await verifySupabaseUserJwt(env, request.headers.get('authorization')?.replace(/^Bearer /, '') ?? '');
          if (!userId) return jsonResponse({ error: 'access_denied' }, 401, baseCors);
          const prefs = await deps.store.getUserPreferences(userId);
          if (prefs?.ai_connect_enabled !== true) return jsonResponse({ error: 'ai_connect_disabled' }, 403, baseCors);
          return jsonResponse({ allowed_scopes: ticket.scopes.filter(s => scopeEnabledInApp(s, prefs.default_ai_permissions)) }, 200, baseCors);
        }

        const consumed = await deps.store.consumeConsentTicket(
          await sha256Hex(rawTicket),
          await sha256Hex(cookieNonce),
        );
        if (!consumed) {
          return jsonResponse({ error: 'invalid_grant' }, 400, baseCors);
        }

        if (!body.approve) {
          return jsonResponse(
            { error: 'access_denied', state: consumed.state, iss: publicBase },
            200,
            { ...baseCors, 'Cache-Control': 'no-store' },
          );
        }

        const bearer = request.headers.get('authorization');
        const userJwt = bearer && bearer.startsWith('Bearer ') ? bearer.slice(7).trim() : '';
        const userId = await verifySupabaseUserJwt(env, userJwt);
        if (!userId) {
          return jsonResponse({ error: 'access_denied' }, 401, baseCors);
        }

        // Enforce user_preferences.ai_connect_enabled (default false when absent!)
        const prefs = await deps.store.getUserPreferences(userId);
        if (prefs?.ai_connect_enabled !== true) {
          return jsonResponse(
            {
              error: 'access_denied',
              error_description: 'Enable AI Connect in AniDash settings before authorizing.',
            },
            403,
            baseCors,
          );
        }

        const approvedScopes = resolveApprovedScopes({
          requestedScopes: consumed.scopes.filter(s => scopeEnabledInApp(s, prefs.default_ai_permissions)),
          approvedScopesInput: Array.isArray(body.approved_scopes) ? body.approved_scopes : [],
          userDefaultPermissions: prefs.default_ai_permissions,
        });
        if (approvedScopes.length === 0) {
          return jsonResponse(
            {
              error: 'access_denied',
              error_description: 'Select at least one permission enabled in AniDash settings.',
            },
            400,
            baseCors,
          );
        }

        const issued = await issueAuthorizationCode({
          store: deps.store,
          env,
          userId,
          clientId: consumed.client_id,
          redirectUri: consumed.redirect_uri,
          codeChallenge: consumed.code_challenge,
          codeChallengeMethod: consumed.code_challenge_method,
          scope: approvedScopes.join(' '),
          resource: consumed.resource,
        });
        if (!issued.ok) {
          return jsonResponse({ error: issued.error }, 400, baseCors);
        }
        return jsonResponse(
          {
            code: issued.code,
            state: consumed.state,
            iss: publicBase,
            resource: issued.resource,
          },
          200,
          { ...baseCors, 'Cache-Control': 'no-store' },
        );
      }

      // OAuth 2.1 Token Exchange + Rotating Refresh Tokens
      if (request.method === 'POST' && path === '/oauth/token') {
        const contentType = request.headers.get('content-type') ?? '';
        let params: URLSearchParams;
        if (contentType.includes('application/x-www-form-urlencoded')) {
          params = new URLSearchParams(await request.text());
        } else {
          const obj = (await request.json().catch(() => ({}))) as Record<string, string>;
          params = new URLSearchParams(obj);
        }
        const result = await handleTokenRequest(deps.store, env, params);
        return jsonResponse(result.payload, result.status, baseCors);
      }

      // RFC 7009 Token Revocation
      if (request.method === 'POST' && path === '/oauth/revoke') {
        const contentType = request.headers.get('content-type') ?? '';
        const params = contentType.includes('application/x-www-form-urlencoded')
          ? new URLSearchParams(await request.text())
          : new URLSearchParams(
              (await request.json().catch(() => ({}))) as Record<string, string>,
            );
        const token = params.get('token') ?? '';
        if (token) {
          const hash = await sha256Hex(token);
          await deps.store.revokeTokenByHash(hash, new Date().toISOString());
        }
        return new Response(null, { status: 200, headers: baseCors });
      }

      // MCP Streamable HTTP Endpoint
      if (path === mcpPath) {
        const auth = await authenticateBearerToken(deps.store, env, request);
        if (!auth) {
          const metadataUrl = `${publicBase}/.well-known/oauth-protected-resource${mcpPath}`;
          return jsonResponse(
            { error: 'unauthorized', error_description: 'Valid OAuth 2.1 bearer token required.' },
            401,
            {
              ...baseCors,
              'WWW-Authenticate': `Bearer resource_metadata="${metadataUrl}"`,
            },
          );
        }

        const rate = await Promise.resolve().then(() => deps.rateLimiter.allow(`user:${auth.userId}`)).catch(() => ({ allowed: false, retryAfterSec: 5 }));
        if (!rate.allowed) {
          await deps.store.logAudit({
            user_id: auth.userId,
            connection_id: auth.connectionId,
            tool_name: 'mcp.transport',
            outcome: 'rate_limited',
            latency_ms: 0,
          });
          return jsonResponse(
            { error: 'rate_limit_exceeded', retry_after: rate.retryAfterSec },
            429,
            { ...baseCors, 'Retry-After': String(rate.retryAfterSec) },
          );
        }

        // Stateless per-request MCP server & transport (Cloudflare Workers best practice)
        const server = new McpServer({
          name: 'anidash-ai-connect',
          version: '2.1.0',
        });
        registerAniDashTools(server, {
          store: deps.store,
          metadata: deps.metadata,
          auth,
        });
        const transport = new WebStandardStreamableHTTPServerTransport({
          sessionIdGenerator: undefined,
          enableJsonResponse: true,
        });
        await server.connect(transport);
        try {
          const mcpResponse = await withTimeout(
            transport.handleRequest(request),
            timeoutMs,
            'MCP request',
          );
          const mergedHeaders = new Headers(mcpResponse.headers);
          for (const [k, v] of Object.entries(baseCors)) {
            mergedHeaders.set(k, v);
          }
          return new Response(mcpResponse.body, {
            status: mcpResponse.status,
            headers: mergedHeaders,
          });
        } catch (err) {
          const msg = err instanceof Error ? err.message : 'Request failed';
          return jsonResponse({ error: 'request_timeout', message: msg }, 504, baseCors);
        }
      }

      return jsonResponse({ error: 'not_found' }, 404, baseCors);
    },
  };
}

export default createWorkerHandler();
