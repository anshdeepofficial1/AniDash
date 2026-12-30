import { EpisodeInfoItem } from './spoiler';
import { Env } from './types';
import { withTimeout } from './security';

export interface AnimeSummary {
  anilist_id: number | null;
  mal_id: number | null;
  title: string;
  english_title: string | null;
  native_title: string | null;
  format: string | null;
  status: string | null;
  episodes: number | null;
  average_score: number | null;
  genres: string[];
  description: string | null;
  cover_image: string | null;
  next_airing_episode: { episode: number; airing_at: string } | null;
  relations: Array<{
    relation_type: string;
    anilist_id: number;
    title: string;
    format: string | null;
    episodes: number | null;
  }>;
  recommendations: Array<{
    anilist_id: number;
    title: string;
    format: string | null;
    average_score: number | null;
  }>;
}

export type MetadataResult<T> =
  | { ok: true; data: T; source: string }
  | { ok: false; error_code: 'metadata_upstream_error' | 'not_found'; message: string; upstream_errors: string[] };

export interface MetadataProvider {
  searchAnime(query: string, limit: number): Promise<MetadataResult<AnimeSummary[]>>;
  getAnimeDetails(anilistId: number): Promise<MetadataResult<AnimeSummary>>;
  getEpisodes(malId: number | null, anilistId: number | null): Promise<EpisodeInfoItem[] | null>;
  getReleaseSchedule(day?: string): Promise<Array<{ anilist_id: number; title: string; episode: number; airing_at: string }> | null>;
}

const ANIDASH_UA = 'AniDash-AI-Connect/2.0 (+https://anidashweb.vercel.app)';

const ANILIST_SEARCH_QUERY = `
query ($search: String, $perPage: Int) {
  Page(perPage: $perPage) {
    media(search: $search, type: ANIME, isAdult: false) {
      id idMal format status episodes averageScore genres description(asHtml: false)
      title { romaji english native }
      coverImage { large }
      nextAiringEpisode { episode airingAt }
    }
  }
}`;

const ANILIST_DETAILS_QUERY = `
query ($id: Int) {
  Media(id: $id, type: ANIME) {
    id idMal format status episodes averageScore genres description(asHtml: false)
    title { romaji english native }
    coverImage { large }
    nextAiringEpisode { episode airingAt }
    relations {
      edges {
        relationType
        node { id format episodes title { romaji english } }
      }
    }
    recommendations(perPage: 10, sort: RATING_DESC) {
      nodes {
        mediaRecommendation { id format averageScore title { romaji english } }
      }
    }
  }
}`;

const ANILIST_SCHEDULE_QUERY = `
query ($from: Int, $to: Int) {
  Page(perPage: 25) {
    airingSchedules(airingAt_greater: $from, airingAt_lesser: $to, sort: TIME) {
      episode
      airingAt
      media { id title { romaji english } isAdult }
    }
  }
}`;

export class PublicAnimeMetadataProvider implements MetadataProvider {
  private readonly anilistUrl: string;
  private readonly jikanUrl: string;
  private readonly anizipUrl: string;
  private readonly kitsuUrl: string;
  private readonly timeoutMs: number;

  constructor(env: Env) {
    this.anilistUrl = env.ANILIST_GRAPHQL_URL ?? 'https://graphql.anilist.co';
    this.jikanUrl = (env.JIKAN_API_URL ?? 'https://api.jikan.moe/v4').replace(/\/+$/, '');
    this.anizipUrl = (env.ANIZIP_API_URL ?? 'https://api.ani.zip').replace(/\/+$/, '');
    this.kitsuUrl = (env.KITSU_API_URL ?? 'https://kitsu.io/api/edge').replace(/\/+$/, '');
    this.timeoutMs = Number(env.REQUEST_TIMEOUT_MS ?? 8000);
  }

  private async postAnilist<T>(
    query: string,
    variables: Record<string, unknown>,
  ): Promise<{ ok: true; data: T } | { ok: false; error: string }> {
    const attempt = async (): Promise<{ ok: true; data: T } | { ok: false; status?: number; error: string }> => {
      try {
        const res = await withTimeout(
          fetch(this.anilistUrl, {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              Accept: 'application/json',
              'User-Agent': ANIDASH_UA,
            },
            body: JSON.stringify({ query, variables }),
          }),
          this.timeoutMs,
          'AniList query',
        );
        if (!res.ok) {
          return { ok: false, status: res.status, error: `anilist:http_${res.status}` };
        }
        const json = (await res.json()) as { data?: T; errors?: Array<{ message?: string }> };
        if (json.errors && json.errors.length > 0 && !json.data) {
          return { ok: false, error: `anilist:graphql_${json.errors[0]?.message ?? 'error'}` };
        }
        if (!json.data) {
          return { ok: false, error: 'anilist:empty_data' };
        }
        return { ok: true, data: json.data };
      } catch (err) {
        return { ok: false, error: `anilist:${err instanceof Error ? err.message : 'network_error'}` };
      }
    };

    const first = await attempt();
    if (first.ok) return first;
    if (first.status === 429) {
      const retry = await attempt();
      if (retry.ok) return retry;
      return { ok: false, error: retry.error };
    }
    return { ok: false, error: first.error };
  }

  private mapMedia(m: Record<string, unknown>): AnimeSummary {
    const titleObj = (m.title ?? {}) as Record<string, string | null>;
    const coverObj = (m.coverImage ?? {}) as Record<string, string | null>;
    const nextAir = m.nextAiringEpisode as { episode: number; airingAt: number } | null;
    const relationsEdges = ((m.relations as { edges?: Array<{ relationType: string; node: Record<string, unknown> }> })?.edges ?? []);
    const recNodes = ((m.recommendations as { nodes?: Array<{ mediaRecommendation?: Record<string, unknown> }> })?.nodes ?? []);

    return {
      anilist_id: typeof m.id === 'number' ? m.id : null,
      mal_id: typeof m.idMal === 'number' ? m.idMal : null,
      title: titleObj.english ?? titleObj.romaji ?? titleObj.native ?? 'Unknown Anime',
      english_title: titleObj.english ?? null,
      native_title: titleObj.native ?? null,
      format: typeof m.format === 'string' ? m.format : null,
      status: typeof m.status === 'string' ? m.status : null,
      episodes: typeof m.episodes === 'number' ? m.episodes : null,
      average_score: typeof m.averageScore === 'number' ? m.averageScore : null,
      genres: Array.isArray(m.genres) ? m.genres.filter((g): g is string => typeof g === 'string') : [],
      description: typeof m.description === 'string' ? m.description : null,
      cover_image: coverObj.large ?? null,
      next_airing_episode: nextAir
        ? { episode: nextAir.episode, airing_at: new Date(nextAir.airingAt * 1000).toISOString() }
        : null,
      relations: relationsEdges.map((edge) => {
        const nt = (edge.node.title ?? {}) as Record<string, string | null>;
        return {
          relation_type: edge.relationType,
          anilist_id: Number(edge.node.id),
          title: nt.english ?? nt.romaji ?? 'Unknown',
          format: typeof edge.node.format === 'string' ? edge.node.format : null,
          episodes: typeof edge.node.episodes === 'number' ? edge.node.episodes : null,
        };
      }),
      recommendations: recNodes
        .map((n) => n.mediaRecommendation)
        .filter((r): r is Record<string, unknown> => Boolean(r))
        .map((r) => {
          const rt = (r.title ?? {}) as Record<string, string | null>;
          return {
            anilist_id: Number(r.id),
            title: rt.english ?? rt.romaji ?? 'Unknown',
            format: typeof r.format === 'string' ? r.format : null,
            average_score: typeof r.averageScore === 'number' ? r.averageScore : null,
          };
        }),
    };
  }

  private mapJikanAnime(item: Record<string, unknown>): AnimeSummary {
    const images = (item.images ?? {}) as { jpg?: { large_image_url?: string; image_url?: string } };
    const genresRaw = Array.isArray(item.genres) ? item.genres : [];
    const score = typeof item.score === 'number' ? Math.round(item.score * 10) : null;
    const titleEng = typeof item.title_english === 'string' ? item.title_english : null;
    const titleDef = typeof item.title === 'string' ? item.title : 'Unknown Anime';
    return {
      anilist_id: null,
      mal_id: typeof item.mal_id === 'number' ? item.mal_id : null,
      title: titleEng ?? titleDef,
      english_title: titleEng,
      native_title: typeof item.title_japanese === 'string' ? item.title_japanese : null,
      format: typeof item.type === 'string' ? item.type.toUpperCase() : null,
      status: typeof item.status === 'string' ? item.status.toUpperCase() : null,
      episodes: typeof item.episodes === 'number' ? item.episodes : null,
      average_score: score,
      genres: genresRaw
        .map((g) => (g && typeof g === 'object' ? (g as { name?: string }).name : null))
        .filter((n): n is string => typeof n === 'string'),
      description: typeof item.synopsis === 'string' ? item.synopsis : null,
      cover_image: images.jpg?.large_image_url ?? images.jpg?.image_url ?? null,
      next_airing_episode: null,
      relations: [],
      recommendations: [],
    };
  }

  async searchAnime(query: string, limit: number): Promise<MetadataResult<AnimeSummary[]>> {
    const capped = Math.min(Math.max(limit, 1), 25);
    const errors: string[] = [];

    // 1. Primary: AniList GraphQL
    const ani = await this.postAnilist<{ Page?: { media?: Array<Record<string, unknown>> } }>(
      ANILIST_SEARCH_QUERY,
      { search: query, perPage: capped },
    );
    if (ani.ok) {
      const list = (ani.data.Page?.media ?? []).map((m) => this.mapMedia(m));
      return { ok: true, data: list, source: 'anilist' };
    }
    errors.push(ani.error);

    // 2. Fallback: Jikan v4 (MAL)
    try {
      const res = await withTimeout(
        fetch(`${this.jikanUrl}/anime?q=${encodeURIComponent(query)}&limit=${capped}&sfw`, {
          headers: { Accept: 'application/json', 'User-Agent': ANIDASH_UA },
        }),
        this.timeoutMs,
        'Jikan search',
      );
      if (res.ok) {
        const json = (await res.json()) as { data?: Array<Record<string, unknown>> };
        return {
          ok: true,
          data: (json.data ?? []).map((item) => this.mapJikanAnime(item)),
          source: 'jikan',
        };
      }
      errors.push(`jikan:http_${res.status}`);
    } catch (err) {
      errors.push(`jikan:${err instanceof Error ? err.message : 'network_error'}`);
    }

    // 3. Fallback: Kitsu Edge API
    try {
      const res = await withTimeout(
        fetch(`${this.kitsuUrl}/anime?filter[text]=${encodeURIComponent(query)}&page[limit]=${capped}`, {
          headers: { Accept: 'application/vnd.api+json', 'User-Agent': ANIDASH_UA },
        }),
        this.timeoutMs,
        'Kitsu search',
      );
      if (res.ok) {
        const json = (await res.json()) as {
          data?: Array<{
            attributes?: {
              canonicalTitle?: string;
              titles?: { en?: string; ja_jp?: string };
              subtype?: string;
              status?: string;
              episodeCount?: number | null;
              averageRating?: string | null;
              synopsis?: string | null;
              posterImage?: { large?: string; medium?: string };
            };
          }>;
        };
        const mapped: AnimeSummary[] = (json.data ?? []).map((entry) => {
          const a = entry.attributes ?? {};
          const rating = a.averageRating ? Math.round(Number(a.averageRating)) : null;
          return {
            anilist_id: null,
            mal_id: null,
            title: a.titles?.en ?? a.canonicalTitle ?? 'Unknown Anime',
            english_title: a.titles?.en ?? null,
            native_title: a.titles?.ja_jp ?? null,
            format: a.subtype ? a.subtype.toUpperCase() : null,
            status: a.status ? a.status.toUpperCase() : null,
            episodes: typeof a.episodeCount === 'number' ? a.episodeCount : null,
            average_score: rating !== null && Number.isFinite(rating) ? rating : null,
            genres: [],
            description: a.synopsis ?? null,
            cover_image: a.posterImage?.large ?? a.posterImage?.medium ?? null,
            next_airing_episode: null,
            relations: [],
            recommendations: [],
          };
        });
        return { ok: true, data: mapped, source: 'kitsu' };
      }
      errors.push(`kitsu:http_${res.status}`);
    } catch (err) {
      errors.push(`kitsu:${err instanceof Error ? err.message : 'network_error'}`);
    }

    return {
      ok: false,
      error_code: 'metadata_upstream_error',
      message: 'All configured anime metadata providers failed or timed out. This is an upstream error, not an empty search result.',
      upstream_errors: errors,
    };
  }

  async getAnimeDetails(anilistId: number): Promise<MetadataResult<AnimeSummary>> {
    const errors: string[] = [];
    const ani = await this.postAnilist<{ Media?: Record<string, unknown> }>(
      ANILIST_DETAILS_QUERY,
      { id: anilistId },
    );
    if (ani.ok) {
      if (!ani.data.Media) {
        return {
          ok: false,
          error_code: 'not_found',
          message: `No anime found for AniList ID ${anilistId}.`,
          upstream_errors: [],
        };
      }
      return { ok: true, data: this.mapMedia(ani.data.Media), source: 'anilist' };
    }
    errors.push(ani.error);

    return {
      ok: false,
      error_code: 'metadata_upstream_error',
      message: 'Anime metadata provider failed or timed out.',
      upstream_errors: errors,
    };
  }

  async getEpisodes(malId: number | null, anilistId: number | null): Promise<EpisodeInfoItem[] | null> {
    if (malId !== null) {
      try {
        const res = await withTimeout(
          fetch(`${this.jikanUrl}/anime/${malId}/episodes`, {
            headers: { Accept: 'application/json', 'User-Agent': ANIDASH_UA },
          }),
          this.timeoutMs,
          'Jikan episodes',
        );
        if (res.ok) {
          const json = (await res.json()) as {
            data?: Array<{
              mal_id: number;
              title?: string | null;
              aired?: string | null;
              filler?: boolean;
              recap?: boolean;
            }>;
          };
          if (Array.isArray(json.data) && json.data.length > 0) {
            return json.data.map((ep) => ({
              episode_number: ep.mal_id,
              title: ep.title ?? null,
              synopsis: null,
              thumbnail_url: null,
              aired_at: ep.aired ?? null,
              is_filler: typeof ep.filler === 'boolean' ? ep.filler : null,
              is_mixed: null,
            }));
          }
        }
      } catch {
        // Fallback to Ani-Zip below.
      }
    }

    if (anilistId !== null) {
      try {
        const res = await withTimeout(
          fetch(`${this.anizipUrl}/mappings?anilist_id=${anilistId}`, {
            headers: { Accept: 'application/json', 'User-Agent': ANIDASH_UA },
          }),
          this.timeoutMs,
          'Ani-Zip mappings',
        );
        if (res.ok) {
          const json = (await res.json()) as {
            episodes?: Record<
              string,
              {
                episode?: string;
                title?: { en?: string };
                summary?: string;
                image?: string;
                airDateUtc?: string;
              }
            >;
          };
          const eps = json.episodes ?? {};
          const items: EpisodeInfoItem[] = [];
          for (const [key, ep] of Object.entries(eps)) {
            const num = Number(key);
            if (!Number.isInteger(num) || num <= 0) continue;
            items.push({
              episode_number: num,
              title: ep.title?.en ?? null,
              synopsis: ep.summary ?? null,
              thumbnail_url: ep.image ?? null,
              aired_at: ep.airDateUtc ?? null,
              is_filler: null,
              is_mixed: null,
            });
          }
          if (items.length > 0) {
            return items.sort((a, b) => a.episode_number - b.episode_number);
          }
        }
      } catch {
        // Explicitly return null (unavailable) rather than fabricating episodes.
      }
    }

    return null;
  }

  async getReleaseSchedule(day?: string): Promise<Array<{ anilist_id: number; title: string; episode: number; airing_at: string }> | null> {
    const nowSec = Math.floor(Date.now() / 1000);
    const windowDays = day ? 1 : 7;
    const ani = await this.postAnilist<{
      Page?: {
        airingSchedules?: Array<{
          episode: number;
          airingAt: number;
          media?: { id: number; isAdult?: boolean; title?: { romaji?: string; english?: string } };
        }>;
      };
    }>(ANILIST_SCHEDULE_QUERY, { from: nowSec, to: nowSec + windowDays * 86400 });
    if (!ani.ok) return null;
    const list = ani.data.Page?.airingSchedules;
    if (!list) return null;
    return list
      .filter((item) => item.media && !item.media.isAdult)
      .map((item) => ({
        anilist_id: item.media!.id,
        title: item.media!.title?.english ?? item.media!.title?.romaji ?? 'Unknown',
        episode: item.episode,
        airing_at: new Date(item.airingAt * 1000).toISOString(),
      }));
  }
}
