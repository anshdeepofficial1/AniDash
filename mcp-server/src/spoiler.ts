import {
  SkippedFillerRecord,
  UserPreferencesRecord,
  WatchProgressRecord,
} from './types';

export interface SpoilerBoundary {
  anime_id: string;
  spoiler_protection_active: boolean;
  last_completed_episode: number;
  highest_reached_episode: number;
  actual_watched_episodes_count: number;
  skipped_filler_episodes: number[];
  next_episode: number | null;
  current_arc: string | null;
  spoilers_permitted_through_episode: number;
  policy_note: string;
}

/**
 * Computes the server-level spoiler boundary strictly from verified user data.
 *
 * Critical invariants:
 * - Skipped fillers are NEVER counted as watched episodes.
 * - Distinguishes `highest_reached_episode` from `actual_watched_episodes_count`.
 * - Never fabricates an arc name when arc metadata is unknown.
 */
export function computeSpoilerBoundary(params: {
  animeId: string;
  progressRows: WatchProgressRecord[];
  skippedFillers: SkippedFillerRecord[];
  preferences: UserPreferencesRecord | null;
  totalEpisodes?: number | null;
  arcs?: Array<{ title: string; start_episode: number; end_episode: number }>;
}): SpoilerBoundary {
  const { animeId, progressRows, skippedFillers, preferences, totalEpisodes, arcs } = params;
  const rows = progressRows.filter((r) => r.anime_id === animeId);
  const skippedSet = new Set<number>([
    ...skippedFillers.filter((s) => s.anime_id === animeId).map((s) => s.episode_number),
    ...rows.filter((r) => r.status === 'skipped').map((r) => r.episode_number),
  ]);

  const actuallyWatchedEpisodes = new Set<number>();
  let lastCompletedEpisode = 0;
  let highestReachedEpisode = 0;

  for (const row of rows) {
    if (row.episode_number > highestReachedEpisode) {
      highestReachedEpisode = row.episode_number;
    }
    if (row.last_completed_episode > lastCompletedEpisode) {
      lastCompletedEpisode = row.last_completed_episode;
    }
    const isRealWatch =
      (row.status === 'watched' || row.status === 'manually_marked') &&
      !skippedSet.has(row.episode_number) &&
      !row.is_filler;
    if (isRealWatch) {
      actuallyWatchedEpisodes.add(row.episode_number);
      if (row.episode_number > lastCompletedEpisode) {
        lastCompletedEpisode = row.episode_number;
      }
    }
  }

  const override = preferences?.spoiler_shield_overrides?.[animeId];
  const protectionActive = override ?? preferences?.spoiler_shield_enabled ?? true;
  const total = totalEpisodes ?? rows.reduce((m, r) => Math.max(m, r.total_episodes), 0);
  const candidateNext = lastCompletedEpisode + 1;
  const nextEpisode = total > 0 && candidateNext > total ? null : candidateNext;

  let currentArc: string | null = null;
  if (arcs && arcs.length > 0) {
    const targetEp = lastCompletedEpisode > 0 ? lastCompletedEpisode : 1;
    const match = arcs.find(
      (a) => targetEp >= a.start_episode && targetEp <= a.end_episode,
    );
    currentArc = match ? match.title : null;
  }

  const permittedThrough = protectionActive ? lastCompletedEpisode : Number.MAX_SAFE_INTEGER;

  return {
    anime_id: animeId,
    spoiler_protection_active: protectionActive,
    last_completed_episode: lastCompletedEpisode,
    highest_reached_episode: highestReachedEpisode,
    actual_watched_episodes_count: actuallyWatchedEpisodes.size,
    skipped_filler_episodes: [...skippedSet].sort((a, b) => a - b),
    next_episode: nextEpisode,
    current_arc: currentArc,
    spoilers_permitted_through_episode: protectionActive ? lastCompletedEpisode : (total || lastCompletedEpisode),
    policy_note: protectionActive
      ? `Server-side Spoiler Shield active: do not reveal events, transformations, deaths, twists, titles, or thumbnails beyond Episode ${permittedThrough}.`
      : 'Spoiler Shield disabled by user preference for this anime.',
  };
}

export interface EpisodeInfoItem {
  episode_number: number;
  title: string | null;
  synopsis: string | null;
  thumbnail_url: string | null;
  aired_at: string | null;
  is_filler: boolean | null;
  is_mixed: boolean | null;
  classification_source?: string;
}

export function applySpoilerFilterToEpisode(
  episode: EpisodeInfoItem,
  boundary: SpoilerBoundary,
): EpisodeInfoItem & { spoiler_redacted: boolean } {
  if (
    !boundary.spoiler_protection_active ||
    episode.episode_number <= boundary.last_completed_episode
  ) {
    return { ...episode, spoiler_redacted: false };
  }
  return {
    episode_number: episode.episode_number,
    title: null,
    synopsis: null,
    thumbnail_url: null,
    aired_at: episode.aired_at,
    is_filler: episode.is_filler,
    is_mixed: episode.is_mixed,
    classification_source:episode.classification_source,
    spoiler_redacted: true,
  };
}

export function applySpoilerFilterToArcs(
  arcs: Array<{ title: string; start_episode: number; end_episode: number }>,
  boundary: SpoilerBoundary,
): Array<{ title: string; start_episode: number; end_episode: number; spoiler_redacted: boolean }> {
  return arcs.map((arc) => {
    if (
      !boundary.spoiler_protection_active ||
      arc.start_episode <= boundary.last_completed_episode
    ) {
      return { ...arc, spoiler_redacted: false };
    }
    return {
      title: 'Upcoming arc (hidden by Spoiler Shield)',
      start_episode: arc.start_episode,
      end_episode: arc.end_episode,
      spoiler_redacted: true,
    };
  });
}
