// ignore_for_file: constant_identifier_names

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:collection/collection.dart';
import 'package:ani_dash/features/downloads/model/download_item.dart';
import 'package:ani_dash/features/downloads/model/download_status.dart';
import 'package:ani_dash/core/utils/video_quality_label.dart';
import 'package:ani_dash/features/downloads/view_model/downloads_notifier.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart'
    hide Source;
import 'package:flutter/material.dart';
import 'package:ani_dash/router/router_config.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ani_dash/core/models/anime/episode_model.dart';
import 'package:ani_dash/core/models/anime/server_model.dart';
import 'package:ani_dash/core/models/anime/source_model.dart';
import 'package:ani_dash/features/watch/view_model/player/player_provider.dart';
import 'package:ani_dash/features/watch/view_model/aniskip_notifier.dart';
import 'package:ani_dash/shared/providers/anime_source_provider.dart';
import 'package:ani_dash/shared/providers/anime_source_health_provider.dart';
import 'package:ani_dash/core/registery/sources/anime/anime_provider.dart';
import 'package:ani_dash/core/services/download_service.dart';
import 'package:ani_dash/core/utils/app_logger.dart';
import 'package:ani_dash/core/repositories/watch_progress_repository.dart';
import 'package:ani_dash/data/hive/models/anime_watch_progress_model.dart';
import 'package:ani_dash/core/utils/video_utils.dart';
import 'package:ani_dash/features/watch/view/widgets/download_source_selector.dart';
import 'package:ani_dash/core/registery/sources/anime/justanime.dart';
import 'package:ani_dash/features/watch/view_model/episode_list_provider.dart';
import 'package:ani_dash/shared/providers/settings/download_settings_notifier.dart';
import 'package:ani_dash/core/models/settings/experimental_model.dart';
import 'package:ani_dash/shared/providers/settings/experimental_notifier.dart';
import 'package:ani_dash/shared/providers/settings/player_notifier.dart';
import 'package:ani_dash/shared/providers/settings/source_notifier.dart';
import 'package:ani_dash/features/watch/view_model/next_episode_prompt_provider.dart';
import 'package:ani_dash/core/utils/extractors.dart' as extractor;
import 'package:ani_dash/helpers/matcher.dart';
import 'package:ani_dash/shared/providers/anime_match_service.dart';
import 'package:ani_dash/core/utils/language_utils.dart';
import 'package:ani_dash/helpers/ui.dart';
import 'package:ani_dash/core/models/universal/universal_media.dart';
import 'package:ani_dash/features/details/view_model/details_page_notifier.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

part 'episode_stream_provider.g.dart';

enum EpisodeStreamState {
  SOURCE_LOADING,
  SUBTITLE_LOADING,
  SERVER_LOADING,
  QUALITY_LOADING,
}

class _CachedSourceEntry {
  final BaseSourcesModel data;
  final DateTime timestamp;

  _CachedSourceEntry(this.data) : timestamp = DateTime.now();

  bool get isExpired =>
      DateTime.now().difference(timestamp) > const Duration(seconds: 45);
}

final Map<String, _CachedSourceEntry> _sourceCache = {};
final Map<String, List<ServerData>> _serverListCache = {};
final Map<String, String> _animeSearchMatchCache = {};
final Map<String, List<EpisodeDataModel>> _animeEpisodesCache = {};

class _PlaybackTiming {
  final int episode;
  final Stopwatch totalStopwatch = Stopwatch()..start();
  int? mappingMs;
  int? streamResolveMs;
  int? playerOpenMs;

  _PlaybackTiming({required this.episode});

  void logSummary({String? server, String? provider}) {
    totalStopwatch.stop();
    AppLogger.d(
      '[PlaybackTiming] Ep $episode (${provider ?? "unknown"}${server != null ? " / $server" : ""}) | '
      'Mapping: ${mappingMs ?? 0}ms | '
      'Stream: ${streamResolveMs ?? 0}ms | '
      'Player Open: ${playerOpenMs ?? 0}ms | '
      'Total: ${totalStopwatch.elapsedMilliseconds}ms',
    );
  }
}

@immutable
class EpisodeDataState {
  final Map<String, String>? headers;
  final List<Source> sources;
  final List<Subtitle> subtitles;
  final List<Map<String, dynamic>> qualityOptions;
  final List<ServerData> servers;
  final int? selectedQualityIdx;
  final int? selectedSourceIdx;
  final int? selectedEpisode;
  final int selectedSubtitleIdx;
  final ServerData? selectedServer;
  final Set<EpisodeStreamState> states;
  final String? error;
  final String? languageNotice;
  final String? sourceNotice;

  /// Provider that produced the stream currently opened by the player.
  /// This is intentionally separate from the global preference because the
  /// latter can change while a stream request is in flight.
  final String? activeProviderKey;

  const EpisodeDataState({
    this.headers,
    this.sources = const [],
    this.subtitles = const [],
    this.qualityOptions = const [],
    this.servers = const [],
    this.selectedQualityIdx,
    this.selectedSourceIdx,
    this.selectedEpisode,
    this.selectedSubtitleIdx = 0,
    this.selectedServer,
    this.states = const {},
    this.error,
    this.languageNotice,
    this.sourceNotice,
    this.activeProviderKey,
  });

  factory EpisodeDataState.local({
    required int episode,
    required List<Subtitle> subtitles,
    required bool autoEnableSubtitles,
  }) => EpisodeDataState(
    selectedEpisode: episode,
    subtitles: subtitles,
    selectedSubtitleIdx: (autoEnableSubtitles && subtitles.length > 1) ? 1 : 0,
  );

  bool get isLoading => states.isNotEmpty;

  EpisodeDataState copyWith({
    Map<String, String>? headers,
    List<Source>? sources,
    List<Subtitle>? subtitles,
    List<Map<String, dynamic>>? qualityOptions,
    List<ServerData>? servers,
    int? selectedQualityIdx,
    int? selectedSourceIdx,
    int? selectedEpisode,
    int? selectedSubtitleIdx,
    ServerData? selectedServer,
    EpisodeStreamState? addState,
    EpisodeStreamState? removeState,
    String? error,
    String? languageNotice,
    String? sourceNotice,
    String? activeProviderKey,
    bool clearError = false,
    bool clearLanguageNotice = false,
    bool clearSourceNotice = false,
  }) {
    final newStates = Set<EpisodeStreamState>.from(states);
    if (removeState != null) newStates.remove(removeState);
    if (addState != null) newStates.add(addState);

    return EpisodeDataState(
      headers: headers ?? this.headers,
      sources: sources ?? this.sources,
      subtitles: subtitles ?? this.subtitles,
      qualityOptions: qualityOptions ?? this.qualityOptions,
      servers: servers ?? this.servers,
      selectedQualityIdx: selectedQualityIdx ?? this.selectedQualityIdx,
      selectedSourceIdx: selectedSourceIdx ?? this.selectedSourceIdx,
      selectedEpisode: selectedEpisode ?? this.selectedEpisode,
      selectedSubtitleIdx: selectedSubtitleIdx ?? this.selectedSubtitleIdx,
      selectedServer: selectedServer ?? this.selectedServer,
      states: newStates,
      error: clearError ? null : (error ?? this.error),
      languageNotice:
          clearLanguageNotice ? null : (languageNotice ?? this.languageNotice),
      sourceNotice:
          clearSourceNotice ? null : (sourceNotice ?? this.sourceNotice),
      activeProviderKey: activeProviderKey ?? this.activeProviderKey,
    );
  }
}

@Riverpod(keepAlive: true)
class EpisodeData extends _$EpisodeData {
  int _loadGeneration = 0;
  String? _activeMediaKey;
  EpisodeListState get _epList => ref.read(episodeListProvider);
  ExperimentalFeaturesModel get _exp => ref.read(experimentalProvider);
  SourceNotifier get _srcNotifier => ref.read(sourceProvider.notifier);
  PlayerStateNotifier get _player => ref.read(playerStateProvider.notifier);

  String? get _effectiveProviderKey {
    final resolved = _epList.resolvedProviderKey?.trim().toLowerCase();
    // Episode ids are provider-specific. When the list was recovered from a
    // fallback provider, that actual provider must win over the saved
    // preference for this title/session.
    if (resolved != null &&
        ref.read(animeSourceRegistryProvider).has(resolved)) {
      return resolved;
    }

    final selected =
        ref.read(selectedProviderKeyProvider)?.trim().toLowerCase();
    if (selected != null && selected.isNotEmpty) return selected;

    // A resolved provider belongs to the old title and must not override
    // an explicitly selected installed extension.
    if (_exp.useExtensions &&
        ref.read(sourceProvider).activeAnimeSource != null) {
      return null;
    }
    return (resolved == null || resolved.isEmpty) ? null : resolved;
  }

  bool get _isNativeProvider {
    final key = _effectiveProviderKey;
    if (key == null || key.isEmpty) return false;
    return ref.read(animeSourceRegistryProvider).has(key);
  }

  String get _streamSourceKey {
    final selected = _effectiveProviderKey;
    if (selected != null && selected.isNotEmpty) return selected;
    final extension = ref.read(sourceProvider).activeAnimeSource;
    final extensionId = extension?.id?.toString().trim().toLowerCase();
    if (extensionId != null && extensionId.isNotEmpty) {
      return 'ext:$extensionId';
    }
    final extensionName = extension?.name?.trim().toLowerCase();
    if (extensionName != null && extensionName.isNotEmpty) {
      return 'ext:$extensionName';
    }
    return _effectiveProvider?.providerName.toLowerCase() ?? 'unknown';
  }

  AnimeProvider? get _effectiveProvider {
    final registry = ref.read(animeSourceRegistryProvider);
    final currentKey = _effectiveProviderKey;
    if (currentKey != null && currentKey.isNotEmpty) {
      return registry.has(currentKey) ? registry.get(currentKey) : null;
    }
    return registry.get('hianime');
  }

  String get _justAnimeId {
    if (_epList.mediaId != null && int.tryParse(_epList.mediaId!) != null) {
      return _epList.mediaId!;
    }
    if (int.tryParse(_epList.animeId ?? '') != null) {
      return _epList.animeId!;
    }
    return _epList.mediaId ?? _epList.animeId ?? '';
  }

  @override
  EpisodeDataState build() => const EpisodeDataState();

  Future<void> loadEpisode({
    required int ep,
    bool play = true,
    Duration? startAt,
    String? mediaId,
  }) async {
    if (!_isValidEp(ep)) {
      AppLogger.fail('Invalid episode requested: $ep');
      return;
    }

    final targetMediaKey =
        mediaId ?? _epList.mediaId ?? _epList.animeId ?? 'unknown';
    final mediaChanged =
        _activeMediaKey != null && _activeMediaKey != targetMediaKey;
    if (mediaChanged) {
      // Episode numbers repeat across every title. Clear the old stream before
      // resolving the new title so an Ep 1 request can never reuse another
      // anime's Ep 1 source while the network request is pending or fails.
      ++_loadGeneration;
      await _player.stop();
      state = const EpisodeDataState();
      _failedRuntimeServerIds.clear();
      _prefetchedSourceData = null;
      _prefetchedRouteKey = null;
    }
    _activeMediaKey = targetMediaKey;

    final episodeChanged =
        state.selectedEpisode != null && state.selectedEpisode != ep;
    if (episodeChanged) {
      _failedRuntimeServerIds.clear();
    }

    final generation = ++_loadGeneration;

    AppLogger.section('Loading Episode $ep');
    final playerSettings = ref.read(playerSettingsProvider);
    final preferDub = playerSettings.preferDub;
    ServerData? currentServer = state.selectedServer;

    if (currentServer != null && currentServer.isDub != preferDub) {
      final matching =
          state.servers.firstWhereOrNull(
            (s) =>
                s.isDub == preferDub &&
                (s.id == currentServer?.id || s.name == currentServer?.name),
          ) ??
          state.servers.firstWhereOrNull((s) => s.isDub == preferDub);
      currentServer = matching ?? currentServer.copyWith(isDub: preferDub);
    } else if (currentServer == null) {
      if (state.servers.isNotEmpty) {
        currentServer = state.servers.firstWhereOrNull(
          (s) => s.isDub == preferDub,
        );
      }
      currentServer ??= ServerData(
        id: 'auto',
        name: 'Automatic (Best available)',
        isDub: preferDub,
      );
    }

    state = state.copyWith(
      selectedEpisode: ep,
      selectedServer: currentServer,
      addState: play ? EpisodeStreamState.SOURCE_LOADING : null,
      clearError: true,
      clearLanguageNotice: true,
      clearSourceNotice: true,
    );

    if (episodeChanged) {
      // Publish the new episode/loading state before awaiting the player. This
      // makes Next/Mark watched -> Next react immediately instead of leaving
      // the preceding episode UI apparently stuck while mpv pauses.
      await _player.pause();
      _player.resetForNewEpisode(episode: ep);
      if (generation != _loadGeneration) return;
    }

    // Server lists are useful for manual switching, but they must not hold the
    // first frame hostage. Discover servers concurrently in background.
    _fetchServers(ep, generation);

    if (play) {
      Duration resolvedStartAt = startAt ?? Duration.zero;
      if (startAt == null) {
        final targetMediaId = mediaId ?? _epList.mediaId ?? _epList.animeId;
        if (targetMediaId != null) {
          final saved = ref
              .read(watchProgressRepositoryProvider)
              .getEpisodeProgress(targetMediaId, ep);
          final savedSec = saved?.progressInSeconds ?? 0;
          final durSec = saved?.durationInSeconds ?? 0;
          if (savedSec > 0 &&
              !isPlaybackEffectivelyComplete(
                progressInSeconds: savedSec,
                durationInSeconds: durSec,
              )) {
            resolvedStartAt = Duration(seconds: savedSec);
          }
        }
      }
      await _playCurrent(resolvedStartAt, generation: generation);
    }
  }

  Future<void> changeEpisode(
    int? ep, {
    Duration? startAt,
    int by = 0,
    bool force = false,
  }) async {
    final currentEp = state.selectedEpisode ?? 1;
    final target = by != 0 ? currentEp + by : ep;
    if (target == null || !_isValidEp(target)) return;

    // Stop playback after current episode when requested.
    if (!force &&
        target > currentEp &&
        ref.read(playerSettingsProvider).stopAfterCurrentEpisode) {
      AppLogger.i(
        'Stop After This Episode active: Halting changeEpisode to $target.',
      );
      ref
          .read(playerSettingsProvider.notifier)
          .updateSettings((s) => s.copyWith(stopAfterCurrentEpisode: false));
      ref.read(playerStateProvider.notifier).pause();
      ref.read(nextEpisodePromptProvider.notifier).dismiss();
      return;
    }

    AppLogger.i('Changing to episode: $target');
    await loadEpisode(ep: target, play: true, startAt: startAt);
  }

  void setLocalPlaybackState({
    required int episode,
    required List<Subtitle> subtitles,
  }) {
    final autoEnableSubs = ref.read(playerSettingsProvider).autoEnableSubtitles;
    // Offline playback shares this provider with online playback. Rebuild the
    // state instead of copyWith so stale online quality/source URLs cannot be
    // selected while a downloaded file is open (which could also drop audio).
    state = EpisodeDataState.local(
      episode: episode,
      subtitles: subtitles,
      autoEnableSubtitles: autoEnableSubs,
    );
  }

  void clearEpisodeCache({String? mediaId, int? episodeNumber}) {
    final targetMediaId = mediaId ?? _epList.animeId ?? _epList.mediaId;
    if (targetMediaId == null && episodeNumber == null) {
      _sourceCache.clear();
      _serverListCache.clear();
    } else if (targetMediaId != null && episodeNumber != null) {
      _sourceCache.removeWhere(
        (k, _) => k.startsWith('${targetMediaId}_$episodeNumber'),
      );
      _serverListCache.removeWhere(
        (k, _) => k.startsWith('$targetMediaId:$episodeNumber:'),
      );
    } else if (targetMediaId != null) {
      _sourceCache.removeWhere((k, _) => k.startsWith('${targetMediaId}_'));
      _serverListCache.removeWhere((k, _) => k.startsWith('$targetMediaId:'));
    }
    _prefetchedEpNum = null;
    _prefetchedSourceData = null;
    _prefetchedIsDub = null;
    _prefetchedRouteKey = null;
    JustAnimeProvider.clearCache(
      animeId: targetMediaId,
      episode: episodeNumber,
    );
    AppLogger.i(
      'Cleared episode stream cache for $targetMediaId Ep $episodeNumber',
    );
  }

  int? _prefetchedEpNum;
  BaseSourcesModel? _prefetchedSourceData;
  bool? _prefetchedIsDub;
  String? _prefetchedRouteKey;
  bool _isPrefetching = false;
  bool _isRecoveringPlayback = false;
  final Set<String> _failedRuntimeServerIds = <String>{};

  Future<void> prefetchNextEpisode() async {
    final currentEp = state.selectedEpisode;
    if (currentEp == null || _isPrefetching) return;
    final nextEpNum = currentEp + 1;
    if (!_isValidEp(nextEpNum)) return;
    if (_prefetchedEpNum == nextEpNum && _prefetchedSourceData != null) return;

    final settings = ref.read(playerSettingsProvider);
    if (!settings.prefetchNextEpisode) return;

    _isPrefetching = true;
    try {
      AppLogger.i('⚡ Background pre-fetching stream for Episode $nextEpNum');
      final epModel = _epList.getEpisode(nextEpNum);
      if (epModel == null) return;

      final data = await _fetchSourceData(
        epModel,
        server: state.selectedServer,
      ).timeout(const Duration(seconds: 15));

      if (data != null && data.sources.isNotEmpty) {
        _prefetchedEpNum = nextEpNum;
        _prefetchedSourceData = data;
        _prefetchedIsDub = state.selectedServer?.isDub == true;
        _prefetchedRouteKey =
            '$_streamSourceKey:${state.selectedServer?.id ?? 'default'}';
        AppLogger.success(
          '⚡ Successfully pre-fetched Episode $nextEpNum stream ready for instant play!',
        );
      }
    } catch (e) {
      AppLogger.w('Background prefetch failed: $e');
    } finally {
      _isPrefetching = false;
    }
  }

  Future<void> changeServer(ServerData server) async {
    final generation = ++_loadGeneration;
    AppLogger.infoPair('Changing Server', server.name ?? server.id);
    ref
        .read(playerSettingsProvider.notifier)
        .updateSettings((s) => s.copyWith(preferDub: server.isDub));
    state = state.copyWith(selectedServer: server);
    await _playCurrent(
      ref.read(playerStateProvider).position,
      generation: generation,
    );
  }

  /// Changes both episode metadata and playback to the provider explicitly
  /// selected by the user. Provider-specific ids must be rematched before a
  /// stream request; reusing an id from another provider is not valid.
  Future<void> changeProvider(String providerKey) async {
    final key = providerKey.trim().toLowerCase();
    final registry = ref.read(animeSourceRegistryProvider);
    if (key.isEmpty || !registry.has(key) || key == _effectiveProviderKey) {
      return;
    }

    final currentEpisode = state.selectedEpisode;
    final title = _epList.animeTitle?.trim();
    if (currentEpisode == null || title == null || title.isEmpty) return;

    final mediaId = _epList.mediaId;
    final animeCover = _epList.animeCover;
    final malId = _epList.malId;
    final isAdult = _epList.isAdult;
    final isMovie = _epList.isMovie;
    final resumeAt = ref.read(playerStateProvider).position;
    final preferDub = ref.read(playerSettingsProvider).preferDub;
    final generation = ++_loadGeneration;

    // Keep the captured resume point stable during provider rematching.
    await _player.pause();

    ref.read(selectedProviderKeyProvider.notifier).select(key);
    ref.read(experimentalProvider.notifier).toggleExtensions(false);
    _prefetchedEpNum = null;
    _prefetchedSourceData = null;
    _prefetchedIsDub = null;
    _prefetchedRouteKey = null;
    _failedRuntimeServerIds.clear();
    state = state.copyWith(
      servers: const [],
      sources: const [],
      subtitles: const [],
      qualityOptions: const [],
      selectedServer: ServerData(
        id: 'auto',
        name: 'Automatic (Best available)',
        isDub: preferDub,
      ),
      clearError: true,
      sourceNotice: 'Switching to ${registry.get(key)?.providerName ?? key}',
    );

    try {
      final match = await ref
          .read(animeMatchServiceProvider)
          .findBestMatch(
            UniversalTitle(english: title, romaji: title),
            isAdult: isAdult,
            mediaId: mediaId,
            malId: malId?.toString(),
          );
      if (generation != _loadGeneration) return;
      if (match?.id == null || match!.id!.isEmpty) {
        throw StateError('Anime was not found on the selected source');
      }

      final episodes = await ref
          .read(episodeListProvider.notifier)
          .fetchEpisodes(
            animeTitle: title,
            animeId: match.id,
            mediaId: mediaId,
            animeCover: animeCover,
            force: true,
            malId: malId,
            isAdult: isAdult,
            isMovie: isMovie,
          );
      if (generation != _loadGeneration) return;
      if (episodes.isEmpty ||
          !episodes.any((episode) => episode.number == currentEpisode)) {
        throw StateError('Episode is unavailable on the selected source');
      }

      await _fetchServers(currentEpisode, generation);
      if (generation != _loadGeneration) return;
      await _playCurrent(resumeAt, generation: generation);
    } catch (error, stack) {
      if (generation != _loadGeneration) return;
      AppLogger.e('Provider switch failed', error, stack);
      state = state.copyWith(
        error: 'This episode is unavailable on the selected source.',
        sourceNotice:
            'Could not switch to ${registry.get(key)?.providerName ?? key}',
      );
    }
  }

  /// Records a runtime stream failure without silently changing the user's
  /// selected server or provider. Recovery is explicitly user-controlled.
  Future<void> recoverFromPlaybackFailure() async {
    if (_isRecoveringPlayback) return;
    final ep = state.selectedEpisode;
    if (ep == null) return;
    final livePlayer = ref.read(playerStateProvider);
    if (livePlayer.isPlaying && livePlayer.position > Duration.zero) {
      ref.read(playerStateProvider.notifier).clearPlaybackError();
      return;
    }

    _isRecoveringPlayback = true;
    final selectedServer = state.selectedServer;
    final failedServerId = selectedServer?.id;
    if (failedServerId != null && failedServerId != 'auto') {
      _failedRuntimeServerIds.add(failedServerId);
    }
    if (failedServerId == 'auto') {
      final sourceIndex = state.selectedSourceIdx ?? 0;
      final failedType =
          sourceIndex >= 0 && sourceIndex < state.sources.length
              ? state.sources[sourceIndex].type?.toLowerCase()
              : null;
      final actualFailedId = switch (failedType) {
        'momo' => 'megaplay',
        'zoko' => 'zokoanime',
        'gigi' => 'animegg',
        'neko' => 'anineko',
        _ => null,
      };
      if (actualFailedId != null) _failedRuntimeServerIds.add(actualFailedId);
    }
    ref.read(aniSkipProvider.notifier).clearSourceFallback();
    state = state.copyWith(
      error: 'The selected server could not start this video.',
      sourceNotice: 'Selected server unavailable',
    );
    _isRecoveringPlayback = false;
  }

  Future<void> retrySelectedServer() async {
    final generation = ++_loadGeneration;
    ref.read(aniSkipProvider.notifier).clearSourceFallback();
    clearEpisodeCache(
      mediaId: _epList.mediaId ?? _epList.animeId,
      episodeNumber: state.selectedEpisode,
    );
    state = state.copyWith(clearError: true, clearSourceNotice: true);
    await _playCurrent(_player.lastStablePosition, generation: generation);
  }

  Future<void> retryWithAnotherServer() async {
    final current = state.selectedServer;
    final alternate = state.servers.firstWhereOrNull(
      (server) =>
          server.isDub == current?.isDub &&
          server.id != current?.id &&
          !_failedRuntimeServerIds.contains(server.id),
    );
    if (alternate == null) {
      state = state.copyWith(
        error:
            'No other ${current?.isDub == true ? 'dub' : 'sub'} server is available.',
      );
      return;
    }
    final generation = ++_loadGeneration;
    ref.read(aniSkipProvider.notifier).clearSourceFallback();
    state = state.copyWith(
      selectedServer: alternate,
      clearError: true,
      sourceNotice: 'Trying ${alternate.name ?? alternate.id}',
    );
    clearEpisodeCache(
      mediaId: _epList.mediaId ?? _epList.animeId,
      episodeNumber: state.selectedEpisode,
    );
    await _playCurrent(_player.lastStablePosition, generation: generation);
  }

  Future<void> switchAudioLanguage(String language) async {
    final generation = ++_loadGeneration;
    ref
        .read(playerSettingsProvider.notifier)
        .setPreferredAudioLanguage(language);

    final isDub = language == 'dub';
    final current = state.selectedServer;
    ServerData? alt = state.servers.firstWhereOrNull(
      (s) =>
          s.isDub == isDub && (s.id == current?.id || s.name == current?.name),
    );
    alt ??= state.servers.firstWhereOrNull((s) => s.isDub == isDub);
    alt ??=
        (current != null)
            ? current.copyWith(isDub: isDub)
            : ServerData(id: 'default', name: 'Default', isDub: isDub);

    AppLogger.i('Switching audio track to: ${isDub ? "DUB" : "SUB"}');
    state = state.copyWith(selectedServer: alt);
    await _playCurrent(
      ref.read(playerStateProvider).position,
      generation: generation,
    );
  }

  Future<void> toggleDubSub() async {
    final currentPref = ref.read(playerSettingsProvider).preferredAudioLanguage;
    final next = currentPref == 'dub' ? 'sub' : 'dub';
    await switchAudioLanguage(next);
  }

  Future<void> changeSource(int idx) async {
    if (idx < 0 || idx >= state.sources.length) return;
    AppLogger.infoPair('Changing Source Index', idx);
    await _loadSourceStream(
      idx,
      startAt: ref.read(playerStateProvider).position,
    );
  }

  Future<void> changeQuality(int idx) async {
    if (idx < 0 || idx >= state.qualityOptions.length) return;

    final url = state.qualityOptions[idx]['url'] as String?;
    if (url == null) return;

    AppLogger.infoPair(
      'Changing Quality',
      state.qualityOptions[idx]['quality'],
    );
    state = state.copyWith(selectedQualityIdx: idx);
    // Use the per-quality headers stored in the quality option map.
    // Falling back to global state.headers only if the entry doesn't carry its own.
    final qualityHeaders =
        state.qualityOptions[idx]['headers'] as Map<String, String>? ??
        state.headers?.cast<String, String>();
    _player.open(
      url,
      ref.read(playerStateProvider).position,
      headers: qualityHeaders,
      isHls: state.qualityOptions[idx]['isHls'] as bool?,
      mediaId: _epList.mediaId ?? _epList.animeId,
      episode: state.selectedEpisode,
    );
  }

  Future<void> changeSubtitle(int idx) async {
    state = state.copyWith(
      addState: EpisodeStreamState.SUBTITLE_LOADING,
      clearError: true,
    );

    if (idx <= 0 || idx >= state.subtitles.length) {
      AppLogger.d('Disabling Subtitles');
      await _player.setSubtitle(null);
      state = state.copyWith(
        selectedSubtitleIdx: 0,
        removeState: EpisodeStreamState.SUBTITLE_LOADING,
      );
      return;
    }

    final sub = state.subtitles[idx];
    if (sub.url != null) {
      await _player.setSubtitle(sub.url!, headers: state.headers);
    }

    state = state.copyWith(
      selectedSubtitleIdx: idx,
      removeState: EpisodeStreamState.SUBTITLE_LOADING,
    );
  }

  Future<void> addLocalSubtitle(File file) async {
    AppLogger.i('Adding local subtitle: ${file.path}');
    final sub = Subtitle(
      url: 'file://${file.path}',
      lang: 'Local: ${file.path.split('/').last}',
    );

    state = state.copyWith(subtitles: [...state.subtitles, sub]);
    await changeSubtitle(state.subtitles.length - 1);
  }

  Future<void> downloadEpisode(BuildContext context, int epNum) async {
    final link = ref.keepAlive();
    try {
      if (!_isValidEp(epNum) || _epList.animeId == null) return;

      final ep = _epList.episodes.firstWhereOrNull((i) => i.number == epNum);
      if (ep == null) return;

      final dlSettings = ref.read(downloadSettingsProvider);
      final isExtension =
          !_isNativeProvider &&
          _exp.useExtensions &&
          ref.read(sourceProvider).activeAnimeSource != null;
      if (dlSettings.rememberDownloadPreferences && !isExtension) {
        final queued = await _directDownloadSingle(
          context,
          ep,
          dlSettings.preferredLanguage,
          dlSettings.preferredQuality,
          showUnavailableMessage: false,
        );
        if (queued) return;
        // A remembered language/server can be unavailable for a newly aired
        // episode (for example DUB is not released yet). Fall through to the
        // selector instead of ending with a misleading "no sources" toast,
        // so the user can choose an actually available server/language.
      }

      AppLogger.section('Initializing Download for Ep $epNum');
      if (!context.mounted) return;

      List<ServerData> servers = [];
      _showLoading(context);
      try {
        servers = await _getRawServers(
          ep,
        ).timeout(const Duration(seconds: 10), onTimeout: () => <ServerData>[]);
      } catch (e) {
        AppLogger.w('Failed to get raw servers: $e');
      } finally {
        if (context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }

      if (!context.mounted) return;

      final prefersDub = dlSettings.preferredLanguage == 'dub';
      final preferredServerId = dlSettings.preferredServerId;
      ServerData? selected =
          preferredServerId == 'auto'
              ? null
              : servers.firstWhereOrNull(
                (server) =>
                    server.id?.toLowerCase() ==
                        preferredServerId.toLowerCase() &&
                    server.isDub == (dlSettings.preferredLanguage == 'dub'),
              );
      selected ??= state.selectedServer;
      if (selected != null &&
          !servers.any(
            (server) =>
                server.id == selected!.id && server.isDub == selected.isDub,
          )) {
        selected = null;
      }
      selected ??= servers.firstWhereOrNull(
        (server) => server.isDub == prefersDub,
      );
      selected ??= servers.firstOrNull;

      if (!context.mounted) return;

      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useRootNavigator: true,
        backgroundColor: Colors.transparent,
        builder:
            (sheetContext) => ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
              ),
              child: DownloadSourceSelector(
                animeTitle: _epList.animeTitle ?? 'Unknown',
                animeCover: _epList.animeCover,
                episode: ep,
                episodeCount: 1,
                server: selected,
                availableServers: servers,
                fetchSources: () => _fetchSourceData(ep, server: selected),
                fetchSourcesForServer:
                    (server) => _fetchSourceData(ep, server: server),
              ),
            ),
      );
    } catch (e, st) {
      AppLogger.e('Download initialization failed', e, st);
      if (context.mounted) {
        _showSnack(context, "Download failed: $e");
      }
    } finally {
      link.close();
    }
  }

  Future<bool> _directDownloadSingle(
    BuildContext context,
    EpisodeDataModel ep,
    String language,
    String quality, {
    bool showUnavailableMessage = true,
  }) async {
    final epNum = ep.number ?? 0;
    final animeTitle = _epList.animeTitle ?? 'Unknown';

    try {
      _showLoading(context);
      BaseSourcesModel? data;
      ServerData? preferredServer;
      try {
        if (_isNativeProvider) {
          final servers = await _getRawServers(ep).timeout(
            const Duration(seconds: 12),
            onTimeout: () => <ServerData>[],
          );
          preferredServer = servers.firstWhereOrNull(
            (server) => language == 'dub' ? server.isDub : !server.isDub,
          );
          // Do not invent a language-specific server. A synthetic DUB server
          // made unavailable episodes look downloadable and then fail later.
          if (preferredServer == null) {
            return false;
          }
        }
        data = await _fetchSourceData(ep, server: preferredServer);
      } finally {
        if (context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }

      if (!context.mounted) return false;

      if (data == null || data.sources.isEmpty) {
        if (showUnavailableMessage) {
          _showSnack(context, "No download sources available for Ep $epNum");
        }
        return false;
      }

      final langSources =
          data.sources
              .where((s) => language == 'dub' ? s.isDub : !s.isDub)
              .toList();
      final candidateSources =
          langSources.isNotEmpty ? langSources : data.sources;

      // 1. Direct quality match on extension-provided sources
      Source? matchedSource = candidateSources.firstWhereOrNull(
        (s) =>
            s.quality != null &&
            s.quality!.toLowerCase().contains(quality.toLowerCase()),
      );

      // 2. If no direct quality match, check for an M3U8 source for variant playlist extraction
      matchedSource ??= candidateSources.firstWhereOrNull(
        (s) => s.isM3U8 || (s.url?.contains('.m3u8') ?? false),
      );

      // 3. Fallback to first candidate
      matchedSource ??= candidateSources.firstOrNull;

      if (matchedSource == null && language == 'dub') {
        if (showUnavailableMessage) {
          _showSnack(
            context,
            'DUB is not available for this episode. Choose SUB or another server.',
          );
        }
        return false;
      }

      if (matchedSource == null ||
          !VideoUtils.isValidNetworkUrl(matchedSource.url)) {
        if (showUnavailableMessage) {
          _showSnack(context, "Could not find stream for Ep $epNum");
        }
        return false;
      }

      String downloadUrl = matchedSource.url!;
      final isM3U8 = matchedSource.isM3U8 || downloadUrl.contains('.m3u8');

      if (isM3U8) {
        try {
          final extracted = await extractor
              .extractQualities(
                matchedSource.url!,
                matchedSource.headers ?? {},
                true,
              )
              .timeout(const Duration(seconds: 6));

          final target = extracted.firstWhereOrNull(
            (q) => (q['quality'] as String).toLowerCase().contains(
              quality.toLowerCase(),
            ),
          );
          if (target != null &&
              VideoUtils.isValidNetworkUrl(target['url']?.toString())) {
            downloadUrl = target['url'] as String;
          }
        } catch (_) {}
      }

      if (!context.mounted) return false;
      if (!VideoUtils.isValidNetworkUrl(downloadUrl)) {
        if (showUnavailableMessage) {
          _showSnack(context, 'This server returned an invalid download link.');
        }
        return false;
      }

      final ext = isM3U8 ? 'ts' : 'mp4';
      final sanitizedTitle = animeTitle.replaceAll(
        RegExp(r'[\\/:*?"<>|]'),
        '_',
      );
      final qualityName = quality.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final fileName = '${sanitizedTitle}_EP${epNum}_$qualityName.$ext';

      final animeCover = _epList.animeCover ?? '';
      final thumb =
          (ep.thumbnail != null && ep.thumbnail!.isNotEmpty)
              ? ep.thumbnail!
              : animeCover;

      final audioTrackUrl =
          matchedSource.audios
              ?.firstWhereOrNull((a) => VideoUtils.isValidNetworkUrl(a.url))
              ?.url;

      final item = DownloadItem(
        animeTitle: animeTitle,
        animeId: _epList.mediaId ?? _epList.animeId,
        totalEpisodes: _epList.episodes.length,
        episodeTitle: ep.title ?? 'Episode $epNum',
        episodeNumber: epNum,
        thumbnail: thumb,
        state: DownloadStatus.queued,
        progress: 0,
        downloadUrl: downloadUrl,
        quality: quality,
        filePath: fileName,
        subtitles: data.tracks.map((s) => jsonEncode(s.toJson())).toList(),
        contentType: isM3U8 ? 'application/vnd.apple.mpegurl' : null,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
          ...?matchedSource.headers,
          if (audioTrackUrl != null)
            DownloadService.externalAudioUrlHeader: audioTrackUrl,
        },
        isAdult: _epList.isAdult,
        audioLanguage: LanguageUtils.formatAudioLanguage(
          language,
          LanguageUtils.detectLanguage(
            sourceLang: _srcNotifier.state.activeAnimeSource?.lang,
            genres:
                ref
                    .read(detailsPageProvider(_epList.mediaId ?? ''))
                    .details
                    .value
                    ?.genres,
            title: _epList.animeTitle,
          ),
        ),
      );

      await ref.read(downloadsProvider.notifier).addDownload(item);
      if (context.mounted) {
        _showSnack(
          context,
          "Download queued for Ep $epNum ($quality)",
          showDownloadsAction: true,
          downloadId: item.id,
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, "Download failed: $e");
      }
      return false;
    }
  }

  Future<void> downloadBatchEpisodes(
    BuildContext context,
    List<int> epNums, {
    String? preferredLanguage,
    String? preferredQuality,
  }) async {
    final epModels =
        _epList.episodes
            .where((e) => e.number != null && epNums.contains(e.number))
            .toList()
          ..sort((a, b) => (a.number ?? 0).compareTo(b.number ?? 0));

    if (epModels.isEmpty) return;

    final animeTitle = _epList.animeTitle ?? 'Unknown';
    final dlSettings = ref.read(downloadSettingsProvider);
    final targetLang = preferredLanguage ?? dlSettings.preferredLanguage;
    final targetQuality = preferredQuality ?? dlSettings.preferredQuality;
    int queuedCount = 0;

    for (final ep in epModels) {
      try {
        final epNum = ep.number!;
        ServerData? preferredServer;
        if (_isNativeProvider) {
          final servers = await _getRawServers(ep).timeout(
            const Duration(seconds: 12),
            onTimeout: () => <ServerData>[],
          );
          preferredServer = servers.firstWhereOrNull(
            (server) => targetLang == 'dub' ? server.isDub : !server.isDub,
          );
          if (preferredServer == null) {
            AppLogger.w(
              'Batch download: $targetLang server unavailable for Ep $epNum',
            );
            continue;
          }
        }
        final data = await _fetchSourceData(ep, server: preferredServer);
        if (data == null || data.sources.isEmpty) {
          AppLogger.w('Batch download: No sources for Ep $epNum');
          continue;
        }

        final langSources =
            data.sources
                .where((s) => targetLang == 'dub' ? s.isDub : !s.isDub)
                .toList();
        final candidateSources =
            langSources.isNotEmpty ? langSources : data.sources;

        // 1. Direct quality match on extension sources
        Source? source = candidateSources.firstWhereOrNull(
          (s) =>
              s.quality != null &&
              s.quality!.toLowerCase().contains(targetQuality.toLowerCase()),
        );

        // 2. Fallback to M3U8 source for variant playlist extraction
        source ??= candidateSources.firstWhereOrNull(
          (s) => s.isM3U8 || (s.url?.contains('.m3u8') ?? false),
        );

        // 3. Fallback to first candidate
        source ??= candidateSources.firstOrNull;

        if (source == null && targetLang == 'dub') {
          AppLogger.w('Batch download: DUB not verified for Ep $epNum');
          continue;
        }

        if (source == null || !VideoUtils.isValidNetworkUrl(source.url)) {
          continue;
        }

        String downloadUrl = source.url!;
        final isM3U8 = source.isM3U8 || downloadUrl.contains('.m3u8');

        if (isM3U8) {
          try {
            final extracted = await extractor
                .extractQualities(source.url!, source.headers ?? {}, true)
                .timeout(const Duration(seconds: 5));

            final target = extracted.firstWhereOrNull(
              (q) => (q['quality'] as String).toLowerCase().contains(
                targetQuality.toLowerCase(),
              ),
            );
            if (target != null &&
                VideoUtils.isValidNetworkUrl(target['url']?.toString())) {
              downloadUrl = target['url'] as String;
            }
          } catch (_) {}
        }

        if (!VideoUtils.isValidNetworkUrl(downloadUrl)) continue;

        final ext = isM3U8 ? 'ts' : 'mp4';
        final sanitizedTitle = animeTitle.replaceAll(
          RegExp(r'[\\/:*?"<>|]'),
          '_',
        );
        final qualityName = targetQuality.replaceAll(
          RegExp(r'[\\/:*?"<>|]'),
          '_',
        );
        final fileName = '${sanitizedTitle}_EP${epNum}_$qualityName.$ext';

        final animeCover = _epList.animeCover ?? '';
        final thumb =
            (ep.thumbnail != null && ep.thumbnail!.isNotEmpty)
                ? ep.thumbnail!
                : animeCover;

        final audioTrackUrl =
            source.audios
                ?.firstWhereOrNull((a) => VideoUtils.isValidNetworkUrl(a.url))
                ?.url;

        final item = DownloadItem(
          animeTitle: animeTitle,
          animeId: _epList.mediaId ?? _epList.animeId,
          totalEpisodes: _epList.episodes.length,
          episodeTitle: ep.title ?? 'Episode $epNum',
          episodeNumber: epNum,
          thumbnail: thumb,
          state: DownloadStatus.queued,
          progress: 0,
          downloadUrl: downloadUrl,
          quality: targetQuality,
          filePath: fileName,
          subtitles: data.tracks.map((s) => jsonEncode(s.toJson())).toList(),
          contentType: isM3U8 ? 'application/vnd.apple.mpegurl' : null,
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
            ...?source.headers,
            if (audioTrackUrl != null)
              DownloadService.externalAudioUrlHeader: audioTrackUrl,
          },
          isAdult: _epList.isAdult,
          audioLanguage: LanguageUtils.formatAudioLanguage(
            targetLang,
            LanguageUtils.detectLanguage(
              sourceLang: _srcNotifier.state.activeAnimeSource?.lang,
              genres:
                  ref
                      .read(detailsPageProvider(_epList.mediaId ?? ''))
                      .details
                      .value
                      ?.genres,
              title: _epList.animeTitle,
            ),
          ),
        );

        await ref.read(downloadsProvider.notifier).addDownload(item);
        queuedCount++;
      } catch (e) {
        AppLogger.e('Error batch downloading Ep ${ep.number}', e);
      }
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: LocalizedText(
            'Queued $queuedCount of ${epModels.length} episodes ($targetLang, $targetQuality)',
          ),
          backgroundColor:
              queuedCount > 0 ? Colors.green.shade700 : Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'View Downloads',
            textColor: Colors.white,
            onPressed: () => routerConfig.go('/downloads'),
          ),
        ),
      );
    }
  }

  void reset() {
    _loadGeneration++;
    _activeMediaKey = null;
    state = const EpisodeDataState();
  }

  bool _isValidEp(int ep) {
    if (_epList.episodes.isEmpty) {
      // Allow episode 1 for movies/single-episode media
      return ep == 1;
    }
    return _epList.episodes.any((i) => i.number == ep) ||
        (ep == 1 && _epList.episodes.isEmpty);
  }

  Future<List<ServerData>> _getRawServers(EpisodeDataModel ep) async {
    final provider = _effectiveProvider;
    final currentKey = _effectiveProviderKey;
    final activeExt =
        ref.read(sourceProvider).activeAnimeSource?.name?.toLowerCase() ?? '';
    final isJustAnime =
        (currentKey == 'justanime' ||
            (currentKey == null && provider?.providerName == 'justanime')) ||
        (!_isNativeProvider && activeExt.contains('justanime'));

    if (!_isNativeProvider && _exp.useExtensions && !isJustAnime) {
      return [];
    }

    final effectiveId =
        isJustAnime
            ? _justAnimeId
            : ((int.tryParse(_epList.animeId ?? '') != null)
                ? _epList.animeId
                : (_epList.mediaId ?? _epList.animeId));

    return (await provider?.getSupportedServers(
          metadata: {'id': effectiveId, 'epNumber': ep.number, 'epId': ep.id},
        ))?.flatten() ??
        [];
  }

  Future<void> _fetchServers(int epNum, [int? generation]) async {
    final mediaKey = _epList.mediaId ?? _epList.animeId ?? 'unknown';
    final cacheKey = '$mediaKey:$epNum:$_streamSourceKey';
    final cached = _serverListCache[cacheKey];
    if (cached != null && cached.isNotEmpty) {
      final preferDub = ref.read(playerSettingsProvider).preferDub;
      final currentServer = state.selectedServer;
      ServerData? selected;
      if (currentServer != null) {
        selected = cached.firstWhereOrNull(
          (s) =>
              (s.id == currentServer.id || s.name == currentServer.name) &&
              s.isDub == currentServer.isDub,
        );
      }
      selected ??= cached.firstWhereOrNull((s) => s.isDub == preferDub);
      selected ??= cached.firstOrNull;

      state = state.copyWith(servers: cached, selectedServer: selected);
      AppLogger.d('Using cached servers (${cached.length}) for Ep $epNum');
      return;
    }

    state = state.copyWith(
      addState: EpisodeStreamState.SERVER_LOADING,
      clearError: true,
    );

    try {
      var ep = _epList.episodes.firstWhereOrNull((e) => e.number == epNum);
      ep ??= EpisodeDataModel(
        id: epNum.toString(),
        number: epNum,
        title: _epList.animeTitle ?? 'Episode $epNum',
      );

      var list = await _getRawServers(ep).timeout(const Duration(seconds: 15));
      if (generation != null && generation != _loadGeneration) return;
      if (list.isEmpty) {
        state = state.copyWith(servers: [], selectedServer: null);
        return;
      }

      final preferDub = ref.read(playerSettingsProvider).preferDub;
      final currentServer = state.selectedServer;
      ServerData? selected;
      if (currentServer != null) {
        selected = list.firstWhereOrNull(
          (s) =>
              (s.id == currentServer.id || s.name == currentServer.name) &&
              s.isDub == currentServer.isDub,
        );
      }
      selected ??= list.firstWhereOrNull((s) => s.isDub == preferDub);
      selected ??= list.firstOrNull;

      _serverListCache[cacheKey] = list;
      state = state.copyWith(servers: list, selectedServer: selected);
      AppLogger.success(
        'Fetched ${list.length} servers (Default: ${selected?.name}, Dub: ${selected?.isDub})',
      );
    } catch (e, stack) {
      AppLogger.e("Server fetch failed", e, stack);
    } finally {
      if (generation == null || generation == _loadGeneration) {
        state = state.copyWith(removeState: EpisodeStreamState.SERVER_LOADING);
      }
    }
  }

  Future<void> _playCurrent(Duration startAt, {int? generation}) async {
    final activeGeneration = generation ?? _loadGeneration;
    final epNum = state.selectedEpisode;
    if (epNum == null) return;

    final timing = _PlaybackTiming(episode: epNum);
    // Snapshot the route used for this request. The global source preference
    // may be rebuilt or changed later; the player label must describe the
    // stream that actually opened, not whatever provider is globally active
    // at paint time.
    final requestedProviderKey = _streamSourceKey;

    state = state.copyWith(
      addState: EpisodeStreamState.SOURCE_LOADING,
      clearError: true,
      clearSourceNotice: true,
    );
    ref.read(aniSkipProvider.notifier).clearSourceFallback();

    try {
      var epModel = _epList.getEpisode(epNum);
      epModel ??= EpisodeDataModel(
        id: epNum.toString(),
        number: epNum,
        title: _epList.animeTitle ?? 'Movie',
        thumbnail: _epList.animeCover,
      );

      BaseSourcesModel? data;
      final streamSw = Stopwatch()..start();
      final requestedDub = state.selectedServer?.isDub == true;
      if (epNum == _prefetchedEpNum &&
          _prefetchedSourceData != null &&
          _prefetchedIsDub == requestedDub &&
          _prefetchedRouteKey ==
              '$_streamSourceKey:${state.selectedServer?.id ?? 'default'}') {
        AppLogger.success('⚡ Using pre-fetched stream data for Episode $epNum');
        data = _prefetchedSourceData;
        _prefetchedEpNum = null;
        _prefetchedSourceData = null;
        _prefetchedIsDub = null;
        _prefetchedRouteKey = null;
      } else {
        try {
          data = await _fetchSourceData(
            epModel,
            server: state.selectedServer,
            generation: activeGeneration,
          ).timeout(const Duration(seconds: 22));
        } on TimeoutException {
          AppLogger.w(
            'Selected source did not resolve Episode $epNum within 22s; trying fallback',
          );
          data = null;
        }
      }

      // A provider being reachable does not guarantee that one title/episode
      // is available. If the preferred route yields no playable stream, match
      // the title and episode number on another built-in source. This does not
      // overwrite the user's saved preference and the UI reports the provider
      // that actually won.
      if ((data == null || data.sources.isEmpty) &&
          activeGeneration == _loadGeneration) {
        final category = requestedDub ? 'dub' : 'sub';
        final failedKey = _effectiveProviderKey;
        data = await _fetchFallbackNativeSourceData(
          epModel,
          category,
          generation: activeGeneration,
          excludedProviderKeys: {
            if (failedKey != null && failedKey.isNotEmpty) failedKey,
          },
        ).timeout(const Duration(seconds: 18), onTimeout: () => null);
      }
      streamSw.stop();
      timing.streamResolveMs = streamSw.elapsedMilliseconds;

      if (activeGeneration != _loadGeneration) return;

      if (data == null || data.sources.isEmpty) {
        throw StateError('No playable sources found');
      }
      final allTracks = [Subtitle(lang: 'None'), ...data.tracks];
      final autoEnableSubs =
          ref.read(playerSettingsProvider).autoEnableSubtitles;
      final activeSourceLang =
          LanguageUtils.detectLanguage(
            sourceLang: _srcNotifier.state.activeAnimeSource?.lang,
            title: _epList.animeTitle,
          )?.toLowerCase();
      final prefMatch = allTracks.indexWhere((t) {
        if (t.lang == null) return false;
        final l = t.lang!.toLowerCase();
        if (activeSourceLang != null &&
            activeSourceLang.isNotEmpty &&
            activeSourceLang != 'all') {
          final shortName =
              LanguageUtils.getShortName(activeSourceLang).toLowerCase();
          if (l.contains(shortName) || l.contains(activeSourceLang)) {
            return true;
          }
        }
        return l.contains('english') || l.contains('eng');
      });
      final initialSubIdx =
          autoEnableSubs
              ? (prefMatch > 0 ? prefMatch : (allTracks.length > 1 ? 1 : 0))
              : 0;

      final actualProviderKey =
          _epList.resolvedProviderKey?.trim().toLowerCase() ??
          requestedProviderKey;
      state = state.copyWith(
        sources: data.sources,
        subtitles: allTracks,
        selectedSubtitleIdx: initialSubIdx,
        headers: data.headers?.cast<String, String>(),
        activeProviderKey: actualProviderKey,
      );
      if (data.intro != null || data.outro != null) {
        ref
            .read(aniSkipProvider.notifier)
            .setFallbackFromSource(intro: data.intro, outro: data.outro);
      }
      final playerSw = Stopwatch()..start();
      await _loadSourceStream(
        0,
        startAt: startAt,
        generation: activeGeneration,
      );
      playerSw.stop();
      if (activeGeneration != _loadGeneration) return;
      ref
          .read(aniSkipProvider.notifier)
          .setFallbackFromSource(intro: data.intro, outro: data.outro);
      timing.playerOpenMs = playerSw.elapsedMilliseconds;
      timing.logSummary(
        server: state.selectedServer?.name ?? state.selectedServer?.id,
        provider: _effectiveProvider?.providerName,
      );
    } catch (e, stack) {
      if (activeGeneration != _loadGeneration) return;
      AppLogger.e('Episode playback failed', e, stack);
      // Pause the player so the previous episode's video doesn't keep playing
      try {
        ref.read(playerStateProvider.notifier).pause();
      } catch (_) {}
      ref.read(aniSkipProvider.notifier).clearSourceFallback();
      final failedProvider =
          requestedProviderKey.replaceFirst('ext:', '').toUpperCase();
      state = state.copyWith(
        error:
            '$failedProvider and the available fallback sources did not return a playable stream for Episode $epNum. This is usually a temporary provider, network, or DNS availability issue. Your AniDash source preference has been preserved.',
        sourceNotice: 'Provider stream unavailable',
      );
    } finally {
      if (activeGeneration == _loadGeneration) {
        state = state.copyWith(removeState: EpisodeStreamState.SOURCE_LOADING);
      }
    }
  }

  Future<({bool sub, bool dub})> checkLanguageAvailability(
    EpisodeDataModel episode,
  ) async {
    final provider = _effectiveProvider;
    final animeId =
        (provider?.providerName == 'justanime')
            ? _justAnimeId
            : (_epList.animeId ?? _justAnimeId);
    if (provider == null || animeId.isEmpty) {
      return (sub: true, dub: false);
    }
    final episodeId = episode.id ?? episode.number?.toString() ?? '1';

    Future<bool> hasAudio(String audio) async {
      try {
        final result = await provider
            .getSources(animeId, episodeId, null, audio)
            .timeout(const Duration(seconds: 10));
        // This response was requested from a concrete audio category. Several
        // adapters omit isDub on otherwise valid DUB URLs, so availability is
        // determined by a playable response, not that optional annotation.
        return result.sources.isNotEmpty;
      } catch (_) {
        return false;
      }
    }

    final availability = await Future.wait([hasAudio('sub'), hasAudio('dub')]);
    return (sub: availability[0], dub: availability[1]);
  }

  Future<void> _loadSourceStream(
    int sourceIdx, {
    required Duration startAt,
    int? generation,
  }) async {
    final activeGeneration = generation ?? _loadGeneration;
    if (sourceIdx < 0 || sourceIdx >= state.sources.length) return;
    if (activeGeneration != _loadGeneration) return;

    state = state.copyWith(addState: EpisodeStreamState.QUALITY_LOADING);

    try {
      // Build quality options with Auto and all available discrete qualities
      final allQualities = <Map<String, dynamic>>[];
      final primarySrc = state.sources[sourceIdx];
      final streamHeaders = {...?state.headers, ...?primarySrc.headers};

      allQualities.add({
        'quality': 'Auto',
        'url': primarySrc.url,
        'isHls': primarySrc.isM3U8,
        'headers': streamHeaders, // primary source headers
      });

      final qualityLabels = <String>{'Auto'};
      for (final src in state.sources) {
        if (src.url != null &&
            src.url!.isNotEmpty &&
            src.url != primarySrc.url) {
          final qualityLabel = normalizeVideoQualityLabel(src.quality);
          if (qualityLabel == 'Auto' || !qualityLabels.add(qualityLabel)) {
            continue;
          }
          // Each source gets its own merged headers (global + source-specific)
          final srcHeaders = {...?state.headers, ...?src.headers};
          allQualities.add({
            'quality': qualityLabel,
            'url': src.url,
            'isHls': src.isM3U8,
            'headers': srcHeaders,
          });
        }
      }

      // Sort discrete qualities: 1080p > 720p > 480p > 360p
      final discrete = allQualities.skip(1).toList();
      discrete.sort((a, b) {
        final aVal =
            int.tryParse(
              (a['quality'] as String).replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            0;
        final bVal =
            int.tryParse(
              (b['quality'] as String).replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            0;
        return bVal.compareTo(aVal);
      });
      allQualities.removeRange(1, allQualities.length);
      allQualities.addAll(discrete);

      // Pick best match for preferred quality
      final prefQuality = ref.read(playerSettingsProvider).defaultQuality;
      int qIdx = 0;
      if (prefQuality.toLowerCase() != 'auto') {
        final matchIdx = allQualities.indexWhere(
          (q) => (q['quality'] as String).toLowerCase().contains(
            prefQuality.toLowerCase(),
          ),
        );
        if (matchIdx != -1) qIdx = matchIdx;
      }

      AppLogger.d(
        'Opening stream: ${allQualities[qIdx]['quality']} '
        '(${allQualities.length} quality options available)',
      );

      // Always hand the original HLS URL to mpv. Saving a live playlist as a
      // local file freezes its segment window and breaks relative segment URLs;
      // after the cached entries run out mpv stalls and reopens near startAt.
      final selectedOption = allQualities[qIdx];
      final playbackUrl = selectedOption['url'] as String;
      final playbackHeaders =
          selectedOption['headers'] as Map<String, String>? ?? streamHeaders;

      // Do not time out Player.open and immediately open an alternate URL.
      // The first MPV open keeps running after Future.timeout; starting a
      // second open creates two competing loads and the late completion can
      // jump playback back to the episode start. MPV's own network timeout and
      // the visible startup watchdog handle a genuinely stalled connection.
      await _player.open(
        playbackUrl,
        startAt,
        headers: playbackHeaders,
        isHls: selectedOption['isHls'] as bool?,
        mediaId: _epList.mediaId ?? _epList.animeId,
        episode: state.selectedEpisode,
      );

      if (activeGeneration != _loadGeneration) return;

      final autoEnableSubs =
          ref.read(playerSettingsProvider).autoEnableSubtitles;
      final isDub = state.selectedServer?.isDub == true || primarySrc.isDub;
      if (!isDub && autoEnableSubs) {
        int targetSubIdx = state.selectedSubtitleIdx;
        if (targetSubIdx <= 0 || targetSubIdx >= state.subtitles.length) {
          final activeSourceLang =
              LanguageUtils.detectLanguage(
                sourceLang: _srcNotifier.state.activeAnimeSource?.lang,
                title: _epList.animeTitle,
              )?.toLowerCase();
          final langIdx = state.subtitles.indexWhere((s) {
            if (s.lang == null) return false;
            final l = s.lang!.toLowerCase();
            if (activeSourceLang != null &&
                activeSourceLang.isNotEmpty &&
                activeSourceLang != 'all') {
              final shortName =
                  LanguageUtils.getShortName(activeSourceLang).toLowerCase();
              if (l.contains(shortName) || l.contains(activeSourceLang)) {
                return true;
              }
            }
            return l.contains('eng') || l.contains('english');
          });
          targetSubIdx =
              langIdx != -1 ? langIdx : (state.subtitles.length > 1 ? 1 : 0);
        }
        if (targetSubIdx > 0 && targetSubIdx < state.subtitles.length) {
          changeSubtitle(targetSubIdx);
        }
      }

      state = state.copyWith(
        qualityOptions: allQualities,
        selectedSourceIdx: sourceIdx,
        selectedQualityIdx: qIdx,
      );

      // Light pre-fetch next episode metadata / stream after initial playback is rolling
      if (ref.read(playerSettingsProvider).prefetchNextEpisode) {
        Future.delayed(const Duration(seconds: 4), () {
          if (activeGeneration == _loadGeneration && !_isPrefetching) {
            prefetchNextEpisode();
          }
        });
      }

      // In background, extract sub-qualities for M3U8 without delaying playback start
      if (primarySrc.isM3U8) {
        _getQualities(primarySrc, streamHeaders)
            .then((extracted) {
              if (extracted.isNotEmpty) {
                final merged = [
                  {
                    'quality': 'Auto',
                    'url': primarySrc.url,
                    'headers': streamHeaders,
                  },
                  ...extracted.map(
                    (quality) => {
                      ...quality,
                      'quality': normalizeVideoQualityLabel(quality['quality']),
                      'headers': streamHeaders,
                    },
                  ),
                  ...state.qualityOptions.where((q) => q['quality'] != 'Auto'),
                ];
                final seenUrls = <String>{};
                final seenNames = <String>{};
                merged.retainWhere((m) {
                  final u = m['url'] as String?;
                  final q = m['quality'] as String?;
                  if (u == null || seenUrls.contains(u)) return false;
                  if (q != null && q != 'Auto' && seenNames.contains(q)) {
                    return false;
                  }
                  seenUrls.add(u);
                  if (q != null) seenNames.add(q);
                  return true;
                });
                state = state.copyWith(qualityOptions: merged);
              }
            })
            .catchError((e) {
              AppLogger.d('Background quality extraction completed: $e');
            });
      }
    } finally {
      if (activeGeneration == _loadGeneration) {
        state = state.copyWith(removeState: EpisodeStreamState.QUALITY_LOADING);
      }
    }
  }

  Future<BaseSourcesModel?> _fetchSourceData(
    EpisodeDataModel ep, {
    ServerData? server,
    int? generation,
  }) async {
    final activeGeneration = generation ?? _loadGeneration;
    if (activeGeneration != _loadGeneration) return null;

    final playerSettings = ref.read(playerSettingsProvider);
    final isDubRequested = server?.isDub ?? playerSettings.preferDub;
    final effectiveMediaKey = _epList.mediaId ?? _epList.animeId ?? 'unknown';
    final cacheKey =
        '${effectiveMediaKey}_${ep.number}_${_streamSourceKey}_${ep.id}_${server?.id}_${isDubRequested ? "dub" : "sub"}';
    final cached = _sourceCache[cacheKey];
    if (cached != null && !cached.isExpired && cached.data.sources.isNotEmpty) {
      AppLogger.success(
        '⚡ Using cached source data for Episode ${ep.number} (${cached.data.sources.length} sources, 0ms latency)',
      );
      return cached.data;
    }

    BaseSourcesModel? saveAndReturn(BaseSourcesModel? model) {
      if (model != null && model.sources.isNotEmpty) {
        _sourceCache[cacheKey] = _CachedSourceEntry(model);
      }
      return model;
    }

    AppLogger.d(
      'Fetching source data via ${server?.name ?? "Default"} (${isDubRequested ? "DUB" : "SUB"})',
    );

    final provider = _effectiveProvider;
    final currentKey = _effectiveProviderKey;
    final isNative = _isNativeProvider;
    final extensionIsSelected =
        !isNative &&
        _exp.useExtensions &&
        ref.read(sourceProvider).activeAnimeSource != null;
    final isJustAnime =
        currentKey == 'justanime' ||
        (!extensionIsSelected &&
            currentKey == null &&
            provider?.providerName == 'justanime');

    final effectiveAnimeId =
        (isJustAnime &&
                _epList.mediaId != null &&
                int.tryParse(_epList.mediaId!) != null)
            ? _epList.mediaId!
            : (int.tryParse(_epList.animeId ?? '') != null)
            ? _epList.animeId!
            : (_epList.mediaId ?? _epList.animeId ?? '');

    // If JustAnime is active or available, fetch directly with full multi-server & exact intro/outro support!
    if (isJustAnime && provider != null && effectiveAnimeId.isNotEmpty) {
      final category = isDubRequested ? 'dub' : 'sub';
      // The native JustAnime API is keyed by the visible episode number,
      // not an extension-specific episode ID. Using the latter could turn
      // Episode 1 into /episode/2 (or an opaque slug) and leave playback on
      // the startup screen after a 404.
      final targetEpId = ep.number?.toString() ?? '1';
      // The provider already races its internal servers. Do one bounded
      // request here; retrying the same provider three times only turns a
      // clear failure into a 30+ second spinner. The UI exposes explicit
      // Retry and Another server actions.
      for (var attempt = 1; attempt <= 1; attempt++) {
        try {
          state = state.copyWith(
            sourceNotice:
                attempt == 1
                    ? 'Loading from JUSTANIME…'
                    : 'JUSTANIME retry $attempt of 3…',
          );
          final res = await provider
              .getSources(effectiveAnimeId, targetEpId, server?.id, category)
              .timeout(const Duration(seconds: 16));
          if (res.sources.isNotEmpty) {
            state = state.copyWith(sourceNotice: 'Connected to JUSTANIME');
            return saveAndReturn(res);
          }
        } catch (e) {
          AppLogger.w('JustAnime source attempt $attempt failed: $e');
        }
      }
    }

    // Extension episode ids are source-local.  A few Hindi/An1yomi adapters
    // return an episode number as `id` while the actual detail URL is only
    // available from the extension's detail response.  Passing that number
    // straight to getVideoList makes the extension report an empty source
    // list (and the UI falls back to "Needs selection").  Resolve the URL
    // lazily only when the mapped episode does not contain one.
    //
    // Built-in providers never use extension URLs. Searching the active
    // extension for them only burned several seconds (and its own timeouts)
    // before the real fallback providers were even tried.
    final usingExtensionRoute = !_isNativeProvider && _exp.useExtensions;
    final epTargetUrl =
        usingExtensionRoute ? await _resolveExtensionEpisodeUrl(ep) : null;
    if (usingExtensionRoute &&
        epTargetUrl != null &&
        epTargetUrl.isNotEmpty) {
      final extName =
          ref.read(sourceProvider).activeAnimeSource?.name?.toUpperCase() ??
          'EXTENSION';
      state = state.copyWith(sourceNotice: 'Loading from $extName…');
      try {
        final res = await _srcNotifier
            .getSources(
              DEpisode(episodeNumber: ep.number.toString(), url: epTargetUrl),
            )
            .timeout(const Duration(seconds: 30));
        final extractedHeaders =
            res
                .firstWhereOrNull(
                  (v) => v?.headers != null && v!.headers!.isNotEmpty,
                )
                ?.headers ??
            res.firstOrNull?.headers;

        var sources =
            res.where((s) => s != null && s.url.isNotEmpty).map((s) {
              final item = s!;
              final title = item.title?.trim() ?? '';
              final quality = item.quality.trim();
              final cleanQ =
                  title.isEmpty
                      ? (quality.isEmpty ? 'Default' : quality)
                      : (quality.isEmpty ||
                          title == quality ||
                          title.contains(quality))
                      ? title
                      : (quality.contains(title) ? quality : '$title $quality');

              final isDubSource =
                  item.url.toLowerCase().contains('dub') ||
                  item.title?.toLowerCase().contains('dub') == true ||
                  item.quality.toLowerCase().contains('dub');

              return Source(
                url: item.url,
                isM3U8: item.url.contains('.m3u8'),
                quality: cleanQ,
                headers: item.headers ?? extractedHeaders,
                isDub: isDubSource,
                audios:
                    item.audios
                        ?.where((a) => a.file != null && a.file!.isNotEmpty)
                        .map((a) => Subtitle(url: a.file, lang: a.label))
                        .toList(),
              );
            }).toList();

        if (isDubRequested) {
          final dubSources = sources.where((s) => s.isDub).toList();
          if (dubSources.isNotEmpty) sources = dubSources;
        }

        if (sources.isNotEmpty) {
          final allTracks = <Subtitle>[];
          final seenUrls = <String>{};
          final langCount = <String, int>{};

          for (final v in res) {
            if (v?.subtitles != null) {
              for (final t in v!.subtitles!) {
                if (t.file != null && !seenUrls.contains(t.file)) {
                  seenUrls.add(t.file!);
                  String label = t.label?.trim() ?? 'Unknown';
                  final baseKey = label.toLowerCase();
                  langCount[baseKey] = (langCount[baseKey] ?? 0) + 1;

                  // If there are duplicate languages, disambiguate
                  if (langCount[baseKey]! > 1) {
                    if (t.file!.toLowerCase().contains('sign') ||
                        label.toLowerCase().contains('sign')) {
                      label = '$label (Signs & Songs)';
                    } else {
                      label = '$label (Track ${langCount[baseKey]})';
                    }
                  }

                  allTracks.add(
                    Subtitle(url: t.file, lang: label, isSub: true),
                  );
                }
              }
            }
          }

          return saveAndReturn(
            BaseSourcesModel(
              sources: sources,
              headers: extractedHeaders,
              tracks: allTracks,
            ),
          );
        }
      } catch (err) {
        AppLogger.e('Selected extension source fetch failed: $err');
      }
    }
    if (extensionIsSelected) {
      AppLogger.w(
        'Selected extension has no sources for episode ${ep.number}. Trying healthy built-in sources...',
      );
      state = state.copyWith(sourceNotice: 'Selected extension unavailable');
      return null;
    }

    final category = isDubRequested ? 'dub' : 'sub';
    final targetEpId =
        (ep.id != null && ep.id!.isNotEmpty)
            ? ep.id!
            : (ep.number?.toString() ?? '');

    final effectiveProvider = _effectiveProvider;
    // JustAnime was already attempted above with its complete hedged server
    // strategy. Repeating the identical provider call here adds another full
    // timeout window without increasing the chance of finding a source.
    if (effectiveProvider != null && !isJustAnime) {
      // Keep the user's source authoritative and fail fast enough to offer
      // explicit retry/recovery instead of silently changing providers.
      for (var attempt = 1; attempt <= 1; attempt++) {
        try {
          state = state.copyWith(
            sourceNotice:
                attempt == 1
                    ? 'Loading from ${effectiveProvider.providerName.toUpperCase()}…'
                    : '${effectiveProvider.providerName.toUpperCase()} retry $attempt of 3…',
          );
          final res = await effectiveProvider
              .getSources(effectiveAnimeId, targetEpId, server?.id, category)
              .timeout(const Duration(seconds: 12));
          if (res.sources.isNotEmpty) {
            state = state.copyWith(
              sourceNotice:
                  'Connected to ${effectiveProvider.providerName.toUpperCase()}',
            );
            return saveAndReturn(res);
          }
        } catch (e) {
          AppLogger.w(
            '${effectiveProvider.providerName} source attempt $attempt failed: $e',
          );
        }
      }

      // If direct animeId failed (e.g. animeId was an AniList ID or URL), resolve by title
      if (_epList.animeTitle != null && _epList.animeTitle!.isNotEmpty) {
        try {
          AppLogger.w(
            'Resolving anime title on ${effectiveProvider.providerName}: "${_epList.animeTitle}"',
          );
          final searchRes = await effectiveProvider
              .getSearch(_epList.animeTitle!, null, 1)
              .timeout(const Duration(seconds: 8));
          final bestMatches = getBestMatches(
            results: searchRes.results,
            title: _epList.animeTitle!,
            nameSelector: (r) => r.name,
            idSelector: (r) => r.id,
            minThreshold: 0.50,
          );
          final bestId = bestMatches.firstOrNull?.result.id;
          if (bestId != null && bestId != effectiveAnimeId) {
            String resolvedTargetEpId = targetEpId;
            if (effectiveProvider.providerName != 'justanime') {
              try {
                final epListRes = await effectiveProvider
                    .getEpisodes(bestId)
                    .timeout(const Duration(seconds: 8));
                final matchEp = epListRes.episodes?.firstWhereOrNull(
                  (e) => e.number == ep.number,
                );
                if (matchEp?.id != null && matchEp!.id!.isNotEmpty) {
                  resolvedTargetEpId = matchEp.id!;
                }
              } catch (_) {}
            }
            final res = await effectiveProvider
                .getSources(bestId, resolvedTargetEpId, server?.id, category)
                .timeout(const Duration(seconds: 10));
            if (res.sources.isNotEmpty) {
              AppLogger.success(
                'Resolved stream on ${effectiveProvider.providerName}',
              );
              return saveAndReturn(res);
            }
          }
        } catch (e) {
          AppLogger.d('Title recovery on active provider failed: $e');
        }
      }
    }

    return null;
  }

  Future<String?> _resolveExtensionEpisodeUrl(EpisodeDataModel ep) async {
    final direct = ep.url?.trim();
    if (direct != null &&
        direct.isNotEmpty &&
        !RegExp(r'^\d+(?:\.\d+)?$').hasMatch(direct)) {
      return direct;
    }

    final extension = ref.read(sourceProvider).activeAnimeSource;
    final title = _epList.animeTitle?.trim();
    final number = ep.number;
    if (extension == null || title == null || title.isEmpty || number == null) {
      return direct;
    }

    final queries = <String>{
      title,
      title
          .replaceAll(RegExp(r'[:;|/\\_]+'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
      title.replaceFirst(RegExp(r'\s*[-–—].*$'), '').trim(),
    }..removeWhere((q) => q.length < 2);

    try {
      for (final query in queries) {
        final page = await extension.methods
            .search(query, 1, const [])
            .timeout(const Duration(seconds: 6));
        final matches = getBestMatches<DMedia>(
          results: page.list,
          title: title,
          nameSelector: (m) => m.title,
          idSelector: (m) => m.url,
          minThreshold: 0.22,
        );
        for (final match in matches.take(3)) {
          final detail = await extension.methods
              .getDetail(match.result)
              .timeout(const Duration(seconds: 8));
          final chapter = detail.episodes?.firstWhereOrNull((chapter) {
            final parsed = double.tryParse(chapter.episodeNumber);
            if (parsed != null && parsed == number) return true;
            return RegExp(
              r'(?:episode|ep\.?|e)\s*' + number.toString() + r'\b',
              caseSensitive: false,
            ).hasMatch(chapter.name ?? '');
          });
          final url = chapter?.url?.trim();
          if (url != null && url.isNotEmpty) {
            AppLogger.d('Resolved extension episode $number URL from detail');
            return url;
          }
        }
      }
    } catch (error) {
      AppLogger.d('Extension episode URL recovery failed: $error');
    }
    return direct;
  }

  // Used after the selected provider has completed a real bounded attempt and
  // returned no playable sources. Provider-specific anime/episode ids are
  // rematched before extraction, preventing wrong-episode fallbacks.
  Future<BaseSourcesModel?> _fetchFallbackNativeSourceData(
    EpisodeDataModel ep,
    String category, {
    int? generation,
    Set<String> excludedProviderKeys = const {},
  }) async {
    final activeGeneration = generation ?? _loadGeneration;
    if (activeGeneration != _loadGeneration) return null;

    final registry = ref.read(animeSourceRegistryProvider);
    final health = ref.read(animeSourceHealthProvider).asData?.value;
    bool isAvailable(String key) =>
        (health?[key]?['status'] as String?) != 'offline';
    final currentKey = _effectiveProviderKey;
    final targetEpId =
        (ep.id != null && ep.id!.isNotEmpty)
            ? ep.id!
            : (ep.number?.toString() ?? '1');

    final cleanTitle =
        (_epList.animeTitle ?? '')
            .replaceAll(':', ' ')
            .replaceAll('-', ' ')
            .replaceAll(RegExp(r'[^\w\s]'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

    Future<BaseSourcesModel?> resolveFromKey(String altKey) async {
      try {
        if (activeGeneration != _loadGeneration) return null;
        final altProvider = registry.get(altKey);
        if (altProvider == null) return null;
        AppLogger.w('Trying provider for stream: $altKey');

        final searchCacheKey = '$altKey:$cleanTitle';
        String? altMatchId =
            (altKey == 'justanime' &&
                    _epList.mediaId != null &&
                    int.tryParse(_epList.mediaId!) != null)
                ? _epList.mediaId
                : _animeSearchMatchCache[searchCacheKey];
        if (altMatchId == null) {
          final altSearch = await altProvider
              .getSearch(
                cleanTitle.isNotEmpty ? cleanTitle : (_epList.animeTitle ?? ''),
                null,
                1,
              )
              .timeout(const Duration(seconds: 8));
          if (activeGeneration != _loadGeneration) return null;

          final bestMatches = getBestMatches(
            results: altSearch.results,
            title: _epList.animeTitle ?? cleanTitle,
            nameSelector: (r) => r.name,
            idSelector: (r) => r.id,
            minThreshold: 0.55,
          );
          altMatchId = bestMatches.firstOrNull?.result.id;
          if (altMatchId != null) {
            _animeSearchMatchCache[searchCacheKey] = altMatchId;
          }
        }
        if (altMatchId == null) return null;

        String resolvedEpId = ep.number?.toString() ?? targetEpId;
        if (altProvider.providerName != 'justanime') {
          try {
            final episodeCacheKey = '$altKey:$altMatchId';
            var altEpsList = _animeEpisodesCache[episodeCacheKey];
            if (altEpsList == null) {
              final altEps = await altProvider
                  .getEpisodes(
                    altMatchId,
                    anilistId: _epList.mediaId,
                    malId: _epList.malId?.toString(),
                  )
                  .timeout(const Duration(seconds: 8));
              if (activeGeneration != _loadGeneration) return null;
              altEpsList = altEps.episodes;
              if (altEpsList != null) {
                _animeEpisodesCache[episodeCacheKey] = altEpsList;
              }
            }
            // A catalogue entry that lists far more episodes than the list
            // the user is looking at is a different season / the whole
            // franchise with absolute numbering. Episode N there is another
            // episode entirely, so never stream from it.
            final listedCount = _epList.episodes.length;
            final altCount = altEpsList?.length ?? 0;
            if (listedCount > 0 && altCount > (listedCount * 1.5).ceil() + 2) {
              AppLogger.w(
                'Skipping $altKey: it lists $altCount episodes while this '
                'title has $listedCount (probably another season or part)',
              );
              return null;
            }
            final targetEp = altEpsList?.firstWhereOrNull(
              (e) => e.number == ep.number,
            );
            // Never silently fall back to episode 1 when the requested number
            // is missing. That could play a valid stream from the wrong
            // episode/title and was the root of GitHub issue #35.
            if (targetEp == null) return null;
            resolvedEpId = targetEp.id ?? resolvedEpId;
          } catch (_) {}
        }

        if (activeGeneration != _loadGeneration) return null;
        final altSources = await altProvider
            .getSources(altMatchId, resolvedEpId, null, category)
            .timeout(const Duration(seconds: 10));
        if (activeGeneration != _loadGeneration) return null;
        if (altSources.sources.isNotEmpty) {
          AppLogger.success('Provider $altKey found sources!');
          state = state.copyWith(
            sourceNotice: 'Switched to ${altKey.toUpperCase()}',
          );
          ref
              .read(episodeListProvider.notifier)
              .setResolvedProvider(altKey, animeId: altMatchId);
          return altSources;
        }
      } catch (e) {
        AppLogger.d('Provider $altKey stream failed: $e');
      }
      return null;
    }

    // 1. If JustAnime is the active provider and not excluded, try it first
    if (currentKey == 'justanime' &&
        !excludedProviderKeys.contains('justanime') &&
        registry.has('justanime')) {
      final justResult = await resolveFromKey('justanime');
      if (justResult != null && justResult.sources.isNotEmpty) {
        return justResult;
      }
    }

    // 2. Auto-failover order for alternative pre-installed native providers
    final candidateKeys = <String>[
      if (registry.has('hianime') &&
          isAvailable('hianime') &&
          currentKey != 'hianime' &&
          !excludedProviderKeys.contains('hianime'))
        'hianime',
      if (registry.has('anikoto') &&
          isAvailable('anikoto') &&
          currentKey != 'anikoto' &&
          !excludedProviderKeys.contains('anikoto'))
        'anikoto',
      if (registry.has('justanime') &&
          isAvailable('justanime') &&
          currentKey != 'justanime' &&
          !excludedProviderKeys.contains('justanime'))
        'justanime',
      ...registry.keys.where(
        (k) =>
            k != currentKey &&
            isAvailable(k) &&
            !excludedProviderKeys.contains(k) &&
            k != 'hianime' &&
            k != 'anikoto' &&
            k != 'justanime',
      ),
    ];

    if (candidateKeys.isEmpty) return null;

    final result = Completer<BaseSourcesModel?>();
    var remaining = candidateKeys.length;

    for (final altKey in candidateKeys) {
      () async {
        try {
          if (activeGeneration != _loadGeneration) return;
          final res = await resolveFromKey(altKey);
          if (res != null && res.sources.isNotEmpty && !result.isCompleted) {
            AppLogger.success(
              'Auto-failover to $altKey succeeded with ${res.sources.length} sources',
            );
            result.complete(res);
          }
        } catch (_) {
        } finally {
          remaining--;
          if (remaining <= 0 && !result.isCompleted) {
            result.complete(null);
          }
        }
      }();
    }

    state = state.copyWith(
      sourceNotice:
          'Selected source did not respond. Checking available alternatives…',
    );
    return result.future.timeout(
      const Duration(seconds: 16),
      onTimeout: () => null,
    );
  }

  Future<List<Map<String, dynamic>>> _getQualities(
    Source src,
    Map<String, String>? headers,
  ) async {
    if (src.url == null) return [];
    if (!src.isM3U8) {
      return [
        {'quality': src.quality ?? 'Default', 'url': src.url},
      ];
    }

    try {
      AppLogger.d('Extracting M3U8 qualities...');
      return await extractor.extractQualities(src.url!, headers ?? {}, true);
    } catch (e, stack) {
      AppLogger.e(
        'Quality extraction failed, falling back to default',
        e,
        stack,
      );
      return [
        {'quality': src.quality ?? 'Default', 'url': src.url},
      ];
    }
  }

  void _showLoading(BuildContext context) => showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );

  void _showSnack(
    BuildContext context,
    String msg, {
    bool showDownloadsAction = false,
    String? downloadId,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        content:
            showDownloadsAction
                ? Row(
                  children: [
                    Expanded(child: LocalizedText(msg)),
                    TextButton(
                      onPressed: () {
                        messenger.hideCurrentSnackBar();
                        UIHelper.exitImmersiveMode();
                        UIHelper.forcePortrait();
                        routerConfig.push('/downloads');
                      },
                      child: const LocalizedText('View Downloads'),
                    ),
                  ],
                )
                : LocalizedText(msg),
        behavior: SnackBarBehavior.floating,
        action:
            showDownloadsAction
                ? SnackBarAction(
                  label: downloadId == null ? 'View Downloads' : 'Cancel',
                  onPressed: () {
                    messenger.hideCurrentSnackBar();
                    if (downloadId == null) {
                      UIHelper.exitImmersiveMode();
                      UIHelper.forcePortrait();
                      routerConfig.push('/downloads');
                    } else {
                      ref
                          .read(downloadsProvider.notifier)
                          .cancelDownload(downloadId);
                    }
                  },
                )
                : null,
      ),
    );
  }
}
