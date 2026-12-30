-- Follow-up for the AniDash AI Connect schema. Apply once after ai_connect_sync.
-- Keep OAuth storage server-only and restrict RPCs to signed-in users.
revoke all on table public.ai_connect_profiles, public.watch_progress, public.watch_history, public.watchlist_items, public.favorites, public.skipped_fillers, public.user_preferences, public.ai_connections, public.ai_audit_logs, public.oauth_clients, public.oauth_auth_codes, public.oauth_tokens from anon, authenticated, public;
grant select, insert, update, delete on table public.ai_connect_profiles, public.watch_progress, public.watchlist_items, public.favorites, public.skipped_fillers, public.user_preferences to authenticated;
grant select, insert on public.watch_history to authenticated;
grant select on public.ai_connections, public.ai_audit_logs to authenticated;
grant select, insert, update, delete on table public.ai_connect_profiles, public.watch_progress, public.watch_history, public.watchlist_items, public.favorites, public.skipped_fillers, public.user_preferences, public.ai_connections, public.ai_audit_logs, public.oauth_clients, public.oauth_auth_codes, public.oauth_tokens to service_role;
revoke all on sequence public.ai_audit_logs_id_seq from anon, authenticated, public;
grant usage, select on sequence public.ai_audit_logs_id_seq to service_role;

alter policy "profiles_owner_all" on public.ai_connect_profiles
  to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
alter policy "watch_progress_owner_all" on public.watch_progress
  to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
alter policy "watch_history_owner_select" on public.watch_history
  to authenticated using ((select auth.uid()) = user_id);
alter policy "watch_history_owner_insert" on public.watch_history
  to authenticated with check ((select auth.uid()) = user_id);
alter policy "watchlist_owner_all" on public.watchlist_items
  to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
alter policy "favorites_owner_all" on public.favorites
  to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
alter policy "skipped_fillers_owner_all" on public.skipped_fillers
  to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
alter policy "preferences_owner_all" on public.user_preferences
  to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
alter policy "ai_connections_owner_select" on public.ai_connections
  to authenticated using ((select auth.uid()) = user_id);
alter policy "ai_audit_logs_owner_select" on public.ai_audit_logs
  to authenticated using ((select auth.uid()) = user_id);

-- The elevated helper is outside the public API. Keep the same public RPC signature.
create schema if not exists anidash_private;
revoke all on schema anidash_private from public,anon,authenticated;
grant usage on schema anidash_private to authenticated,service_role;
alter function public.revoke_ai_connection(uuid) set schema anidash_private;
alter function anidash_private.revoke_ai_connection(uuid) set search_path = '';
revoke all on function anidash_private.revoke_ai_connection(uuid) from public,anon;
grant execute on function anidash_private.revoke_ai_connection(uuid) to authenticated,service_role;
create function public.revoke_ai_connection(p_connection_id uuid)
returns boolean language sql security invoker set search_path = ''
as $$ select anidash_private.revoke_ai_connection(p_connection_id); $$;
revoke all on function public.revoke_ai_connection(uuid) from public,anon;
grant execute on function public.revoke_ai_connection(uuid) to authenticated,service_role;

create index if not exists idx_ai_audit_logs_connection_id on public.ai_audit_logs (connection_id);
create index if not exists idx_ai_connections_client_id on public.ai_connections (client_id);
create index if not exists idx_oauth_auth_codes_client_id on public.oauth_auth_codes (client_id);
create index if not exists idx_oauth_auth_codes_user_id on public.oauth_auth_codes (user_id);
create index if not exists idx_oauth_tokens_client_id on public.oauth_tokens (client_id);
create index if not exists idx_oauth_tokens_connection_id on public.oauth_tokens (connection_id);

-- Preserve the furthest position for the same status, including out-of-order batches.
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
  if jsonb_typeof(p_items) is distinct from 'array' then
    raise exception 'p_items must be a JSON array';
  end if;
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_status := v_item->>'status';
    if v_status is null or v_status not in ('watched', 'skipped', 'partially_watched', 'manually_marked') then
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
        when excluded.status = public.watch_progress.status then greatest(public.watch_progress.playback_position_sec, excluded.playback_position_sec)
        when public.watch_progress.status in ('watched', 'manually_marked')
             and excluded.status = 'partially_watched'
          then public.watch_progress.playback_position_sec
        when excluded.last_watched_at >= public.watch_progress.last_watched_at
          then excluded.playback_position_sec
        else public.watch_progress.playback_position_sec
      end,
      duration_sec = greatest(public.watch_progress.duration_sec, excluded.duration_sec),
      completion_pct = case
        when excluded.status = public.watch_progress.status then
          case when greatest(public.watch_progress.duration_sec, excluded.duration_sec) > 0
            then least(100,round(100::numeric * greatest(public.watch_progress.playback_position_sec, excluded.playback_position_sec) / greatest(public.watch_progress.duration_sec, excluded.duration_sec),2))
            else greatest(public.watch_progress.completion_pct, excluded.completion_pct)
          end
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

revoke all on function public.upsert_watch_progress_batch(jsonb) from public, anon;
grant execute on function public.upsert_watch_progress_batch(jsonb) to authenticated;
