create extension if not exists pgcrypto;

create table if not exists public.ai_connect_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'AniDash Viewer',
  anilist_id integer,
  anilist_username text,
  mal_id integer,
  mal_username text,
  is_demo_reviewer boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.watch_progress (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  anime_id text not null,
  anime_title text not null,
  anilist_id integer,
  mal_id integer,
  anime_format text not null default 'TV',
  anime_cover text,
  season_number integer not null default 1 check (season_number >= 0),
  episode_number integer not null check (episode_number >= 0),
  last_completed_episode integer not null default 0 check (last_completed_episode >= 0),
  current_episode integer not null default 1 check (current_episode >= 0),
  playback_position_sec integer not null default 0 check (playback_position_sec >= 0),
  duration_sec integer not null default 0 check (duration_sec >= 0),
  completion_pct numeric(5,2) not null default 0 check (completion_pct >= 0 and completion_pct <= 100),
  status text not null check (status in ('watched', 'skipped', 'partially_watched', 'manually_marked')),
  is_filler boolean not null default false,
  is_mixed boolean not null default false,
  audio_language text,
  subtitle_language text,
  total_episodes integer not null default 0 check (total_episodes >= 0),
  device_id text not null default 'android',
  client_event_id text,
  last_watched_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, anime_id, season_number, episode_number)
);

create index if not exists idx_watch_progress_user_updated
  on public.watch_progress (user_id, last_watched_at desc);
create index if not exists idx_watch_progress_user_anime
  on public.watch_progress (user_id, anime_id, episode_number desc);

create table if not exists public.watch_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  anime_id text not null,
  anime_title text not null,
  anilist_id integer,
  mal_id integer,
  anime_format text not null default 'TV',
  season_number integer not null default 1,
  episode_number integer not null,
  status text not null check (status in ('watched', 'skipped', 'partially_watched', 'manually_marked')),
  duration_watched_sec integer not null default 0 check (duration_watched_sec >= 0),
  is_filler boolean not null default false,
  client_event_id text,
  device_id text not null default 'android',
  occurred_at timestamptz not null default now(),
  unique (user_id, client_event_id)
);

create index if not exists idx_watch_history_user_time
  on public.watch_history (user_id, occurred_at desc);

create table if not exists public.watchlist_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  anime_id text not null,
  anime_title text not null,
  anilist_id integer,
  mal_id integer,
  anime_format text not null default 'TV',
  anime_cover text,
  list_status text not null check (list_status in ('watching', 'planning', 'completed', 'paused', 'dropped', 'rewatching')),
  score numeric(4,1) check (score is null or (score >= 0 and score <= 10)),
  episodes_completed integer not null default 0 check (episodes_completed >= 0),
  total_episodes integer not null default 0 check (total_episodes >= 0),
  updated_at timestamptz not null default now(),
  unique (user_id, anime_id)
);

create table if not exists public.favorites (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  anime_id text not null,
  anime_title text not null,
  anilist_id integer,
  mal_id integer,
  anime_format text not null default 'TV',
  anime_cover text,
  added_at timestamptz not null default now(),
  unique (user_id, anime_id)
);

create table if not exists public.skipped_fillers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  anime_id text not null,
  episode_number integer not null check (episode_number >= 1),
  reason text not null default 'filler',
  skipped_at timestamptz not null default now(),
  unique (user_id, anime_id, episode_number)
);

create table if not exists public.user_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  audio_language text not null default 'sub',
  subtitle_language text not null default 'en',
  preferred_quality text not null default '1080p',
  spoiler_shield_enabled boolean not null default false,
  spoiler_shield_overrides jsonb not null default '{}'::jsonb,
  story_watch_mode text not null default 'complete' check (story_watch_mode in ('complete', 'canon', 'canon_movies', 'chronological', 'release')),
  ai_connect_enabled boolean not null default false,
  default_ai_permissions jsonb not null default '{"read_watch_progress":true,"read_watch_history":true,"read_watchlists":true,"read_favorites":true,"read_statistics":true,"read_preferences":true}'::jsonb,
  total_watch_time_sec bigint not null default 0 check (total_watch_time_sec >= 0),
  updated_at timestamptz not null default now()
);

create table if not exists public.oauth_clients (
  client_id text primary key,
  client_name text not null,
  redirect_uris text[] not null,
  grant_types text[] not null default array['authorization_code', 'refresh_token'],
  scope text not null default '',
  client_uri text,
  token_endpoint_auth_method text not null default 'none',
  created_at timestamptz not null default now()
);

create table if not exists public.oauth_auth_codes (
  code_hash text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null references public.oauth_clients(client_id) on delete cascade,
  redirect_uri text not null,
  code_challenge text not null,
  code_challenge_method text not null check (code_challenge_method = 'S256'),
  resource text not null,
  scopes text[] not null,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.ai_connections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null references public.oauth_clients(client_id) on delete cascade,
  client_name text not null,
  platform text not null default 'mcp' check (platform in ('chatgpt', 'claude', 'gemini', 'codex', 'mcp')),
  scopes text[] not null default array[]::text[],
  last_used_at timestamptz,
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);

create index if not exists idx_ai_connections_user
  on public.ai_connections (user_id, revoked_at, created_at desc);

create table if not exists public.oauth_tokens (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null references public.ai_connections(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null references public.oauth_clients(client_id) on delete cascade,
  token_type text not null check (token_type in ('access', 'refresh')),
  token_hash text not null unique,
  resource text not null,
  scopes text[] not null,
  family_id uuid not null default gen_random_uuid(),
  replaced_by uuid,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_oauth_tokens_user_active
  on public.oauth_tokens (user_id, token_type, revoked_at, expires_at);

create table if not exists public.ai_audit_logs (
  id bigserial primary key,
  user_id uuid references auth.users(id) on delete set null,
  connection_id uuid references public.ai_connections(id) on delete set null,
  tool_name text not null,
  outcome text not null check (outcome in ('ok', 'denied', 'rate_limited', 'error')),
  latency_ms integer not null default 0,
  error_code text,
  created_at timestamptz not null default now()
);

create index if not exists idx_ai_audit_logs_user_time
  on public.ai_audit_logs (user_id, created_at desc);

alter table public.ai_connect_profiles enable row level security;
alter table public.watch_progress enable row level security;
alter table public.watch_history enable row level security;
alter table public.watchlist_items enable row level security;
alter table public.favorites enable row level security;
alter table public.skipped_fillers enable row level security;
alter table public.user_preferences enable row level security;
alter table public.ai_connections enable row level security;
alter table public.ai_audit_logs enable row level security;
alter table public.oauth_clients enable row level security;
alter table public.oauth_auth_codes enable row level security;
alter table public.oauth_tokens enable row level security;

drop policy if exists "profiles_owner_all" on public.ai_connect_profiles;
create policy "profiles_owner_all" on public.ai_connect_profiles
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "watch_progress_owner_all" on public.watch_progress;
create policy "watch_progress_owner_all" on public.watch_progress
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "watch_history_owner_select" on public.watch_history;
create policy "watch_history_owner_select" on public.watch_history
  for select using (auth.uid() = user_id);

drop policy if exists "watch_history_owner_insert" on public.watch_history;
create policy "watch_history_owner_insert" on public.watch_history
  for insert with check (auth.uid() = user_id);

drop policy if exists "watchlist_owner_all" on public.watchlist_items;
create policy "watchlist_owner_all" on public.watchlist_items
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "favorites_owner_all" on public.favorites;
create policy "favorites_owner_all" on public.favorites
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "skipped_fillers_owner_all" on public.skipped_fillers;
create policy "skipped_fillers_owner_all" on public.skipped_fillers
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "preferences_owner_all" on public.user_preferences;
create policy "preferences_owner_all" on public.user_preferences
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "ai_connections_owner_select" on public.ai_connections;
create policy "ai_connections_owner_select" on public.ai_connections
  for select using (auth.uid() = user_id);

drop policy if exists "ai_audit_logs_owner_select" on public.ai_audit_logs;
create policy "ai_audit_logs_owner_select" on public.ai_audit_logs
  for select using (auth.uid() = user_id);

drop policy if exists "ai_connections_owner_revoke" on public.ai_connections;

create or replace function public.revoke_ai_connection(p_connection_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_updated integer := 0;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  update public.ai_connections
     set revoked_at = coalesce(revoked_at, now())
   where id = p_connection_id and user_id = v_user_id;
  get diagnostics v_updated = row_count;

  if v_updated > 0 then
    update public.oauth_tokens
       set revoked_at = coalesce(revoked_at, now())
     where connection_id = p_connection_id and user_id = v_user_id;
    insert into public.ai_audit_logs (user_id, connection_id, tool_name, outcome)
    values (v_user_id, p_connection_id, 'connection.revoke', 'ok');
    return true;
  end if;
  return false;
end;
$$;
revoke all on function public.revoke_ai_connection(uuid) from public;
grant execute on function public.revoke_ai_connection(uuid) to authenticated;

create or replace function public.upsert_watch_progress_batch(p_items jsonb)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_item jsonb;
  v_count integer := 0;
  v_status text;
  v_pos integer;
  v_dur integer;
  v_pct numeric(5,2);
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if jsonb_typeof(p_items) <> 'array' then
    raise exception 'p_items must be a JSON array';
  end if;
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_status := v_item->>'status';
    if v_status not in ('watched', 'skipped', 'partially_watched', 'manually_marked') then
      continue;
    end if;
    v_pos := greatest(0, coalesce((v_item->>'playback_position_sec')::integer, 0));
    v_dur := greatest(0, coalesce((v_item->>'duration_sec')::integer, 0));
    v_pct := case
      when v_dur > 0 then least(100, round((v_pos::numeric / v_dur::numeric) * 100, 2))
      when v_status in ('watched', 'manually_marked') then 100
      else 0
    end;
    insert into public.watch_progress (
      user_id, anime_id, anime_title, anilist_id, mal_id, anime_format, anime_cover, season_number, episode_number, last_completed_episode, current_episode, playback_position_sec, duration_sec, completion_pct, status, is_filler, is_mixed, audio_language, subtitle_language, total_episodes, device_id, client_event_id, last_watched_at, updated_at
    ) values (
      v_user_id,
      v_item->>'anime_id',
      coalesce(v_item->>'anime_title', 'Anime'),
      nullif(v_item->>'anilist_id', '')::integer,
      nullif(v_item->>'mal_id', '')::integer,
      coalesce(v_item->>'anime_format', 'TV'),
      nullif(v_item->>'anime_cover', ''),
      greatest(0, coalesce((v_item->>'season_number')::integer, 1)),
      greatest(0, coalesce((v_item->>'episode_number')::integer, 0)),
      greatest(0, coalesce((v_item->>'last_completed_episode')::integer, 0)),
      greatest(0, coalesce((v_item->>'current_episode')::integer, 1)),
      v_pos, v_dur, v_pct, v_status,
      coalesce((v_item->>'is_filler')::boolean, false),
      coalesce((v_item->>'is_mixed')::boolean, false),
      nullif(v_item->>'audio_language', ''),
      nullif(v_item->>'subtitle_language', ''),
      greatest(0, coalesce((v_item->>'total_episodes')::integer, 0)),
      coalesce(nullif(v_item->>'device_id', ''), 'android'),
      nullif(v_item->>'client_event_id', ''),
      coalesce((v_item->>'last_watched_at')::timestamptz, now()),
      now()
    )
    on conflict (user_id, anime_id, season_number, episode_number) do update set
      anime_title = excluded.anime_title,
      anilist_id = coalesce(excluded.anilist_id, public.watch_progress.anilist_id),
      mal_id = coalesce(excluded.mal_id, public.watch_progress.mal_id),
      anime_format = excluded.anime_format,
      anime_cover = coalesce(excluded.anime_cover, public.watch_progress.anime_cover),
      last_completed_episode = greatest(public.watch_progress.last_completed_episode, excluded.last_completed_episode),
      current_episode = case
        when excluded.last_watched_at >= public.watch_progress.last_watched_at
          then excluded.current_episode
        else public.watch_progress.current_episode
      end,
      playback_position_sec = case
        when public.watch_progress.status in ('watched', 'manually_marked')
             and excluded.status = 'partially_watched'
          then public.watch_progress.playback_position_sec
        when excluded.last_watched_at >= public.watch_progress.last_watched_at
          then excluded.playback_position_sec
        else public.watch_progress.playback_position_sec
      end,
      duration_sec = greatest(public.watch_progress.duration_sec, excluded.duration_sec),
      completion_pct = case
        when public.watch_progress.status in ('watched', 'manually_marked')
             and excluded.status = 'partially_watched'
          then public.watch_progress.completion_pct
        when excluded.last_watched_at >= public.watch_progress.last_watched_at
          then excluded.completion_pct
        else public.watch_progress.completion_pct
      end,
      status = case
        when public.watch_progress.status in ('watched', 'manually_marked')
             and excluded.status = 'partially_watched'
          then public.watch_progress.status
        when excluded.last_watched_at >= public.watch_progress.last_watched_at
          then excluded.status
        else public.watch_progress.status
      end,
      is_filler = excluded.is_filler or public.watch_progress.is_filler,
      is_mixed = excluded.is_mixed or public.watch_progress.is_mixed,
      audio_language = coalesce(excluded.audio_language, public.watch_progress.audio_language),
      subtitle_language = coalesce(excluded.subtitle_language, public.watch_progress.subtitle_language),
      total_episodes = greatest(public.watch_progress.total_episodes, excluded.total_episodes),
      device_id = case
        when excluded.last_watched_at >= public.watch_progress.last_watched_at
          then excluded.device_id
        else public.watch_progress.device_id
      end,
      last_watched_at = greatest(public.watch_progress.last_watched_at, excluded.last_watched_at),
      updated_at = now();
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.upsert_watch_progress_batch(jsonb) from public;
grant execute on function public.upsert_watch_progress_batch(jsonb) to authenticated;
