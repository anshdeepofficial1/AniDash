// ignore_for_file: curly_braces_in_flow_control_structures
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ani_dash/core/models/universal/universal_news.dart';
import 'package:ani_dash/data/hive/models/anime_watch_progress_model.dart';
import 'package:ani_dash/core/utils/app_logger.dart';

import 'package:ani_dash/main.dart';
import 'package:ani_dash/core/models/anime/page_model.dart';
import 'package:ani_dash/core/models/universal/universal_media.dart';
import 'package:ani_dash/core/models/universal/universal_page_response.dart';
import 'package:ani_dash/core/repositories/watch_progress_repository.dart';
import 'package:ani_dash/core/models/universal/universal_media_list_entry.dart';
import 'package:ani_dash/core/utils/cloud_watch_progress_sync.dart';
import 'package:ani_dash/features/home/model/home_section.dart';
import 'package:ani_dash/shared/providers/settings/home_layout_notifier.dart';
import 'package:ani_dash/features/home/view/widget/continue_section.dart';
import 'package:ani_dash/features/home/view_model/homepage_notifier.dart';
import 'package:ani_dash/features/home/view/widget/header_section.dart';
import 'package:ani_dash/features/home/view/widget/home_section.dart';
import 'package:ani_dash/features/home/view/widget/spotlight_section.dart';
import 'package:ani_dash/features/browse/view/section_screen.dart';
import 'package:ani_dash/shared/providers/anime_repo_provider.dart';
import 'package:ani_dash/features/news/view_model/news_provider.dart';
import 'package:ani_dash/features/watchlist/view_model/watchlist_notifier.dart';
import 'package:ani_dash/shared/auth/providers/auth_notifier.dart';
import 'package:ani_dash/shared/providers/continue_watching_dismissed_provider.dart';
import 'package:ani_dash/shared/providers/settings/notification_settings_notifier.dart';
import 'package:go_router/go_router.dart';
import 'package:ani_dash/shared/providers/settings/ui_notifier.dart';
import 'package:ani_dash/shared/ui/adaptive_media_skeleton.dart';
import 'package:ani_dash/core/services/feedback_service.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';
import 'package:ani_dash/features/rewind/rewind_service.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  late final ProviderSubscription<AsyncValue<List<UniversalNews>>>
  _newsListener;
  late final ProviderSubscription<AuthState> _authListener;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setAppOpenStatus(true);
    _setupAuthListener();
    _setupNewsListener();
    Future.microtask(() {
      if (!mounted) return;
      ref.read(homepageProvider.notifier).initialize();
      Future.delayed(const Duration(milliseconds: 700), () async {
        if (!mounted || !RewindService.isActive) return;
        final seen = sharedPrefs.getBool(RewindService.campaignKey) ?? false;
        if (!seen) {
          await sharedPrefs.setBool(RewindService.campaignKey, true);
          if (mounted) context.push('/rewind');
        }
      });
      final auth = ref.read(authProvider);
      if (auth.isAniListAuthenticated || auth.isMalAuthenticated) {
        _syncAccountWatchProgress();
      }
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) {
          FeedbackService().checkForNewIssuesAndNotify();
        }
      });
    });
  }

  void _setupAuthListener() {
    _authListener = ref.listenManual(authProvider, (previous, next) {
      if (!mounted) return;
      final wasAuthed =
          (previous?.isAniListAuthenticated ?? false) ||
          (previous?.isMalAuthenticated ?? false);
      final isAuthed = next.isAniListAuthenticated || next.isMalAuthenticated;
      if (!wasAuthed && isAuthed) {
        AppLogger.i('Auth restored/ready, triggering account sync...');
        _syncAccountWatchProgress();
      }
    });
  }

  void _setupNewsListener() {
    _newsListener = ref.listenManual(newsProvider, (previous, next) {
      if (!ref.read(notificationSettingsProvider).enableNews) return;
      if (previous is AsyncData && next is AsyncData) {
        if (!mounted) return;
        final router = GoRouter.of(context);
        final String currentLocation =
            router.routerDelegate.currentConfiguration.last.matchedLocation;
        const mainTabs = {'/', '/browse', '/downloads', '/watchlist'};

        if (!mainTabs.contains(currentLocation)) return;

        final oldList = previous?.value ?? [];
        final newList = next.value ?? [];
        final oldUrls = oldList.map((e) => e.url).toSet();
        final newItems =
            newList.where((e) => !oldUrls.contains(e.url)).toList();

        if (newItems.isNotEmpty) {
          final count = newItems.length;
          final message =
              count == 1
                  ? 'New Article: ${newItems.first.title ?? "Check it out!"}'
                  : '$count New Articles Available!';

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: LocalizedText(message),
              action: SnackBarAction(
                label: 'VIEW',
                onPressed: () => context.push('/news'),
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _setAppOpenStatus(false);
    _authListener.close();
    _newsListener.close();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // let background tasks know if we're actually looking at the app
  Future<void> _setAppOpenStatus(bool isOpen) async {
    await sharedPrefs.setBool('is_app_open', isOpen);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isOpen = state == AppLifecycleState.resumed;
    _setAppOpenStatus(isOpen);
    if (isOpen) {
      _syncAccountWatchProgress();
    }
  }

  Future<void> _syncAccountWatchProgress() async {
    try {
      final auth = ref.read(authProvider);
      if (!auth.isAniListAuthenticated && !auth.isMalAuthenticated) return;

      final statusQuery = auth.isMalAuthenticated ? 'watching' : 'CURRENT';

      // Also trigger watchlistProvider to fetch watching list in background
      ref.read(watchlistProvider.notifier).fetchListForStatus(statusQuery);

      final repo = ref.read(animeRepositoryProvider);
      final response = await repo.getUserAnimeList(
        type: 'ANIME',
        status: statusQuery,
        page: 1,
        perPage: 50,
      );

      if (response.data.isEmpty) return;

      final progressRepo = ref.read(watchProgressRepositoryProvider);

      for (final entry in response.data) {
        final media = entry.media;
        final mediaId = media.id;
        final watchedCount = entry.progress > 0 ? entry.progress : 0;
        final totalEpisodes = media.episodes ?? 0;
        final nextEpisode =
            (totalEpisodes > 0 && watchedCount >= totalEpisodes)
                ? totalEpisodes
                : (watchedCount > 0 ? watchedCount + 1 : 1);

        final local = progressRepo.getProgress(mediaId);
        final checkpoint = CloudWatchProgressSync.parseNotes(entry.notes);
        final hasRemotePartial = CloudWatchProgressSync.isPartialCheckpoint(
          trackerProgress: watchedCount,
          notesEpisode: checkpoint?.episode,
          notesSeconds: checkpoint?.seconds ?? 0,
          notesDuration: checkpoint?.duration ?? 0,
        );
        // A full-duration checkpoint explicitly confirms completion on another
        // device. Do not mistake it for the legacy eager episode-count update.
        final confirmedCompleted =
            checkpoint != null &&
            checkpoint.duration > 0 &&
            checkpoint.seconds >= checkpoint.duration &&
            checkpoint.episode <= watchedCount;
        bool confirmedByCloud(int episode) =>
            confirmedCompleted && checkpoint.episode >= episode;

        // A remote tracker only stores a whole episode number; it cannot
        // represent an in-progress local playback position. Keep the newest
        // genuinely unfinished local episode authoritative so a partially
        // watched E264 (for example 18/23 minutes) is not overwritten as
        // completed and replaced by E265 during the home-page sync.
        EpisodeProgress? unfinishedLocalEpisode;
        if (local != null) {
          for (final episode in local.episodesProgress.values) {
            final position = episode.progressInSeconds ?? 0;
            final isUnfinished =
                position > 0 && !isEpisodeProgressEffectivelyComplete(episode);
            // Older builds could eagerly send the currently-playing episode
            // number to the tracker. Keep a fresh local partial for that same
            // episode authoritative so 10 seconds of E5 cannot become E6.
            final watchedAt = episode.watchedAt;
            final isFresh =
                watchedAt != null &&
                DateTime.now().difference(watchedAt).abs() <
                    const Duration(hours: 6);
            final isEligible =
                episode.episodeNumber >= nextEpisode ||
                (episode.episodeNumber == watchedCount && isFresh);
            if (!isUnfinished ||
                !isEligible ||
                confirmedByCloud(episode.episodeNumber)) {
              continue;
            }
            final currentTime =
                unfinishedLocalEpisode?.watchedAt ?? DateTime(0);
            final candidateTime = episode.watchedAt ?? DateTime(0);
            if (unfinishedLocalEpisode == null ||
                candidateTime.isAfter(currentTime)) {
              unfinishedLocalEpisode = episode;
            }
          }
        }

        // If local progress is already ahead of remote tracker, keep local
        if (local != null &&
            local.currentEpisode > nextEpisode &&
            !(hasRemotePartial &&
                checkpoint!.episode >= local.currentEpisode)) {
          continue;
        }

        // Only protect an unfinished local session if the user is currently
        // on or ahead of nextEpisode. If watchedCount >= local.currentEpisode,
        // the user watched ahead on another device (e.g. mobile), so local must advance!
        if (local != null && local.currentEpisode >= nextEpisode) {
          final localEpisode = local.episodesProgress[local.currentEpisode];
          final localPosition = localEpisode?.progressInSeconds ?? 0;
          final hasUnfinishedLocalEpisode =
              localEpisode != null &&
              localPosition > 0 &&
              !isEpisodeProgressEffectivelyComplete(localEpisode);
          if (hasUnfinishedLocalEpisode &&
              !confirmedByCloud(local.currentEpisode) &&
              !hasRemotePartial) {
            continue;
          }
        }

        final episodesMap = Map<int, EpisodeProgress>.from(
          local?.episodesProgress ?? {},
        );

        for (int i = 1; i <= watchedCount; i++) {
          final existing = episodesMap[i];
          // Remote progress is authoritative for every completed episode.
          // Keeping an older local partial here caused EP1/EP2 to reappear
          // after another device had already advanced the tracker to EP4.
          if (existing == null || !existing.isCompleted) {
            episodesMap[i] = EpisodeProgress(
              episodeNumber: i,
              episodeTitle: existing?.episodeTitle ?? 'Episode $i',
              episodeThumbnail: existing?.episodeThumbnail,
              progressInSeconds: existing?.durationInSeconds ?? 1440,
              durationInSeconds: existing?.durationInSeconds ?? 1440,
              isCompleted: true,
              watchedAt: existing?.watchedAt ?? DateTime.now(),
            );
          }
        }

        final title =
            media.title.english ??
            media.title.romaji ??
            media.title.native ??
            '';
        final cover =
            media.highResCoverImage.isNotEmpty
                ? media.highResCoverImage
                : media.highResCoverImage;

        if (hasRemotePartial && checkpoint != null) {
          final existing = episodesMap[checkpoint.episode];
          episodesMap[checkpoint.episode] = EpisodeProgress(
            episodeNumber: checkpoint.episode,
            episodeTitle:
                existing?.episodeTitle ?? 'Episode ${checkpoint.episode}',
            episodeThumbnail: existing?.episodeThumbnail,
            progressInSeconds: checkpoint.seconds,
            durationInSeconds:
                checkpoint.duration > 0 ? checkpoint.duration : 1440,
            isCompleted: false,
            watchedAt: DateTime.now(),
          );
        }

        final targetEpNum =
            hasRemotePartial
                ? checkpoint!.episode
                : (unfinishedLocalEpisode?.episodeNumber ?? nextEpisode);
        if (local != null &&
            local.currentEpisode == targetEpNum &&
            local.episodesProgress.length >= watchedCount &&
            !confirmedCompleted &&
            !hasRemotePartial &&
            watchedCount > 0) {
          continue;
        }

        final isRemoteAhead =
            local == null ||
            watchedCount >= local.currentEpisode ||
            (hasRemotePartial && checkpoint!.episode >= local.currentEpisode);
        final effectiveLastPlayedAt =
            isRemoteAhead
                ? DateTime.now()
                : (local.lastPlayedAt ?? DateTime.now());
        final isCompleted =
            (totalEpisodes > 0 && watchedCount >= totalEpisodes) ||
            entry.status.toLowerCase() == 'completed';

        final updated = (local ??
                AnimeWatchProgressEntry(
                  animeId: mediaId,
                  animeTitle: title,
                  animeFormat: media.format,
                  animeCover: cover,
                  totalEpisodes: media.episodes ?? 0,
                  episodesProgress: episodesMap,
                  lastUpdated: DateTime.now(),
                  lastPlayedAt: effectiveLastPlayedAt,
                  currentEpisode: nextEpisode,
                  status: isCompleted ? 'completed' : 'watching',
                ))
            .copyWith(
              episodesProgress: episodesMap,
              currentEpisode:
                  unfinishedLocalEpisode?.episodeNumber ?? nextEpisode,
              lastPlayedAt: effectiveLastPlayedAt,
              lastUpdated: DateTime.now(),
              status: isCompleted ? 'completed' : 'watching',
              animeTitle: title.isNotEmpty ? title : null,
              animeCover: cover.isNotEmpty ? cover : null,
            );

        await progressRepo.saveProgress(updated);
      }
    } catch (e) {
      AppLogger.e('Error syncing account watch progress: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(homepageProvider);
    final layout = ref.watch(homeLayoutProvider);
    final sections = layout.where((s) => s.enabled).toList();

    final isDesktop = MediaQuery.sizeOf(context).width > 800;

    if (state.isLoading && state.homePage == null) {
      return Scaffold(
        body: ListView(
          padding: const EdgeInsets.only(top: 10, bottom: 100),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: HeaderSection(isDesktop: isDesktop),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: _ContinueWatchingSection(),
            ),
            const _HomeLoadingSkeleton(),
          ],
        ),
      );
    }

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            ref.read(homepageProvider.notifier).fetchHomePage(force: true),
            _syncAccountWatchProgress(),
          ]);
          // Re-read the local progress stream so Continue Watching reflects
          // marks/syncs made on another device immediately after refresh.
          ref.invalidate(watchProgressStreamProvider);
        },
        child: Stack(
          children: [
            ListView.builder(
              padding: const EdgeInsets.only(top: 10),
              itemCount: sections.length + 2,
              itemBuilder: (context, index) {
                if (index == 0)
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: HeaderSection(isDesktop: isDesktop),
                  );

                // bottom spacer so the nav bar doesn't choke the content
                if (index == sections.length + 1)
                  return const SizedBox(height: 80);

                final section = sections[index - 1];

                // Continue Watching section runs independently from remote homePage API
                if (section.type == HomeSectionType.continueWatching) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: _ContinueWatchingSection(),
                  );
                }

                if (state.error != null)
                  return Center(child: LocalizedText('Error: ${state.error}'));

                final home = state.homePage;
                if (home == null) return const SizedBox.shrink();

                return _HomeSectionRenderer(section: section, home: home);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeLoadingSkeleton extends StatelessWidget {
  const _HomeLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SkeletonBox(height: 210, radius: 20),
          SizedBox(height: 28),
          _SkeletonBox(width: 170, height: 24),
          SizedBox(height: 14),
          _SkeletonCardRow(),
          SizedBox(height: 28),
          _SkeletonBox(width: 140, height: 24),
          SizedBox(height: 14),
          _SkeletonCardRow(),
        ],
      ),
    );
  }
}

class _SkeletonCardRow extends ConsumerWidget {
  const _SkeletonCardRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(uiSettingsProvider).cardStyle;
    final size = mode.getDimensions(context);
    return SizedBox(
      height: size.height,
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        scrollDirection: Axis.horizontal,
        itemCount: (MediaQuery.sizeOf(context).width / size.width).ceil() + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder:
            (_, index) => SizedBox(
              width: size.width,
              height: size.height,
              child: AdaptiveMediaSkeleton(size: size),
            ),
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({this.width, required this.height, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

//  handles the switching logic so the main build isn't a mess
class _HomeSectionRenderer extends ConsumerWidget {
  final HomeSection section;
  final HomePage home;

  const _HomeSectionRenderer({required this.section, required this.home});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (section.type) {
      case HomeSectionType.spotlight:
        final spotlight =
            home.trendingAnime.data.isNotEmpty
                ? home.trendingAnime.data
                : home.popularAnime.data.take(25).toList();
        return SpotlightSection(
          spotlightAnime: spotlight.isEmpty ? null : spotlight,
        );

      case HomeSectionType.continueWatching:
        return const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: _ContinueWatchingSection(),
        );

      case HomeSectionType.standard:
        final mediaResponse = _getStandardMedia(section.dataId, home);
        if (mediaResponse == null || mediaResponse.data.isEmpty)
          return const SizedBox.shrink();
        return HomeSectionWidget(
          title: section.title,
          mediaList: mediaResponse.data,
          onTitleTap: () {
            final repo = ref.read(animeRepositoryProvider);
            final fetcher = switch (section.dataId) {
              'trending' => repo.getTrendingAnime,
              'popular' => repo.getPopularAnime,
              'top_rated' => repo.getTopRatedAnime,
              'recently_updated' => repo.getRecentlyUpdatedAnime,
              'upcoming' => repo.getUpcomingAnime,
              'most_favorite' => repo.getMostFavoriteAnime,
              _ => null,
            };
            if (fetcher != null) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder:
                      (_) => SectionScreen(
                        title: section.title,
                        fetchItems: fetcher,
                        ranked: section.dataId == 'trending',
                      ),
                ),
              );
            }
          },
        );

      case HomeSectionType.watchlist:
        return _WatchlistHomeSection(
          title: section.title,
          status: section.dataId!,
        );
    }
  }

  // mapping the dynamic data IDs to the actual home page lists
  UniversalPageResponse<UniversalMedia>? _getStandardMedia(
    String? id,
    HomePage home,
  ) {
    return switch (id) {
      'trending' => home.trendingAnime,
      'popular' => home.popularAnime,
      'most_favorite' => home.mostFavoriteAnime,
      'most_watched' => home.mostWatchedAnime,
      'top_rated' => home.topRatedAnime,
      'recently_updated' => home.recentlyUpdated,
      'upcoming' => home.upcomingAnime,
      _ => null,
    };
  }
}

class _WatchlistHomeSection extends ConsumerStatefulWidget {
  final String title;
  final String status;

  const _WatchlistHomeSection({required this.title, required this.status});

  @override
  ConsumerState<_WatchlistHomeSection> createState() =>
      _WatchlistHomeSectionState();
}

class _WatchlistHomeSectionState extends ConsumerState<_WatchlistHomeSection> {
  @override
  void initState() {
    super.initState();
    _fetchListIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _WatchlistHomeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status) {
      _fetchListIfNeeded();
    }
  }

  void _fetchListIfNeeded() {
    final state = ref.read(watchlistProvider);
    final list = state.listFor(widget.status);

    if (list.isEmpty && !state.loadingStatuses.contains(widget.status)) {
      ref.read(watchlistProvider.notifier).fetchListForStatus(widget.status);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(
      watchlistProvider.select((state) => state.listFor(widget.status)),
    );

    if (list.isEmpty) {
      return const SizedBox.shrink();
    }

    return HomeSectionWidget(
      title: widget.title,
      mediaList: list.map((e) => e.media).toList(),
    );
  }
}

final sortedWatchProgressProvider =
    Provider<AsyncValue<List<AnimeWatchProgressEntry>>>((ref) {
      return ref.watch(watchProgressStreamProvider).whenData((list) {
        if (list.isEmpty) return [];
        return list
            .whereType<AnimeWatchProgressEntry>()
            .where((e) => !e.isAdult)
            .toList()
          ..sort(AnimeWatchProgressEntry.compareByRecency);
      });
    });

class _ContinueWatchingSection extends ConsumerWidget {
  const _ContinueWatchingSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final sortedAsync = ref.watch(sortedWatchProgressProvider);
    final watchlist = ref.watch(watchlistProvider);
    final watchingStatus = auth.isMalAuthenticated ? 'watching' : 'CURRENT';
    final dismissedIds = ref.watch(continueWatchingDismissedProvider);
    final cloudWatching =
        watchlist
            .listFor(watchingStatus)
            .where((c) => !dismissedIds.contains(c.media.id))
            .toList();

    AnimeWatchProgressEntry createCloudProgressEntry(
      UniversalMediaListEntry cloudItem,
    ) {
      final media = cloudItem.media;
      final parsed = CloudWatchProgressSync.parseNotes(cloudItem.notes);
      final targetProgress = CloudWatchProgressSync.resolveContinueEpisode(
        trackerProgress: cloudItem.progress,
        notesEpisode: parsed?.episode,
        notesSeconds: parsed?.seconds ?? 0,
        notesDuration: parsed?.duration ?? 0,
        totalEpisodes: media.episodes ?? 0,
      );
      final notesBelongToTarget = parsed?.episode == targetProgress;
      final progressSec = notesBelongToTarget ? (parsed?.seconds ?? 0) : 0;
      final durationSec = parsed?.duration ?? 1440;

      final episodesMap = <int, EpisodeProgress>{};
      for (int i = 1; i <= cloudItem.progress; i++) {
        episodesMap[i] = EpisodeProgress(
          episodeNumber: i,
          episodeTitle: 'Episode $i',
          episodeThumbnail: media.highResCoverImage,
          progressInSeconds: 1440,
          durationInSeconds: 1440,
          isCompleted: true,
          watchedAt: DateTime.fromMillisecondsSinceEpoch(0),
        );
      }
      episodesMap[targetProgress] = EpisodeProgress(
        episodeNumber: targetProgress,
        episodeTitle: 'Episode $targetProgress',
        episodeThumbnail: media.highResCoverImage,
        progressInSeconds: progressSec,
        durationInSeconds: durationSec,
        isCompleted: false,
        watchedAt: DateTime.fromMillisecondsSinceEpoch(0),
      );

      return AnimeWatchProgressEntry(
        animeId: media.id,
        animeTitle:
            media.title.english ??
            media.title.romaji ??
            media.title.native ??
            '',
        animeFormat: media.format,
        animeCover: media.highResCoverImage,
        totalEpisodes: media.episodes ?? 0,
        episodesProgress: episodesMap,
        lastUpdated: DateTime.fromMillisecondsSinceEpoch(0),
        currentEpisode: targetProgress,
        status: 'watching',
      );
    }

    return sortedAsync.when(
      data: (sorted) {
        final Map<String, AnimeWatchProgressEntry> merged = {};
        for (final entry in sorted) {
          if (!dismissedIds.contains(entry.animeId)) {
            merged[entry.animeId] = entry;
          }
        }

        // Merge cloud watching items. Tracker progress wins over stale local
        // episodes, while a genuinely later local partial session stays.
        for (final cloudItem in cloudWatching) {
          final media = cloudItem.media;
          final cloudEntry = createCloudProgressEntry(cloudItem);
          final local = merged[media.id];
          if (local == null) {
            merged[media.id] = cloudEntry;
          } else {
            // Trackers only store whole episode counts and may be one episode
            // ahead while a local position sync is still settling. Never let
            // that transient value replace a fresh, genuinely unfinished local
            // episode; otherwise Continue Watching jumps ahead or disappears.
            final freshLocalPartial = local.episodesProgress.values.any((ep) {
              final watchedAt = ep.watchedAt;
              final position = ep.progressInSeconds ?? 0;
              return position > 0 &&
                  !isEpisodeProgressEffectivelyComplete(ep) &&
                  watchedAt != null &&
                  DateTime.now().difference(watchedAt).abs() <
                      const Duration(hours: 24);
            });
            final checkpoint = CloudWatchProgressSync.parseNotes(
              cloudItem.notes,
            );
            final hasRemotePartial = CloudWatchProgressSync.isPartialCheckpoint(
              trackerProgress: cloudItem.progress,
              notesEpisode: checkpoint?.episode,
              notesSeconds: checkpoint?.seconds ?? 0,
              notesDuration: checkpoint?.duration ?? 0,
            );
            final confirmedCompleted =
                checkpoint != null &&
                checkpoint.duration > 0 &&
                checkpoint.seconds >= checkpoint.duration &&
                checkpoint.episode <= cloudItem.progress &&
                checkpoint.episode >= local.currentEpisode;
            final cloudOnlyOneAhead =
                cloudEntry.currentEpisode <= local.currentEpisode + 1;
            final targetEp =
                (hasRemotePartial ||
                        (local.currentEpisode < cloudEntry.currentEpisode &&
                            !(freshLocalPartial &&
                                cloudOnlyOneAhead &&
                                !confirmedCompleted)))
                    ? cloudEntry.currentEpisode
                    : local.currentEpisode;

            final mergedEpisodes = Map<int, EpisodeProgress>.from(
              local.episodesProgress,
            );
            for (final entry in cloudEntry.episodesProgress.entries) {
              if (hasRemotePartial && entry.key == cloudEntry.currentEpisode) {
                // Exact website/app checkpoint is newer cloud state and must
                // replace a stale local timestamp for the same episode.
                mergedEpisodes[entry.key] = entry.value;
              } else if (confirmedCompleted &&
                  entry.key <= cloudItem.progress &&
                  entry.value.isCompleted) {
                mergedEpisodes[entry.key] = entry.value;
              } else {
                mergedEpisodes.putIfAbsent(entry.key, () => entry.value);
              }
            }

            final localUpdated = local.lastUpdated;
            final cloudUpdated = cloudEntry.lastUpdated;
            final effectiveUpdated =
                (localUpdated != null && cloudUpdated != null)
                    ? (localUpdated.isAfter(cloudUpdated)
                        ? localUpdated
                        : cloudUpdated)
                    : (localUpdated ?? cloudUpdated);

            merged[media.id] = local.copyWith(
              currentEpisode: targetEp,
              episodesProgress: mergedEpisodes,
              lastUpdated: effectiveUpdated,
            );
          }
        }

        final combinedList =
            merged.values.toList()
              ..sort(AnimeWatchProgressEntry.compareByRecency);

        if (combinedList.isEmpty) return const SizedBox.shrink();
        return ContinueSection(allProgress: combinedList.take(15).toList());
      },
      loading: () {
        List<AnimeWatchProgressEntry> syncList = [];
        try {
          syncList =
              ref
                  .read(watchProgressRepositoryProvider)
                  .getAllProgress()
                  .where((e) => !dismissedIds.contains(e.animeId))
                  .toList()
                ..sort(AnimeWatchProgressEntry.compareByRecency);
        } catch (_) {}
        if (syncList.isNotEmpty) {
          return ContinueSection(allProgress: syncList.take(15).toList());
        }

        if (cloudWatching.isNotEmpty) {
          final synthetic =
              cloudWatching
                  .map<AnimeWatchProgressEntry>(createCloudProgressEntry)
                  .toList();
          return ContinueSection(allProgress: synthetic.take(15).toList());
        }
        return const SizedBox.shrink();
      },
      error: (_, _) {
        List<AnimeWatchProgressEntry> syncList = [];
        try {
          syncList =
              ref
                  .read(watchProgressRepositoryProvider)
                  .getAllProgress()
                  .where((e) => !dismissedIds.contains(e.animeId))
                  .toList()
                ..sort(AnimeWatchProgressEntry.compareByRecency);
        } catch (_) {}
        if (syncList.isNotEmpty) {
          return ContinueSection(allProgress: syncList.take(15).toList());
        }

        if (cloudWatching.isNotEmpty) {
          final synthetic =
              cloudWatching
                  .map<AnimeWatchProgressEntry>(createCloudProgressEntry)
                  .toList();
          return ContinueSection(allProgress: synthetic.take(15).toList());
        }
        return const SizedBox.shrink();
      },
    );
  }
}
