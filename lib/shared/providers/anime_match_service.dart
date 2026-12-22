import 'package:ani_dash/core/utils/language_utils.dart';
import 'package:ani_dash/core/utils/episode_source_routing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:ani_dash/core/models/anime/anime_model.dep.dart';
import 'package:ani_dash/core/models/universal/universal_media.dart';
import 'package:ani_dash/core/repositories/source_preference_repository.dart';
import 'package:ani_dash/data/isar/isar_source_preference.dart';
import 'package:ani_dash/core/utils/app_logger.dart';
import 'package:ani_dash/helpers/matcher.dart';
import 'package:ani_dash/shared/providers/anime_source_provider.dart';
import 'package:ani_dash/shared/providers/settings/experimental_notifier.dart';
import 'package:ani_dash/shared/providers/settings/content_settings_notifier.dart';
import 'package:collection/collection.dart';
import 'package:ani_dash/core/registery/sources/anime/justanime.dart';
import 'package:ani_dash/shared/providers/settings/source_notifier.dart';

part 'anime_match_service.g.dart';

@Riverpod(keepAlive: true)
AnimeMatchService animeMatchService(Ref ref) {
  return AnimeMatchService(ref);
}

final hindiDubAvailabilityProvider = FutureProvider.autoDispose
    .family<bool, ({String mediaId, UniversalTitle title})>((ref, arg) async {
      return ref
          .read(animeMatchServiceProvider)
          .probeHindiDubAvailability(arg.title, mediaId: arg.mediaId);
    });

class AnimeMatchService {
  final Ref _ref;
  static final Map<String, bool> _hindiAvailabilityCache = {};

  AnimeMatchService(this._ref);

  static bool? isHindiAvailableCached(String? mediaId) {
    if (mediaId == null || mediaId.isEmpty) return null;
    return _hindiAvailabilityCache[mediaId];
  }

  /// Probes whether Hindi dub is available for the given anime across installed Hindi extensions.
  Future<bool> probeHindiDubAvailability(
    UniversalTitle title, {
    String? mediaId,
  }) async {
    final cacheKey =
        mediaId ?? title.english ?? title.romaji ?? title.userPreferred;
    if (_hindiAvailabilityCache.containsKey(cacheKey)) {
      return _hindiAvailabilityCache[cacheKey]!;
    }

    final installedExtensions =
        _ref.read(sourceProvider).installedAnimeExtensions;
    final hindiExtensions =
        installedExtensions
            .where(
              (s) => LanguageUtils.isHindiSourceNameOrLang(
                name: s.name,
                lang: s.lang,
              ),
            )
            .toList();

    if (hindiExtensions.isEmpty) {
      // Extensions may still be bootstrapping. Do not permanently cache a
      // negative result from that transient state.
      return false;
    }

    final candidateQueries = <String>[];
    void addQuery(String? raw) {
      if (raw == null || raw.trim().isEmpty) return;
      final clean =
          raw
              .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
              .replaceAll(RegExp(r'\s*\[[^\]]*\]'), '')
              .replaceAll(':', ' ')
              .replaceAll('-', ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
      if (clean.length >= 3 && !candidateQueries.contains(clean)) {
        candidateQueries.add(clean);
      }
    }

    addQuery(title.english);
    addQuery(title.romaji);
    addQuery(title.userPreferred);

    if (candidateQueries.isEmpty) {
      return false;
    }

    for (final ext in hindiExtensions) {
      for (final query in candidateQueries.take(2)) {
        try {
          final res = await ext.methods
              .search(query, 1, const [])
              .timeout(const Duration(seconds: 4));
          if (res.list.isNotEmpty) {
            final matches = getBestMatches(
              results: res.list,
              title: query,
              nameSelector: (r) => r.title,
              idSelector: (r) => r.url,
              minThreshold: 0.40,
            );
            if (matches.isNotEmpty) {
              _hindiAvailabilityCache[cacheKey] = true;
              return true;
            }
          }
        } catch (_) {
          // Continue to next extension/query
        }
      }
    }

    // A failed network/source probe is transient. Leaving the negative result
    // uncached lets a later retry discover Hindi without an app restart.
    return false;
  }

  /// Finds the best match for the given [title] using the active source.
  ///
  /// Iterates through English, Romaji, and Native titles.
  /// Returns the best match as a [BaseAnimeModel] or null if no match is found.
  Future<BaseAnimeModel?> findBestMatch(
    UniversalTitle title, {
    bool isAdult = false,
    String? mediaId,
    String? malId,
  }) async {
    final rawTitles = [
      title.english,
      title.romaji,
      title.userPreferred,
      title.native,
    ];
    final titles = <String>[];
    final seen = <String>{};
    // Every shortened search variant remembers the complete title it came
    // from. The variant only decides what to *search for*; the complete title
    // still decides which season / part is acceptable. Without this a bare
    // "Dr. Stone" probe matched Season 1 with a perfect score even though the
    // user opened "Dr. Stone: Science Future Part 2", so the wrong (older)
    // episodes were played.
    final guardByTitle = <String, String>{};

    const blockedKeywords = {'anime', 'loading', 'unknown', 'null'};
    void addTitle(String? t, {String? guard}) {
      if (t == null) return;
      final trimmed = t.trim();
      if (trimmed.isEmpty) return;
      final lower = trimmed.toLowerCase();
      if (blockedKeywords.contains(lower)) return;
      if (seen.add(lower)) {
        titles.add(trimmed);
        if (guard != null && guard.trim().isNotEmpty) {
          guardByTitle[lower] = guard.trim();
        }
      }
    }

    for (final raw in rawTitles) {
      if (raw == null || raw.trim().isEmpty) continue;
      addTitle(raw);

      // 1. Colon-separated prefix (e.g. "Demon Slayer: Kimetsu no Yaiba" -> "Demon Slayer")
      if (raw.contains(':')) {
        final prefix = raw.split(':').first.trim();
        if (prefix.length >= 3) addTitle(prefix, guard: raw);
      }

      // 2. Dash-separated prefix (e.g. "Naruto Shippuden - The Movie" -> "Naruto Shippuden")
      if (raw.contains(' - ') || raw.contains(' – ')) {
        final prefix = raw.split(RegExp(r'\s*[-–]\s*')).first.trim();
        if (prefix.length >= 3) addTitle(prefix, guard: raw);
      }

      // 3. Remove parentheses / brackets: e.g. "Attack on Titan (TV)" -> "Attack on Titan"
      final withoutParens =
          raw
              .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
              .replaceAll(RegExp(r'\s*\[[^\]]*\]'), '')
              .trim();
      if (withoutParens.isNotEmpty && withoutParens.length >= 3) {
        addTitle(withoutParens, guard: raw);
      }

      // Extension catalogues often keep the franchise title and put the
      // season/cour in a separate suffix.  Search that base title as a second
      // pass so a title relation without an explicit season can still resolve
      // to the correct Hindi extension entry.
      final baseTitle =
          raw
              .replaceAll(
                RegExp(
                  r'\b(?:season|series|part|cour|stage)\s*\d+(?:\s*[-/]?\s*part\s*\d+)?',
                  caseSensitive: false,
                ),
                ' ',
              )
              .replaceAll(
                RegExp(
                  r'\b\d+(?:st|nd|rd|th)?\s+(?:season|cour|part)\b',
                  caseSensitive: false,
                ),
                ' ',
              )
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
      if (baseTitle.length >= 3 && baseTitle.split(' ').length > 1) {
        addTitle(baseTitle, guard: raw);
      }
    }

    if (titles.isEmpty) {
      AppLogger.w("No valid title available for searching episodes.");
      return null;
    }

    BaseAnimeModel? bestCandidate;
    double bestSimilarity = 0.0;

    final nativeKey = _ref.read(selectedProviderKeyProvider)?.toLowerCase();
    final useExt = _ref.read(experimentalProvider).useExtensions;
    // The extension bridge restores installed sources asynchronously.  Do not
    // snapshot the active source before the first search: on a cold start the
    // Hindi extension is often restored by `search()` itself, and the stale
    // null snapshot used to apply the strict native match threshold and leave
    // the details page stuck on "Needs selection".
    bool isHindiExtensionSelected() {
      final activeExtension = _ref.read(sourceProvider).activeAnimeSource;
      return useExt &&
          activeExtension != null &&
          LanguageUtils.isHindiSourceNameOrLang(
            name: activeExtension.name,
            lang: activeExtension.lang,
          );
    }

    final isExplicitJustAnime = !useExt && (nativeKey == 'justanime');
    if (isExplicitJustAnime &&
        mediaId != null &&
        int.tryParse(mediaId) != null) {
      try {
        final registry = _ref.read(animeSourceRegistryProvider);
        final justProvider = registry.get('justanime');
        if (justProvider is JustAnimeProvider) {
          final exists = await justProvider.probeAnimeExists(mediaId);
          if (exists) {
            AppLogger.success(
              'JustAnime direct AniList ID match verified for ID: $mediaId',
            );
            return BaseAnimeModel(
              id: mediaId,
              anilistId: int.tryParse(mediaId),
              name: title.english ?? title.romaji ?? title.userPreferred,
            );
          }
        }
      } catch (e) {
        AppLogger.w('JustAnime direct AniList ID probe failed: $e');
      }
    }

    for (final title in titles) {
      try {
        final results = await search(title, isAdult: isAdult);

        if (results.isEmpty) continue;

        final isHindiExt = isHindiExtensionSelected();

        // 1. Direct AniList / MAL ID Match (e.g. JustAnime where ID == AniList ID)
        if (mediaId != null && mediaId.isNotEmpty) {
          final idMatch = results.firstWhereOrNull(
            (r) => r.id == mediaId || r.anilistId?.toString() == mediaId,
          );
          if (idMatch != null) {
            AppLogger.d(
              'Direct AniList ID match found: ${idMatch.name} (id: $mediaId)',
            );
            return idMatch;
          }
        }
        if (malId != null && malId.isNotEmpty) {
          final malMatch = results.firstWhereOrNull((r) => r.id == malId);
          if (malMatch != null) {
            AppLogger.d(
              'Direct MAL ID match found: ${malMatch.name} (malId: $malId)',
            );
            return malMatch;
          }
        }

        final matches = getBestMatches<BaseAnimeModel>(
          results: results,
          title: title,
          nameSelector: (r) => r.name,
          idSelector: (r) => r.id,
          guardTitle: guardByTitle[title.toLowerCase()],
        );

        if (matches.isNotEmpty) {
          final topMatch = matches.first;
          if (topMatch.similarity >= 0.75) {
            AppLogger.d(
              'High-confidence match found: ${topMatch.result.name} (via "$title")',
            );
            _saveMatchPreference(mediaId, topMatch.result);
            return topMatch.result;
          }
          if (topMatch.similarity > bestSimilarity) {
            bestSimilarity = topMatch.similarity;
            bestCandidate = topMatch.result;
          }

          // A few Hindi extensions return a title with a localized suffix or
          // a season label that scores below the normal confidence threshold.
          // Validate a small number of plausible candidates through the
          // selected extension before declaring that a manual match is needed.
          // This remains source-authoritative and never falls back to a native
          // provider.
          // Hindi catalogues frequently shorten the title to a franchise
          // name (or transliterate it), so the first result can score below
          // the normal candidate gate even though its detail page is valid.
          // Let the selected extension prove the match by returning episodes;
          // this is safer than accepting an unverified low-score result and
          // fixes the “Needs selection” dead-end for Hindi sources.
          if (useExt && isHindiExt && topMatch.similarity >= 0.05) {
            final sourceNotifier = _ref.read(sourceProvider.notifier);
            for (final candidate in matches.take(5)) {
              if (candidate.similarity < 0.05 ||
                  candidate.result.id?.trim().isEmpty != false) {
                continue;
              }
              try {
                final detail = await sourceNotifier
                    .getDetails(
                      DMedia(
                        title: candidate.result.name,
                        url: candidate.result.id,
                        cover: candidate.result.poster,
                      ),
                    )
                    .timeout(const Duration(seconds: 8));
                if (detail?.episodes?.isNotEmpty == true) {
                  AppLogger.d(
                    'Validated extension match: ${candidate.result.name} '
                    '(via "$title")',
                  );
                  _saveMatchPreference(mediaId, candidate.result);
                  return candidate.result;
                }
              } catch (error) {
                AppLogger.d(
                  'Extension candidate validation failed for '
                  '${candidate.result.name}: $error',
                );
              }
            }
          }
        }
      } catch (e) {
        AppLogger.e('Error searching for title: $title', e);
        // Continue to next title
      }
    }

    // Hindi extension catalogues often expose a perfectly valid title with a
    // localized suffix (or only the season label), which scores below the
    // stricter native-provider threshold.  The season mismatch guards in
    // matcher.dart still reject an explicitly different season, so this is a
    // safe source-local fallback and prevents the common "Needs selection"
    // dead end when the extension detail endpoint is temporarily slow.
    final extensionThreshold = isHindiExtensionSelected() ? 0.28 : 0.40;
    if (bestCandidate != null && bestSimilarity >= extensionThreshold) {
      AppLogger.d(
        'Using closest match: ${bestCandidate.name} (similarity: ${bestSimilarity.toStringAsFixed(2)})',
      );
      _saveMatchPreference(mediaId, bestCandidate);
      return bestCandidate;
    }

    if (bestCandidate != null &&
        isHindiExtensionSelected() &&
        mediaId != null &&
        mediaId.isNotEmpty) {
      _hindiAvailabilityCache[mediaId] = true;
    }

    // Keep the source the user selected. A failed Hindi lookup must not
    // silently route back to JustAnime (especially while it is offline). The
    // failed result is deliberately not cached because extension indexes and
    // network state can recover during the same session.

    return null;
  }

  void _saveMatchPreference(String? mediaId, BaseAnimeModel anime) {
    if (mediaId == null || mediaId.isEmpty) return;
    try {
      final repo = _ref.read(sourcePreferenceRepositoryProvider);
      final useExtensions = _ref.read(experimentalProvider).useExtensions;
      final nativeKey = _ref.read(selectedProviderKeyProvider);
      final isNative =
          nativeKey != null &&
          _ref.read(animeSourceRegistryProvider).has(nativeKey);

      if (useExtensions && !isNative) {
        final activeSource = _ref.read(sourceProvider).activeAnimeSource;
        if (activeSource != null) {
          final selection = IsarSourcePreference(
            animeId: mediaId,
            sourceId: activeSource.id?.toString(),
            sourceType: 'mangayomi',
            matchedAnimeId: anime.id,
            matchedAnimeTitle: anime.name,
          );
          repo.saveSourcePreference(mediaId, anime.poster ?? '', selection);
        }
      } else {
        final currentKey = _ref.read(selectedProviderKeyProvider) ?? 'hianime';
        final selection = IsarSourcePreference(
          animeId: mediaId,
          sourceId: currentKey,
          sourceType: 'legacy',
          matchedAnimeId: anime.id,
          matchedAnimeTitle: anime.name,
        );
        repo.saveSourcePreference(mediaId, anime.poster ?? '', selection);
      }
    } catch (e) {
      AppLogger.w('Failed to auto-persist match preference: $e');
    }
  }

  /// Searches for anime using the configured source (Mangayomi or Legacy).
  Future<List<BaseAnimeModel>> search(
    String query, {
    bool isAdult = false,
  }) async {
    final useExtensions = _ref.read(experimentalProvider).useExtensions;
    final activeSource = _ref.read(sourceProvider).activeAnimeSource;
    final nativeKey = _ref.read(selectedProviderKeyProvider)?.toLowerCase();

    if (useExtensions && activeSource != null) {
      try {
        final res = await _ref.read(sourceProvider.notifier).search(query);

        return res.list
            .where((r) => r.title != null && r.url != null)
            .map(
              (r) => BaseAnimeModel(id: r.url, name: r.title, poster: r.cover),
            )
            .toList();
      } catch (e) {
        AppLogger.w('Extension search for "$query" failed: $e');
      }
      // An explicitly selected extension is authoritative. Falling through to
      // a native provider here produces a native match id that the extension
      // cannot resolve, which was especially visible with Hindi sources.
      return const [];
    }

    final registry = _ref.read(animeSourceRegistryProvider);
    final currentKey = nativeKey ?? 'hianime';
    final candidate = registry.get(currentKey);
    if (candidate != null) {
      try {
        final res = await candidate
            .getSearch(query, null, 1)
            .timeout(const Duration(seconds: 20));
        final results =
            res.results
                .where((item) => item.id != null && item.name != null)
                .map(
                  (item) => BaseAnimeModel(
                    id: item.id,
                    anilistId: item.anilistId,
                    name: item.name,
                    jname: item.jname,
                    type: item.type,
                    poster: item.poster,
                    releaseDate: item.releaseDate,
                    number: item.number,
                  ),
                )
                .toList();
        if (results.isNotEmpty) return results;
      } catch (error) {
        AppLogger.d('Search failed on $currentKey: $error');
      }
    }
    return [];
  }

  /// Attempts to restore a previously selected source for the given [animeId].
  ///
  /// Checks if smart source is enabled and if a saved selection exists.
  /// resteres the source (legacy or extension) and returns the matched anime.
  /// Returns null if restoration fails or is disabled.
  Future<BaseAnimeModel?> restoreSource(
    String animeId, {
    bool showSnackbar = false,
    bool verify = true,
    List<String?> expectedTitles = const [],
  }) async {
    final repo = _ref.read(sourcePreferenceRepositoryProvider);
    final savedBefore = repo.getSourcePreference(animeId);
    final restored = await _restoreSourceUnchecked(
      animeId,
      showSnackbar: showSnackbar,
      verify: verify,
    );
    if (restored == null || savedBefore == null) return restored;

    // Matches saved by older versions could point at the wrong season or
    // cour (a bare franchise title used to win over the "Part 2" entry), so
    // every later visit replayed the old episodes. The saved source (provider
    // or extension) is kept - it was applied above - but the matched entry is
    // dropped and re-resolved by the corrected matcher.
    if (_isStaleSavedMatch(animeId, savedBefore, expectedTitles, repo)) {
      AppLogger.w(
        'Auto-Restore: Discarding unverified saved match '
        '"${savedBefore.matchedAnimeTitle}" for a season/part title',
      );
      try {
        await repo.clearSourcePreference(animeId);
      } catch (_) {}
      return null;
    }
    return restored;
  }

  bool _isStaleSavedMatch(
    String animeId,
    IsarSourcePreference saved,
    List<String?> expectedTitles,
    SourcePreferenceRepository repo,
  ) {
    final expected =
        expectedTitles
            .whereType<String>()
            .map((title) => title.trim())
            .where((title) => title.isNotEmpty)
            .toList();
    // Only titles that name a season or part can be mis-matched this way.
    if (expected.isEmpty || !expected.any(titleHasSeasonMarker)) return false;
    // Anything saved after this fix (automatic or manual) is trusted.
    if (repo.isTrustedSourceMatch(animeId)) return false;

    final savedTitle = saved.matchedAnimeTitle?.trim() ?? '';
    final lowerSaved = savedTitle.toLowerCase();
    // Playback used to overwrite the saved title with the AniList title, so
    // such a record says nothing about which source entry it points to.
    final uninformative =
        lowerSaved.isEmpty ||
        lowerSaved == 'none' ||
        lowerSaved == 'unknown' ||
        expected.any((title) => title.toLowerCase() == lowerSaved);
    if (uninformative) return true;
    return expected.any(
      (title) => !titlesAreSeasonCompatible(title, savedTitle),
    );
  }

  Future<BaseAnimeModel?> _restoreSourceUnchecked(
    String animeId, {
    bool showSnackbar = false,
    bool verify = true,
  }) async {
    try {
      final repo = _ref.read(sourcePreferenceRepositoryProvider);
      final settings = _ref.read(contentSettingsProvider);

      // Smart Source Persistence Check
      AppLogger.d('Auto-Restore: Check enabled=${settings.smartSourceEnabled}');
      if (!settings.smartSourceEnabled) return null;

      final selection = repo.getSourcePreference(animeId);
      AppLogger.d('Auto-Restore: Selection found=${selection != null}');

      if (selection == null) {
        _ref
            .read(selectedProviderKeyProvider.notifier)
            .select(EpisodeSourceRouting.defaultNativeSourceKey);
        _ref.read(experimentalProvider.notifier).toggleExtensions(false);
        return null;
      }

      if (selection.sourceType == 'legacy') {
        final targetSourceKey =
            selection.sourceId ?? EpisodeSourceRouting.defaultNativeSourceKey;
        final registry = _ref.read(animeSourceRegistryProvider);
        final provider = registry.get(targetSourceKey);
        final matchedId = selection.matchedAnimeId ?? animeId;
        if (provider != null && matchedId.isNotEmpty) {
          // Apply the saved source before network validation. If its saved
          // match is stale, the following rematch still runs on the correct
          // per-title provider instead of inheriting the previous anime's.
          _ref
              .read(selectedProviderKeyProvider.notifier)
              .select(targetSourceKey);
          _ref.read(experimentalProvider.notifier).toggleExtensions(false);
          if (!verify) {
            return BaseAnimeModel(
              id: matchedId,
              name: selection.matchedAnimeTitle,
            );
          }
          try {
            if (provider is JustAnimeProvider) {
              final exists = await provider
                  .probeAnimeExists(matchedId)
                  .timeout(const Duration(seconds: 6), onTimeout: () => true);
              if (exists) {
                AppLogger.d(
                  'Auto-Restore: Fast verified JustAnime for ID $matchedId',
                );
                return BaseAnimeModel(
                  id: matchedId,
                  name: selection.matchedAnimeTitle,
                  anilistId: int.tryParse(matchedId),
                );
              }
            }
            final episodes = await provider
                .getEpisodes(matchedId)
                .timeout(const Duration(seconds: 20));
            if (episodes.episodes?.isNotEmpty == true) {
              AppLogger.d(
                'Auto-Restore: Success with ${provider.providerName}',
              );
              return BaseAnimeModel(
                id: matchedId,
                name: selection.matchedAnimeTitle,
              );
            }
            AppLogger.w('Auto-Restore: Saved match has no episodes');
          } catch (error) {
            AppLogger.w('Auto-Restore: Saved match is stale: $error');
          }
        } else {
          AppLogger.w('Auto-Restore: Legacy provider not found');
          _ref
              .read(selectedProviderKeyProvider.notifier)
              .select(EpisodeSourceRouting.defaultNativeSourceKey);
          _ref.read(experimentalProvider.notifier).toggleExtensions(false);
        }
      } else if (['mangayomi', 'aniyomi'].contains(selection.sourceType)) {
        final targetSourceId = selection.sourceId;
        final bridge = _ref.read(sourceProvider);
        final matchingSource = bridge.installedAnimeExtensions.firstWhereOrNull(
          (s) => s.id?.toString() == targetSourceId,
        );
        if (matchingSource != null) {
          _ref.read(selectedProviderKeyProvider.notifier).clear();
          _ref.read(sourceProvider.notifier).setActiveSource(matchingSource);
          _ref.read(experimentalProvider.notifier).toggleExtensions(true);
        } else {
          _ref
              .read(selectedProviderKeyProvider.notifier)
              .select(EpisodeSourceRouting.defaultNativeSourceKey);
          _ref.read(experimentalProvider.notifier).toggleExtensions(false);
          return null;
        }

        // Don't restore if title was "None" or empty or invalid
        if (selection.matchedAnimeTitle == null ||
            selection.matchedAnimeTitle!.trim().isEmpty ||
            selection.matchedAnimeTitle!.toLowerCase() == 'none' ||
            selection.matchedAnimeId == null ||
            selection.matchedAnimeId!.trim().isEmpty) {
          return null;
        }

        AppLogger.d(
          'Auto-Restore: Restoring extension source ${selection.sourceId}',
        );
        final sourceNotifier = _ref.read(sourceProvider.notifier);
        final source = _ref
            .read(sourceProvider)
            .installedAnimeExtensions
            .firstWhereOrNull((s) => s.id.toString() == selection.sourceId);

        if (source != null) {
          sourceNotifier.setActiveSource(source);
          AppLogger.d('Auto-Restore: Success');
          return BaseAnimeModel(
            id: selection.matchedAnimeId,
            name: selection.matchedAnimeTitle,
          );
        } else {
          AppLogger.w('Auto-Restore: Extension source not found');
        }
      }
    } catch (e, st) {
      AppLogger.e('Failed to auto-restore source selection', e, st);
    }
    return null;
  }
}
