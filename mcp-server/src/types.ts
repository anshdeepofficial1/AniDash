export type AiReadScope =
  | 'read_watch_progress'
  | 'read_watch_history'
  | 'read_watchlists'
  | 'read_favorites'
  | 'read_statistics'
  | 'read_preferences';

export type AiWriteScope =
  | 'write_watch_progress'
  | 'write_watch_history'
  | 'write_watchlists'
  | 'write_favorites'
  | 'write_preferences';

export type AiScope = AiReadScope | AiWriteScope | 'offline_access';

export const DEFAULT_READ_SCOPES: readonly AiReadScope[] = [
  'read_watch_progress',
  'read_watch_history',
  'read_watchlists',
  'read_favorites',
  'read_statistics',
  'read_preferences',
] as const;

export const ALL_WRITE_SCOPES: readonly AiWriteScope[] = [
  'write_watch_progress',
  'write_watch_history',
  'write_watchlists',
  'write_favorites',
  'write_preferences',
] as const;

export const USER_PERMISSION_SCOPES: readonly AiScope[] = [
  ...DEFAULT_READ_SCOPES,
  ...ALL_WRITE_SCOPES,
] as const;

export const ALL_SUPPORTED_SCOPES: readonly AiScope[] = [
  ...USER_PERMISSION_SCOPES,
  'offline_access',
] as const;

export function isWriteScope(scope: AiScope): scope is AiWriteScope {
  return (ALL_WRITE_SCOPES as readonly string[]).includes(scope);
}

export type PlaybackStatus =
  | 'watched'
  | 'skipped'
  | 'partially_watched'
  | 'manually_marked';

export type WatchlistStatus =
  | 'watching'
  | 'planning'
  | 'completed'
  | 'paused'
  | 'dropped'
  | 'rewatching';

export type StoryWatchMode =
  | 'complete'
  | 'canon'
  | 'canon_movies'
  | 'chronological'
  | 'release';

export type PlatformKind = 'chatgpt' | 'claude' | 'gemini' | 'codex' | 'mcp';

export interface Env {
  ANIDASH_GUARD?: DurableObjectNamespace<import('./guard').AniDashGuard>;
  PUBLIC_BASE_URL: string;
  MCP_PATH?: string;
  SUPABASE_URL?: string;
  SUPABASE_ANON_KEY?: string;
  SUPABASE_PUBLISHABLE_KEY?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  OAUTH_SIGNING_SECRET?: string;
  RATE_LIMIT_PER_MINUTE?: string;
  REQUEST_TIMEOUT_MS?: string;
  ANILIST_GRAPHQL_URL?: string;
  JIKAN_API_URL?: string;
  ANIZIP_API_URL?: string;
  KITSU_API_URL?: string;
}

export interface ConsentTicketRecord {
  ticket_hash: string;
  cookie_hash: string;
  client_id: string;
  client_name: string;
  redirect_uri: string;
  resource: string;
  scopes: AiScope[];
  code_challenge: string;
  code_challenge_method: 'S256';
  state: string;
  expires_at: string;
  consumed_at: string | null;
}

export interface UserProfileRecord {
  user_id: string;
  display_name: string;
  anilist_id: number | null;
  anilist_username: string | null;
  mal_id: number | null;
  mal_username: string | null;
  is_demo_reviewer: boolean;
}

export interface WatchProgressRecord {
  anime_id: string;
  anime_title: string;
  anilist_id: number | null;
  mal_id: number | null;
  anime_format: string;
  anime_cover: string | null;
  season_number: number;
  episode_number: number;
  last_completed_episode: number;
  current_episode: number;
  playback_position_sec: number;
  duration_sec: number;
  completion_pct: number;
  status: PlaybackStatus;
  is_filler: boolean;
  is_mixed: boolean;
  audio_language: string | null;
  subtitle_language: string | null;
  total_episodes: number;
  device_id: string;
  last_watched_at: string;
}

export interface WatchHistoryRecord {
  anime_id: string;
  anime_title: string;
  anilist_id: number | null;
  mal_id: number | null;
  anime_format: string;
  season_number: number;
  episode_number: number;
  status: PlaybackStatus;
  duration_watched_sec: number;
  is_filler: boolean;
  client_event_id?: string | null;
  device_id: string;
  occurred_at: string;
}

export interface WatchlistItemRecord {
  anime_id: string;
  anime_title: string;
  anilist_id: number | null;
  mal_id: number | null;
  anime_format: string;
  anime_cover: string | null;
  list_status: WatchlistStatus;
  score: number | null;
  episodes_completed: number;
  total_episodes: number;
  updated_at: string;
}

export interface FavoriteRecord {
  anime_id: string;
  anime_title: string;
  anilist_id: number | null;
  mal_id: number | null;
  anime_format: string;
  anime_cover: string | null;
  added_at: string;
}

export interface SkippedFillerRecord {
  anime_id: string;
  episode_number: number;
  reason: string;
  skipped_at: string;
}

export interface CustomCollectionItemRecord {
  collection_id: string;
  anime_id: string;
  anime_title: string;
  anilist_id: number | null;
  mal_id: number | null;
  anime_format: string;
  added_at: string;
}

export interface CustomCollectionRecord {
  id: string;
  user_id: string;
  name: string;
  description: string | null;
  created_at: string;
  updated_at: string;
  items?: CustomCollectionItemRecord[];
}

export interface ImportJobRecord {
  id: string;
  user_id: string;
  connection_id: string | null;
  idempotency_key: string;
  source_service: string;
  status: 'previewed' | 'applied' | 'failed';
  items_count: number;
  summary: Record<string, unknown>;
  created_at: string;
  applied_at: string | null;
}

export interface UserPreferencesRecord {
  user_id: string;
  audio_language: string;
  subtitle_language: string;
  preferred_quality: string;
  spoiler_shield_enabled: boolean;
  spoiler_shield_overrides: Record<string, boolean>;
  story_watch_mode: StoryWatchMode;
  ai_connect_enabled: boolean;
  default_ai_permissions?: Record<string, boolean>;
  preferred_genres?: string[];
  preferred_languages?: string[];
  total_watch_time_sec: number;
}

export interface OAuthClientRecord {
  client_id: string;
  client_name: string;
  redirect_uris: string[];
  grant_types: string[];
  scope: string;
  client_uri?: string | null;
  token_endpoint_auth_method: string;
  created_at: string;
}

export interface OAuthAuthCodeRecord {
  code_hash: string;
  user_id: string;
  client_id: string;
  redirect_uri: string;
  code_challenge: string;
  code_challenge_method: 'S256';
  resource: string;
  scopes: AiScope[];
  expires_at: string;
  consumed_at: string | null;
}

export interface AiConnectionRecord {
  id: string;
  user_id: string;
  client_id: string;
  client_name: string;
  platform: PlatformKind;
  scopes: AiScope[];
  last_used_at: string | null;
  created_at: string;
  revoked_at: string | null;
}

export interface OAuthTokenRecord {
  id: string;
  connection_id: string;
  user_id: string;
  client_id: string;
  token_type: 'access' | 'refresh';
  token_hash: string;
  resource: string;
  scopes: AiScope[];
  family_id: string;
  replaced_by: string | null;
  expires_at: string;
  revoked_at: string | null;
}

export interface AuthContext {
  userId: string;
  connectionId: string;
  clientId: string;
  scopes: AiScope[];
  resource: string;
}

export interface AuditLogInput {
  user_id: string | null;
  connection_id: string | null;
  tool_name: string;
  outcome: 'ok' | 'denied' | 'rate_limited' | 'error';
  latency_ms: number;
  error_code?: string;
  metadata?: Record<string, unknown>;
}
