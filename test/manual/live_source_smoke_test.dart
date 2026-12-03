import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;

import 'package:ani_dash/core/registery/anime_source_registery.dart';

const _runLiveTests = bool.fromEnvironment('RUN_LIVE_SOURCE_TESTS');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory hiveDirectory;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'anidash_live_source_',
    );
    Hive.init(hiveDirectory.path);
  });

  tearDownAll(() async {
    await Hive.close();
    if (await hiveDirectory.exists()) {
      await hiveDirectory.delete(recursive: true);
    }
  });

  for (final providerKey in const ['justanime', 'hianime', 'anikoto']) {
    test(
      '$providerKey resolves and serves One Piece episode 440',
      () async {
        final provider = AnimeSourceRegistry().get(providerKey);
        expect(provider, isNotNull);

        final search = await provider!
            .getSearch('one piece', null, 1)
            .timeout(const Duration(seconds: 25));
        expect(search.results, isNotEmpty);

        final onePiece = search.results.firstWhere(
          (result) => (result.name ?? '').toLowerCase().contains('one piece'),
          orElse: () => search.results.first,
        );
        final animeId = onePiece.id;
        expect(animeId, isNotNull);
        final episodes = await provider
            .getEpisodes(
              animeId!,
              anilistId: providerKey == 'anikoto' ? '21' : null,
            )
            .timeout(const Duration(seconds: 30));
        final episodeItems = episodes.episodes ?? const [];
        expect(episodeItems, isNotEmpty);

        final episode = episodeItems.firstWhere(
          (item) => item.number.toString() == '440',
        );
        final episodeId = episode.id;
        expect(episodeId, isNotNull);
        final servers = await provider
            .getSupportedServers(
              metadata: {
                'id': onePiece.id,
                'epId': episode.id,
                'epNumber': episode.number,
              },
            )
            .timeout(const Duration(seconds: 25));
        final availableServers = servers.flatten();
        expect(availableServers, isNotEmpty);

        Object? lastError;
        for (final server in availableServers) {
          try {
            final resolved = await provider
                .getSources(
                  animeId,
                  episodeId!,
                  server.id,
                  server.isDub ? 'dub' : 'sub',
                )
                .timeout(const Duration(seconds: 30));
            if (resolved.sources.isEmpty) continue;

            final streamUrl = resolved.sources.first.url;
            if (streamUrl == null || streamUrl.isEmpty) continue;
            final response = await http
                .get(
                  Uri.parse(streamUrl),
                  headers: {
                    ...resolved.headers.cast<String, String>(),
                    'Range': 'bytes=0-2047',
                  },
                )
                .timeout(const Duration(seconds: 25));
            if (response.statusCode < 400 && response.bodyBytes.isNotEmpty) {
              return;
            }
            lastError = StateError(
              'HTTP ${response.statusCode} from ${server.name}',
            );
          } catch (error) {
            lastError = error;
          }
        }

        fail('No playable $providerKey server: $lastError');
      },
      skip: _runLiveTests ? false : 'Set RUN_LIVE_SOURCE_TESTS=true',
      timeout: const Timeout(Duration(minutes: 4)),
    );
  }
}
