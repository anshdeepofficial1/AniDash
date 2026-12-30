-- AniDash AI Connect v2.0 — Granular Read/Write, Collections, Import Jobs & Preferences
-- Strictly additive migration. Do NOT modify or rerun 20261227134125 or 20261227134222.
-- Apply manually in Supabase SQL Editor or via Supabase CLI when authorized.

create table if not exists public.ai_collections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 80),
  description text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, name)
);

create index if not exists idx_ai_collections_user
  on public.ai_collections (user_id, updated_at desc);

create table if not exists public.ai_collection_items (
  id uuid primary key default gen_random_uuid(),
  collection_id uuid not null references public.ai_collections(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  anime_id text not null,
  anime_title text not null,
  anilist_id integer,
  mal_id integer,
  anime_format text not null default 'TV',
  added_at timestamptz not null default now(),
  unique (collection_id, anime_id)
);

create index if not exists idx_ai_collection_items_user_col
  on public.ai_collection_items (user_id, collection_id, added_at desc);

create table if not exists public.ai_import_jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  connection_id uuid references public.ai_connections(id) on delete set null,
  idempotency_key text not null check (char_length(trim(idempotency_key)) between 1 and 128),
  source_service text not null default 'other',
  status text not null check (status in ('previewed', 'applied', 'failed')),
  items_count integer not null default 0 check (items_count >= 0),
  summary jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  applied_at timestamptz,
  unique (user_id, idempotency_key)
);

create index if not exists idx_ai_import_jobs_user_time
  on public.ai_import_jobs (user_id, created_at desc);

-- Additive preference fields for personalized anime discovery & language settings
alter table public.user_preferences
  add column if not exists preferred_genres text[] not null default array[]::text[],
  add column if not exists preferred_languages text[] not null default array[]::text[];

-- Least-privilege default AI permissions for newly initialized rows (read ON, write OFF until explicitly granted)
alter table public.user_preferences
  alter column default_ai_permissions set default
  '{"read_watch_progress":true,"read_watch_history":true,"read_watchlists":true,"read_favorites":true,"read_statistics":true,"read_preferences":true,"write_watch_progress":false,"write_watch_history":false,"write_watchlists":false,"write_favorites":false,"write_preferences":false}'::jsonb;

-- Structured non-secret metadata column for mutation audit trails
alter table public.ai_audit_logs
  add column if not exists metadata jsonb not null default '{}'::jsonb;

-- Durable server-side OAuth 2.1 consent tickets (service_role only — works across all Cloudflare Worker isolates)
create table if not exists public.oauth_consent_tickets (
  ticket_hash text primary key,
  cookie_hash text not null,
  client_id text not null references public.oauth_clients(client_id) on delete cascade,
  client_name text not null,
  redirect_uri text not null,
  resource text not null,
  scopes text[] not null,
  code_challenge text not null,
  code_challenge_method text not null check (code_challenge_method = 'S256'),
  state text not null,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_oauth_consent_tickets_expiry
  on public.oauth_consent_tickets (expires_at);

alter table public.oauth_consent_tickets enable row level security;
revoke all on table public.oauth_consent_tickets from anon, authenticated, public;
grant select, insert, update, delete on table public.oauth_consent_tickets to service_role;

-- Row Level Security (strict owner isolation)
alter table public.ai_collections enable row level security;
alter table public.ai_collection_items enable row level security;
alter table public.ai_import_jobs enable row level security;

revoke all on table public.ai_collections, public.ai_collection_items, public.ai_import_jobs from anon, authenticated, public;
grant select, insert, update, delete on table public.ai_collections, public.ai_collection_items to authenticated;
grant select on table public.ai_import_jobs to authenticated;
grant select, insert, update, delete on table public.ai_collections, public.ai_collection_items, public.ai_import_jobs to service_role;

drop policy if exists "ai_collections_owner_all" on public.ai_collections;
create policy "ai_collections_owner_all" on public.ai_collections
  to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

drop policy if exists "ai_collection_items_owner_all" on public.ai_collection_items;
create policy "ai_collection_items_owner_all" on public.ai_collection_items
  to authenticated using ((select auth.uid()) = user_id and exists (select 1 from public.ai_collections c where c.id = collection_id and c.user_id = (select auth.uid())))
  with check ((select auth.uid()) = user_id and exists (select 1 from public.ai_collections c where c.id = collection_id and c.user_id = (select auth.uid())));

drop policy if exists "ai_import_jobs_owner_select" on public.ai_import_jobs;
create policy "ai_import_jobs_owner_select" on public.ai_import_jobs
  for select to authenticated using ((select auth.uid()) = user_id);

drop policy if exists "ai_import_jobs_owner_insert" on public.ai_import_jobs;
-- Only the service role may create or update verified import jobs.

-- Atomic, idempotent transactional batch import RPC (service_role only — invoked by MCP Worker after OAuth scope verification)
create or replace function public.apply_ai_import_batch(
  p_user_id uuid,
  p_connection_id uuid,
  p_idempotency_key text,
  p_source_service text,
  p_watchlist_items jsonb,
  p_progress_items jsonb,
  p_history_items jsonb,
  p_summary jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_existing public.ai_import_jobs%rowtype;
  v_job_id uuid;
  v_item jsonb;
  v_wl_count integer := 0;
  v_prog_count integer := 0;
  v_hist_count integer := 0;
  v_status text;
  v_pos integer;
  v_dur integer;
  v_pct numeric(5,2);
begin
  if p_user_id is null or nullif(trim(p_idempotency_key), '') is null then
    raise exception 'p_user_id and p_idempotency_key are required';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text || '/' || p_idempotency_key, 0));

  select * into v_existing
    from public.ai_import_jobs
   where user_id = p_user_id and idempotency_key = p_idempotency_key
   limit 1;

  if found and v_existing.status = 'applied' then
    if v_existing.summary->>'payload_digest' is distinct from p_summary->>'payload_digest' then
      raise exception 'preview_mismatch: batch payload does not match applied import';
    end if;
    return jsonb_build_object(
      'job_id', v_existing.id,
      'idempotent_replay', true,
      'summary', v_existing.summary
    );
  end if;

  if jsonb_typeof(p_watchlist_items) = 'array' then
    for v_item in select * from jsonb_array_elements(p_watchlist_items) loop
      insert into public.watchlist_items (
        user_id, anime_id, anime_title, anilist_id, mal_id, anime_format, anime_cover,
        list_status, score, episodes_completed, total_episodes, updated_at
      ) values (
        p_user_id,
        v_item->>'anime_id',
        coalesce(nullif(v_item->>'anime_title', ''), 'Anime'),
        nullif(v_item->>'anilist_id', '')::integer,
        nullif(v_item->>'mal_id', '')::integer,
        coalesce(nullif(v_item->>'anime_format', ''), 'TV'),
        nullif(v_item->>'anime_cover', ''),
        v_item->>'list_status',
        case when v_item->>'score' is not null and v_item->>'score' <> '' then (v_item->>'score')::numeric(4,1) else null end,
        greatest(0, coalesce((v_item->>'episodes_completed')::integer, 0)),
        greatest(0, coalesce((v_item->>'total_episodes')::integer, 0)),
        now()
      )
      on conflict (user_id, anime_id) do update set
        anime_title = excluded.anime_title,
        anilist_id = coalesce(excluded.anilist_id, public.watchlist_items.anilist_id),
        mal_id = coalesce(excluded.mal_id, public.watchlist_items.mal_id),
        anime_format = excluded.anime_format,
        anime_cover = coalesce(excluded.anime_cover, public.watchlist_items.anime_cover),
        list_status = excluded.list_status,
        score = coalesce(excluded.score, public.watchlist_items.score),
        episodes_completed = case
          when coalesce((v_item->>'overwrite_existing')::boolean, false) then excluded.episodes_completed
          else greatest(public.watchlist_items.episodes_completed, excluded.episodes_completed)
        end,
        total_episodes = greatest(public.watchlist_items.total_episodes, excluded.total_episodes),
        updated_at = now();
      v_wl_count := v_wl_count + 1;
    end loop;
  end if;

  if jsonb_typeof(p_progress_items) = 'array' then
    for v_item in select * from jsonb_array_elements(p_progress_items) loop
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
        user_id, anime_id, anime_title, anilist_id, mal_id, anime_format, anime_cover,
        season_number, episode_number, last_completed_episode, current_episode,
        playback_position_sec, duration_sec, completion_pct, status, is_filler, is_mixed,
        total_episodes, device_id, client_event_id, last_watched_at, updated_at
      ) values (
        p_user_id,
        v_item->>'anime_id',
        coalesce(nullif(v_item->>'anime_title', ''), 'Anime'),
        nullif(v_item->>'anilist_id', '')::integer,
        nullif(v_item->>'mal_id', '')::integer,
        coalesce(nullif(v_item->>'anime_format', ''), 'TV'),
        nullif(v_item->>'anime_cover', ''),
        greatest(0, coalesce((v_item->>'season_number')::integer, 1)),
        greatest(0, coalesce((v_item->>'episode_number')::integer, 1)),
        greatest(0, coalesce((v_item->>'last_completed_episode')::integer, 0)),
        greatest(0, coalesce((v_item->>'current_episode')::integer, 1)),
        v_pos, v_dur, v_pct, v_status,
        coalesce((v_item->>'is_filler')::boolean, false),
        false,
        greatest(0, coalesce((v_item->>'total_episodes')::integer, 0)),
        coalesce(nullif(p_source_service, ''), 'ai_import'),
        nullif(v_item->>'client_event_id', ''),
        coalesce(nullif(v_item->>'last_watched_at', '')::timestamptz, now()),
        now()
      )
      on conflict (user_id, anime_id, season_number, episode_number) do update set
        last_completed_episode = greatest(public.watch_progress.last_completed_episode, excluded.last_completed_episode),
        playback_position_sec = case
          when public.watch_progress.status in ('watched', 'manually_marked') and excluded.status = 'partially_watched'
            then public.watch_progress.playback_position_sec
          when excluded.status = public.watch_progress.status
            then greatest(public.watch_progress.playback_position_sec, excluded.playback_position_sec)
          else excluded.playback_position_sec
        end,
        duration_sec = greatest(public.watch_progress.duration_sec, excluded.duration_sec),
        status = case
          when public.watch_progress.status in ('watched', 'manually_marked') and excluded.status = 'partially_watched'
            then public.watch_progress.status
          else excluded.status
        end,
        total_episodes = greatest(public.watch_progress.total_episodes, excluded.total_episodes),
        updated_at = now();
      v_prog_count := v_prog_count + 1;
    end loop;
  end if;

  if jsonb_typeof(p_history_items) = 'array' then
    for v_item in select * from jsonb_array_elements(p_history_items) loop
      if nullif(v_item->>'occurred_at', '') is null then
        -- Never fabricate watched dates when absent in imported data.
        continue;
      end if;
      insert into public.watch_history (
        user_id, anime_id, anime_title, anilist_id, mal_id, anime_format,
        season_number, episode_number, status, duration_watched_sec, is_filler,
        client_event_id, device_id, occurred_at
      ) values (
        p_user_id,
        v_item->>'anime_id',
        coalesce(nullif(v_item->>'anime_title', ''), 'Anime'),
        nullif(v_item->>'anilist_id', '')::integer,
        nullif(v_item->>'mal_id', '')::integer,
        coalesce(nullif(v_item->>'anime_format', ''), 'TV'),
        greatest(0, coalesce((v_item->>'season_number')::integer, 1)),
        greatest(0, coalesce((v_item->>'episode_number')::integer, 1)),
        v_item->>'status',
        greatest(0, coalesce((v_item->>'duration_watched_sec')::integer, 0)),
        coalesce((v_item->>'is_filler')::boolean, false),
        nullif(v_item->>'client_event_id', ''),
        coalesce(nullif(p_source_service, ''), 'ai_import'),
        (v_item->>'occurred_at')::timestamptz
      )
      on conflict (user_id, client_event_id) do nothing;
      v_hist_count := v_hist_count + 1;
    end loop;
  end if;

  insert into public.ai_import_jobs (
    user_id, connection_id, idempotency_key, source_service, status,
    items_count, summary, applied_at
  ) values (
    p_user_id, p_connection_id, p_idempotency_key,
    coalesce(nullif(p_source_service, ''), 'other'), 'applied',
    v_wl_count + v_prog_count,
    coalesce(p_summary, '{}'::jsonb) || jsonb_build_object(
      'watchlist_written', v_wl_count,
      'progress_written', v_prog_count,
      'history_events_written', v_hist_count
    ),
    now()
  )
  on conflict (user_id, idempotency_key) do update set
    status = 'applied',
    items_count = excluded.items_count,
    summary = excluded.summary,
    applied_at = now()
  returning id into v_job_id;

  return jsonb_build_object(
    'job_id', v_job_id,
    'idempotent_replay', false,
    'watchlist_written', v_wl_count,
    'progress_written', v_prog_count,
    'history_events_written', v_hist_count
  );
end;
$$;

revoke all on function public.apply_ai_import_batch(uuid, uuid, text, text, jsonb, jsonb, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.apply_ai_import_batch(uuid, uuid, text, text, jsonb, jsonb, jsonb, jsonb) to service_role;
