import { describe, expect, it, vi } from 'vitest';
import {
  issueAuthorizationCode,
  parseValidScopes,
  protectedResourceMetadata,
  resolveApprovedScopes,
} from '../src/auth';
import { createWorkerHandler } from '../src/index';
import { MetadataProvider } from '../src/providers';
import {
  SlidingWindowRateLimiter,
  sanitizeToolPayload,
  sha256Base64Url,
} from '../src/security';
import { InMemoryDataStore } from '../src/store';
import { ALL_TOOL_NAMES } from '../src/tools/registerTools';
import { AiScope, ALL_SUPPORTED_SCOPES, ALL_WRITE_SCOPES, DEFAULT_READ_SCOPES, Env } from '../src/types';

const TEST_ENV: Env = {
  PUBLIC_BASE_URL: 'https://mcp.anshdeepofficial1.tech',
  MCP_PATH: '/anidash',
  RATE_LIMIT_PER_MINUTE: '50',
  REQUEST_TIMEOUT_MS: '5000',
};

function createFakeMetadata(opts?: { failSearch?: boolean }): MetadataProvider {
  return {
    async searchAnime(query) {
      if (opts?.failSearch) {
        return {
          ok: false,
          error_code: 'metadata_upstream_error',
          message: 'Upstream metadata APIs failed.',
          upstream_errors: ['anilist:http_429', 'jikan:timeout'],
        };
      }
      const lower = query.toLowerCase();
      if (lower.includes('one piece')) {
        return {
          ok: true,
          source: 'anilist',
          data: [
            {
              anilist_id: 21,
              mal_id: 21,
              title: 'One Piece',
              english_title: 'One Piece',
              native_title: 'ONE PIECE',
              format: 'TV',
              status: 'RELEASING',
              episodes: 1122,
              average_score: 88,
              genres: ['Action', 'Adventure'],
              description: 'Pirates adventure.',
              cover_image: null,
              next_airing_episode: { episode: 1123, airing_at: '2026-12-30T10:00:00.000Z' },
              relations: [],
              recommendations: [],
            },
          ],
        };
      }
      if (lower.includes('frieren')) {
        return {
          ok: true,
          source: 'jikan',
          data: [
            {
              anilist_id: 154587,
              mal_id: 52991,
              title: 'Frieren: Beyond Journey\'s End',
              english_title: 'Frieren: Beyond Journey\'s End',
              native_title: null,
              format: 'TV',
              status: 'FINISHED',
              episodes: 28,
              average_score: 91,
              genres: ['Fantasy'],
              description: null,
              cover_image: null,
              next_airing_episode: null,
              relations: [],
              recommendations: [],
            },
            {
              anilist_id: 182255,
              mal_id: 59978,
              title: 'Frieren Season 2',
              english_title: 'Frieren Season 2',
              native_title: null,
              format: 'TV',
              status: 'NOT_YET_RELEASED',
              episodes: null,
              average_score: null,
              genres: ['Fantasy'],
              description: null,
              cover_image: null,
              next_airing_episode: null,
              relations: [],
              recommendations: [],
            },
          ],
        };
      }
      return { ok: true, source: 'anilist', data: [] };
    },
    async getAnimeDetails(anilistId) {
      return {
        ok: true,
        source: 'anilist',
        data: {
          anilist_id: anilistId,
          mal_id: anilistId === 21 ? 21 : 52991,
          title: anilistId === 21 ? 'One Piece' : 'Frieren',
          english_title: anilistId === 21 ? 'One Piece' : 'Frieren',
          native_title: null,
          format: 'TV',
          status: 'RELEASING',
          episodes: anilistId === 21 ? 1122 : 28,
          average_score: 90,
          genres: ['Action'],
          description: 'Details',
          cover_image: 'https://example.com/verified-cover.jpg',
          next_airing_episode: null,
          relations: [
            {
              relation_type: 'SIDE_STORY',
              anilist_id: 10001,
              title: 'One Piece Film: Red',
              format: 'MOVIE',
              episodes: 1,
            },
          ],
          recommendations: [
            { anilist_id: 136, title: 'Hunter x Hunter', format: 'TV', average_score: 90 },
          ],
        },
      };
    },
    async getEpisodes() {
      return [
        {
          episode_number: 595,
          title: 'Capture M! The Master Plan Begins',
          synopsis: 'Events through 595.',
          thumbnail_url: 'https://img.example.test/595.jpg',
          aired_at: '2013-05-12',
          is_filler: false,
          is_mixed: false,
        },
        {
          episode_number: 596,
          title: 'MAJOR FUTURE SPOILER TITLE',
          synopsis: 'Future twist that must be redacted!',
          thumbnail_url: 'https://img.example.test/596-spoiler.jpg',
          aired_at: '2013-05-19',
          is_filler: false,
          is_mixed: false,
        },
      ];
    },
    async getReleaseSchedule() {
      return [
        {
          anilist_id: 21,
          title: 'One Piece',
          episode: 1123,
          airing_at: '2026-12-30T10:00:00.000Z',
        },
      ];
    },
  };
}

function seedTwoUsers(store: InMemoryDataStore) {
  store.profiles.set('user-a', {
    user_id: 'user-a',
    display_name: 'Alice Viewer',
    anilist_id: 101,
    anilist_username: 'alice',
    mal_id: 99,
    mal_username: 'alice_mal',
    is_demo_reviewer: false,
  });
  store.profiles.set('user-b', {
    user_id: 'user-b',
    display_name: 'Bob Viewer',
    anilist_id: 202,
    anilist_username: 'bob',
    mal_id: null,
    mal_username: null,
    is_demo_reviewer: false,
  });

  store.preferences.set('user-a', {
    user_id: 'user-a',
    audio_language: 'sub',
    subtitle_language: 'en',
    preferred_quality: '1080p',
    spoiler_shield_enabled: true,
    spoiler_shield_overrides: {},
    story_watch_mode: 'canon',
    ai_connect_enabled: true,
    default_ai_permissions: Object.fromEntries(ALL_WRITE_SCOPES.map(scope => [scope, true])),
    preferred_genres: ['Action', 'Adventure'],
    preferred_languages: ['ja', 'hi'],
    total_watch_time_sec: 7200,
  });
  store.preferences.set('user-b', {
    user_id: 'user-b',
    audio_language: 'dub',
    subtitle_language: 'en',
    preferred_quality: '720p',
    spoiler_shield_enabled: false,
    spoiler_shield_overrides: {},
    story_watch_mode: 'complete',
    ai_connect_enabled: true,
    total_watch_time_sec: 3600,
  });

  store.progress.set('user-a', [
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      anime_cover: null,
      season_number: 1,
      episode_number: 594,
      last_completed_episode: 594,
      current_episode: 595,
      playback_position_sec: 1410,
      duration_sec: 1440,
      completion_pct: 97.92,
      status: 'watched',
      is_filler: false,
      is_mixed: false,
      audio_language: 'sub',
      subtitle_language: 'en',
      total_episodes: 1122,
      device_id: 'android',
      last_watched_at: '2026-12-27T10:00:00.000Z',
    },
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      anime_cover: null,
      season_number: 1,
      episode_number: 595,
      last_completed_episode: 595,
      current_episode: 596,
      playback_position_sec: 1420,
      duration_sec: 1440,
      completion_pct: 98.61,
      status: 'watched',
      is_filler: false,
      is_mixed: false,
      audio_language: 'sub',
      subtitle_language: 'en',
      total_episodes: 1122,
      device_id: 'android',
      last_watched_at: '2026-12-27T11:00:00.000Z',
    },
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      anime_cover: null,
      season_number: 1,
      episode_number: 590,
      last_completed_episode: 595,
      current_episode: 596,
      playback_position_sec: 0,
      duration_sec: 1440,
      completion_pct: 0,
      status: 'skipped',
      is_filler: true,
      is_mixed: false,
      audio_language: 'sub',
      subtitle_language: 'en',
      total_episodes: 1122,
      device_id: 'android',
      last_watched_at: '2026-12-27T09:00:00.000Z',
    },
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      anime_cover: null,
      season_number: 1,
      episode_number: 596,
      last_completed_episode: 595,
      current_episode: 596,
      playback_position_sec: 612,
      duration_sec: 1440,
      completion_pct: 42.5,
      status: 'partially_watched',
      is_filler: false,
      is_mixed: false,
      audio_language: 'sub',
      subtitle_language: 'en',
      total_episodes: 1122,
      device_id: 'android',
      last_watched_at: '2026-12-27T12:00:00.000Z',
    },
  ]);

  store.skippedFillers.set('user-a', [
    {
      anime_id: '21',
      episode_number: 590,
      reason: 'optional_crossover',
      skipped_at: '2026-12-27T09:00:00.000Z',
    },
  ]);

  store.watchlists.set('user-a', [
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      anime_cover: null,
      list_status: 'watching',
      score: 9.5,
      episodes_completed: 595,
      total_episodes: 1122,
      updated_at: '2026-12-27T12:00:00.000Z',
    },
  ]);
  store.watchlists.set('user-b', [
    {
      anime_id: '16498',
      anime_title: 'Attack on Titan',
      anilist_id: 16498,
      mal_id: 16498,
      anime_format: 'TV',
      anime_cover: null,
      list_status: 'completed',
      score: 10,
      episodes_completed: 25,
      total_episodes: 25,
      updated_at: '2026-12-26T12:00:00.000Z',
    },
  ]);

  store.favorites.set('user-a', [
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      anime_cover: null,
      added_at: '2026-12-01T00:00:00.000Z',
    },
  ]);

  const now = Date.now();
  store.history.set('user-a', [
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      season_number: 1,
      episode_number: 595,
      status: 'watched',
      duration_watched_sec: 1420,
      is_filler: false,
      device_id: 'android',
      occurred_at: new Date(now - 3600_000).toISOString(),
    },
    {
      anime_id: '21',
      anime_title: 'One Piece',
      anilist_id: 21,
      mal_id: 21,
      anime_format: 'TV',
      season_number: 1,
      episode_number: 594,
      status: 'watched',
      duration_watched_sec: 1410,
      is_filler: false,
      device_id: 'android',
      occurred_at: new Date(now - 86_400_000 - 3600_000).toISOString(),
    },
  ]);
}

async function mintTokenForUser(
  handler: ReturnType<typeof createWorkerHandler>,
  store: InMemoryDataStore,
  userId: string,
  scopes?: AiScope[],
) {
  const regRes = await handler.fetch(
    new Request('https://mcp.anshdeepofficial1.tech/oauth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        client_name: 'ChatGPT Test',
        redirect_uris: ['https://chatgpt.com/connector_platform_oauth_redirect'],
        ...(scopes ? { scope: scopes.join(' ') } : {}),
      }),
    }),
    TEST_ENV,
  );
  const regJson = (await regRes.json()) as { client_id: string };
  const verifier = 'v'.repeat(48);
  const challenge = await sha256Base64Url(verifier);
  const issued = await issueAuthorizationCode({
    store,
    env: TEST_ENV,
    userId,
    clientId: regJson.client_id,
    redirectUri: 'https://chatgpt.com/connector_platform_oauth_redirect',
    codeChallenge: challenge,
    codeChallengeMethod: 'S256',
    ...(scopes ? { scope: scopes.join(' ') } : {}),
    resource: 'https://mcp.anshdeepofficial1.tech/anidash',
  });
  if (!issued.ok) throw new Error(issued.description);

  const tokRes = await handler.fetch(
    new Request('https://mcp.anshdeepofficial1.tech/oauth/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'authorization_code',
        client_id: regJson.client_id,
        code: issued.code,
        redirect_uri: 'https://chatgpt.com/connector_platform_oauth_redirect',
        code_verifier: verifier,
      }),
    }),
    TEST_ENV,
  );
  const tokJson = (await tokRes.json()) as {
    access_token: string;
    refresh_token?: string;
    scope: string;
  };
  return { clientId: regJson.client_id, ...tokJson };
}

async function rpcCall(
  handler: ReturnType<typeof createWorkerHandler>,
  accessToken: string,
  method: string,
  params: Record<string, unknown> = {},
) {
  const res = await handler.fetch(
    new Request('https://mcp.anshdeepofficial1.tech/anidash', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json, text/event-stream',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
    }),
    TEST_ENV,
  );
  const body = (await res.json()) as {
    result?: {
      tools?: Array<{ name: string; annotations?: { readOnlyHint?: boolean; destructiveHint?: boolean } }>;
      content?: Array<{ type: string; text: string }>;
      isError?: boolean;
    };
  };
  return { status: res.status, body };
}

describe('AniDash Universal MCP Server v2.0', () => {
  it('defaults omitted OAuth scope to all 6 read scopes while keeping write scopes strictly opt-in', () => {
    expect(parseValidScopes(undefined)).toEqual([...DEFAULT_READ_SCOPES]);
    expect(parseValidScopes('')).toEqual([...DEFAULT_READ_SCOPES]);
    const approved = resolveApprovedScopes({
      requestedScopes: ['read_watch_progress', 'write_watchlists', 'write_preferences'],
    });
    expect(approved).toEqual(['read_watch_progress']);
    const explicitWrite = resolveApprovedScopes({
      requestedScopes: ['read_watch_progress', 'write_watchlists'],
      approvedScopesInput: ['read_watch_progress', 'write_watchlists', 'write_preferences'],
    });
    // Server strictly intersects with requested scopes!
    expect(explicitWrite).toEqual(['read_watch_progress', 'write_watchlists']);
  });

  it('serves profile, history, library, streaks, and yearly stats with default read scopes', async () => {
    const store = new InMemoryDataStore();
    seedTwoUsers(store);
    const handler = createWorkerHandler(() => ({
      store,
      metadata: createFakeMetadata(),
      rateLimiter: new SlidingWindowRateLimiter(50),
    }));

    const { access_token, scope } = await mintTokenForUser(handler, store, 'user-a');
    expect(scope).toContain('read_watch_history');
    expect(scope).toContain('read_preferences');
    expect(scope).not.toContain('write_');

    const profile = JSON.parse(
      (await rpcCall(handler, access_token, 'tools/call', { name: 'get_user_profile' }))
        .body.result!.content![0]!.text,
    );
    expect(profile.status).toBe('ok');
    expect(profile.linked_accounts.anilist.username).toBe('alice');

    const hist = JSON.parse(
      (await rpcCall(handler, access_token, 'tools/call', { name: 'get_watch_history' }))
        .body.result!.content![0]!.text,
    );
    expect(hist.status).toBe('ok');
    expect(hist.total).toBe(2);

    const streaks = JSON.parse(
      (await rpcCall(handler, access_token, 'tools/call', { name: 'get_watch_streaks' }))
        .body.result!.content![0]!.text,
    );
    expect(streaks.status).toBe('ok');
    expect(streaks.longest_streak_days).toBeGreaterThanOrEqual(2);

    const yearly = JSON.parse(
      (await rpcCall(handler, access_token, 'tools/call', { name: 'get_yearly_watch_statistics' }))
        .body.result!.content![0]!.text,
    );
    expect(yearly.status).toBe('ok');
    expect(yearly.lifetime_watch_time_seconds).toBe(7200);
  });

  it('reports metadata upstream failures truthfully instead of returning empty arrays', async () => {
    const store = new InMemoryDataStore();
    seedTwoUsers(store);
    const handler = createWorkerHandler(() => ({
      store,
      metadata: createFakeMetadata({ failSearch: true }),
      rateLimiter: new SlidingWindowRateLimiter(50),
    }));
    const { access_token } = await mintTokenForUser(handler, store, 'user-a');
    const search = JSON.parse(
      (
        await rpcCall(handler, access_token, 'tools/call', {
          name: 'search_anime',
          arguments: { query: 'One Piece' },
        })
      ).body.result!.content![0]!.text,
    );
    expect(search.status).toBe('unavailable');
    expect(search.error_code).toBe('metadata_upstream_error');
    expect(search.upstream_errors).toContain('anilist:http_429');
  });

  it('registers all v2 tools and enforces granular write scopes, collections, ratings & prefs', async () => {
    const store = new InMemoryDataStore();
    seedTwoUsers(store);
    const handler = createWorkerHandler(() => ({
      store,
      metadata: createFakeMetadata(),
      rateLimiter: new SlidingWindowRateLimiter(50),
    }));

    const { access_token } = await mintTokenForUser(handler, store, 'user-a', [
      'read_watch_progress',
      'read_watch_history',
      'read_watchlists',
      'read_favorites',
      'read_statistics',
      'read_preferences',
      'write_watch_progress',
      'write_watch_history',
      'write_watchlists',
      'write_favorites',
      'write_preferences',
    ]);

    const listRes = await rpcCall(handler, access_token, 'tools/list');
    const tools = listRes.body.result?.tools ?? [];
    const names = tools.map((t) => t.name).sort();
    expect(names).toEqual([...ALL_TOOL_NAMES].sort());
    expect(names.length).toBe(50);

    for (const tool of tools) {
      expect(tool.annotations?.destructiveHint).toBe(tool.annotations?.readOnlyHint === false);
    }

    // Add to watchlist + rate + custom collection
    const addResponse = await rpcCall(handler, access_token, 'tools/call', {
      name: 'add_to_watchlist',
      arguments: {
        anime_id: '154587',
        anime_title: 'Frieren',
        anilist_id: 154587,
        list_status: 'watching',
        episodes_completed: 12,
        total_episodes: 28,
      },
    });
    const added = JSON.parse(addResponse.body.result!.content![0]!.text);
    expect(added.status).toBe('ok');
    expect(added.item.anime_cover).toBe('https://example.com/verified-cover.jpg');
    expect(added.external_tracker_synced).toBe(false);
    expect(added.device_sync_verified).toBe(false);
    const persisted = await store.getWatchlist('user-a', { limit: 100 });
    expect(persisted.items.find((item) => item.anime_id === '154587')?.anime_cover).toBe('https://example.com/verified-cover.jpg');
    const retry = JSON.parse((await rpcCall(handler, access_token, 'tools/call', {
      name: 'add_to_watchlist',
      arguments: {
        anime_id: '154587',
        anime_title: 'Frieren',
        anilist_id: 154587,
        list_status: 'watching',
        episodes_completed: 0,
      },
    })).body.result!.content![0]!.text);
    expect(retry.item.episodes_completed).toBe(12);
    expect(retry.item.anime_cover).toBe('https://example.com/verified-cover.jpg');
    await rpcCall(handler, access_token, 'tools/call', {
      name: 'update_anime_rating',
      arguments: { anime_id: '154587', score: 9.5 },
    });
    await rpcCall(handler, access_token, 'tools/call', {
      name: 'manage_custom_collection',
      arguments: {
        action: 'add_item',
        collection_name: 'Cozy Fantasy',
        anime_id: '154587',
        anime_title: 'Frieren',
      },
    });
    const cols = JSON.parse(
      (await rpcCall(handler, access_token, 'tools/call', { name: 'get_custom_collections' }))
        .body.result!.content![0]!.text,
    );
    expect(cols.collections[0].items[0].anime_id).toBe('154587');

    // Update preferences never flips ai_connect_enabled off
    const prefRes = JSON.parse(
      (
        await rpcCall(handler, access_token, 'tools/call', {
          name: 'update_user_preferences',
          arguments: { audio_language: 'dub', preferred_genres: ['Fantasy'] },
        })
      ).body.result!.content![0]!.text,
    );
    expect(prefRes.preferences.audio_language).toBe('dub');
    expect(prefRes.preferences.ai_connect_enabled).toBe(true);

    // Bob remains isolated
    const bobList = await store.getWatchlist('user-b');
    expect(bobList.items.some((i) => i.anime_id === '154587')).toBe(false);
  });

  it('previews and idempotently imports watch history preserving newer local progress and omitting fake dates', async () => {
    const store = new InMemoryDataStore();
    seedTwoUsers(store);
    const handler = createWorkerHandler(() => ({
      store,
      metadata: createFakeMetadata(),
      rateLimiter: new SlidingWindowRateLimiter(50),
    }));
    const { access_token } = await mintTokenForUser(handler, store, 'user-a', [
      'read_watchlists',
      'read_watch_history',
      'write_watch_history',
      'write_watchlists',
      'write_watch_progress',
    ]);

    const preview = JSON.parse(
      (
        await rpcCall(handler, access_token, 'tools/call', {
          name: 'preview_watch_history_import',
          arguments: {
            source_service: 'crunchyroll',
            items: [
              { title: 'One Piece', episodes_completed: 200 },
              { title: 'Frieren', episodes_completed: 10 },
            ],
          },
        })
      ).body.result!.content![0]!.text,
    );
    expect(preview.summary.matched).toBe(1);
    expect(preview.summary.conflicts_existing_newer).toBe(1);
    expect(preview.summary.ambiguous).toBe(1);
    expect(preview.preview_key).toMatch(/^preview_/);

    const reviewed = JSON.parse(
      (await rpcCall(handler, access_token, 'tools/call', {
        name: 'preview_watch_history_import',
        arguments: { source_service: 'crunchyroll', items: [
          { title: 'One Piece', episodes_completed: 200 },
          { title: 'Frieren', anilist_id: 154587, episodes_completed: 10, list_status: 'watching' },
        ] },
      })).body.result!.content![0]!.text
    );
    expect(reviewed.apply_items).toHaveLength(2);
    const changed = await rpcCall(handler, access_token, 'tools/call', {
      name: 'bulk_import_watch_history',
      arguments: {
        idempotency_key: reviewed.apply_idempotency_key, preview_key: reviewed.preview_key,
        source_service: 'crunchyroll', confirmed: true,
        items: [{ ...reviewed.apply_items[1], episodes_completed: 999 }],
      },
    });
    expect(changed.body.result?.isError).toBe(true);
    expect(changed.body.result?.content?.[0]?.text).toContain('preview_mismatch');

    // Requires explicit confirmation (returns MCP error, no mutation!)
    const unconfirmedRpc = await rpcCall(handler, access_token, 'tools/call', {
      name: 'bulk_import_watch_history',
      arguments: {
        idempotency_key: reviewed.apply_idempotency_key,
        preview_key: reviewed.preview_key,
        source_service: 'crunchyroll',
        confirmed: false,
        items: [{ anime_id: '21', anime_title: 'One Piece', episodes_completed: 200 }],
      },
    });
    expect(unconfirmedRpc.body.result?.isError).toBe(true);
    expect(unconfirmedRpc.body.result?.content?.[0]?.text).toContain('confirmation_required');

    // Requires overwrite_acknowledged when confirm_overwrite=true
    const unackOverwrite = await rpcCall(handler, access_token, 'tools/call', {
      name: 'bulk_import_watch_history',
      arguments: {
        idempotency_key: reviewed.apply_idempotency_key,
        preview_key: reviewed.preview_key,
        source_service: 'crunchyroll',
        confirmed: true,
        confirm_overwrite: true,
        overwrite_acknowledged: false,
        items: [{ anime_id: '21', anime_title: 'One Piece', episodes_completed: 200 }],
      },
    });
    expect(unackOverwrite.body.result?.isError).toBe(true);
    expect(unackOverwrite.body.result?.content?.[0]?.text).toContain('confirmation_required');

    // Rejects forged preview_key
    const badPreview = await rpcCall(handler, access_token, 'tools/call', {
      name: 'bulk_import_watch_history',
      arguments: {
        idempotency_key: reviewed.apply_idempotency_key,
        preview_key: 'preview_forged_invalid',
        source_service: 'crunchyroll',
        confirmed: true,
        items: [{ anime_id: '154587', anime_title: 'Frieren', episodes_completed: 10 }],
      },
    });
    expect(badPreview.body.result?.isError).toBe(true);
    expect(badPreview.body.result?.content?.[0]?.text).toContain('preview_required');

    const prevHistLen = (await store.getWatchHistory('user-a')).total;
    const applied = JSON.parse(
      (
        await rpcCall(handler, access_token, 'tools/call', {
          name: 'bulk_import_watch_history',
          arguments: {
            idempotency_key: reviewed.apply_idempotency_key,
            preview_key: reviewed.preview_key,
            source_service: 'crunchyroll',
            confirmed: true,
            items: reviewed.apply_items,
          },
        })
      ).body.result!.content![0]!.text,
    );
    expect(applied.conflicts.length).toBe(1);
    expect(applied.succeeded).toEqual(['154587']);
    // No watched_at supplied -> MUST NOT invent watch_history timestamps!
    expect((await store.getWatchHistory('user-a')).total).toBe(prevHistLen);

    // Retry with same idempotency_key replays safely without duplicating
    const replay = JSON.parse(
      (
        await rpcCall(handler, access_token, 'tools/call', {
          name: 'bulk_import_watch_history',
          arguments: {
            idempotency_key: reviewed.apply_idempotency_key,
            preview_key: reviewed.preview_key,
            source_service: 'crunchyroll',
            confirmed: true,
            items: reviewed.apply_items,
          },
        })
      ).body.result!.content![0]!.text,
    );
    expect(replay.idempotent_replay).toBe(true);
  });

  it('enforces Spoiler Shield, strips streaming secrets, and validates OAuth metadata + CSRF', async () => {
    const cleaned = sanitizeToolPayload({
      title: 'Safe',
      stream_url: 'https://cdn.example/master.m3u8',
      access_token: 'secret',
    });
    expect(cleaned).toEqual({ title: 'Safe' });

    const store = new InMemoryDataStore();
    seedTwoUsers(store);
    const consentEnv: Env = {
      ...TEST_ENV,
      SUPABASE_URL: 'https://zibaihddjxylpebxbtzg.supabase.co',
      SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_test_key_12345',
    };
    const handler = createWorkerHandler(() => ({
      store,
      metadata: createFakeMetadata(),
      rateLimiter: new SlidingWindowRateLimiter(50),
    }));

    const prRes = await handler.fetch(
      new Request('https://mcp.anshdeepofficial1.tech/.well-known/oauth-protected-resource/anidash'),
      consentEnv,
    );
    expect(await prRes.json()).toEqual(protectedResourceMetadata(consentEnv));

    const { access_token } = await mintTokenForUser(handler, store, 'user-a', ['read_watch_progress']);
    const epRes = JSON.parse(
      (
        await rpcCall(handler, access_token, 'tools/call', {
          name: 'get_episode_information',
          arguments: { anime_id: '21', anilist_id: 21 },
        })
      ).body.result!.content![0]!.text,
    );
    const ep596 = epRes.episodes.find((e: { episode_number: number }) => e.episode_number === 596);
    expect(ep596.spoiler_redacted).toBe(true);
    expect(ep596.title).toBeNull();

    // Check granular checkboxes appear on GET /oauth/authorize
    const reg = (await (
      await handler.fetch(
        new Request('https://mcp.anshdeepofficial1.tech/oauth/register', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            client_name: 'Claude',
            redirect_uris: ['https://claude.ai/api/mcp/auth_callback'],
            scope: 'read_watch_progress write_watchlists',
          }),
        }),
        consentEnv,
      )
    ).json()) as { client_id: string };
    const challenge = await sha256Base64Url('c'.repeat(48));
    const authGet = await handler.fetch(
      new Request(
        `https://mcp.anshdeepofficial1.tech/oauth/authorize?response_type=code&client_id=${encodeURIComponent(reg.client_id)}&redirect_uri=${encodeURIComponent('https://claude.ai/api/mcp/auth_callback')}&code_challenge=${challenge}&code_challenge_method=S256&state=s1&scope=${encodeURIComponent('read_watch_progress write_watchlists')}`,
      ),
      consentEnv,
    );
    const html = await authGet.text();
    expect(html).toContain('value="read_watch_progress" data-requested="true" checked');
    expect(html).toContain('value="write_watchlists" data-requested="true" disabled>'); // Unchecked by default!
    expect(html).toContain('badge write');
    expect(html).toContain('value="write_preferences" data-requested="false" disabled');
    const ticket = html.match(/action:'review',ticket:'([^']+)'/)?.[1];
    expect(ticket).toBeTruthy();
    const cookie = authGet.headers.get('set-cookie')!.split(';')[0]!;
    const post = (user: string, body: object) => handler.fetch(new Request(
      'https://mcp.anshdeepofficial1.tech/oauth/authorize',
      { method: 'POST', headers: { 'Content-Type': 'application/json', Origin: 'https://mcp.anshdeepofficial1.tech', Cookie: cookie, Authorization: 'Bearer ' + user }, body: JSON.stringify({ticket, ...body}) }
    ), consentEnv);
    vi.stubGlobal('fetch', vi.fn(async (_url, options) => new Response(JSON.stringify({
      id: String(options.headers.Authorization).replace('Bearer ', '')
    }), {status: 200})));
    try {
      expect(await (await post('user-a', {action:'review'})).json()).toEqual({allowed_scopes: ['read_watch_progress','write_watchlists']});
      expect(await (await post('user-b', {action:'review'})).json()).toEqual({allowed_scopes: ['read_watch_progress']});
      const decision = await post('user-a', {approve:true, approved_scopes:['read_watch_progress','write_watchlists','write_preferences']});
      expect(decision.status).toBe(200);
      const {code} = await decision.json() as {code: string};
      const exchange = await handler.fetch(new Request('https://mcp.anshdeepofficial1.tech/oauth/token', {
        method: 'POST', headers: {'Content-Type':'application/x-www-form-urlencoded'},
        body: new URLSearchParams({grant_type:'authorization_code',code,client_id:reg.client_id,redirect_uri:'https://claude.ai/api/mcp/auth_callback',code_verifier:'c'.repeat(48)})
      }), consentEnv);
      expect(exchange.status).toBe(200);
      const token = await exchange.json() as {scope:string};
      expect(token.scope.split(' ').sort()).toEqual(['read_watch_progress','write_watchlists']);
    } finally { vi.unstubAllGlobals(); }
    const implicit = await handler.fetch(new Request('https://mcp.anshdeepofficial1.tech/oauth/register', {
      method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({client_name:'ChatGPT',redirect_uris:['https://chatgpt.com/connector/oauth/callback']})
    }), consentEnv);
    expect(implicit.status).toBe(201);
    const registered = await implicit.json() as {scope:string};
    expect(registered.scope.split(' ').sort()).toEqual([...ALL_SUPPORTED_SCOPES].sort());
  });
});
