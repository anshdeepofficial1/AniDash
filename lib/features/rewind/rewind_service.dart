import 'package:shared_preferences/shared_preferences.dart';
import 'package:ani_dash/core/repositories/interfaces/watch_progress_repository_interface.dart';
import 'package:ani_dash/data/hive/models/anime_watch_progress_model.dart';

/// Local, privacy-preserving analytics for AniDash Rewind.
class RewindStats {
  final int minutes;
  final int episodes;
  final int anime;
  final String? favouriteAnime;
  final int favouriteEpisodes;
  final List<AnimeWatchProgressEntry> entries;

  const RewindStats({
    required this.minutes,
    required this.episodes,
    required this.anime,
    required this.favouriteAnime,
    required this.favouriteEpisodes,
    required this.entries,
  });
  bool get hasData => episodes > 0 || anime > 0;
}

class RewindService {
  static const campaignKey = 'anidash_rewind_2026_intro_seen';
  static const completedKey = 'anidash_rewind_2026_completed';

  static bool get isActive {
    final now = DateTime.now();
    return !now.isBefore(DateTime(2026, 1, 1)) &&
        now.isBefore(DateTime(2027, 1, 1));
  }

  static Future<bool> introSeen(SharedPreferences prefs) async =>
      prefs.getBool(campaignKey) ?? false;

  static Future<RewindStats> calculate(
    WatchProgressRepositoryInterface repository,
  ) async {
    final entries = repository.getAllProgress();
    final yearEntries =
        entries.where((e) {
          final date = e.effectiveLastPlayedTime;
          return date.year == 2026;
        }).toList();
    var episodes = 0;
    var minutes = 0;
    for (final entry in yearEntries) {
      for (final ep in entry.episodesProgress.values) {
        final at = ep.watchedAt;
        if (at != null && at.year == 2026 && (ep.progressInSeconds ?? 0) > 0) {
          episodes++;
          minutes += ((ep.progressInSeconds ?? 0) / 60).round();
        }
      }
    }
    yearEntries.sort(
      (a, b) => b.episodesProgress.length.compareTo(a.episodesProgress.length),
    );
    final favourite = yearEntries.isEmpty ? null : yearEntries.first.animeTitle;
    return RewindStats(
      minutes: minutes,
      episodes: episodes,
      anime: yearEntries.length,
      favouriteAnime: favourite,
      favouriteEpisodes:
          yearEntries.isEmpty ? 0 : yearEntries.first.episodesProgress.length,
      entries: yearEntries,
    );
  }
}
