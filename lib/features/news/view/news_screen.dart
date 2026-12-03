import 'package:ani_dash/core/constants/anidash_social.dart';
import 'package:ani_dash/core/models/universal/universal_news.dart';
import 'package:ani_dash/features/news/view/widgets/instagram_news_card.dart';
import 'package:ani_dash/features/news/view/widgets/news_card.dart';
import 'package:ani_dash/features/news/view/widgets/news_compact_card.dart';
import 'package:ani_dash/features/news/view_model/news_provider.dart';
import 'package:ani_dash/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax/iconsax.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

enum _NewsViewMode { cards, list, compact }

class NewsScreen extends ConsumerStatefulWidget {
  const NewsScreen({super.key});

  @override
  ConsumerState<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends ConsumerState<NewsScreen> {
  String? _selectedSourceId;
  late _NewsViewMode _viewMode;

  @override
  void initState() {
    super.initState();
    _viewMode = switch (sharedPrefs.getString('news_view_mode')) {
      'list' => _NewsViewMode.list,
      'compact' => _NewsViewMode.compact,
      _ => _NewsViewMode.cards,
    };
  }

  void _setViewMode(_NewsViewMode mode) {
    setState(() => _viewMode = mode);
    sharedPrefs.setString('news_view_mode', switch (mode) {
      _NewsViewMode.cards => 'grid',
      _NewsViewMode.list => 'list',
      _NewsViewMode.compact => 'compact',
    });
  }

  @override
  Widget build(BuildContext context) {
    final newsAsync = ref.watch(newsProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Iconsax.arrow_left_2),
          tooltip: 'Back',
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LocalizedText('Anime News'),
            LocalizedText(
              'Releases, announcements and industry updates',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<_NewsViewMode>(
            tooltip: 'Change news layout',
            initialValue: _viewMode,
            onSelected: _setViewMode,
            icon: Icon(switch (_viewMode) {
              _NewsViewMode.cards => Icons.grid_view_rounded,
              _NewsViewMode.list => Icons.view_agenda_outlined,
              _NewsViewMode.compact => Icons.view_list_rounded,
            }),
            itemBuilder:
                (context) => const [
                  PopupMenuItem(
                    value: _NewsViewMode.cards,
                    child: _LayoutMenuItem(
                      icon: Icons.grid_view_rounded,
                      label: 'Cards',
                    ),
                  ),
                  PopupMenuItem(
                    value: _NewsViewMode.list,
                    child: _LayoutMenuItem(
                      icon: Icons.view_agenda_outlined,
                      label: 'Comfortable list',
                    ),
                  ),
                  PopupMenuItem(
                    value: _NewsViewMode.compact,
                    child: _LayoutMenuItem(
                      icon: Icons.view_list_rounded,
                      label: 'Compact list',
                    ),
                  ),
                ],
          ),
        ],
      ),
      body: newsAsync.when(
        skipLoadingOnReload: true,
        data: _buildNews,
        error:
            (error, _) => _NewsError(
              message: error.toString(),
              onRetry: () => ref.read(newsProvider.notifier).refresh(),
            ),
        loading: () => const _NewsLoading(),
      ),
    );
  }

  Widget _buildNews(List<UniversalNews> newsList) {
    final sourceNames = <String, String>{
      for (final item in newsList)
        if (item.sourceId != null && item.sourceName != null)
          item.sourceId!: item.sourceName!,
    };
    if (_selectedSourceId != null &&
        !sourceNames.containsKey(_selectedSourceId)) {
      _selectedSourceId = null;
    }

    final filtered =
        _selectedSourceId == null
            ? newsList
            : newsList
                .where((item) => item.sourceId == _selectedSourceId)
                .toList(growable: false);
    final unreadCount = filtered.where((item) => !item.isRead).length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = constraints.maxWidth >= 840 ? 32.0 : 16.0;
        final maxContentWidth = constraints.maxWidth >= 1200 ? 1180.0 : 920.0;

        return RefreshIndicator(
          onRefresh: () => ref.read(newsProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxContentWidth),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        12,
                        horizontalPadding,
                        0,
                      ),
                      child: const InstagramNewsCard(
                        instagramUrl: AniDashSocial.instagramUrl,
                        compact: true,
                      ),
                    ),
                  ),
                ),
              ),
              if (sourceNames.length > 1)
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxContentWidth),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: SizedBox(
                          height: 44,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPadding,
                            ),
                            children: [
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 8,
                                ),
                                child: FilterChip(
                                  avatar: const Icon(
                                    Icons.dynamic_feed_outlined,
                                    size: 17,
                                  ),
                                  label: const LocalizedText('All sources'),
                                  selected: _selectedSourceId == null,
                                  onSelected:
                                      (_) => setState(
                                        () => _selectedSourceId = null,
                                      ),
                                ),
                              ),
                              for (final entry in sourceNames.entries)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: 8,
                                  ),
                                  child: FilterChip(
                                    label: LocalizedText(entry.value),
                                    selected: _selectedSourceId == entry.key,
                                    onSelected:
                                        (_) => setState(
                                          () => _selectedSourceId = entry.key,
                                        ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxContentWidth),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        22,
                        horizontalPadding,
                        12,
                      ),
                      child: _NewsSectionHeader(
                        count: filtered.length,
                        unreadCount: unreadCount,
                        filteredSource:
                            _selectedSourceId == null
                                ? null
                                : sourceNames[_selectedSourceId],
                      ),
                    ),
                  ),
                ),
              ),
              if (filtered.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyNews(
                    isFiltered: _selectedSourceId != null,
                    onClearFilter:
                        _selectedSourceId == null
                            ? null
                            : () => setState(() => _selectedSourceId = null),
                  ),
                )
              else
                ..._buildNewsSlivers(
                  filtered,
                  constraints.maxWidth,
                  horizontalPadding,
                  maxContentWidth,
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildNewsSlivers(
    List<UniversalNews> news,
    double width,
    double horizontalPadding,
    double maxContentWidth,
  ) {
    final delegate = SliverChildBuilderDelegate(
      (context, index) =>
          _viewMode == _NewsViewMode.cards
              ? NewsCard(news: news[index])
              : NewsCompactCard(
                news: news[index],
                comfortable: _viewMode == _NewsViewMode.list,
              ),
      childCount: news.length,
    );

    final Widget content;
    if (_viewMode == _NewsViewMode.cards) {
      content = SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount:
              width >= 1000
                  ? 3
                  : width >= 620
                  ? 2
                  : 1,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          mainAxisExtent: width < 620 ? 238 : 260,
        ),
        delegate: delegate,
      );
    } else {
      content = SliverList.separated(
        itemCount: news.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder:
            (context, index) => NewsCompactCard(
              news: news[index],
              comfortable: _viewMode == _NewsViewMode.list,
            ),
      );
    }

    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(
          horizontal:
              width > maxContentWidth
                  ? ((width - maxContentWidth) / 2) + horizontalPadding
                  : horizontalPadding,
        ),
        sliver: content,
      ),
    ];
  }
}

class _LayoutMenuItem extends StatelessWidget {
  const _LayoutMenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 12),
      LocalizedText(label),
    ],
  );
}

class _NewsSectionHeader extends StatelessWidget {
  const _NewsSectionHeader({
    required this.count,
    required this.unreadCount,
    required this.filteredSource,
  });

  final int count;
  final int unreadCount;
  final String? filteredSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                filteredSource ?? 'Latest stories',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              LocalizedText(
                '$count articles${unreadCount > 0 ? ' • $unreadCount unread' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const Icon(Icons.swipe_down_rounded, size: 18),
        const SizedBox(width: 6),
        LocalizedText('Pull to refresh', style: theme.textTheme.labelSmall),
      ],
    );
  }
}

class _NewsLoading extends StatelessWidget {
  const _NewsLoading();

  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: const EdgeInsets.all(16),
    itemCount: 5,
    separatorBuilder: (_, _) => const SizedBox(height: 12),
    itemBuilder:
        (_, index) => Container(
          height: index == 0 ? 150 : 104,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
          ),
        ),
  );
}

class _EmptyNews extends StatelessWidget {
  const _EmptyNews({required this.isFiltered, required this.onClearFilter});

  final bool isFiltered;
  final VoidCallback? onClearFilter;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.newspaper_rounded,
            size: 52,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 14),
          LocalizedText(
            isFiltered ? 'No stories from this source' : 'No news available',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (onClearFilter != null) ...[
            const SizedBox(height: 12),
            TextButton(
              onPressed: onClearFilter,
              child: const LocalizedText('Show all'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _NewsError extends StatelessWidget {
  const _NewsError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 52,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 14),
          LocalizedText(
            'News could not be loaded',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          LocalizedText(
            message,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const LocalizedText('Try again'),
          ),
        ],
      ),
    ),
  );
}
