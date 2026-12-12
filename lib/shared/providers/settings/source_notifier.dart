import 'dart:async';
import 'dart:io';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:get/instance_manager.dart';
import 'package:get/utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:ani_dash/core/models/anime/server_model.dart';
import 'package:ani_dash/core/repositories/source_repository.dart';
import 'package:ani_dash/core/utils/app_logger.dart';
import 'package:ani_dash/core/models/settings/source_model.dart';
import 'package:ani_dash/main.dart';
import 'package:ani_dash/shared/providers/anime_source_provider.dart';
import 'package:ani_dash/core/services/notification_service.dart';

part 'source_notifier.g.dart';

@Riverpod(keepAlive: true)
class SourceNotifier extends _$SourceNotifier {
  final SourceRepository _repo = SourceRepository();

  @override
  SourceState build() {
    ref.onDispose(() {
      _managerSubscription?.cancel();
      for (final sub in _extensionSubscriptions) {
        sub.cancel();
      }
    });
    return const SourceState(isLoading: true);
  }

  StreamSubscription? _managerSubscription;
  final List<StreamSubscription> _extensionSubscriptions = [];
  Future<void>? _installedAnimeRefresh;

  Future<void> initialize() async {
    try {
      final extensionManager = Get.find<ExtensionManager>();
      // Listen for manager changes (e.g., swapping between Aniyomi/Mangayomi)
      _managerSubscription?.cancel();
      _managerSubscription = extensionManager.currentManagerRx.listen(
        _onManagerChanged,
      );

      // Perform initial setup with the current manager
      await _onManagerChanged(extensionManager.currentManager);
    } catch (e, st) {
      AppLogger.e('Error initializing extensions: $e\n$st');
      state = state.copyWith(isLoading: false);
    }
  }

  List<Extension> _getAllManagers() {
    final List<Extension> managers = [];
    try {
      final m = ExtensionType.mangayomi.getManager();
      managers.add(m);
    } catch (e) {
      AppLogger.w('Failed to get Mangayomi manager: $e');
    }
    if (Platform.isAndroid) {
      try {
        final a = ExtensionType.aniyomi.getManager();
        if (!managers.contains(a)) {
          managers.add(a);
        }
      } catch (e) {
        AppLogger.w('Failed to get Aniyomi manager: $e');
      }
    }
    return managers;
  }

  Future<void> _onManagerChanged(Extension manager) async {
    // Clear old extension subscriptions
    for (final sub in _extensionSubscriptions) {
      sub.cancel();
    }
    _extensionSubscriptions.clear();

    final allManagers = _getAllManagers();

    // Subscribe to installed extension changes from ALL managers (Mangayomi + Aniyomi)
    for (final m in allManagers) {
      _extensionSubscriptions.addAll([
        m.installedAnimeExtensions.listen(
          (_) => _syncCombinedExtensions(ItemType.anime),
        ),
        m.installedMangaExtensions.listen(
          (_) => _syncCombinedExtensions(ItemType.manga),
        ),
        m.installedNovelExtensions.listen(
          (_) => _syncCombinedExtensions(ItemType.novel),
        ),
      ]);
    }

    // Fetch initial repo/store data
    await Future.wait([
      fetchSources(ItemType.anime),
      fetchSources(ItemType.manga),
    ]);

    // Initial fetch of installed extensions across ALL managers
    for (final type in [ItemType.anime, ItemType.manga]) {
      final Set<String> seen = {};
      final List<Source> extensions = [];

      for (final m in allManagers) {
        try {
          List<Source> list = [];
          switch (type) {
            case ItemType.anime:
              list = await m.getInstalledAnimeExtensions();
              break;
            case ItemType.manga:
              list = await m.getInstalledMangaExtensions();
              break;
            case ItemType.novel:
              list = await m.getInstalledNovelExtensions();
              break;
          }
          for (final s in list) {
            final key = s.id ?? s.name ?? '';
            if (key.isNotEmpty && seen.add(key)) {
              extensions.add(s);
            }
          }
        } catch (e) {
          AppLogger.w(
            'Failed to fetch installed extensions for $type from $m: $e',
          );
        }
      }

      _updateExtensions(type, extensions);
    }

    // Installed lists are loaded above, so run the update comparison again
    // after the initial merge.  This covers managers that populate their
    // installed Rx values lazily after the repository catalog is fetched.
    await Future.wait([
      _notifyAvailableUpdates(manager, ItemType.anime),
      _notifyAvailableUpdates(manager, ItemType.manga),
    ]);

    state = state.copyWith(
      activeAnimeRepo: _repo.getActiveAnimeRepo(),
      activeMangaRepo: _repo.getActiveMangaRepo(),
      activeNovelRepo: _repo.getActiveNovelRepo(),
      isLoading: false,
    );

    _restoreActiveSources();
  }

  void _syncCombinedExtensions(ItemType type) {
    final allManagers = _getAllManagers();
    final Set<String> seen = {};
    final List<Source> combined = [];

    for (final m in allManagers) {
      List<Source> list = [];
      switch (type) {
        case ItemType.anime:
          list = m.installedAnimeExtensions.value;
          break;
        case ItemType.manga:
          list = m.installedMangaExtensions.value;
          break;
        case ItemType.novel:
          list = m.installedNovelExtensions.value;
          break;
      }
      for (final s in list) {
        final key = s.id ?? s.name ?? '';
        if (key.isNotEmpty && seen.add(key)) {
          combined.add(s);
        }
      }
    }

    if (combined.isNotEmpty) {
      _updateExtensions(type, combined);
    }
  }

  bool _isAdultSource(Source s) {
    final name = (s.name ?? '').toLowerCase();
    final id = (s.id ?? '').toLowerCase();
    return s.isNsfw == true ||
        name.contains('hanime') ||
        name.contains('hentai') ||
        name.contains('18+') ||
        name.contains('adult') ||
        id.contains('hanime') ||
        id.contains('hentai');
  }

  void _updateExtensions(ItemType type, List<Source> extensions) {
    switch (type) {
      case ItemType.anime:
        final merged = <String, Source>{};
        for (final s in extensions) {
          final key = s.id ?? s.name ?? '';
          if (key.isNotEmpty) merged[key] = s;
        }
        final normal = merged.values.where((s) => !_isAdultSource(s)).toList();
        final adult = merged.values.where((s) => _isAdultSource(s)).toList();
        state = state.copyWith(
          installedAnimeExtensions: normal,
          installedAdultAnimeExtensions: adult,
        );
        break;
      case ItemType.manga:
        final merged = <String, Source>{};
        for (final s in extensions) {
          final key = s.id ?? s.name ?? '';
          if (key.isNotEmpty) merged[key] = s;
        }
        final normal = merged.values.where((s) => !_isAdultSource(s)).toList();
        final adult = merged.values.where((s) => _isAdultSource(s)).toList();
        state = state.copyWith(
          installedMangaExtensions: normal,
          installedAdultMangaExtensions: adult,
        );
        break;
      case ItemType.novel:
        state = state.copyWith(installedNovelExtensions: extensions);
        break;
    }
    _restoreActiveSources();
  }

  void _restoreActiveSources() {
    final savedAnimeId = _repo.getActiveAnimeSourceId();
    final isExplicitExtension =
        sharedPrefs.getString('selected_playback_source_kind') == 'extension';
    final activeAnime =
        (savedAnimeId != null || isExplicitExtension)
            ? (state.installedAnimeExtensions.firstWhereOrNull(
                  (s) =>
                      (s.id == savedAnimeId || s.name == savedAnimeId) &&
                      !_isAdultSource(s),
                ) ??
                state.installedAnimeExtensions.firstWhereOrNull(
                  (s) => (s.name ?? '').toLowerCase().contains('justanime'),
                ) ??
                (isExplicitExtension
                    ? state.installedAnimeExtensions.firstOrNull
                    : null))
            : null;

    final activeAdult = state.installedAdultAnimeExtensions.firstOrNull;

    state = state.copyWith(
      activeAnimeSource: activeAnime,
      activeAdultAnimeSource: activeAdult,
      activeMangaSource:
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.id == _repo.getActiveMangaSourceId() && !_isAdultSource(s),
          ) ??
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.name?.toLowerCase().contains('mangasee') == true,
          ) ??
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.name?.toLowerCase().contains('mangakakalot') == true,
          ) ??
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.name?.toLowerCase().contains('mangabat') == true,
          ) ??
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.name?.toLowerCase().contains('manganato') == true,
          ) ??
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.name?.toLowerCase().contains('asura') == true,
          ) ??
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.name?.toLowerCase().contains('comick') == true,
          ) ??
          state.installedMangaExtensions.firstWhereOrNull(
            (s) => s.name?.toLowerCase().contains('mangadex') == true,
          ) ??
          state.installedMangaExtensions.firstOrNull,
      activeNovelSource:
          state.installedNovelExtensions.firstWhereOrNull(
            (s) => s.id == _repo.getActiveNovelSourceId(),
          ) ??
          state.installedNovelExtensions.firstOrNull,
    );
  }

  void setActiveSource(Source source) {
    if (_isAdultSource(source)) {
      if (source.itemType == ItemType.anime) {
        state = state.copyWith(activeAdultAnimeSource: source);
      }
      return;
    }

    final isAnime =
        source.itemType == ItemType.anime ||
        state.installedAnimeExtensions.any(
          (s) => s.id == source.id || s.name == source.name,
        );
    if (isAnime) {
      ref.read(selectedProviderKeyProvider.notifier).clear();
      state = state.copyWith(
        activeAnimeSource: source,
        lastUpdatedSourceType: 'ANIME',
      );
      if (source.id != null) {
        _repo.saveActiveAnimeSourceId(source.id!);
      }
      return;
    }

    switch (source.itemType) {
      case ItemType.anime:
        ref.read(selectedProviderKeyProvider.notifier).clear();
        state = state.copyWith(
          activeAnimeSource: source,
          lastUpdatedSourceType: 'ANIME',
        );
        _repo.saveActiveAnimeSourceId(source.id!);
        break;
      case ItemType.manga:
        state = state.copyWith(
          activeMangaSource: source,
          lastUpdatedSourceType: 'MANGA',
        );
        _repo.saveActiveMangaSourceId(source.id!);
        break;
      case ItemType.novel:
        state = state.copyWith(
          activeNovelSource: source,
          lastUpdatedSourceType: 'NOVEL',
        );
        _repo.saveActiveNovelSourceId(source.id!);
        break;
      case null:
        break;
    }
  }

  void setActiveRepo(String repoUrl, ItemType mediaType) {
    switch (mediaType) {
      case ItemType.anime:
        state = state.copyWith(activeAnimeRepo: repoUrl);
        _repo.saveActiveAnimeRepo(repoUrl);
        break;
      case ItemType.manga:
        state = state.copyWith(activeMangaRepo: repoUrl);
        _repo.saveActiveMangaRepo(repoUrl);
        break;
      case ItemType.novel:
        state = state.copyWith(activeNovelRepo: repoUrl);
        _repo.saveActiveNovelRepo(repoUrl);
        break;
    }
  }

  Future<void> fetchSources(ItemType mediaType) async {
    final extensionManager = Get.find<ExtensionManager>();
    // Loading available repositories must not change the user's selected
    // AniYomi/MangaYomi engine as a side effect.
    final manager = extensionManager.currentManager;
    final isAniyomi =
        ExtensionType.fromManager(manager) == ExtensionType.aniyomi;
    if (mediaType == ItemType.anime) {
      final savedList = sharedPrefs.getStringList('saved_anime_repos') ?? [];
      final repos =
          <String>{
            if (!isAniyomi) ...[
              'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/anime_index.json',
              'https://raw.githubusercontent.com/m2k3a/mangayomi-extensions/main/anime_index.json',
            ] else ...[
              'https://raw.githubusercontent.com/msrofficial/anime-repo/repo/index.min.json',
              'https://kohiden.xyz/Kohi-den/extensions/raw/branch/main/index.min.json',
            ],
            ...savedList.where(
              (url) =>
                  isAniyomi
                      ? url.contains('index.min.json')
                      : !url.contains('index.min.json'),
            ),
          }.toList();
      await manager.fetchAvailableAnimeExtensions(repos);
      await _notifyAvailableUpdates(manager, ItemType.anime);
    } else if (mediaType == ItemType.manga) {
      final repos =
          <String>{
            if (!isAniyomi)
              'https://raw.githubusercontent.com/kodjodevf/mangayomi-extensions/main/index.json'
            else
              'https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json',
            ...?sharedPrefs
                .getStringList('saved_manga_repos')
                ?.where(
                  (url) =>
                      isAniyomi
                          ? url.contains('index.min.json')
                          : !url.contains('index.min.json'),
                ),
          }.toList();
      await manager.fetchAvailableMangaExtensions(repos);
      await _notifyAvailableUpdates(manager, ItemType.manga);
    } else {
      if (state.activeNovelRepo.isEmpty) return;
      await manager.fetchAvailableNovelExtensions([state.activeNovelRepo]);
    }
  }

  /// Returns the selected extension even when the bridge is still restoring
  /// its installed list. Details screens can be opened immediately after a
  /// cold start, so relying only on the first synchronous state snapshot made
  /// Hindi sources look empty and routed the lookup to a native provider.
  Future<void> _ensureInstalledAnimeSources() async {
    final savedId = _repo.getActiveAnimeSourceId();
    final needsExplicitExtension =
        sharedPrefs.getString('selected_playback_source_kind') == 'extension';
    final hasSavedSource =
        savedId == null ||
        state.installedAnimeExtensions.any(
          (source) => source.id == savedId || source.name == savedId,
        );
    if ((!needsExplicitExtension &&
            state.installedAnimeExtensions.isNotEmpty) ||
        (needsExplicitExtension && hasSavedSource)) {
      return;
    }
    final running = _installedAnimeRefresh;
    if (running != null) {
      await running;
      return;
    }
    final refresh = () async {
      final combined = <Source>[];
      final seen = <String>{};
      for (final manager in _getAllManagers()) {
        try {
          final installed = await manager.getInstalledAnimeExtensions();
          for (final source in installed) {
            final key = (source.id ?? source.name ?? '').trim();
            if (key.isNotEmpty && seen.add(key)) combined.add(source);
          }
        } catch (error) {
          AppLogger.w('Unable to refresh installed anime sources: $error');
        }
      }
      if (combined.isNotEmpty) _updateExtensions(ItemType.anime, combined);
    }();
    _installedAnimeRefresh = refresh;
    try {
      await refresh;
    } finally {
      _installedAnimeRefresh = null;
    }
  }

  Source? _resolveActiveAnimeSource() {
    final active = state.activeAnimeSource;
    if (active != null) return active;

    final savedId = _repo.getActiveAnimeSourceId();
    final installed = state.installedAnimeExtensions;
    final restored =
        savedId == null
            ? null
            : installed.firstWhereOrNull(
              (source) => source.id == savedId || source.name == savedId,
            );
    final explicitExtension =
        sharedPrefs.getString('selected_playback_source_kind') == 'extension';
    final fallback =
        restored ?? (explicitExtension ? installed.firstOrNull : null);
    if (fallback != null) {
      setActiveSource(fallback);
      return fallback;
    }
    return null;
  }

  Future<void> _notifyAvailableUpdates(Extension manager, ItemType type) async {
    final installed = manager.getInstalledRx(type).value;
    final available = manager.getAvailableRx(type).value;
    if (installed.isEmpty || available.isEmpty) return;
    final byId = <String, Source>{
      for (final source in available)
        if ((source.id ?? '').isNotEmpty) source.id!: source,
    };
    final engine = ExtensionType.fromManager(manager).name;
    for (final source in installed) {
      final id = source.id ?? '';
      if (id.isEmpty) continue;
      final candidate = byId[id];
      final installedVersion = source.version;
      final availableVersion = candidate?.version;
      if (candidate == null ||
          installedVersion == null ||
          availableVersion == null ||
          manager.compareVersions(installedVersion, availableVersion) >= 0) {
        continue;
      }
      final key = 'extension_update_notified:$engine:$type:$id';
      if (sharedPrefs.getString(key) == availableVersion) continue;
      await sharedPrefs.setString(key, availableVersion);
      await NotificationService().showExtensionUpdateNotification(
        sourceName: source.name ?? 'Source',
        sourceId: id,
        language: source.lang,
        engine: engine,
        version: availableVersion,
      );
    }
  }

  Future<Pages> search(
    String query, {
    int page = 1,
    List filters = const [],
  }) async {
    try {
      await _ensureInstalledAnimeSources();
      final active = _resolveActiveAnimeSource();
      if (active == null) {
        AppLogger.w('Search: No installed anime extensions available');
        return Pages(list: []);
      }
      AppLogger.d(
        'Search: Using source "${active.name}" (id: ${active.id}, itemType: ${active.itemType}) for query "$query"',
      );
      // Extension catalogues are not consistent about title formatting.  In
      // particular, Hindi catalogues commonly index the short franchise name
      // ("Re Zero") while AniList supplies a long localized/cour title
      // ("Re:ZERO -Starting Life in Another World- Season 4").  Trying only
      // the latter made every Hindi source report an empty result and forced
      // the details screen into "Needs selection".  Keep the user's query
      // first, then use conservative, deterministic variants only when the
      // provider returned no results.
      final queries = _animeSearchQueryVariants(query);
      Object? lastError;
      for (final candidateQuery in queries) {
        for (var attempt = 1; attempt <= 2; attempt++) {
          try {
            final result = await active.methods
                .search(candidateQuery, page, filters)
                .timeout(const Duration(seconds: 20));
            AppLogger.d(
              'Search: Got ${result.list.length} results for "$candidateQuery" '
              '(attempt $attempt)',
            );
            if (result.list.isNotEmpty) return result;
          } catch (error) {
            lastError = error;
            if (attempt == 2) {
              AppLogger.w(
                'Search attempt $attempt failed for ${active.name} '
                'with "$candidateQuery": $error',
              );
            }
          }
          if (attempt == 1) {
            await Future<void>.delayed(const Duration(milliseconds: 350));
          }
        }
      }
      if (lastError != null) throw lastError;
      return Pages(list: []);
    } catch (err, st) {
      AppLogger.e(
        'Search failed for query "$query" with source "${state.activeAnimeSource?.name}" (id: ${state.activeAnimeSource?.id})',
        err,
        st,
      );
      return Pages(list: []);
    }
  }

  /// Returns the small set of title forms used by extension catalogues.
  ///
  /// This intentionally stays local to anime extension search.  We do not
  /// rewrite the title shown in the UI or change the selected source; the
  /// variants only make lookup tolerant of punctuation, localized subtitles,
  /// and season/cour suffixes used by Hindi repositories.
  List<String> _animeSearchQueryVariants(String query) {
    final original = query.trim();
    if (original.isEmpty) return const [];

    final variants = <String>[];
    final seen = <String>{};
    void add(String value) {
      final cleaned = value.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.length >= 2 && seen.add(cleaned.toLowerCase())) {
        variants.add(cleaned);
      }
    }

    add(original);

    // Search engines in several Hindi extensions treat punctuation as a
    // literal character.  Keep the words but remove punctuation/separators.
    final punctuationFree = original
        .replaceAll(RegExp(r'[:;|/\\_]+'), ' ')
        .replaceAll(RegExp(r'\s*[–—-]\s*'), ' ')
        .replaceAll(RegExp(r'[()[\]{}]'), ' ');
    add(punctuationFree);

    // Hindi catalogues often index only the franchise before an AniList
    // subtitle. Keep this conservative prefix as an additional manual-search
    // query without changing the title shown in the UI.
    final dashPrefix = punctuationFree.split(
      RegExp(r'\s*[\u2013\u2014-]\s*'),
    ).first;
    add(dashPrefix);

    // A number of Hindi indexes keep only the franchise portion of a title
    // (for example, "Mushoku Tensei" instead of its full subtitle). Query the
    // first meaningful words as a last, deterministic fallback. The original
    // and full punctuation-free forms remain first, so this cannot replace a
    // more precise result when one exists.
    final meaningfulWords = punctuationFree
        .split(RegExp(r'\s+'))
        .where((word) {
          final lower = word.toLowerCase();
          return lower.length >= 2 &&
              !const {
                'the',
                'and',
                'of',
                'in',
                'a',
                'an',
                'season',
                'series',
                'part',
                'cour',
                'dub',
                'hindi',
              }.contains(lower);
        })
        .toList(growable: false);
    if (meaningfulWords.length > 3) {
      add(meaningfulWords.take(3).join(' '));
      add(meaningfulWords.take(2).join(' '));
    }

    // A long AniList subtitle is often absent from the extension catalogue.
    // Strip only a trailing season/cour/part label; never strip words from
    // the middle of the franchise title.
    final base = punctuationFree
        .replaceFirst(
          RegExp(
            r'\b(?:season|series|part|cour|stage)\s*\d+(?:\s*part\s*\d+)?\s*$',
            caseSensitive: false,
          ),
          '',
        )
        .replaceFirst(
          RegExp(
            r'\b\d+(?:st|nd|rd|th)?\s+(?:season|series|part|cour|stage)\s*$',
            caseSensitive: false,
          ),
          '',
        );
    add(base);

    // Parenthesized medium labels (TV, 2026, etc.) are not part of most
    // extension titles and can prevent a search hit.
    add(base.replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' '));

    return variants;
  }

  Future<DMedia?> getDetails(DMedia media) async {
    try {
      await _ensureInstalledAnimeSources();
      final active = _resolveActiveAnimeSource();
      if (active == null) return null;
      DMedia? last;
      for (var attempt = 1; attempt <= 2; attempt++) {
        try {
          last = await active.methods
              .getDetail(media)
              .timeout(const Duration(seconds: 30));
          if (last.episodes?.isNotEmpty == true || attempt == 2) return last;
        } catch (error) {
          if (attempt == 2) rethrow;
          AppLogger.w(
            'Details attempt $attempt failed for ${active.name}: $error',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      return last;
    } catch (err) {
      AppLogger.e(err);
      return null;
    }
  }

  Future<List<Video?>> getSources(DEpisode episode) async {
    try {
      await _ensureInstalledAnimeSources();
      final active = _resolveActiveAnimeSource();
      if (active == null) return [];
      for (var attempt = 1; attempt <= 2; attempt++) {
        try {
          final sources = await active.methods
              .getVideoList(episode)
              .timeout(const Duration(seconds: 35));
          if (sources.isNotEmpty || attempt == 2) return sources;
        } catch (error) {
          if (attempt == 2) rethrow;
          AppLogger.w(
            'Video source attempt $attempt failed for ${active.name}: $error',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      return [];
    } catch (err) {
      AppLogger.e(err);
      return [];
    }
  }

  Future<List<ServerData?>> getServers(
    String animeId,
    String episodeId,
    String episodeNumber,
  ) async {
    return [];
    //   try {
    //     if (state.activeAnimeSource == null) return [];
    //     final anilist = ref.read(anilistServiceProvider);
    //     final service = _getService(anilist);
    //     return state.activeAnimeSource!.isForAniDash ?? false
    //         ? await service.getSupportedServers(animeId, episodeId, episodeNumber)
    //         : [] as List<ServerData?>;
    //   } catch (err) {
    //     AppLogger.e(err);
    //     return [];
    //   }
    // }
  }
}
