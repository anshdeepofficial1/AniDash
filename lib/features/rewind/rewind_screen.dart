import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:ani_dash/features/rewind/rewind_service.dart';
import 'package:ani_dash/core/repositories/watch_progress_repository.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

final rewindStatsProvider = FutureProvider<RewindStats>((ref) async {
  return RewindService.calculate(ref.read(watchProgressRepositoryProvider));
});

class RewindScreen extends ConsumerStatefulWidget {
  const RewindScreen({super.key});
  @override
  ConsumerState<RewindScreen> createState() => _RewindScreenState();
}

class _RewindScreenState extends ConsumerState<RewindScreen> {
  final _page = PageController();
  int _index = 0;
  bool _paused = false;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!RewindService.isActive) return const SizedBox.shrink();
    final stats = ref.watch(rewindStatsProvider);
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: stats.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Rewind unavailable: $e')),
          data: (data) => _story(context, data),
        ),
      ),
    );
  }

  Widget _story(BuildContext context, RewindStats stats) {
    final slides = <Widget>[
      _intro(context),
      _stat(
        context,
        '${stats.minutes ~/ 60}h ${stats.minutes % 60}m',
        'watched this year',
        Icons.schedule_rounded,
      ),
      _stat(
        context,
        '${stats.episodes}',
        'episodes explored',
        Icons.play_circle_rounded,
      ),
      _stat(
        context,
        '${stats.anime}',
        'anime in your collection',
        Icons.collections_bookmark_rounded,
      ),
      _stat(
        context,
        stats.favouriteAnime ?? 'Your next favourite',
        'your most-watched anime',
        Icons.auto_awesome_rounded,
      ),
      _topFive(context, stats),
      _summary(context, stats),
    ];
    return GestureDetector(
      onTapUp:
          (d) =>
              d.localPosition.dx > MediaQuery.sizeOf(context).width / 2
                  ? _next(slides.length)
                  : _previous(),
      onLongPressStart: (_) => setState(() => _paused = true),
      onLongPressEnd: (_) => setState(() => _paused = false),
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -200) _next(slides.length);
      },
      child: Stack(
        children: [
          PageView.builder(
            controller: _page,
            itemCount: slides.length,
            physics: const NeverScrollableScrollPhysics(),
            itemBuilder: (_, i) => slides[i],
          ),
          Positioned(
            top: 14,
            left: 16,
            right: 16,
            child: Row(
              children: List.generate(
                slides.length,
                (i) => Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    height: 3,
                    decoration: BoxDecoration(
                      color: i <= _index ? Colors.white : Colors.white24,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 28,
            right: 12,
            child: IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ),
          if (_paused)
            Positioned(
              bottom: 24,
              right: 24,
              child: IconButton.filled(
                onPressed: () => setState(() => _paused = false),
                icon: const Icon(Icons.play_arrow),
              ),
            ),
        ],
      ),
    );
  }

  void _next(int count) {
    if (_index >= count - 1) return;
    setState(() => _index++);
    _page.nextPage(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
    );
  }

  void _previous() {
    if (_index == 0) return;
    setState(() => _index--);
    _page.previousPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
    );
  }

  Widget _intro(BuildContext context) => _pageShell(
    context,
    const LocalizedText(
      'AniDash Rewind 2026',
      style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900),
    ),
    const LocalizedText(
      'Your Year. Your Anime. Your Story.',
      style: TextStyle(fontSize: 20),
    ),
  );
  Widget _stat(
    BuildContext context,
    String value,
    String label,
    IconData icon,
  ) => _pageShell(
    context,
    Icon(icon, size: 54),
    Text(
      value,
      style: const TextStyle(fontSize: 58, fontWeight: FontWeight.w900),
    ),
    LocalizedText(label, style: const TextStyle(fontSize: 22)),
  );
  Widget _summary(BuildContext context, RewindStats s) => _pageShell(
    context,
    const Text(
      'Your 2026',
      style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900),
    ),
    Text(
      '${s.episodes} episodes • ${s.anime} anime\n${s.favouriteAnime ?? 'Keep exploring'}',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 22),
    ),
    FilledButton.icon(
      onPressed:
          () => SharePlus.instance.share(
            ShareParams(
              text:
                  'My AniDash Rewind 2026: ${s.episodes} episodes across ${s.anime} anime. #AniDashRewind2026',
            ),
          ),
      icon: const Icon(Icons.share_rounded),
      label: const Text('Share'),
    ),
  );
  Widget _topFive(BuildContext context, RewindStats s) => _pageShell(
    context,
    const Text(
      'Your top anime',
      style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900),
    ),
    Column(
      mainAxisSize: MainAxisSize.min,
      children:
          s.entries.take(5).toList().asMap().entries.map((entry) {
            final item = entry.value;
            return ListTile(
              leading: CircleAvatar(child: Text('${entry.key + 1}')),
              title: Text(item.animeTitle),
              trailing: Text('${item.episodesProgress.length} eps'),
            );
          }).toList(),
    ),
  );
  Widget _pageShell(BuildContext context, Widget a, Widget b, [Widget? c]) =>
      Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            a,
            const SizedBox(height: 24),
            b,
            if (c != null) ...[const SizedBox(height: 24), c],
          ],
        ),
      );
}
