import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { z } from 'zod';
import { MetadataProvider } from '../providers';
import { hasRequiredScope, sanitizeToolPayload, sha256Hex } from '../security';
import {
  applySpoilerFilterToArcs,
  applySpoilerFilterToEpisode,
  computeSpoilerBoundary,
} from '../spoiler';
import { DataStore } from '../store';
import {
  AiScope,
  AuthContext,
  WatchlistItemRecord,
  WatchlistStatus,
} from '../types';

const READ_ONLY_LOCAL = {
  readOnlyHint: true,
  destructiveHint: false,
  idempotentHint: true,
  openWorldHint: false,
} as const;

const READ_ONLY_EXTERNAL = {
  readOnlyHint: true,
  destructiveHint: false,
  idempotentHint: true,
  openWorldHint: true,
} as const;

const WRITE_IDEMPOTENT = {
  readOnlyHint: false,
  destructiveHint: true,
  idempotentHint: true,
  openWorldHint: false,
} as const;

const WRITE_MUTATING = {
  readOnlyHint: false,
  destructiveHint: true,
  idempotentHint: true,
  openWorldHint: false,
} as const;

const WRITE_EXTERNAL_PREVIEW = {
  readOnlyHint: true,
  destructiveHint: false,
  idempotentHint: true,
  openWorldHint: true,
} as const;

async function fullWatchlist(store:DataStore, userId:string) {
  const first=await store.getWatchlist(userId,{limit:100,offset:0});
  const items=[...first.items];
  // Bounded pagination; report incomplete coverage instead of claiming exact totals.
  for(let offset=100;offset<Math.min(first.total,2000);offset+=100){
    const page=await store.getWatchlist(userId,{limit:100,offset});
    items.push(...page.items);
    if(page.items.length<100)break;
  }
  return {items,total:first.total};
}

function reconcileWatchlist(items:WatchlistItemRecord[], progress:Awaited<ReturnType<DataStore['getWatchProgress']>>) {
  const byId=new Map<string,typeof progress>();
  for(const row of progress){
    const rows=byId.get(row.anime_id)??[];
    rows.push(row);byId.set(row.anime_id,rows);
  }
  return items.map(item=>{
    const rows=byId.get(item.anime_id)??[];
    return {...item,mal_id:item.mal_id??rows.find(r=>r.mal_id!==null)?.mal_id??null,
      total_episodes:item.total_episodes||Math.max(0,...rows.map(r=>r.total_episodes)),
      episodes_completed:Math.max(item.episodes_completed,...rows.map(r=>r.last_completed_episode))};
  });
}

function okResponse(payload: unknown) {
  const safe = sanitizeToolPayload(payload);
  return {
    content: [{ type: 'text' as const, text: JSON.stringify(safe, null, 2) }],
  };
}

function errorResponse(code: string, message: string, extra: Record<string, unknown> = {}) {
  return {
    isError: true,
    content: [
      {
        type: 'text' as const,
        text: JSON.stringify({ error: code, message, ...extra }),
      },
    ],
  };
}

export const ALL_READ_TOOL_NAMES = [
  // Account & Library (15)
  'get_user_profile',
  'get_user_library',
  'get_currently_watching',
  'get_watch_progress',
  'get_last_completed_episode',
  'get_resume_position',
  'get_recent_activity',
  'get_watch_history',
  'get_completed_anime',
  'get_completed_movies',
  'get_watchlist',
  'get_favorites',
  'get_custom_collections',
  'get_import_history',
  // Anime Information (10)
  'search_anime',
  'get_anime_details',
  'get_episode_information',
  'get_anime_arcs',
  'get_season_information',
  'get_filler_episodes',
  'get_next_episode',
  'get_movie_watch_order',
  'get_anime_release_schedule',
  'get_dub_availability',
  // Personalized Statistics & Preferences (11)
  'get_watch_statistics',
  'get_total_watch_time',
  'get_daily_watch_statistics',
  'get_weekly_watch_statistics',
  'get_monthly_watch_statistics',
  'get_yearly_watch_statistics',
  'get_watch_streaks',
  'get_anime_progress_percentage',
  'get_user_preferences',
  'get_personalized_recommendations',
  'get_spoiler_boundary',
  // Read-only migration preview (1)
  'preview_watch_history_import',
] as const;

export const ALL_WRITE_TOOL_NAMES = [
  'add_to_watchlist',
  'update_watchlist_status',
  'update_watch_progress',
  'mark_episode_watched',
  'mark_anime_completed',
  'add_to_favorites',
  'toggle_favorite',
  'update_anime_rating',
  'mark_filler_skipped',
  'skip_filler_episode',
  'manage_custom_collection',
  'update_user_preferences',
  'bulk_sync_watchlist',
  'bulk_import_watch_history',
] as const;

export const ALL_TOOL_NAMES = [
  ...ALL_READ_TOOL_NAMES,
  ...ALL_WRITE_TOOL_NAMES,
] as const;

function computePeriodStats(
  history: Array<{ occurred_at: string; duration_watched_sec: number; status: string; is_filler: boolean }>,
  days: number,
  nowMs: number = Date.now(),
) {
  const cutoffIso = new Date(nowMs - days * 86_400_000).toISOString();
  const inWindow = history.filter((h) => h.occurred_at >= cutoffIso);
  const completedNonFiller = inWindow.filter(
    (h) => (h.status === 'watched' || h.status === 'manually_marked') && !h.is_filler,
  );
  const skipped = inWindow.filter((h) => h.status === 'skipped');
  const totalSec = inWindow.reduce((sum, h) => sum + Math.max(0, h.duration_watched_sec), 0);
  return {
    window_days: days,
    since: cutoffIso,
    history_availability:history.length?'recorded_events':'no_synced_events',
    episodes_watched: history.length?completedNonFiller.length:null,
    episodes_skipped: history.length?skipped.length:null,
    watch_time_seconds: history.length?totalSec:null,
    watch_time_minutes: history.length?Math.round(totalSec / 60):null,
    watch_time_hours: history.length?Number((totalSec / 3600).toFixed(2)):null,
  };
}

function computeStreaks(
  history: Array<{ occurred_at: string; status: string; is_filler: boolean }>,
  nowMs: number = Date.now(),
) {
  const validDates = new Set<string>();
  const weekdayCounts = [0, 0, 0, 0, 0, 0, 0];
  for (const h of history) {
    if (h.status === 'skipped' || h.is_filler) continue;
    const ms = Date.parse(h.occurred_at);
    if (!Number.isFinite(ms)) continue;
    const d = new Date(ms);
    validDates.add(d.toISOString().slice(0, 10));
    weekdayCounts[d.getUTCDay()] = (weekdayCounts[d.getUTCDay()] ?? 0) + 1;
  }
  if (validDates.size === 0) return null;

  const sorted = [...validDates].sort();
  let longest = 1;
  let running = 1;
  for (let i = 1; i < sorted.length; i++) {
    const prev = Date.parse(`${sorted[i - 1]}T00:00:00Z`);
    const cur = Date.parse(`${sorted[i]}T00:00:00Z`);
    if (cur - prev === 86_400_000) {
      running++;
      if (running > longest) longest = running;
    } else {
      running = 1;
    }
  }

  let current = 0;
  let cursor = new Date(nowMs);
  const todayKey = cursor.toISOString().slice(0, 10);
  if (!validDates.has(todayKey)) {
    cursor = new Date(nowMs - 86_400_000);
  }
  while (validDates.has(cursor.toISOString().slice(0, 10))) {
    current++;
    cursor = new Date(cursor.getTime() - 86_400_000);
  }

  const dayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  let topDayIdx = 0;
  for (let i = 1; i < 7; i++) {
    if ((weekdayCounts[i] ?? 0) > (weekdayCounts[topDayIdx] ?? 0)) topDayIdx = i;
  }

  return {
    current_streak_days: current,
    longest_streak_days: longest,
    active_days_tracked: validDates.size,
    most_active_weekday_utc: dayNames[topDayIdx],
    weekday_activity_utc: Object.fromEntries(dayNames.map((n, i) => [n, weekdayCounts[i] ?? 0])),
  };
}

function normalizeTitle(raw: string): string {
  return raw.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
}

export function registerAniDashTools(
  server: McpServer,
  ctx: { store: DataStore; metadata: MetadataProvider; auth: AuthContext },
): void {
  const { store, metadata, auth } = ctx;

  async function guard<T>(
    toolName: string,
    requiredScope: AiScope | readonly AiScope[] | null,
    handler: () => Promise<T>,
    auditMeta?: Record<string, unknown>,
  ) {
    const start = Date.now();
    const allowed =
      requiredScope === null
        ? true
        : Array.isArray(requiredScope)
          ? requiredScope.every((scope) => hasRequiredScope(auth, scope))
          : hasRequiredScope(auth, requiredScope as AiScope);
    if (!allowed) {
      const label = Array.isArray(requiredScope) ? requiredScope.join(' & ') : String(requiredScope);
      await store.logAudit({
        user_id: auth.userId,
        connection_id: auth.connectionId,
        tool_name: toolName,
        outcome: 'denied',
        latency_ms: Date.now() - start,
        error_code: `missing_scope:${label}`,
      });
      return errorResponse(
        'insufficient_scope',
        `This connection lacks required permission: ${label}. Re-authorize with that permission enabled.`,
        { required_scope: requiredScope },
      );
    }
    try {
      const result = await handler();
      await store.logAudit({
        user_id: auth.userId,
        connection_id: auth.connectionId,
        tool_name: toolName,
        outcome: 'ok',
        latency_ms: Date.now() - start,
        ...(auditMeta ? { metadata: auditMeta } : {}),
      });
      return okResponse(result);
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Internal tool error';
      await store.logAudit({
        user_id: auth.userId,
        connection_id: auth.connectionId,
        tool_name: toolName,
        outcome: 'error',
        latency_ms: Date.now() - start,
        error_code: 'tool_error',
      });
      return errorResponse('backend_error', message);
    }
  }

  // =========================================================================
  // ACCOUNT, LIBRARY & PROGRESS (READ)
  // =========================================================================
  server.tool(
    'get_user_profile',
    'Get the authenticated user profile and linked AniList/MAL identifiers (never exposes tokens).',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_user_profile', 'read_preferences', async () => {
        const profile = await store.getUserProfile(auth.userId);
        if (!profile) {
          return {
            status: 'unavailable',
            message: 'User profile not yet synced from AniDash. Open Settings > AI Connect and tap Sync.',
          };
        }
        return {
          status: 'ok',
          profile,
          linked_accounts: {
            anilist: profile.anilist_username
              ? { linked: true, id: profile.anilist_id, username: profile.anilist_username }
              : { linked: false, id: null, username: null },
            myanimelist: profile.mal_username
              ? { linked: true, id: profile.mal_id, username: profile.mal_username }
              : { linked: false, id: null, username: null },
          },
        };
      }),
  );

  server.tool(
    'get_user_library',
    'Get a unified overview of the user anime library across all 6 statuses, favorites, and custom collections.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_user_library', 'read_watchlists', async () => {
        const [wl, favs, cols, progress] = await Promise.all([
          fullWatchlist(store,auth.userId),
          store.getFavorites(auth.userId, { limit: 100, offset: 0 }),
          store.getCollections(auth.userId),
          hasRequiredScope(auth,'read_watch_progress')?store.getWatchProgress(auth.userId):Promise.resolve([]),
        ]);
        const items=reconcileWatchlist(wl.items,progress);
        const counts = {
          watching: 0,
          planning: 0,
          completed: 0,
          paused: 0,
          dropped: 0,
          rewatching: 0,
        };
        for (const item of items) {
          counts[item.list_status] = (counts[item.list_status] ?? 0) + 1;
        }
        return {
          status: 'ok',
          total_library_entries: wl.total,
          status_counts: counts,
          favorites_count: favs.total,
          custom_collections_count: cols.length,
          collections: cols.map((c) => ({ id: c.id, name: c.name, count: c.items?.length ?? 0 })),
          items: items.slice(0,100),
          entries_counted:items.length,
          counts_complete:items.length===wl.total,
          total_recorded_non_movie_episodes:items.filter(i=>i.anime_format.toUpperCase()!=='MOVIE').reduce((n,i)=>n+i.episodes_completed,0),
        };
      }),
  );

  server.tool(
    'get_currently_watching',
    'List anime currently being watched, excluding skipped fillers from watched counts.',
    {
      limit: z.number().int().min(1).max(100).default(25),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_LOCAL,
    async ({ limit, offset }) =>
      guard('get_currently_watching', 'read_watch_progress', async () => {
        const [list, progress, skipped, prefs] = await Promise.all([
          store.getWatchlist(auth.userId, { status: 'watching', limit, offset }),
          store.getWatchProgress(auth.userId),
          store.getSkippedFillers(auth.userId),
          store.getUserPreferences(auth.userId),
        ]);
        const items = list.items.map((item) => {
          const boundary = computeSpoilerBoundary({
            animeId: item.anime_id,
            progressRows: progress,
            skippedFillers: skipped,
            preferences: prefs,
            totalEpisodes: item.total_episodes,
          });
          return {
            ...item,
            last_completed_episode: boundary.last_completed_episode,
            highest_reached_episode: boundary.highest_reached_episode,
            actual_watched_episodes_count: boundary.actual_watched_episodes_count,
            skipped_filler_episodes: boundary.skipped_filler_episodes,
            next_episode: boundary.next_episode,
          };
        });
        return {
          status: 'ok',
          total: list.total,
          limit,
          offset,
          items,
          ...(list.total === 0
            ? { note: 'No currently watching entries are synced to AniDash Cloud yet.' }
            : {}),
        };
      }),
  );

  server.tool(
    'get_watch_progress',
    'Get detailed watch progress rows for a specific anime or all tracked anime.',
    {
      anime_id: z.string().min(1).optional(),
      limit: z.number().int().min(1).max(100).default(50),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_LOCAL,
    async ({ anime_id, limit, offset }) =>
      guard('get_watch_progress', 'read_watch_progress', async () => {
        const rows = await store.getWatchProgress(auth.userId, anime_id);
        const library=hasRequiredScope(auth,'read_watchlists')?await fullWatchlist(store,auth.userId):{items:[]};
        const byId=new Map(library.items.map(i=>[i.anime_id,i]));
        return {
          status: 'ok',
          total: rows.length,
          limit,
          offset,
          items: rows.slice(offset, offset + limit).map(r=>({...r,mal_id:r.mal_id??byId.get(r.anime_id)?.mal_id??null,total_episodes:r.total_episodes||byId.get(r.anime_id)?.total_episodes||0})),
          ...(rows.length === 0
            ? { note: 'No watch progress records are synced to AniDash Cloud yet.' }
            : {}),
        };
      }),
  );

  server.tool(
    'get_last_completed_episode',
    'Get the last completed non-filler episode and actual watched count for an anime.',
    { anime_id: z.string().min(1) },
    READ_ONLY_LOCAL,
    async ({ anime_id }) =>
      guard('get_last_completed_episode', 'read_watch_progress', async () => {
        const [rows, skipped, prefs] = await Promise.all([
          store.getWatchProgress(auth.userId, anime_id),
          store.getSkippedFillers(auth.userId, anime_id),
          store.getUserPreferences(auth.userId),
        ]);
        if (rows.length === 0) {
          return { status: 'unavailable', anime_id, message: 'No watch progress recorded for this anime.' };
        }
        const boundary = computeSpoilerBoundary({
          animeId: anime_id,
          progressRows: rows,
          skippedFillers: skipped,
          preferences: prefs,
        });
        return {
          status: 'ok',
          anime_id,
          last_completed_episode: boundary.last_completed_episode,
          highest_reached_episode: boundary.highest_reached_episode,
          actual_watched_episodes_count: boundary.actual_watched_episodes_count,
          skipped_filler_episodes: boundary.skipped_filler_episodes,
          next_episode: boundary.next_episode,
        };
      }),
  );

  server.tool(
    'get_resume_position',
    'Get the exact playback resume timestamp for an anime without exposing streaming URLs.',
    { anime_id: z.string().min(1) },
    READ_ONLY_LOCAL,
    async ({ anime_id }) =>
      guard('get_resume_position', 'read_watch_progress', async () => {
        const rows = await store.getWatchProgress(auth.userId, anime_id);
        if (rows.length === 0) {
          return { status: 'unavailable', anime_id, message: 'No resume position recorded.' };
        }
        const partial = rows.find((r) => r.status === 'partially_watched') ?? rows[0]!;
        return {
          status: 'ok',
          anime_id,
          anime_title: partial.anime_title,
          season_number: partial.season_number,
          episode_number: partial.episode_number,
          playback_position_sec: partial.playback_position_sec,
          duration_sec: partial.duration_sec,
          completion_pct: partial.completion_pct,
          playback_status: partial.status,
          audio_language: partial.audio_language,
          subtitle_language: partial.subtitle_language,
          last_watched_at: partial.last_watched_at,
        };
      }),
  );

  server.tool(
    'get_recent_activity',
    'Get recent watch activity events (newest first).',
    { limit: z.number().int().min(1).max(50).default(15) },
    READ_ONLY_LOCAL,
    async ({ limit }) =>
      guard('get_recent_activity', 'read_watch_history', async () => {
        const data = await store.getWatchHistory(auth.userId, { limit, offset: 0 });
        return { status: 'ok', ...data };
      }),
  );

  server.tool(
    'get_watch_history',
    'Get paginated watch history filtered optionally by anime or ISO timestamp.',
    {
      anime_id: z.string().min(1).optional(),
      since_iso: z.string().optional(),
      limit: z.number().int().min(1).max(100).default(25),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_LOCAL,
    async ({ anime_id, since_iso, limit, offset }) =>
      guard('get_watch_history', 'read_watch_history', async () => {
        const data = await store.getWatchHistory(auth.userId, {
          animeId: anime_id,
          sinceIso: since_iso,
          limit,
          offset,
        });
        return { status: 'ok', limit, offset, ...data };
      }),
  );

  server.tool(
    'get_completed_anime',
    'List completed anime series (excluding movies).',
    {
      limit: z.number().int().min(1).max(100).default(25),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_LOCAL,
    async ({ limit, offset }) =>
      guard('get_completed_anime', 'read_watch_history', async () => {
        const data = await store.getWatchlist(auth.userId, { status: 'completed', limit: 100, offset: 0 });
        const series = data.items.filter((i) => i.anime_format.toUpperCase() !== 'MOVIE');
        return { status: 'ok', total: series.length, limit, offset, items: series.slice(offset, offset + limit) };
      }),
  );

  server.tool(
    'get_completed_movies',
    'List completed anime movies.',
    {
      limit: z.number().int().min(1).max(100).default(25),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_LOCAL,
    async ({ limit, offset }) =>
      guard('get_completed_movies', 'read_watch_history', async () => {
        const data = await store.getWatchlist(auth.userId, { status: 'completed', limit: 100, offset: 0 });
        const movies = data.items.filter((i) => i.anime_format.toUpperCase() === 'MOVIE');
        return { status: 'ok', total: movies.length, limit, offset, items: movies.slice(offset, offset + limit) };
      }),
  );

  server.tool(
    'get_watchlist',
    'List user watchlist entries with optional status filtering and pagination.',
    {
      status: z.enum(['watching', 'planning', 'completed', 'paused', 'dropped', 'rewatching']).optional(),
      limit: z.number().int().min(1).max(100).default(25),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_LOCAL,
    async ({ status, limit, offset }) =>
      guard('get_watchlist', 'read_watchlists', async () => {
        const data = await store.getWatchlist(auth.userId, { status, limit, offset });
        return { status: 'ok', limit, offset, ...data };
      }),
  );

  server.tool(
    'get_favorites',
    'List the authenticated user favorite anime and movies.',
    {
      limit: z.number().int().min(1).max(100).default(25),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_LOCAL,
    async ({ limit, offset }) =>
      guard('get_favorites', 'read_favorites', async () => {
        const data = await store.getFavorites(auth.userId, { limit, offset });
        return { status: 'ok', limit, offset, ...data };
      }),
  );

  server.tool(
    'get_custom_collections',
    'List custom anime collections created by the user.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_custom_collections', 'read_watchlists', async () => {
        const collections = await store.getCollections(auth.userId);
        return { status: 'ok', total: collections.length, collections };
      }),
  );

  server.tool(
    'get_import_history',
    'List past AI-assisted watch history import jobs.',
    { limit: z.number().int().min(1).max(50).default(20) },
    READ_ONLY_LOCAL,
    async ({ limit }) =>
      guard('get_import_history', 'read_watch_history', async () => {
        const jobs = await store.listImportJobs(auth.userId, limit);
        return { status: 'ok', total: jobs.length, jobs };
      }),
  );

  // =========================================================================
  // ANIME INFORMATION (READ — truthful upstream error handling)
  // =========================================================================
  server.tool(
    'search_anime',
    'Search anime via AniList (with Jikan & Kitsu fallbacks). Reports upstream errors instead of returning fake empty results.',
    {
      query: z.string().min(1).max(120),
      limit: z.number().int().min(1).max(25).default(10),
    },
    READ_ONLY_EXTERNAL,
    async ({ query, limit }) =>
      guard('search_anime', null, async () => {
        const res = await metadata.searchAnime(query, limit);
        if (!res.ok) {
          return {
            status: 'unavailable',
            error_code: res.error_code,
            query,
            message: res.message,
            upstream_errors: res.upstream_errors,
          };
        }
        return {
          status: 'ok',
          source: res.source,
          query,
          count: res.data.length,
          results: res.data,
        };
      }),
  );

  server.tool(
    'get_anime_details',
    'Get anime metadata enriched with the user server-side spoiler boundary.',
    { anilist_id: z.number().int().positive() },
    READ_ONLY_EXTERNAL,
    async ({ anilist_id }) =>
      guard('get_anime_details', null, async () => {
        const res = await metadata.getAnimeDetails(anilist_id);
        if (!res.ok) {
          return {
            status: 'unavailable',
            error_code: res.error_code,
            anilist_id,
            message: res.message,
            upstream_errors: res.upstream_errors,
          };
        }
        const [rows, skipped, prefs] = await Promise.all([
          store.getWatchProgress(auth.userId, String(anilist_id)),
          store.getSkippedFillers(auth.userId, String(anilist_id)),
          store.getUserPreferences(auth.userId),
        ]);
        const boundary = computeSpoilerBoundary({
          animeId: String(anilist_id),
          progressRows: rows,
          skippedFillers: skipped,
          preferences: prefs,
          totalEpisodes: res.data.episodes,
        });
        return { status: 'ok', source: res.source, anime: res.data, spoiler_boundary: boundary };
      }),
  );

  server.tool(
    'get_episode_information',
    'Get episode metadata filtered by the user server-level Spoiler Shield.',
    {
      anime_id: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      episode_number: z.number().int().positive().optional(),
      limit: z.number().int().min(1).max(100).default(25),
      offset: z.number().int().min(0).default(0),
    },
    READ_ONLY_EXTERNAL,
    async ({ anime_id, anilist_id, mal_id, episode_number, limit, offset }) =>
      guard('get_episode_information', null, async () => {
        const rawEpisodes = await metadata.getEpisodes(
          mal_id ?? null,
          anilist_id ?? (Number.isInteger(Number(anime_id)) ? Number(anime_id) : null),
        );
        if (!rawEpisodes) {
          return { status: 'unavailable', anime_id, message: 'Verified episode metadata is unavailable from upstream APIs.' };
        }
        const [rows, skipped, prefs] = await Promise.all([
          store.getWatchProgress(auth.userId, anime_id),
          store.getSkippedFillers(auth.userId, anime_id),
          store.getUserPreferences(auth.userId),
        ]);
        const boundary = computeSpoilerBoundary({
          animeId: anime_id,
          progressRows: rows,
          skippedFillers: skipped,
          preferences: prefs,
        });
        const filtered = (
          episode_number ? rawEpisodes.filter((e) => e.episode_number === episode_number) : rawEpisodes
        ).map((ep) => applySpoilerFilterToEpisode(ep, boundary));
        return {
          status: 'ok',
          anime_id,
          spoiler_boundary: boundary,
          total: filtered.length,
          limit,
          offset,
          episodes: filtered.slice(offset, offset + limit),
        };
      }),
  );

  server.tool(
    'get_anime_arcs',
    'Get verified story arcs with future arc names redacted under Spoiler Shield.',
    { anime_id: z.string().min(1) },
    READ_ONLY_EXTERNAL,
    async ({ anime_id }) =>
      guard('get_anime_arcs', null, async () => {
        const [rows, skipped, prefs, arcData] = await Promise.all([
          store.getWatchProgress(auth.userId, anime_id),
          store.getSkippedFillers(auth.userId, anime_id),
          store.getUserPreferences(auth.userId),
          metadata.getArcs&&Number.isSafeInteger(Number(anime_id))&&Number(anime_id)>0?metadata.getArcs(Number(anime_id)):Promise.resolve(null),
        ]);
        const boundary = computeSpoilerBoundary({
          animeId: anime_id,
          progressRows: rows,
          skippedFillers: skipped,
          preferences: prefs,
          arcs:arcData??undefined,
        });
        const arcs=arcData??[];
        if (arcs.length === 0) {
          return {
            status: 'unknown',
            anime_id,
            spoiler_boundary: boundary,
            message: 'Verified server-side arc boundaries are not available for this anime from the connected metadata source.',
          };
        }
        return { status: 'ok', anime_id, source:'FillerLists (CC BY-SA 4.0, https://fillerlists.com/data)', spoiler_boundary: boundary, arcs: applySpoilerFilterToArcs(arcs, boundary) };
      }),
  );

  server.tool(
    'get_season_information',
    'Get verified season and sequel relationships for an anime.',
    { anilist_id: z.number().int().positive() },
    READ_ONLY_EXTERNAL,
    async ({ anilist_id }) =>
      guard('get_season_information', null, async () => {
        const res = await metadata.getAnimeDetails(anilist_id);
        if (!res.ok) return { status: 'unavailable', error_code: res.error_code, anilist_id, message: res.message };
        if(res.data.relations_verified===false) return {status:'unavailable',anilist_id,source:res.source,message:'Basic metadata is available, but season relations are not verified.'};
        const seasons = res.data.relations.filter((r) =>
          ['PREQUEL', 'SEQUEL', 'PARENT', 'SIDE_STORY', 'ALTERNATIVE'].includes(r.relation_type),
        );
        return {
          status: 'ok',
          anilist_id,
          title: res.data.title,
          format: res.data.format,
          episodes: res.data.episodes,
          related_seasons: seasons,
          source:res.source,
          relation_coverage:res.data.relations_partial?'partial':'verified_provider',
        };
      }),
  );

  server.tool(
    'get_filler_episodes',
    'List verified filler episodes and the user skipped filler list.',
    {
      anime_id: z.string().min(1),
      mal_id: z.number().int().positive().optional(),
    },
    READ_ONLY_EXTERNAL,
    async ({ anime_id, mal_id }) =>
      guard('get_filler_episodes', null, async () => {
        const userSkipped = await store.getSkippedFillers(auth.userId, anime_id);
        const numericId=Number(anime_id);
        const episodes = await metadata.getEpisodes(mal_id ?? null, Number.isSafeInteger(numericId)&&numericId>0?numericId:null);
        if (!episodes) {
          return {
            status: 'unknown',
            anime_id,
            user_skipped_fillers: userSkipped.map((s) => s.episode_number),
            message: 'Public filler verification unavailable for this title.',
          };
        }
        return {
          status: episodes.every(e=>e.is_filler!==null)?'ok':episodes.some(e=>e.is_filler!==null)?'partial':'unknown',
          anime_id,
          classification_sources:[...new Set(episodes.map(e=>e.classification_source).filter(Boolean))],
          verified_episode_count:episodes.filter(e=>e.is_filler!==null).length,
          total_metadata_episodes:episodes.length,
          verified_filler_episodes: episodes.filter((e) => e.is_filler === true).map((e) => e.episode_number),
          user_skipped_fillers: userSkipped.map((s) => s.episode_number),
        };
      }),
  );

  server.tool(
    'get_next_episode',
    'Get the next episode for the user to watch plus next airing info if releasing.',
    {
      anime_id: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
    },
    READ_ONLY_EXTERNAL,
    async ({ anime_id, anilist_id }) =>
      guard('get_next_episode', null, async () => {
        const [rows, skipped, prefs, detailsRes] = await Promise.all([
          store.getWatchProgress(auth.userId, anime_id),
          store.getSkippedFillers(auth.userId, anime_id),
          store.getUserPreferences(auth.userId),
          anilist_id ? metadata.getAnimeDetails(anilist_id) : Promise.resolve(null),
        ]);
        const details = detailsRes && detailsRes.ok ? detailsRes.data : null;
        const boundary = computeSpoilerBoundary({
          animeId: anime_id,
          progressRows: rows,
          skippedFillers: skipped,
          preferences: prefs,
          totalEpisodes: details?.episodes ?? null,
        });
        return {
          status: 'ok',
          anime_id,
          next_episode_to_watch: boundary.next_episode,
          last_completed_episode: boundary.last_completed_episode,
          next_airing_episode: details?.next_airing_episode ?? null,
          spoiler_protection_active: boundary.spoiler_protection_active,
        };
      }),
  );

  server.tool(
    'get_movie_watch_order',
    'Get related anime movies and side stories for watch-order guidance.',
    { anilist_id: z.number().int().positive() },
    READ_ONLY_EXTERNAL,
    async ({ anilist_id }) =>
      guard('get_movie_watch_order', null, async () => {
        const res = await metadata.getAnimeDetails(anilist_id);
        if (!res.ok) return { status: 'unavailable', error_code: res.error_code, anilist_id, message: res.message };
        if(res.data.relations_verified===false) return {status:'unavailable',anilist_id,source:res.source,message:'Basic metadata is available, but movie relations are not verified.'};
        const movies = res.data.relations.filter((r) => r.format === 'MOVIE');
        return {
          status: 'ok',
          anilist_id,
          title: res.data.title,
          movies,
          source:res.source,
          relation_coverage:res.data.relations_partial?'partial':'verified_provider',
          placement_note:
            movies.length > 0
              ? 'Exact episode insertion points are only reported when verified.'
              : 'No linked movies reported.',
        };
      }),
  );

  server.tool(
    'get_anime_release_schedule',
    'Get upcoming anime episode release schedule from AniList.',
    { day: z.enum(['today', 'upcoming_week']).optional() },
    READ_ONLY_EXTERNAL,
    async ({ day }) =>
      guard('get_anime_release_schedule', null, async () => {
        const schedule = await metadata.getReleaseSchedule(day === 'today' ? 'today' : undefined);
        if (!schedule) {
          return { status: 'unavailable', message: 'Release schedule is temporarily unavailable.' };
        }
        return { status: schedule.some(s=>s.coverage==='partial')?'partial':'ok', window: day ?? 'upcoming_week', count: schedule.length, schedule, ...(schedule.some(s=>s.coverage==='partial')?{note:'Partial sample of currently airing titles; not a complete release calendar.'}:{}) };
      }),
  );

  server.tool(
    'get_dub_availability',
    'Return verified dub availability status. Never fabricates unverified dub counts.',
    {
      anime_id: z.string().min(1),
      language: z.enum(['hi', 'en', 'ja', 'ta', 'te']).optional(),
    },
    READ_ONLY_LOCAL,
    async ({ anime_id, language }) =>
      guard('get_dub_availability', null, async () => ({
        status: 'unknown',
        anime_id,
        language: language ?? 'all',
        verified_languages: [],
        message:
          'Verified server-side dub episode counts are unavailable. Check inside the AniDash app against installed extensions; AniDash never fabricates dub availability.',
      })),
  );

  // =========================================================================
  // PERSONALIZED STATISTICS & PREFERENCES (READ)
  // =========================================================================
  server.tool(
    'get_watch_statistics',
    'Get summary watch statistics excluding skipped fillers from completed counts.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_watch_statistics', 'read_statistics', async () => {
        const [watchlist, history, skipped, prefs, progress] = await Promise.all([
          fullWatchlist(store,auth.userId),
          store.getWatchHistory(auth.userId, { limit: 100, offset: 0 }),
          store.getSkippedFillers(auth.userId),
          store.getUserPreferences(auth.userId),
          store.getWatchProgress(auth.userId),
        ]);
        watchlist.items=reconcileWatchlist(watchlist.items,progress);
        const watchedNonFiller = history.items.filter(
          (h) => (h.status === 'watched' || h.status === 'manually_marked') && !h.is_filler,
        );
        return {
          status: 'ok',
          completed_series: watchlist.items.filter(
            (i) => i.list_status === 'completed' && i.anime_format.toUpperCase() !== 'MOVIE',
          ).length,
          completed_movies: watchlist.items.filter(
            (i) => i.list_status === 'completed' && i.anime_format.toUpperCase() === 'MOVIE',
          ).length,
          currently_watching: watchlist.items.filter((i) => i.list_status === 'watching').length,
          paused: watchlist.items.filter((i) => i.list_status === 'paused').length,
          dropped: watchlist.items.filter((i) => i.list_status === 'dropped').length,
          rewatching: watchlist.items.filter((i) => i.list_status === 'rewatching').length,
          planning: watchlist.items.filter((i) => i.list_status === 'planning').length,
          skipped_fillers_count: skipped.length,
          recent_non_filler_episodes_watched: history.total===0?null:watchedNonFiller.length,
          recorded_non_movie_episodes_completed:watchlist.items.filter(i=>i.anime_format.toUpperCase()!=='MOVIE').reduce((n,i)=>n+i.episodes_completed,0),
          recorded_episode_count_basis:'library progress; not individually verified watch events',
          library_counts_complete:watchlist.items.length===watchlist.total,
          watch_history_records:history.total,
          total_watch_time_seconds: prefs&&prefs.total_watch_time_sec>0 ? prefs.total_watch_time_sec : null,
          total_watch_time_hours: prefs&&prefs.total_watch_time_sec>0 ? Number((prefs.total_watch_time_sec / 3600).toFixed(2)) : null,
        };
      }),
  );

  server.tool(
    'get_total_watch_time',
    'Get the user total verified watch time (distinguishes unavailable vs zero).',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_total_watch_time', 'read_statistics', async () => {
        const prefs = await store.getUserPreferences(auth.userId);
        if (!prefs || prefs.total_watch_time_sec<=0) {
          return { status: 'unavailable', message: 'Verified watch time has not been synced yet.' };
        }
        const totalSec = prefs.total_watch_time_sec;
        return {
          status: 'ok',
          total_watch_time_seconds: totalSec,
          total_watch_time_minutes: Math.round(totalSec / 60),
          total_watch_time_hours: Number((totalSec / 3600).toFixed(2)),
          total_watch_time_days: Number((totalSec / 86400).toFixed(2)),
        };
      }),
  );

  server.tool(
    'get_daily_watch_statistics',
    'Get viewing statistics for the last 24 hours.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_daily_watch_statistics', 'read_statistics', async () => {
        const { items } = await store.getWatchHistory(auth.userId, { limit: 100, offset: 0 });
        return { status: 'ok', ...computePeriodStats(items, 1) };
      }),
  );

  server.tool(
    'get_weekly_watch_statistics',
    'Get viewing statistics for the last 7 days.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_weekly_watch_statistics', 'read_statistics', async () => {
        const { items } = await store.getWatchHistory(auth.userId, { limit: 100, offset: 0 });
        return { status: 'ok', ...computePeriodStats(items, 7) };
      }),
  );

  server.tool(
    'get_monthly_watch_statistics',
    'Get viewing statistics for the last 30 days.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_monthly_watch_statistics', 'read_statistics', async () => {
        const { items } = await store.getWatchHistory(auth.userId, { limit: 100, offset: 0 });
        return { status: 'ok', ...computePeriodStats(items, 30) };
      }),
  );

  server.tool(
    'get_yearly_watch_statistics',
    'Get viewing statistics for the last 365 days and lifetime total.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_yearly_watch_statistics', 'read_statistics', async () => {
        const [{ items }, prefs] = await Promise.all([
          store.getWatchHistory(auth.userId, { limit: 100, offset: 0 }),
          store.getUserPreferences(auth.userId),
        ]);
        return {
          status: 'ok',
          ...computePeriodStats(items, 365),
          lifetime_watch_time_seconds: prefs&&prefs.total_watch_time_sec>0 ? prefs.total_watch_time_sec : null,
          lifetime_watch_time_hours: prefs&&prefs.total_watch_time_sec>0 ? Number((prefs.total_watch_time_sec / 3600).toFixed(2)) : null,
        };
      }),
  );

  server.tool(
    'get_watch_streaks',
    'Calculate watching streaks and weekday patterns strictly from verified watch_history timestamps.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_watch_streaks', 'read_statistics', async () => {
        const { items } = await store.getWatchHistory(auth.userId, { limit: 100, offset: 0 });
        const streaks = computeStreaks(items);
        if (!streaks) {
          return {
            status: 'unavailable',
            message: 'No timestamped watch history events recorded yet to compute streaks.',
          };
        }
        return { status: 'ok', ...streaks };
      }),
  );

  server.tool(
    'get_anime_progress_percentage',
    'Compute completion percentage for an anime excluding skipped fillers.',
    { anime_id: z.string().min(1) },
    READ_ONLY_LOCAL,
    async ({ anime_id }) =>
      guard('get_anime_progress_percentage', 'read_watch_progress', async () => {
        const [rows, skipped, prefs] = await Promise.all([
          store.getWatchProgress(auth.userId, anime_id),
          store.getSkippedFillers(auth.userId, anime_id),
          store.getUserPreferences(auth.userId),
        ]);
        if (rows.length === 0) {
          return { status: 'unavailable', anime_id, message: 'No progress recorded for this anime.' };
        }
        const totalEpisodes = rows.reduce((m, r) => Math.max(m, r.total_episodes), 0);
        const boundary = computeSpoilerBoundary({
          animeId: anime_id,
          progressRows: rows,
          skippedFillers: skipped,
          preferences: prefs,
          totalEpisodes,
        });
        const percentage =
          totalEpisodes > 0
            ? Number(((boundary.last_completed_episode / totalEpisodes) * 100).toFixed(2))
            : null;
        return {
          status: 'ok',
          anime_id,
          last_completed_episode: boundary.last_completed_episode,
          actual_watched_episodes_count: boundary.actual_watched_episodes_count,
          skipped_filler_episodes: boundary.skipped_filler_episodes,
          total_episodes: totalEpisodes > 0 ? totalEpisodes : null,
          progress_percentage: percentage,
        };
      }),
  );

  server.tool(
    'get_user_preferences',
    'Get user audio, subtitle, Story Mode, genre, language, and Spoiler Shield preferences.',
    {},
    READ_ONLY_LOCAL,
    async () =>
      guard('get_user_preferences', 'read_preferences', async () => {
        const prefs = await store.getUserPreferences(auth.userId);
        if (!prefs) {
          return { status: 'unavailable', message: 'Preferences not yet synced.' };
        }
        return { status: 'ok', preferences: prefs };
      }),
  );

  server.tool(
    'get_personalized_recommendations',
    'Suggest anime based on the user favorites and completed AniList entries.',
    { limit: z.number().int().min(1).max(20).default(10) },
    READ_ONLY_EXTERNAL,
    async ({ limit }) =>
      guard('get_personalized_recommendations', 'read_favorites', async () => {
        const favs = await store.getFavorites(auth.userId, { limit: 5, offset: 0 });
        const seed = favs.items.find((f) => f.anilist_id !== null);
        if (!seed || seed.anilist_id === null) {
          return {
            status: 'unavailable',
            recommendations: [],
            message: 'Add favorites with AniList IDs in AniDash to generate personalized recommendations.',
          };
        }
        const detailsRes = await metadata.getAnimeDetails(seed.anilist_id);
        if (!detailsRes.ok) {
          return {
            status: 'unavailable',
            error_code: detailsRes.error_code,
            seed_title: seed.anime_title,
            message: detailsRes.message,
          };
        }
        if (detailsRes.data.recommendations.length === 0) {
          return { status: 'unavailable', seed_title: seed.anime_title, recommendations: [] };
        }
        return {
          status: 'ok',
          based_on: seed.anime_title,
          recommendations: detailsRes.data.recommendations.slice(0, limit),
        };
      }),
  );

  server.tool(
    'get_spoiler_boundary',
    'Return the authoritative server-side spoiler boundary for an anime.',
    {
      anime_id: z.string().min(1),
      total_episodes: z.number().int().positive().optional(),
    },
    READ_ONLY_LOCAL,
    async ({ anime_id, total_episodes }) =>
      guard('get_spoiler_boundary', 'read_watch_progress', async () => {
        const [rows, skipped, prefs] = await Promise.all([
          store.getWatchProgress(auth.userId, anime_id),
          store.getSkippedFillers(auth.userId, anime_id),
          store.getUserPreferences(auth.userId),
        ]);
        const boundary = computeSpoilerBoundary({
          animeId: anime_id,
          progressRows: rows,
          skippedFillers: skipped,
          preferences: prefs,
          totalEpisodes: total_episodes ?? null,
        });
        return { status: 'ok', ...boundary };
      }),
  );

  // =========================================================================
  // WATCH HISTORY MIGRATION — PREVIEW (READ-ONLY) & BULK APPLY (WRITE)
  // =========================================================================
  const importEntrySchema = z.object({
    title: z.string().min(1).max(200),
    anilist_id: z.number().int().positive().optional(),
    mal_id: z.number().int().positive().optional(),
    format: z.string().optional(),
    season_number: z.number().int().min(0).default(1),
    episodes_completed: z.number().int().min(0).optional(),
    total_episodes: z.number().int().min(0).optional(),
    list_status: z
      .enum(['watching', 'planning', 'completed', 'paused', 'dropped', 'rewatching'])
      .optional(),
    score: z.number().min(0).max(10).nullable().optional(),
    watched_at: z.string().optional(),
  });

  server.tool(
    'preview_watch_history_import',
    'Resolve titles from Crunchyroll/MAL/AniList/Netflix exports against canonical IDs, detect seasons/movies/ambiguity and existing conflicts WITHOUT modifying data.',
    {
      source_service: z.enum(['crunchyroll', 'anilist', 'mal', 'netflix', 'csv', 'other']).default('other'),
      items: z.array(importEntrySchema).min(1).max(50),
    },
    WRITE_EXTERNAL_PREVIEW,
    async ({ source_service, items }) =>
      guard('preview_watch_history_import', ['read_watchlists', 'write_watch_history', 'write_watchlists', 'write_watch_progress'], async () => {
        const existingById = new Map<string, WatchlistItemRecord>();
        for (let offset = 0; ; offset += 100) {
          const page = await store.getWatchlist(auth.userId, { limit: 100, offset });
          for (const row of page.items) existingById.set(row.anime_id, row);
          if (page.items.length < 100 || offset + page.items.length >= page.total) break;
        }

        const preview = [];
        const approvedItems: Array<Record<string, unknown>> = [];
        let matchedCount = 0;
        let ambiguousCount = 0;
        let unmatchedCount = 0;
        let conflictCount = 0;

        const knownByMal=new Map([...existingById.values()].filter(i=>i.mal_id!==null).map(i=>[i.mal_id,i]));
        const queryKeys=[...new Set(items.filter(i=>!i.anilist_id&&!(i.mal_id&&knownByMal.has(i.mal_id))).map(i=>i.title))].slice(0,5);
        const resolved=new Map(await Promise.all(queryKeys.map(async title=>[title,await metadata.searchAnime(title,5)] as const)));
        for (const item of items) {
          let matchType: 'exact' | 'ambiguous' | 'unmatched' | 'metadata_error' = 'unmatched';
          let candidates: Array<{
            anilist_id: number | null;
            mal_id: number | null;
            title: string;
            format: string | null;
            episodes: number | null;
          }> = [];
          const known=item.mal_id?knownByMal.get(item.mal_id):undefined;
          let canonicalId: string | null = item.anilist_id ? String(item.anilist_id) : known?.anime_id??null;

          if (!canonicalId) {
            const search = resolved.get(item.title);
            if(!search){
              unmatchedCount++;
              preview.push({input_title:item.title,match_status:'metadata_error',error_code:'batch_limit',proposed_action:'retry_in_next_batch'});
              continue;
            }
            if (!search.ok) {
              matchType = 'metadata_error';
              unmatchedCount++;
              preview.push({
                input_title: item.title,
                match_status: matchType,
                error_code: search.error_code,
                proposed_action: 'skip_retry_later',
              });
              continue;
            }
            const wanted = normalizeTitle(item.title);
            const wantedFormat = item.format?.toUpperCase();
            candidates = search.data.map((m) => ({
              anilist_id: m.anilist_id,
              mal_id: m.mal_id,
              title: m.title,
              format: m.format,
              episodes: m.episodes,
            }));
            const exactMatches = search.data.filter((m) => {
              const titleMatches =
                normalizeTitle(m.title) === wanted ||
                (m.english_title ? normalizeTitle(m.english_title) === wanted : false);
              if (!titleMatches) return false;
              return wantedFormat ? (m.format?.toUpperCase() === wantedFormat) : true;
            });
            const exact=exactMatches.length===1?exactMatches[0]:undefined;
            if (exact && (exact.anilist_id || exact.mal_id)) {
              matchType = 'exact';
              canonicalId = exact.anilist_id ? String(exact.anilist_id) : `mal_${exact.mal_id}`;
              matchedCount++;
            } else if (search.data.length > 0) {
              matchType = 'ambiguous';
              ambiguousCount++;
            } else {
              matchType = 'unmatched';
              unmatchedCount++;
            }
          } else {
            matchType = 'exact';
            matchedCount++;
          }

          if (matchType === 'exact' && canonicalId) {
            const candidate = candidates.find(c => String(c.anilist_id) === canonicalId || `mal_${c.mal_id}` === canonicalId);
            approvedItems.push({
              anime_id: canonicalId, anime_title: item.title,
              anilist_id: item.anilist_id ?? candidate?.anilist_id ?? known?.anilist_id ?? undefined,
              mal_id: item.mal_id ?? candidate?.mal_id ?? undefined,
              anime_format: item.format ?? candidate?.format ?? 'TV',
              season_number: item.season_number,
              episodes_completed: item.episodes_completed,
              total_episodes: item.total_episodes ?? 0,
              list_status: item.list_status, score: item.score, watched_at: item.watched_at,
            });
          }
          const existing = canonicalId ? existingById.get(canonicalId) : undefined;
          const incomingEp = item.episodes_completed ?? null;
          const hasNewerLocalConflict = Boolean(
            existing && incomingEp !== null && existing.episodes_completed > incomingEp,
          );
          if (hasNewerLocalConflict) conflictCount++;

          preview.push({
            input_title: item.title,
            match_status: matchType,
            canonical_anime_id: canonicalId,
            existing_entry: existing
              ? {
                  list_status: existing.list_status,
                  episodes_completed: existing.episodes_completed,
                  score: existing.score,
                }
              : null,
            incoming_episodes_completed: incomingEp,
            incoming_list_status: item.list_status ?? null,
            incoming_watched_at: item.watched_at ?? null,
            conflict_existing_newer: hasNewerLocalConflict,
            proposed_action:
              matchType === 'exact'
                ? hasNewerLocalConflict
                  ? 'skip_keep_existing'
                  : 'import'
                : 'needs_user_disambiguation',
            candidates: matchType === 'exact' ? candidates.slice(0, 1) : candidates,
          });
        }

        const previewHash = await sha256Hex(JSON.stringify({ userId: auth.userId, source_service, items: approvedItems }));
        const previewKey = `preview_${crypto.randomUUID()}`;
        const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();
        let previewJobId: string | null = null;
        if (hasRequiredScope(auth, 'write_watch_history')) {
          const savedJob = await store.saveImportJob(auth.userId, {
            connection_id: auth.connectionId,
            idempotency_key: previewKey,
            source_service,
            status: 'previewed',
            items_count: items.length,
            summary: {
              matched: matchedCount,
              ambiguous: ambiguousCount,
              unmatched: unmatchedCount,
              conflicts_existing_newer: conflictCount,
              preview_digest: previewHash,
              approved_items: approvedItems,
              expires_at: expiresAt,
            },
            applied_at: null,
          });
          previewJobId = savedJob.id;
        }

        return {
          status: 'ok',
          source_service,
          total_items: items.length,
          preview_key: previewKey,
          preview_job_id: previewJobId,
          preview_digest: previewHash,
          expires_at: expiresAt,
          apply_idempotency_key: `${previewKey}:apply`,
          apply_items: approvedItems,
          summary: {
            matched: matchedCount,
            ambiguous: ambiguousCount,
            unmatched: unmatchedCount,
            conflicts_existing_newer: conflictCount,
          },
          confirmation_required: true,
          note: 'Review ambiguous matches and conflicts. Missing watched dates, episode counts, and completion statuses are never fabricated. Re-preview ambiguous titles with an explicitly selected AniList ID. After user review, call bulk_import_watch_history with confirmed=true, preview_key, apply_idempotency_key, and the exact apply_items (or an unchanged subset).',
          items: preview,
        };
      }),
  );

  server.tool(
    'bulk_import_watch_history',
    'Apply a previously previewed and explicitly confirmed watch history import batch idempotently. Preserves newer existing progress unless confirm_overwrite=true and overwrite_acknowledged=true.',
    {
      idempotency_key: z.string().min(4).max(128),
      preview_key: z.string().min(8).max(128),
      source_service: z.enum(['crunchyroll', 'anilist', 'mal', 'netflix', 'csv', 'other']).default('other'),
      confirmed: z.boolean(),
      confirm_overwrite: z.boolean().default(false),
      overwrite_acknowledged: z.boolean().default(false),
      items: z
        .array(
          z.object({
            anime_id: z.string().min(1),
            anime_title: z.string().min(1),
            anilist_id: z.number().int().positive().optional(),
            mal_id: z.number().int().positive().optional(),
            anime_format: z.string().default('TV'),
            season_number: z.number().int().min(0).default(1),
            episodes_completed: z.number().int().min(0).optional(),
            total_episodes: z.number().int().min(0).default(0),
            list_status: z
              .enum(['watching', 'planning', 'completed', 'paused', 'dropped', 'rewatching'])
              .optional(),
            score: z.number().min(0).max(10).nullable().optional(),
            watched_at: z.string().optional(),
          }),
        )
        .min(1)
        .max(100),
    },
    WRITE_MUTATING,
    async ({
      idempotency_key,
      preview_key,
      source_service,
      confirmed,
      confirm_overwrite,
      overwrite_acknowledged,
      items,
    }) =>
      guard('bulk_import_watch_history', ['read_watchlists', 'write_watch_history', 'write_watchlists', 'write_watch_progress'], async () => {
        if (!confirmed) {
          throw new Error(
            'confirmation_required: Explicit user confirmation (confirmed=true) is required after preview_watch_history_import.',
          );
        }
        if (confirm_overwrite && !overwrite_acknowledged) {
          throw new Error(
            'confirmation_required: Overwriting newer existing progress requires both confirm_overwrite=true and overwrite_acknowledged=true.',
          );
        }
        const previewJob = await store.getImportJobByKey(auth.userId, preview_key);
        if (!previewJob || previewJob.status !== 'previewed' || previewJob.connection_id !== auth.connectionId || previewJob.source_service !== source_service) {
          throw new Error(
            'preview_required: Provided preview_key does not match a stored preview for this user. Run preview_watch_history_import first.',
          );
        }

        if (idempotency_key !== `${preview_key}:apply`) {
          throw new Error('preview_required: Use apply_idempotency_key returned by the preview.');
        }
        // Compare stable, top-level keys, including optional data and dates.
        const canonical = (item: Record<string, unknown>) => JSON.stringify(Object.fromEntries(
          Object.entries(item).filter(([, value]) => value !== undefined).sort(([a], [b]) => a.localeCompare(b))
        ));
        const approved = previewJob.summary.approved_items;
        const keys = new Set(Array.isArray(approved) ? approved.map(item => canonical(item as Record<string, unknown>)) : []);
        if (new Set(items.map(item => item.anime_id)).size !== items.length ||
            items.some(item => !keys.has(canonical(item)))) {
          throw new Error('preview_mismatch: Apply only the exact approved items. Re-preview any changed or ambiguous entries.');
        }
        const payloadDigest = await sha256Hex(JSON.stringify({ source_service, confirm_overwrite, items: items.map(canonical).sort() }));
        const existingJob = await store.getImportJobByKey(auth.userId, idempotency_key);
        if (existingJob && existingJob.status === 'applied') {
          if (existingJob.summary.payload_digest !== payloadDigest) throw new Error('preview_mismatch: This preview has already been applied with a different payload.');
          return {
            status: 'ok',
            idempotent_replay: true,
            job_id: existingJob.id,
            summary: existingJob.summary,
          };
        }

        if (typeof previewJob.summary.expires_at !== 'string' || Date.parse(previewJob.summary.expires_at) <= Date.now()) {
          throw new Error('preview_required: Preview expired; run preview again.');
        }
        const existingById = new Map<string, WatchlistItemRecord>();
        for (let offset = 0; ; offset += 100) {
          const page = await store.getWatchlist(auth.userId, { limit: 100, offset });
          for (const row of page.items) existingById.set(row.anime_id, row);
          if (page.items.length < 100 || offset + page.items.length >= page.total) break;
        }

        const now = new Date().toISOString();
        const succeeded: string[] = [];
        const skipped: Array<{ anime_id: string; reason: string }> = [];
        const conflicts: Array<{ anime_id: string; existing_episodes: number; incoming_episodes: number }> = [];
        const failed: Array<{ anime_id: string; reason: string }> = [];
        const toUpsertWl: Array<WatchlistItemRecord & { overwrite_existing: boolean }> = [];
        const toUpsertProgress: import('../types').WatchProgressRecord[] = [];
        const toInsertHistory: import('../types').WatchHistoryRecord[] = [];

        for (const item of items) {
          try {
            const existing = existingById.get(item.anime_id);
            const incomingEp = item.episodes_completed;
            if (
              existing &&
              incomingEp !== undefined &&
              existing.episodes_completed > incomingEp &&
              !confirm_overwrite
            ) {
              conflicts.push({
                anime_id: item.anime_id,
                existing_episodes: existing.episodes_completed,
                incoming_episodes: incomingEp,
              });
              skipped.push({
                anime_id: item.anime_id,
                reason: 'Existing local progress is newer (preserved by default).',
              });
              continue;
            }

            const finalStatus: WatchlistStatus =
              item.list_status ?? existing?.list_status ?? 'watching';
            const finalEp =
              incomingEp !== undefined
                ? incomingEp
                : (existing?.episodes_completed ?? 0);

            toUpsertWl.push({
              anime_id: item.anime_id,
              anime_title: item.anime_title,
              anilist_id: item.anilist_id ?? existing?.anilist_id ?? null,
              mal_id: item.mal_id ?? existing?.mal_id ?? null,
              anime_format: item.anime_format || existing?.anime_format || 'TV',
              anime_cover: existing?.anime_cover ?? null,
              list_status: finalStatus,
              score: item.score !== undefined ? item.score : (existing?.score ?? null),
              episodes_completed: finalEp,
              total_episodes: Math.max(existing?.total_episodes ?? 0, item.total_episodes),
              updated_at: now,
              overwrite_existing: confirm_overwrite,
            });

            if (incomingEp !== undefined && incomingEp > 0 && item.watched_at && Number.isFinite(Date.parse(item.watched_at))) {
              toUpsertProgress.push({
                anime_id: item.anime_id,
                anime_title: item.anime_title,
                anilist_id: item.anilist_id ?? null,
                mal_id: item.mal_id ?? null,
                anime_format: item.anime_format,
                anime_cover: null,
                season_number: item.season_number,
                episode_number: incomingEp,
                last_completed_episode: incomingEp,
                current_episode: incomingEp,
                playback_position_sec: 0,
                duration_sec: 0,
                completion_pct: 100,
                status: 'manually_marked',
                is_filler: false,
                is_mixed: false,
                audio_language: null,
                subtitle_language: null,
                total_episodes: item.total_episodes,
                device_id: `import:${source_service}`,
                last_watched_at: new Date(item.watched_at).toISOString(),
              });
            }

            // Never fabricate watched dates when absent in imported data!
            if (item.watched_at && Number.isFinite(Date.parse(item.watched_at)) && incomingEp !== undefined && incomingEp > 0) {
              toInsertHistory.push({
                anime_id: item.anime_id,
                anime_title: item.anime_title,
                anilist_id: item.anilist_id ?? null,
                mal_id: item.mal_id ?? null,
                anime_format: item.anime_format,
                season_number: item.season_number,
                episode_number: incomingEp,
                status: 'manually_marked',
                duration_watched_sec: 0,
                is_filler: false,
                client_event_id: `import_${idempotency_key}_${item.anime_id}_s${item.season_number}_ep${incomingEp}`,
                device_id: `import:${source_service}`,
                occurred_at: new Date(item.watched_at).toISOString(),
              });
            }
            succeeded.push(item.anime_id);
          } catch (err) {
            failed.push({
              anime_id: item.anime_id,
              reason: err instanceof Error ? err.message : 'write_failed',
            });
          }
        }

        const summary = {
          source_service,
          payload_digest: payloadDigest,
          succeeded_count: succeeded.length,
          skipped_count: skipped.length,
          conflicts_count: conflicts.length,
          failed_count: failed.length,
        };
        const job = await store.applyImportBatch(auth.userId, auth.connectionId, idempotency_key, source_service, toUpsertWl, toUpsertProgress, toInsertHistory, summary);

        return {
          status: 'ok',
          idempotent_replay: job.idempotent_replay,
          job_id: job.job_id,
          succeeded,
          skipped,
          conflicts,
          failed,
          summary,
        };
      }),
  );

  // The Android tracker and AniDash Cloud are separate stores. An MCP write
  // confirms the cloud row only; it cannot confirm a device or tracker sync.
  const cloudWriteReceipt = {
    sync_target: 'anidash_cloud',
    external_tracker_synced: false,
    device_sync_verified: false,
    sync_note: 'Saved to AniDash Cloud. External AniList/MAL and device visibility are not confirmed by this operation.',
  } as const;

  // Best-effort cover hydration uses the canonical AniList ID, never an
  // arbitrary caller-supplied URL, and must not block a valid cloud write.
  async function hydrateWatchlistCover(anilistId: number | null, existingCover: string | null): Promise<string | null> {
    if (existingCover || anilistId === null) return existingCover;
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      const timeout = new Promise<null>((resolve) => { timer = setTimeout(() => resolve(null), 4000); });
      const result = await Promise.race([metadata.getAnimeDetails(anilistId), timeout]);
      if (!result?.ok || result.data.anilist_id !== anilistId || !result.data.cover_image) return null;
      const cover = new URL(result.data.cover_image);
      return cover.protocol === 'https:' && !cover.username && !cover.password ? cover.href : null;
    } catch {
      return null;
    } finally {
      if (timer !== undefined) clearTimeout(timer);
    }
  }

  // =========================================================================
  // GRANULAR WRITE TOOLS (SEPARATE WRITE SCOPES)
  // =========================================================================
  server.tool(
    'add_to_watchlist',
    'Add an anime to AniDash Cloud without overwriting existing episode counts. External tracker and device sync are not confirmed.',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      anime_format: z.string().default('TV'),
      list_status: z
        .enum(['watching', 'planning', 'completed', 'paused', 'dropped', 'rewatching'])
        .default('planning'),
      score: z.number().min(0).max(10).nullable().optional(),
      episodes_completed: z.number().int().min(0).default(0),
      total_episodes: z.number().int().min(0).default(0),
    },
    { ...WRITE_IDEMPOTENT, openWorldHint: true },
    async (args) =>
      guard('add_to_watchlist', 'write_watchlists', async () => {
        const current = await fullWatchlist(store, auth.userId);
        const existing = current.items.find((i) => i.anime_id === args.anime_id);
        // Do not overwrite an unseen row in a library larger than the read cap.
        if (!existing && current.items.length < current.total) {
          return { status: 'unavailable', message: 'Could not safely verify whether this anime is already in the library.' };
        }
        const anilistId = args.anilist_id ?? existing?.anilist_id ?? null;
        const cover = await hydrateWatchlistCover(anilistId, existing?.anime_cover ?? null);
        const now = new Date().toISOString();
        const item: WatchlistItemRecord = {
          anime_id: args.anime_id,
          anime_title: args.anime_title,
          anilist_id: anilistId,
          mal_id: args.mal_id ?? existing?.mal_id ?? null,
          anime_format: args.anime_format,
          anime_cover: cover,
          list_status: args.list_status,
          score: args.score !== undefined ? args.score : (existing?.score ?? null),
          episodes_completed: Math.max(existing?.episodes_completed ?? 0, args.episodes_completed),
          total_episodes: Math.max(existing?.total_episodes ?? 0, args.total_episodes),
          updated_at: now,
        };
        await store.upsertWatchlistItems(auth.userId, [item]);
        return { status: 'ok', item, existed_previously: Boolean(existing), ...cloudWriteReceipt };
      }),
  );

  server.tool(
    'update_watchlist_status',
    'Update the watchlist status of an existing anime entry (may change completed/dropped/paused state).',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1).optional(),
      list_status: z.enum(['watching', 'planning', 'completed', 'paused', 'dropped', 'rewatching']),
    },
    WRITE_MUTATING,
    async ({ anime_id, anime_title, list_status }) =>
      guard('update_watchlist_status', 'write_watchlists', async () => {
        const current = await store.getWatchlist(auth.userId, { limit: 100, offset: 0 });
        const existing = current.items.find((i) => i.anime_id === anime_id);
        if (!existing && !anime_title) {
          return { status: 'unavailable', anime_id, message: 'Anime not found in library; provide anime_title to add it.' };
        }
        const updated: WatchlistItemRecord = {
          anime_id,
          anime_title: anime_title ?? existing!.anime_title,
          anilist_id: existing?.anilist_id ?? null,
          mal_id: existing?.mal_id ?? null,
          anime_format: existing?.anime_format ?? 'TV',
          anime_cover: existing?.anime_cover ?? null,
          list_status,
          score: existing?.score ?? null,
          episodes_completed:
            list_status === 'completed' && existing && existing.total_episodes > 0
              ? existing.total_episodes
              : (existing?.episodes_completed ?? 0),
          total_episodes: existing?.total_episodes ?? 0,
          updated_at: new Date().toISOString(),
        };
        await store.upsertWatchlistItems(auth.userId, [updated]);
        return { status: 'ok', item: updated };
      }),
  );

  server.tool(
    'update_watch_progress',
    'Update watch progress for an anime episode (preserves completed status against downgrade to partial).',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      anime_format: z.string().default('TV'),
      season_number: z.number().int().min(0).default(1),
      episode_number: z.number().int().min(1),
      playback_position_sec: z.number().int().min(0).default(0),
      duration_sec: z.number().int().min(0).default(0),
      status: z.enum(['watched', 'skipped', 'partially_watched', 'manually_marked']),
      total_episodes: z.number().int().min(0).default(0),
      is_filler: z.boolean().default(false),
    },
    WRITE_IDEMPOTENT,
    async (args) =>
      guard('update_watch_progress', 'write_watch_progress', async () => {
        const pct =
          args.duration_sec > 0
            ? Number(Math.min(100, (args.playback_position_sec / args.duration_sec) * 100).toFixed(2))
            : args.status === 'watched' || args.status === 'manually_marked'
              ? 100
              : 0;
        const record = {
          anime_id: args.anime_id,
          anime_title: args.anime_title,
          anilist_id: args.anilist_id ?? null,
          mal_id: args.mal_id ?? null,
          anime_format: args.anime_format,
          anime_cover: null,
          season_number: args.season_number,
          episode_number: args.episode_number,
          last_completed_episode:
            args.status === 'watched' || args.status === 'manually_marked'
              ? args.episode_number
              : Math.max(0, args.episode_number - 1),
          current_episode: args.episode_number,
          playback_position_sec: args.playback_position_sec,
          duration_sec: args.duration_sec,
          completion_pct: pct,
          status: args.status,
          is_filler: args.is_filler,
          is_mixed: false,
          audio_language: null,
          subtitle_language: null,
          total_episodes: args.total_episodes,
          device_id: 'ai_connect',
          last_watched_at: new Date().toISOString(),
        };
        await store.upsertWatchProgress(auth.userId, record);
        return { status: 'ok', updated: record };
      }),
  );

  server.tool(
    'mark_episode_watched',
    'Mark a specific episode as watched and append an idempotent watch_history event.',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      anime_format: z.string().default('TV'),
      season_number: z.number().int().min(0).default(1),
      episode_number: z.number().int().min(1),
      total_episodes: z.number().int().min(0).default(0),
      duration_sec: z.number().int().min(0).default(0),
      is_filler: z.boolean().default(false),
    },
    WRITE_IDEMPOTENT,
    async (args) =>
      guard('mark_episode_watched', 'write_watch_progress', async () => {
        const now = new Date().toISOString();
        const record = {
          anime_id: args.anime_id,
          anime_title: args.anime_title,
          anilist_id: args.anilist_id ?? null,
          mal_id: args.mal_id ?? null,
          anime_format: args.anime_format,
          anime_cover: null,
          season_number: args.season_number,
          episode_number: args.episode_number,
          last_completed_episode: args.episode_number,
          current_episode: args.episode_number + (args.total_episodes > args.episode_number ? 1 : 0),
          playback_position_sec: args.duration_sec,
          duration_sec: args.duration_sec,
          completion_pct: 100,
          status: 'manually_marked' as const,
          is_filler: args.is_filler,
          is_mixed: false,
          audio_language: null,
          subtitle_language: null,
          total_episodes: args.total_episodes,
          device_id: 'ai_connect',
          last_watched_at: now,
        };
        await store.upsertWatchProgress(auth.userId, record);
        await store.insertWatchHistoryEvent(auth.userId, {
          anime_id: args.anime_id,
          anime_title: args.anime_title,
          anilist_id: args.anilist_id ?? null,
          mal_id: args.mal_id ?? null,
          anime_format: args.anime_format,
          season_number: args.season_number,
          episode_number: args.episode_number,
          status: 'manually_marked',
          duration_watched_sec: args.duration_sec,
          is_filler: args.is_filler,
          client_event_id: `ai_mark_${args.anime_id}_s${args.season_number}_ep${args.episode_number}`,
          device_id: 'ai_connect',
          occurred_at: now,
        });
        return { status: 'ok', marked_episode: args.episode_number, anime_id: args.anime_id };
      }),
  );

  server.tool(
    'mark_anime_completed',
    'Mark an anime or movie as completed in the user library and progress records.',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      anime_format: z.string().default('TV'),
      total_episodes: z.number().int().min(1),
      score: z.number().min(0).max(10).nullable().optional(),
    },
    WRITE_IDEMPOTENT,
    async (args) =>
      guard('mark_anime_completed', 'write_watch_progress', async () => {
        const now = new Date().toISOString();
        await store.upsertWatchlistItems(auth.userId, [
          {
            anime_id: args.anime_id,
            anime_title: args.anime_title,
            anilist_id: args.anilist_id ?? null,
            mal_id: args.mal_id ?? null,
            anime_format: args.anime_format,
            anime_cover: null,
            list_status: 'completed',
            score: args.score ?? null,
            episodes_completed: args.total_episodes,
            total_episodes: args.total_episodes,
            updated_at: now,
          },
        ]);
        await store.upsertWatchProgress(auth.userId, {
          anime_id: args.anime_id,
          anime_title: args.anime_title,
          anilist_id: args.anilist_id ?? null,
          mal_id: args.mal_id ?? null,
          anime_format: args.anime_format,
          anime_cover: null,
          season_number: 1,
          episode_number: args.total_episodes,
          last_completed_episode: args.total_episodes,
          current_episode: args.total_episodes,
          playback_position_sec: 0,
          duration_sec: 0,
          completion_pct: 100,
          status: 'manually_marked',
          is_filler: false,
          is_mixed: false,
          audio_language: null,
          subtitle_language: null,
          total_episodes: args.total_episodes,
          device_id: 'ai_connect',
          last_watched_at: now,
        });
        return { status: 'ok', anime_id: args.anime_id, list_status: 'completed', episodes_completed: args.total_episodes };
      }),
  );

  server.tool(
    'add_to_favorites',
    'Add an anime or movie to favorites.',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      anime_format: z.string().default('TV'),
    },
    WRITE_IDEMPOTENT,
    async (args) =>
      guard('add_to_favorites', 'write_favorites', async () => {
        await store.setFavorite(
          auth.userId,
          {
            anime_id: args.anime_id,
            anime_title: args.anime_title,
            anilist_id: args.anilist_id ?? null,
            mal_id: args.mal_id ?? null,
            anime_format: args.anime_format,
            anime_cover: null,
            added_at: new Date().toISOString(),
          },
          true,
        );
        return { status: 'ok', anime_id: args.anime_id, favorited: true };
      }),
  );

  server.tool(
    'toggle_favorite',
    'Add or remove an anime or movie from the user favorites (favorited=false removes it).',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      anime_format: z.string().default('TV'),
      favorited: z.boolean(),
    },
    WRITE_MUTATING,
    async ({ anime_id, anime_title, anilist_id, mal_id, anime_format, favorited }) =>
      guard('toggle_favorite', 'write_favorites', async () => {
        await store.setFavorite(
          auth.userId,
          {
            anime_id,
            anime_title,
            anilist_id: anilist_id ?? null,
            mal_id: mal_id ?? null,
            anime_format,
            anime_cover: null,
            added_at: new Date().toISOString(),
          },
          favorited,
        );
        return { status: 'ok', anime_id, favorited };
      }),
  );

  server.tool(
    'update_anime_rating',
    'Set, overwrite, or clear (null) a user rating (0 to 10) for an anime in the watchlist.',
    {
      anime_id: z.string().min(1),
      anime_title: z.string().min(1).optional(),
      score: z.number().min(0).max(10).nullable(),
    },
    WRITE_MUTATING,
    async ({ anime_id, anime_title, score }) =>
      guard('update_anime_rating', 'write_favorites', async () => {
        const current = await store.getWatchlist(auth.userId, { limit: 100, offset: 0 });
        const existing = current.items.find((i) => i.anime_id === anime_id);
        if (!existing && !anime_title) {
          return { status: 'unavailable', anime_id, message: 'Anime not found in library; provide anime_title to rate it.' };
        }
        const updated: WatchlistItemRecord = {
          anime_id,
          anime_title: anime_title ?? existing!.anime_title,
          anilist_id: existing?.anilist_id ?? null,
          mal_id: existing?.mal_id ?? null,
          anime_format: existing?.anime_format ?? 'TV',
          anime_cover: existing?.anime_cover ?? null,
          list_status: existing?.list_status ?? 'completed',
          score,
          episodes_completed: existing?.episodes_completed ?? 0,
          total_episodes: existing?.total_episodes ?? 0,
          updated_at: new Date().toISOString(),
        };
        await store.upsertWatchlistItems(auth.userId, [updated]);
        return { status: 'ok', anime_id, score };
      }),
  );

  server.tool(
    'mark_filler_skipped',
    'Record a filler episode as skipped without counting it as watched.',
    {
      anime_id: z.string().min(1),
      episode_number: z.number().int().min(1),
      reason: z.string().default('filler'),
    },
    WRITE_IDEMPOTENT,
    async ({ anime_id, episode_number, reason }) =>
      guard('mark_filler_skipped', 'write_watch_progress', async () => {
        await store.addSkippedFiller(auth.userId, {
          anime_id,
          episode_number,
          reason,
          skipped_at: new Date().toISOString(),
        });
        return { status: 'ok', anime_id, episode_number, skipped: true };
      }),
  );

  server.tool(
    'skip_filler_episode',
    'Alias for mark_filler_skipped (backwards compatibility).',
    {
      anime_id: z.string().min(1),
      episode_number: z.number().int().min(1),
      reason: z.string().default('filler'),
    },
    WRITE_IDEMPOTENT,
    async ({ anime_id, episode_number, reason }) =>
      guard('skip_filler_episode', 'write_watch_progress', async () => {
        await store.addSkippedFiller(auth.userId, {
          anime_id,
          episode_number,
          reason,
          skipped_at: new Date().toISOString(),
        });
        return { status: 'ok', anime_id, episode_number, skipped: true };
      }),
  );

  server.tool(
    'manage_custom_collection',
    'Create a custom anime collection, add an anime, or remove an anime from a collection.',
    {
      action: z.enum(['create_collection', 'add_item', 'remove_item']),
      collection_name: z.string().min(1).max(80),
      description: z.string().max(240).optional(),
      anime_id: z.string().min(1).optional(),
      anime_title: z.string().min(1).optional(),
      anilist_id: z.number().int().positive().optional(),
      mal_id: z.number().int().positive().optional(),
      anime_format: z.string().default('TV'),
    },
    WRITE_MUTATING,
    async (args) =>
      guard('manage_custom_collection', 'write_watchlists', async () => {
        if (args.action === 'create_collection') {
          const col = await store.upsertCollection(auth.userId, args.collection_name, args.description);
          return { status: 'ok', collection: col };
        }
        const cols = await store.getCollections(auth.userId);
        let col = cols.find((c) => c.name.toLowerCase() === args.collection_name.trim().toLowerCase());
        if (args.action === 'add_item') {
          if (!args.anime_id || !args.anime_title) {
            return { status: 'invalid_input', message: 'anime_id and anime_title are required for add_item.' };
          }
          col ??= await store.upsertCollection(auth.userId, args.collection_name, args.description);
          await store.addCollectionItem(auth.userId, col.id, {
            anime_id: args.anime_id,
            anime_title: args.anime_title,
            anilist_id: args.anilist_id ?? null,
            mal_id: args.mal_id ?? null,
            anime_format: args.anime_format,
            added_at: new Date().toISOString(),
          });
          return { status: 'ok', action: 'add_item', collection_id: col.id, anime_id: args.anime_id };
        }
        if (!col || !args.anime_id) {
          return { status: 'unavailable', message: 'Collection or anime_id not found.' };
        }
        const removed = await store.removeCollectionItem(auth.userId, col.id, args.anime_id);
        return { status: 'ok', action: 'remove_item', collection_id: col.id, removed };
      }),
  );

  server.tool(
    'update_user_preferences',
    'Update supported anime-related preferences (overwrites specified fields; never changes master ai_connect_enabled or OAuth permissions).',
    {
      audio_language: z.enum(['sub', 'dub', 'hi', 'ja', 'en']).optional(),
      subtitle_language: z.string().min(2).max(12).optional(),
      preferred_quality: z.enum(['auto', '360p', '480p', '720p', '1080p']).optional(),
      spoiler_shield_enabled: z.boolean().optional(),
      story_watch_mode: z.enum(['complete', 'canon', 'canon_movies', 'chronological', 'release']).optional(),
      preferred_genres: z.array(z.string().min(1).max(40)).max(20).optional(),
      preferred_languages: z.array(z.string().min(2).max(20)).max(10).optional(),
    },
    WRITE_MUTATING,
    async (args) =>
      guard('update_user_preferences', 'write_preferences', async () => {
        const updated = await store.updateUserPreferences(auth.userId, args);
        return { status: 'ok', preferences: updated };
      }),
  );

  server.tool(
    'bulk_sync_watchlist',
    'Import or update up to 100 watchlist entries at once, preserving newer episode counts by default.',
    {
      items: z
        .array(
          z.object({
            anime_id: z.string().min(1),
            anime_title: z.string().min(1),
            anilist_id: z.number().int().positive().optional(),
            mal_id: z.number().int().positive().optional(),
            anime_format: z.string().default('TV'),
            list_status: z.enum(['watching', 'planning', 'completed', 'paused', 'dropped', 'rewatching']),
            score: z.number().min(0).max(10).nullable().optional(),
            episodes_completed: z.number().int().min(0).default(0),
            total_episodes: z.number().int().min(0).default(0),
          }),
        )
        .min(1)
        .max(100),
    },
    WRITE_IDEMPOTENT,
    async ({ items }) =>
      guard('bulk_sync_watchlist', 'write_watchlists', async () => {
        const current = await store.getWatchlist(auth.userId, { limit: 100, offset: 0 });
        const existingById = new Map<string, WatchlistItemRecord>();
        for (const r of current.items) existingById.set(r.anime_id, r);
        const now = new Date().toISOString();
        const safeItems = items.map((item) => {
          const ex = existingById.get(item.anime_id);
          return {
            anime_id: item.anime_id,
            anime_title: item.anime_title,
            anilist_id: item.anilist_id ?? ex?.anilist_id ?? null,
            mal_id: item.mal_id ?? ex?.mal_id ?? null,
            anime_format: item.anime_format,
            anime_cover: ex?.anime_cover ?? null,
            list_status: item.list_status,
            score: item.score !== undefined ? item.score : (ex?.score ?? null),
            episodes_completed: Math.max(ex?.episodes_completed ?? 0, item.episodes_completed),
            total_episodes: Math.max(ex?.total_episodes ?? 0, item.total_episodes),
            updated_at: now,
          };
        });
        const count = await store.upsertWatchlistItems(auth.userId, safeItems);
        return { status: 'ok', synced_count: count };
      }),
  );
}
