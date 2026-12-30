import {
  AiConnectionRecord,
  AuditLogInput,
  ConsentTicketRecord,
  CustomCollectionItemRecord,
  CustomCollectionRecord,
  Env,
  FavoriteRecord,
  ImportJobRecord,
  OAuthAuthCodeRecord,
  OAuthClientRecord,
  OAuthTokenRecord,
  PlatformKind,
  SkippedFillerRecord,
  UserPreferencesRecord,
  UserProfileRecord,
  WatchHistoryRecord,
  WatchProgressRecord,
  WatchlistItemRecord,
} from './types';

export interface DataStore {
  // User-scoped read queries (strictly filtered by userId)
  getUserProfile(userId: string): Promise<UserProfileRecord | null>;
  getWatchProgress(userId: string, animeId?: string): Promise<WatchProgressRecord[]>;
  getWatchHistory(
    userId: string,
    opts?: { limit?: number; offset?: number; sinceIso?: string; animeId?: string },
  ): Promise<{ items: WatchHistoryRecord[]; total: number }>;
  getWatchlist(
    userId: string,
    opts?: { status?: string; limit?: number; offset?: number },
  ): Promise<{ items: WatchlistItemRecord[]; total: number }>;
  getFavorites(
    userId: string,
    opts?: { limit?: number; offset?: number },
  ): Promise<{ items: FavoriteRecord[]; total: number }>;
  getSkippedFillers(userId: string, animeId?: string): Promise<SkippedFillerRecord[]>;
  getUserPreferences(userId: string): Promise<UserPreferencesRecord | null>;
  getCollections(userId: string): Promise<CustomCollectionRecord[]>;
  getImportJobByKey(userId: string, idempotencyKey: string): Promise<ImportJobRecord | null>;
  listImportJobs(userId: string, limit?: number): Promise<ImportJobRecord[]>;

  // Write / sync operations (strictly scoped by authenticated userId)
  upsertWatchProgress(userId: string, record: WatchProgressRecord): Promise<void>;
  insertWatchHistoryEvent(userId: string, event: WatchHistoryRecord): Promise<void>;
  upsertWatchlistItems(userId: string, items: WatchlistItemRecord[]): Promise<number>;
  setFavorite(
    userId: string,
    item: FavoriteRecord,
    favorited: boolean,
  ): Promise<void>;
  addSkippedFiller(userId: string, record: SkippedFillerRecord): Promise<void>;
  updateUserPreferences(
    userId: string,
    patch: Partial<Omit<UserPreferencesRecord, 'user_id' | 'ai_connect_enabled' | 'total_watch_time_sec'>>,
  ): Promise<UserPreferencesRecord>;
  upsertCollection(
    userId: string,
    name: string,
    description?: string | null,
  ): Promise<CustomCollectionRecord>;
  addCollectionItem(userId: string, collectionId: string, item: Omit<CustomCollectionItemRecord, 'collection_id'>): Promise<void>;
  removeCollectionItem(userId: string, collectionId: string, animeId: string): Promise<boolean>;
  saveImportJob(userId: string, job: Omit<ImportJobRecord, 'id' | 'user_id' | 'created_at'>): Promise<ImportJobRecord>;

  applyImportBatch(userId: string, connectionId: string, idempotencyKey: string, sourceService: string, watchlist: Array<WatchlistItemRecord & { overwrite_existing: boolean }>, progress: WatchProgressRecord[], history: WatchHistoryRecord[], summary: Record<string, unknown>): Promise<{ job_id: string; idempotent_replay: boolean; summary?: Record<string, unknown> }>;

  // OAuth 2.1 storage (server-side only)
  createOAuthClient(client: OAuthClientRecord): Promise<void>;
  getOAuthClient(clientId: string): Promise<OAuthClientRecord | null>;
  saveAuthCode(record: OAuthAuthCodeRecord): Promise<void>;
  consumeAuthCode(codeHash: string): Promise<OAuthAuthCodeRecord | null>;
  saveConsentTicket(ticket: ConsentTicketRecord): Promise<void>;
  peekConsentTicket(ticketHash: string, cookieHash: string): Promise<ConsentTicketRecord | null>;
  consumeConsentTicket(
    ticketHash: string,
    cookieHash: string,
  ): Promise<ConsentTicketRecord | null>;
  createConnection(conn: AiConnectionRecord): Promise<void>;
  getConnection(connectionId: string): Promise<AiConnectionRecord | null>;
  touchConnection(connectionId: string, isoTime: string): Promise<void>;
  revokeConnection(userId: string, connectionId: string): Promise<boolean>;
  saveToken(token: OAuthTokenRecord): Promise<void>;
  getTokenByHash(tokenHash: string): Promise<OAuthTokenRecord | null>;
  markTokenRotated(oldTokenId: string, replacedById: string, revokedAt: string): Promise<void>;
  revokeTokenFamily(familyId: string, revokedAt: string): Promise<void>;
  revokeTokenByHash(tokenHash: string, revokedAt: string): Promise<boolean>;

  // Audit logging
  logAudit(entry: AuditLogInput): Promise<void>;
}

/**
 * Production Supabase REST adapter (Cloudflare Workers).
 * Uses SUPABASE_SERVICE_ROLE_KEY strictly inside server env for OAuth tables
 * and explicit user_id scoping on every user-data query.
 */
export class SupabaseDataStore implements DataStore {
  private readonly baseUrl: string;
  private readonly serviceKey: string;

  constructor(env: Env) {
    if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) {
      throw new Error('SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required');
    }
    let baseEnd = env.SUPABASE_URL.length;
    while (baseEnd > 0 && env.SUPABASE_URL.charCodeAt(baseEnd - 1) === 47) baseEnd--;
    this.baseUrl = env.SUPABASE_URL.slice(0, baseEnd);
    this.serviceKey = env.SUPABASE_SERVICE_ROLE_KEY;
  }

  private async request<T>(
    path: string,
    init: RequestInit = {},
  ): Promise<{ data: T; count: number | null }> {
    const res = await fetch(`${this.baseUrl}/rest/v1/${path}`, {
      ...init,
      headers: {
        apikey: this.serviceKey,
        Authorization: `Bearer ${this.serviceKey}`,
        'Content-Type': 'application/json',
        Prefer: 'return=representation,count=exact',
        ...(init.headers ?? {}),
      },
    });
    if (!res.ok) {
      throw new Error(`Supabase REST error ${res.status} on ${path.split('?')[0]}`);
    }
    const contentRange = res.headers.get('content-range');
    let count: number | null = null;
    if (contentRange && contentRange.includes('/')) {
      const total = Number(contentRange.split('/')[1]);
      if (Number.isFinite(total)) count = total;
    }
    const text = await res.text();
    const data = text ? (JSON.parse(text) as T) : ([] as unknown as T);
    return { data, count };
  }

  async getUserProfile(userId: string): Promise<UserProfileRecord | null> {
    const { data } = await this.request<UserProfileRecord[]>(
      `ai_connect_profiles?user_id=eq.${encodeURIComponent(userId)}&limit=1`,
    );
    return data[0] ?? null;
  }

  async getWatchProgress(userId: string, animeId?: string): Promise<WatchProgressRecord[]> {
    const animeFilter = animeId ? `&anime_id=eq.${encodeURIComponent(animeId)}` : '';
    const { data } = await this.request<WatchProgressRecord[]>(
      `watch_progress?user_id=eq.${encodeURIComponent(userId)}${animeFilter}&order=last_watched_at.desc&limit=500`,
    );
    return data;
  }

  async getWatchHistory(
    userId: string,
    opts?: { limit?: number; offset?: number; sinceIso?: string; animeId?: string },
  ): Promise<{ items: WatchHistoryRecord[]; total: number }> {
    const limit = Math.min(Math.max(opts?.limit ?? 25, 1), 100);
    const offset = Math.max(opts?.offset ?? 0, 0);
    const since = opts?.sinceIso ? `&occurred_at=gte.${encodeURIComponent(opts.sinceIso)}` : '';
    const anime = opts?.animeId ? `&anime_id=eq.${encodeURIComponent(opts.animeId)}` : '';
    const { data, count } = await this.request<WatchHistoryRecord[]>(
      `watch_history?user_id=eq.${encodeURIComponent(userId)}${since}${anime}&order=occurred_at.desc&limit=${limit}&offset=${offset}`,
    );
    return { items: data, total: count ?? data.length };
  }

  async getWatchlist(
    userId: string,
    opts?: { status?: string; limit?: number; offset?: number },
  ): Promise<{ items: WatchlistItemRecord[]; total: number }> {
    const limit = Math.min(Math.max(opts?.limit ?? 25, 1), 100);
    const offset = Math.max(opts?.offset ?? 0, 0);
    const status = opts?.status ? `&list_status=eq.${encodeURIComponent(opts.status)}` : '';
    const { data, count } = await this.request<WatchlistItemRecord[]>(
      `watchlist_items?user_id=eq.${encodeURIComponent(userId)}${status}&order=updated_at.desc&limit=${limit}&offset=${offset}`,
    );
    return { items: data, total: count ?? data.length };
  }

  async getFavorites(
    userId: string,
    opts?: { limit?: number; offset?: number },
  ): Promise<{ items: FavoriteRecord[]; total: number }> {
    const limit = Math.min(Math.max(opts?.limit ?? 25, 1), 100);
    const offset = Math.max(opts?.offset ?? 0, 0);
    const { data, count } = await this.request<FavoriteRecord[]>(
      `favorites?user_id=eq.${encodeURIComponent(userId)}&order=added_at.desc&limit=${limit}&offset=${offset}`,
    );
    return { items: data, total: count ?? data.length };
  }

  async getSkippedFillers(userId: string, animeId?: string): Promise<SkippedFillerRecord[]> {
    const anime = animeId ? `&anime_id=eq.${encodeURIComponent(animeId)}` : '';
    const { data } = await this.request<SkippedFillerRecord[]>(
      `skipped_fillers?user_id=eq.${encodeURIComponent(userId)}${anime}&order=episode_number.asc`,
    );
    return data;
  }

  async getUserPreferences(userId: string): Promise<UserPreferencesRecord | null> {
    const { data } = await this.request<UserPreferencesRecord[]>(
      `user_preferences?user_id=eq.${encodeURIComponent(userId)}&limit=1`,
    );
    return data[0] ?? null;
  }

  async upsertWatchProgress(userId: string, record: WatchProgressRecord): Promise<void> {
    await this.request('watch_progress?on_conflict=user_id,anime_id,season_number,episode_number', {
      method: 'POST',
      headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
      body: JSON.stringify({ ...record, user_id: userId, updated_at: new Date().toISOString() }),
    });
  }

  async upsertWatchlistItems(userId: string, items: WatchlistItemRecord[]): Promise<number> {
    if (items.length === 0) return 0;
    const now = new Date().toISOString();
    await this.request('watchlist_items?on_conflict=user_id,anime_id', {
      method: 'POST',
      headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
      body: JSON.stringify(items.map((item) => ({ ...item, user_id: userId, updated_at: now }))),
    });
    return items.length;
  }

  async setFavorite(userId: string, item: FavoriteRecord, favorited: boolean): Promise<void> {
    if (favorited) {
      await this.request('favorites?on_conflict=user_id,anime_id', {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
        body: JSON.stringify({ ...item, user_id: userId }),
      });
    } else {
      await this.request(
        `favorites?user_id=eq.${encodeURIComponent(userId)}&anime_id=eq.${encodeURIComponent(item.anime_id)}`,
        { method: 'DELETE' },
      );
    }
  }

  async addSkippedFiller(userId: string, record: SkippedFillerRecord): Promise<void> {
    await this.request('skipped_fillers?on_conflict=user_id,anime_id,episode_number', {
      method: 'POST',
      headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
      body: JSON.stringify({ ...record, user_id: userId }),
    });
  }

  async insertWatchHistoryEvent(userId: string, event: WatchHistoryRecord): Promise<void> {
    await this.request('watch_history', {
      method: 'POST',
      headers: { Prefer: 'resolution=ignore-duplicates,return=minimal' },
      body: JSON.stringify({ ...event, user_id: userId }),
    });
  }

  async getCollections(userId: string): Promise<CustomCollectionRecord[]> {
    const { data: cols } = await this.request<CustomCollectionRecord[]>(
      `ai_collections?user_id=eq.${encodeURIComponent(userId)}&order=updated_at.desc`,
    );
    if (cols.length === 0) return [];
    const { data: items } = await this.request<CustomCollectionItemRecord[]>(
      `ai_collection_items?user_id=eq.${encodeURIComponent(userId)}&order=added_at.desc`,
    );
    const byCol = new Map<string, CustomCollectionItemRecord[]>();
    for (const item of items) {
      const list = byCol.get(item.collection_id) ?? [];
      list.push(item);
      byCol.set(item.collection_id, list);
    }
    return cols.map((c) => ({ ...c, items: byCol.get(c.id) ?? [] }));
  }

  async upsertCollection(
    userId: string,
    name: string,
    description?: string | null,
  ): Promise<CustomCollectionRecord> {
    const now = new Date().toISOString();
    const { data } = await this.request<CustomCollectionRecord[]>(
      'ai_collections?on_conflict=user_id,name',
      {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=representation' },
        body: JSON.stringify({
          user_id: userId,
          name: name.trim(),
          description: description ?? null,
          updated_at: now,
        }),
      },
    );
    return data[0]!;
  }

  async addCollectionItem(
    userId: string,
    collectionId: string,
    item: Omit<CustomCollectionItemRecord, 'collection_id'>,
  ): Promise<void> {
    await this.request('ai_collection_items?on_conflict=collection_id,anime_id', {
      method: 'POST',
      headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
      body: JSON.stringify({ ...item, user_id: userId, collection_id: collectionId }),
    });
  }

  async removeCollectionItem(userId: string, collectionId: string, animeId: string): Promise<boolean> {
    const { data } = await this.request<CustomCollectionItemRecord[]>(
      `ai_collection_items?user_id=eq.${encodeURIComponent(userId)}&collection_id=eq.${encodeURIComponent(collectionId)}&anime_id=eq.${encodeURIComponent(animeId)}`,
      { method: 'DELETE', headers: { Prefer: 'return=representation' } },
    );
    return data.length > 0;
  }

  async updateUserPreferences(
    userId: string,
    patch: Partial<Omit<UserPreferencesRecord, 'user_id' | 'ai_connect_enabled' | 'total_watch_time_sec'>>,
  ): Promise<UserPreferencesRecord> {
    const existing = await this.getUserPreferences(userId);
    const merged: Record<string, unknown> = {
      user_id: userId,
      audio_language: patch.audio_language ?? existing?.audio_language ?? 'sub',
      subtitle_language: patch.subtitle_language ?? existing?.subtitle_language ?? 'en',
      preferred_quality: patch.preferred_quality ?? existing?.preferred_quality ?? '1080p',
      spoiler_shield_enabled: patch.spoiler_shield_enabled ?? existing?.spoiler_shield_enabled ?? false,
      spoiler_shield_overrides: patch.spoiler_shield_overrides ?? existing?.spoiler_shield_overrides ?? {},
      story_watch_mode: patch.story_watch_mode ?? existing?.story_watch_mode ?? 'complete',
      updated_at: new Date().toISOString(),
    };
    if (patch.preferred_genres !== undefined) merged.preferred_genres = patch.preferred_genres;
    if (patch.preferred_languages !== undefined) merged.preferred_languages = patch.preferred_languages;
    const { data } = await this.request<UserPreferencesRecord[]>(
      'user_preferences?on_conflict=user_id',
      {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=representation' },
        body: JSON.stringify(merged),
      },
    );
    return data[0]!;
  }

  async getImportJobByKey(userId: string, idempotencyKey: string): Promise<ImportJobRecord | null> {
    const { data } = await this.request<ImportJobRecord[]>(
      `ai_import_jobs?user_id=eq.${encodeURIComponent(userId)}&idempotency_key=eq.${encodeURIComponent(idempotencyKey)}&limit=1`,
    );
    return data[0] ?? null;
  }

  async listImportJobs(userId: string, limit = 20): Promise<ImportJobRecord[]> {
    const safeLimit = Math.min(Math.max(limit, 1), 50);
    const { data } = await this.request<ImportJobRecord[]>(
      `ai_import_jobs?user_id=eq.${encodeURIComponent(userId)}&order=created_at.desc&limit=${safeLimit}`,
    );
    return data;
  }

  async saveImportJob(
    userId: string,
    job: Omit<ImportJobRecord, 'id' | 'user_id' | 'created_at'>,
  ): Promise<ImportJobRecord> {
    const { data } = await this.request<ImportJobRecord[]>(
      'ai_import_jobs?on_conflict=user_id,idempotency_key',
      {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=representation' },
        body: JSON.stringify({ ...job, user_id: userId }),
      },
    );
    return data[0]!;
  }

  async applyImportBatch(userId: string, connectionId: string, idempotencyKey: string, sourceService: string, watchlist: Array<WatchlistItemRecord & { overwrite_existing: boolean }>, progress: WatchProgressRecord[], history: WatchHistoryRecord[], summary: Record<string, unknown>): Promise<{ job_id: string; idempotent_replay: boolean; summary?: Record<string, unknown> }> {
    const { data } = await this.request<{ job_id: string; idempotent_replay: boolean; summary?: Record<string, unknown> }>('rpc/apply_ai_import_batch', {
      method: 'POST', body: JSON.stringify({ p_user_id: userId, p_connection_id: connectionId, p_idempotency_key: idempotencyKey, p_source_service: sourceService, p_watchlist_items: watchlist, p_progress_items: progress, p_history_items: history, p_summary: summary }),
    });
    return data;
  }

  async createOAuthClient(client: OAuthClientRecord): Promise<void> {
    await this.request('oauth_clients', { method: 'POST', body: JSON.stringify(client) });
  }

  async getOAuthClient(clientId: string): Promise<OAuthClientRecord | null> {
    const { data } = await this.request<OAuthClientRecord[]>(
      `oauth_clients?client_id=eq.${encodeURIComponent(clientId)}&limit=1`,
    );
    return data[0] ?? null;
  }

  async saveAuthCode(record: OAuthAuthCodeRecord): Promise<void> {
    await this.request('oauth_auth_codes', { method: 'POST', body: JSON.stringify(record) });
  }

  async consumeAuthCode(codeHash: string): Promise<OAuthAuthCodeRecord | null> {
    const now = new Date().toISOString();
    const { data } = await this.request<OAuthAuthCodeRecord[]>(
      `oauth_auth_codes?code_hash=eq.${encodeURIComponent(codeHash)}&consumed_at=is.null&expires_at=gt.${encodeURIComponent(now)}`,
      { method: 'PATCH', body: JSON.stringify({ consumed_at: now }) },
    );
    return data[0] ?? null;
  }

  async saveConsentTicket(ticket: ConsentTicketRecord): Promise<void> {
    await this.request('oauth_consent_tickets', {
      method: 'POST',
      headers: { Prefer: 'return=minimal' },
      body: JSON.stringify(ticket),
    });
  }

  async peekConsentTicket(ticketHash: string, cookieHash: string): Promise<ConsentTicketRecord | null> {
    const now = new Date().toISOString();
    const { data } = await this.request<ConsentTicketRecord[]>(`oauth_consent_tickets?ticket_hash=eq.${encodeURIComponent(ticketHash)}&cookie_hash=eq.${encodeURIComponent(cookieHash)}&consumed_at=is.null&expires_at=gt.${encodeURIComponent(now)}&limit=1`);
    return data[0] ?? null;
  }

  async consumeConsentTicket(
    ticketHash: string,
    cookieHash: string,
  ): Promise<ConsentTicketRecord | null> {
    const now = new Date().toISOString();
    // Atomic single-use DB update: prevents replay and works across all Worker isolates.
    const { data } = await this.request<ConsentTicketRecord[]>(
      `oauth_consent_tickets?ticket_hash=eq.${encodeURIComponent(ticketHash)}&cookie_hash=eq.${encodeURIComponent(cookieHash)}&consumed_at=is.null&expires_at=gt.${encodeURIComponent(now)}`,
      {
        method: 'PATCH',
        headers: { Prefer: 'return=representation' },
        body: JSON.stringify({ consumed_at: now }),
      },
    );
    return data[0] ?? null;
  }

  async createConnection(conn: AiConnectionRecord): Promise<void> {
    await this.request('ai_connections', { method: 'POST', body: JSON.stringify(conn) });
  }

  async getConnection(connectionId: string): Promise<AiConnectionRecord | null> {
    const { data } = await this.request<AiConnectionRecord[]>(
      `ai_connections?id=eq.${encodeURIComponent(connectionId)}&limit=1`,
    );
    return data[0] ?? null;
  }

  async touchConnection(connectionId: string, isoTime: string): Promise<void> {
    await this.request(`ai_connections?id=eq.${encodeURIComponent(connectionId)}`, {
      method: 'PATCH',
      body: JSON.stringify({ last_used_at: isoTime }),
    });
  }

  async revokeConnection(userId: string, connectionId: string): Promise<boolean> {
    const now = new Date().toISOString();
    const { data } = await this.request<AiConnectionRecord[]>(
      `ai_connections?id=eq.${encodeURIComponent(connectionId)}&user_id=eq.${encodeURIComponent(userId)}`,
      { method: 'PATCH', body: JSON.stringify({ revoked_at: now }) },
    );
    if (data.length === 0) return false;
    await this.request(
      `oauth_tokens?connection_id=eq.${encodeURIComponent(connectionId)}&user_id=eq.${encodeURIComponent(userId)}`,
      { method: 'PATCH', body: JSON.stringify({ revoked_at: now }) },
    );
    return true;
  }

  async saveToken(token: OAuthTokenRecord): Promise<void> {
    await this.request('oauth_tokens', { method: 'POST', body: JSON.stringify(token) });
  }

  async getTokenByHash(tokenHash: string): Promise<OAuthTokenRecord | null> {
    const { data } = await this.request<OAuthTokenRecord[]>(
      `oauth_tokens?token_hash=eq.${encodeURIComponent(tokenHash)}&limit=1`,
    );
    return data[0] ?? null;
  }

  async markTokenRotated(oldTokenId: string, replacedById: string, revokedAt: string): Promise<void> {
    await this.request(`oauth_tokens?id=eq.${encodeURIComponent(oldTokenId)}`, {
      method: 'PATCH',
      body: JSON.stringify({ replaced_by: replacedById, revoked_at: revokedAt }),
    });
  }

  async revokeTokenFamily(familyId: string, revokedAt: string): Promise<void> {
    await this.request(`oauth_tokens?family_id=eq.${encodeURIComponent(familyId)}`, {
      method: 'PATCH',
      body: JSON.stringify({ revoked_at: revokedAt }),
    });
  }

  async revokeTokenByHash(tokenHash: string, revokedAt: string): Promise<boolean> {
    const { data } = await this.request<OAuthTokenRecord[]>(
      `oauth_tokens?token_hash=eq.${encodeURIComponent(tokenHash)}`,
      { method: 'PATCH', body: JSON.stringify({ revoked_at: revokedAt }) },
    );
    return data.length > 0;
  }

  async logAudit(entry: AuditLogInput): Promise<void> {
    await this.request('ai_audit_logs', {
      method: 'POST',
      body: JSON.stringify({ ...entry, created_at: new Date().toISOString() }),
    }).catch(() => {
      // Never break request execution if audit write fails transiently.
    });
  }
}

/**
 * Deterministic in-memory adapter used exclusively by automated tests.
 */
export class InMemoryDataStore implements DataStore {
  profiles = new Map<string, UserProfileRecord>();
  progress = new Map<string, WatchProgressRecord[]>();
  history = new Map<string, WatchHistoryRecord[]>();
  watchlists = new Map<string, WatchlistItemRecord[]>();
  favorites = new Map<string, FavoriteRecord[]>();
  skippedFillers = new Map<string, SkippedFillerRecord[]>();
  preferences = new Map<string, UserPreferencesRecord>();
  collections = new Map<string, CustomCollectionRecord[]>();
  importJobs = new Map<string, ImportJobRecord[]>();

  clients = new Map<string, OAuthClientRecord>();
  authCodes = new Map<string, OAuthAuthCodeRecord>();
  consentTickets = new Map<string, ConsentTicketRecord>();
  connections = new Map<string, AiConnectionRecord>();
  tokens = new Map<string, OAuthTokenRecord>();
  audits: AuditLogInput[] = [];

  async getUserProfile(userId: string): Promise<UserProfileRecord | null> {
    return this.profiles.get(userId) ?? null;
  }

  async getWatchProgress(userId: string, animeId?: string): Promise<WatchProgressRecord[]> {
    const rows = this.progress.get(userId) ?? [];
    return (animeId ? rows.filter((r) => r.anime_id === animeId) : rows).sort((a, b) =>
      b.last_watched_at.localeCompare(a.last_watched_at),
    );
  }

  async getWatchHistory(
    userId: string,
    opts?: { limit?: number; offset?: number; sinceIso?: string; animeId?: string },
  ): Promise<{ items: WatchHistoryRecord[]; total: number }> {
    let rows = [...(this.history.get(userId) ?? [])];
    if (opts?.animeId) rows = rows.filter((r) => r.anime_id === opts.animeId);
    if (opts?.sinceIso) rows = rows.filter((r) => r.occurred_at >= opts.sinceIso!);
    rows.sort((a, b) => b.occurred_at.localeCompare(a.occurred_at));
    const total = rows.length;
    const offset = Math.max(opts?.offset ?? 0, 0);
    const limit = Math.min(Math.max(opts?.limit ?? 25, 1), 100);
    return { items: rows.slice(offset, offset + limit), total };
  }

  async getWatchlist(
    userId: string,
    opts?: { status?: string; limit?: number; offset?: number },
  ): Promise<{ items: WatchlistItemRecord[]; total: number }> {
    let rows = [...(this.watchlists.get(userId) ?? [])];
    if (opts?.status) rows = rows.filter((r) => r.list_status === opts.status);
    rows.sort((a, b) => b.updated_at.localeCompare(a.updated_at));
    const total = rows.length;
    const offset = Math.max(opts?.offset ?? 0, 0);
    const limit = Math.min(Math.max(opts?.limit ?? 25, 1), 100);
    return { items: rows.slice(offset, offset + limit), total };
  }

  async getFavorites(
    userId: string,
    opts?: { limit?: number; offset?: number },
  ): Promise<{ items: FavoriteRecord[]; total: number }> {
    const rows = [...(this.favorites.get(userId) ?? [])].sort((a, b) =>
      b.added_at.localeCompare(a.added_at),
    );
    const total = rows.length;
    const offset = Math.max(opts?.offset ?? 0, 0);
    const limit = Math.min(Math.max(opts?.limit ?? 25, 1), 100);
    return { items: rows.slice(offset, offset + limit), total };
  }

  async getSkippedFillers(userId: string, animeId?: string): Promise<SkippedFillerRecord[]> {
    const rows = this.skippedFillers.get(userId) ?? [];
    return (animeId ? rows.filter((r) => r.anime_id === animeId) : rows).sort(
      (a, b) => a.episode_number - b.episode_number,
    );
  }

  async getUserPreferences(userId: string): Promise<UserPreferencesRecord | null> {
    return this.preferences.get(userId) ?? null;
  }

  async upsertWatchProgress(userId: string, record: WatchProgressRecord): Promise<void> {
    const rows = [...(this.progress.get(userId) ?? [])];
    const idx = rows.findIndex(
      (r) =>
        r.anime_id === record.anime_id &&
        r.season_number === record.season_number &&
        r.episode_number === record.episode_number,
    );
    if (idx >= 0) {
      const prev = rows[idx]!;
      const preserveDone =
        (prev.status === 'watched' || prev.status === 'manually_marked') &&
        record.status === 'partially_watched';
      rows[idx] = preserveDone
        ? { ...prev, last_completed_episode: Math.max(prev.last_completed_episode, record.last_completed_episode) }
        : {
            ...record,
            playback_position_sec:
              prev.status === record.status
                ? Math.max(prev.playback_position_sec, record.playback_position_sec)
                : record.playback_position_sec,
            last_completed_episode: Math.max(prev.last_completed_episode, record.last_completed_episode),
          };
    } else {
      rows.push(record);
    }
    this.progress.set(userId, rows);
  }

  async upsertWatchlistItems(userId: string, items: WatchlistItemRecord[]): Promise<number> {
    const existing = [...(this.watchlists.get(userId) ?? [])];
    for (const item of items) {
      const idx = existing.findIndex((x) => x.anime_id === item.anime_id);
      if (idx >= 0) existing[idx] = item;
      else existing.push(item);
    }
    this.watchlists.set(userId, existing);
    return items.length;
  }

  async setFavorite(userId: string, item: FavoriteRecord, favorited: boolean): Promise<void> {
    const existing = [...(this.favorites.get(userId) ?? [])];
    if (favorited) {
      const idx = existing.findIndex((f) => f.anime_id === item.anime_id);
      if (idx >= 0) existing[idx] = item;
      else existing.push(item);
      this.favorites.set(userId, existing);
    } else {
      this.favorites.set(
        userId,
        existing.filter((f) => f.anime_id !== item.anime_id),
      );
    }
  }

  async addSkippedFiller(userId: string, record: SkippedFillerRecord): Promise<void> {
    const existing = [...(this.skippedFillers.get(userId) ?? [])];
    const idx = existing.findIndex(
      (s) => s.anime_id === record.anime_id && s.episode_number === record.episode_number,
    );
    if (idx >= 0) existing[idx] = record;
    else existing.push(record);
    this.skippedFillers.set(userId, existing);
  }

  async insertWatchHistoryEvent(userId: string, event: WatchHistoryRecord): Promise<void> {
    const existing = [...(this.history.get(userId) ?? [])];
    if (event.client_event_id && existing.some((e) => e.client_event_id === event.client_event_id)) {
      return;
    }
    existing.push(event);
    this.history.set(userId, existing);
  }

  async getCollections(userId: string): Promise<CustomCollectionRecord[]> {
    return (this.collections.get(userId) ?? []).map((c) => ({ ...c, items: [...(c.items ?? [])] }));
  }

  async upsertCollection(
    userId: string,
    name: string,
    description?: string | null,
  ): Promise<CustomCollectionRecord> {
    const existing = [...(this.collections.get(userId) ?? [])];
    const idx = existing.findIndex((c) => c.name.toLowerCase() === name.trim().toLowerCase());
    const now = new Date().toISOString();
    if (idx >= 0) {
      const updated = { ...existing[idx]!, description: description ?? existing[idx]!.description, updated_at: now };
      existing[idx] = updated;
      this.collections.set(userId, existing);
      return updated;
    }
    const created: CustomCollectionRecord = {
      id: crypto.randomUUID(),
      user_id: userId,
      name: name.trim(),
      description: description ?? null,
      created_at: now,
      updated_at: now,
      items: [],
    };
    existing.push(created);
    this.collections.set(userId, existing);
    return created;
  }

  async addCollectionItem(
    userId: string,
    collectionId: string,
    item: Omit<CustomCollectionItemRecord, 'collection_id'>,
  ): Promise<void> {
    const existing = [...(this.collections.get(userId) ?? [])];
    const idx = existing.findIndex((c) => c.id === collectionId);
    if (idx < 0) throw new Error('Collection not found.');
    const col = existing[idx]!;
    const items = [...(col.items ?? [])].filter((x) => x.anime_id !== item.anime_id);
    items.push({ ...item, collection_id: collectionId });
    existing[idx] = { ...col, items, updated_at: new Date().toISOString() };
    this.collections.set(userId, existing);
  }

  async removeCollectionItem(userId: string, collectionId: string, animeId: string): Promise<boolean> {
    const existing = [...(this.collections.get(userId) ?? [])];
    const idx = existing.findIndex((c) => c.id === collectionId);
    if (idx < 0) return false;
    const col = existing[idx]!;
    const prevLen = col.items?.length ?? 0;
    const nextItems = (col.items ?? []).filter((x) => x.anime_id !== animeId);
    if (nextItems.length === prevLen) return false;
    existing[idx] = { ...col, items: nextItems, updated_at: new Date().toISOString() };
    this.collections.set(userId, existing);
    return true;
  }

  async updateUserPreferences(
    userId: string,
    patch: Partial<Omit<UserPreferencesRecord, 'user_id' | 'ai_connect_enabled' | 'total_watch_time_sec'>>,
  ): Promise<UserPreferencesRecord> {
    const existing = this.preferences.get(userId) ?? {
      user_id: userId,
      audio_language: 'sub',
      subtitle_language: 'en',
      preferred_quality: '1080p',
      spoiler_shield_enabled: false,
      spoiler_shield_overrides: {},
      story_watch_mode: 'complete' as const,
      ai_connect_enabled: true,
      total_watch_time_sec: 0,
    };
    const updated: UserPreferencesRecord = {
      ...existing,
      ...patch,
      user_id: userId,
      ai_connect_enabled: existing.ai_connect_enabled,
      total_watch_time_sec: existing.total_watch_time_sec,
    };
    this.preferences.set(userId, updated);
    return updated;
  }

  async getImportJobByKey(userId: string, idempotencyKey: string): Promise<ImportJobRecord | null> {
    return (this.importJobs.get(userId) ?? []).find((j) => j.idempotency_key === idempotencyKey) ?? null;
  }

  async listImportJobs(userId: string, limit = 20): Promise<ImportJobRecord[]> {
    return (this.importJobs.get(userId) ?? [])
      .slice()
      .sort((a, b) => b.created_at.localeCompare(a.created_at))
      .slice(0, limit);
  }

  async saveImportJob(
    userId: string,
    job: Omit<ImportJobRecord, 'id' | 'user_id' | 'created_at'>,
  ): Promise<ImportJobRecord> {
    const existing = [...(this.importJobs.get(userId) ?? [])];
    const idx = existing.findIndex((j) => j.idempotency_key === job.idempotency_key);
    const now = new Date().toISOString();
    if (idx >= 0) {
      const updated = { ...existing[idx]!, ...job };
      existing[idx] = updated;
      this.importJobs.set(userId, existing);
      return updated;
    }
    const created: ImportJobRecord = {
      id: crypto.randomUUID(),
      user_id: userId,
      created_at: now,
      ...job,
    };
    existing.push(created);
    this.importJobs.set(userId, existing);
    return created;
  }

  async applyImportBatch(userId: string, connectionId: string, idempotencyKey: string, sourceService: string, watchlist: Array<WatchlistItemRecord & { overwrite_existing: boolean }>, progress: WatchProgressRecord[], history: WatchHistoryRecord[], summary: Record<string, unknown>): Promise<{ job_id: string; idempotent_replay: boolean; summary?: Record<string, unknown> }> {
    const existing = await this.getImportJobByKey(userId, idempotencyKey);
    if (existing?.status === 'applied') {
      if (existing.summary.payload_digest !== summary.payload_digest) throw new Error('preview_mismatch');
      return { job_id: existing.id, idempotent_replay: true, summary: existing.summary };
    }
    await this.upsertWatchlistItems(userId, watchlist.map(({overwrite_existing: _, ...item}) => item));
    for (const row of progress) await this.upsertWatchProgress(userId, row);
    for (const row of history) await this.insertWatchHistoryEvent(userId, row);
    const job = await this.saveImportJob(userId, { connection_id: connectionId, idempotency_key: idempotencyKey, source_service: sourceService, status: 'applied', items_count: watchlist.length, summary, applied_at: new Date().toISOString() });
    return { job_id: job.id, idempotent_replay: false, summary };
  }

  async createOAuthClient(client: OAuthClientRecord): Promise<void> {
    this.clients.set(client.client_id, client);
  }

  async getOAuthClient(clientId: string): Promise<OAuthClientRecord | null> {
    return this.clients.get(clientId) ?? null;
  }

  async saveAuthCode(record: OAuthAuthCodeRecord): Promise<void> {
    this.authCodes.set(record.code_hash, record);
  }

  async consumeAuthCode(codeHash: string): Promise<OAuthAuthCodeRecord | null> {
    const found = this.authCodes.get(codeHash);
    if (!found || found.consumed_at) return null;
    if (Date.parse(found.expires_at) <= Date.now()) return null;
    const updated = { ...found, consumed_at: new Date().toISOString() };
    this.authCodes.set(codeHash, updated);
    return updated;
  }

  async saveConsentTicket(ticket: ConsentTicketRecord): Promise<void> {
    this.consentTickets.set(ticket.ticket_hash, ticket);
  }

  async peekConsentTicket(ticketHash: string, cookieHash: string): Promise<ConsentTicketRecord | null> {
    const found = this.consentTickets.get(ticketHash);
    return found && found.cookie_hash === cookieHash && !found.consumed_at && Date.parse(found.expires_at) > Date.now() ? found : null;
  }

  async consumeConsentTicket(
    ticketHash: string,
    cookieHash: string,
  ): Promise<ConsentTicketRecord | null> {
    const found = this.consentTickets.get(ticketHash);
    if (!found || found.consumed_at) return null;
    if (Date.parse(found.expires_at) <= Date.now()) return null;
    if (found.cookie_hash !== cookieHash) return null;
    const consumed = { ...found, consumed_at: new Date().toISOString() };
    this.consentTickets.set(ticketHash, consumed);
    return consumed;
  }

  async createConnection(conn: AiConnectionRecord): Promise<void> {
    this.connections.set(conn.id, conn);
  }

  async getConnection(connectionId: string): Promise<AiConnectionRecord | null> {
    return this.connections.get(connectionId) ?? null;
  }

  async touchConnection(connectionId: string, isoTime: string): Promise<void> {
    const existing = this.connections.get(connectionId);
    if (existing) this.connections.set(connectionId, { ...existing, last_used_at: isoTime });
  }

  async revokeConnection(userId: string, connectionId: string): Promise<boolean> {
    const existing = this.connections.get(connectionId);
    if (!existing || existing.user_id !== userId) return false;
    const now = new Date().toISOString();
    this.connections.set(connectionId, { ...existing, revoked_at: now });
    for (const [id, tok] of this.tokens.entries()) {
      if (tok.connection_id === connectionId && tok.user_id === userId) {
        this.tokens.set(id, { ...tok, revoked_at: now });
      }
    }
    return true;
  }

  async saveToken(token: OAuthTokenRecord): Promise<void> {
    this.tokens.set(token.id, token);
  }

  async getTokenByHash(tokenHash: string): Promise<OAuthTokenRecord | null> {
    for (const tok of this.tokens.values()) {
      if (tok.token_hash === tokenHash) return tok;
    }
    return null;
  }

  async markTokenRotated(oldTokenId: string, replacedById: string, revokedAt: string): Promise<void> {
    const tok = this.tokens.get(oldTokenId);
    if (tok) this.tokens.set(oldTokenId, { ...tok, replaced_by: replacedById, revoked_at: revokedAt });
  }

  async revokeTokenFamily(familyId: string, revokedAt: string): Promise<void> {
    for (const [id, tok] of this.tokens.entries()) {
      if (tok.family_id === familyId) {
        this.tokens.set(id, { ...tok, revoked_at: revokedAt });
      }
    }
  }

  async revokeTokenByHash(tokenHash: string, revokedAt: string): Promise<boolean> {
    for (const [id, tok] of this.tokens.entries()) {
      if (tok.token_hash === tokenHash) {
        this.tokens.set(id, { ...tok, revoked_at: revokedAt });
        return true;
      }
    }
    return false;
  }

  async logAudit(entry: AuditLogInput): Promise<void> {
    this.audits.push(entry);
  }
}

export function inferPlatform(clientName: string): PlatformKind {
  const lower = clientName.toLowerCase();
  if (lower.includes('chatgpt') || lower.includes('openai')) return 'chatgpt';
  if (lower.includes('codex')) return 'codex';
  if (lower.includes('claude') || lower.includes('anthropic')) return 'claude';
  if (lower.includes('gemini') || lower.includes('antigravity')) return 'gemini';
  return 'mcp';
}
