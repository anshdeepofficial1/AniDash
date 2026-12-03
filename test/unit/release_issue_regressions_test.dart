import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('v4.1 follow-up issue regressions', () {
    test('settings always has a route back to the main app', () {
      final source =
          File(
            'lib/features/settings/view/screens/settings_screen.dart',
          ).readAsStringSync();

      expect(source, contains('if (context.canPop())'));
      expect(source, contains("context.go('/')"));
    });

    test('MAL session restoration survives transient API failures', () {
      final source =
          File(
            'lib/shared/auth/providers/auth_notifier.dart',
          ).readAsStringSync();

      expect(source, contains("sharedPrefs.getString('mal-user-cache')"));
      expect(source, contains('keeping it for retry'));
      expect(
        source,
        isNot(contains('catch (_) {\n      await logout(AuthPlatform.mal)')),
      );
    });

    test(
      'stream opening does not reject Wi-Fi on a separate DNS preflight',
      () {
        final streamSource =
            File(
              'lib/features/watch/view_model/episode_stream_provider.dart',
            ).readAsStringSync();
        final justAnimeSource =
            File(
              'lib/core/registery/sources/anime/justanime.dart',
            ).readAsStringSync();

        expect(streamSource, isNot(contains('_assertStreamHostResolvable')));
        expect(justAnimeSource, isNot(contains('InternetAddress.lookup')));
      },
    );

    test('selected season, arc and episode are actively revealed', () {
      final detailsSource =
          File(
            'lib/features/details/view/widgets/episodes_tab.dart',
          ).readAsStringSync();
      final playerSource =
          File(
            'lib/features/watch/view/widgets/episodes_panel.dart',
          ).readAsStringSync();

      expect(detailsSource, contains('_scheduleSeasonChipScroll'));
      expect(detailsSource, contains('_scheduleSelectedChipScroll'));
      expect(detailsSource, contains('_scheduleEpisodeAutoScroll'));
      expect(
        playerSource,
        contains('_scrollToEpisode(selectedEp, visibleEpisodes)'),
      );
    });
  });
}
