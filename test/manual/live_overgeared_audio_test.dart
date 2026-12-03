import 'dart:io';

import 'package:ani_dash/core/registery/anime_source_registery.dart';
import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

const _runLiveTests = bool.fromEnvironment('RUN_LIVE_SOURCE_TESTS');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory hiveDirectory;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'anidash_live_audio_',
    );
    Hive.init(hiveDirectory.path);
  });

  tearDownAll(() async {
    await Hive.close();
    if (await hiveDirectory.exists()) {
      await hiveDirectory.delete(recursive: true);
    }
  });

  test(
    'Overgeared episode 10 resolves a stream containing audio',
    () async {
      final diagnostics = <String>[];

      for (final providerKey in const ['justanime', 'hianime', 'anikoto']) {
        final provider = AnimeSourceRegistry().get(providerKey);
        if (provider == null) continue;
        try {
          final search = await provider
              .getSearch('overgeared', null, 1)
              .timeout(const Duration(seconds: 25));
          final match =
              search.results.where((result) {
                final name = (result.name ?? '').toLowerCase();
                return name == 'overgeared' || name.contains('overgeared');
              }).firstOrNull;
          if (match?.id == null) {
            diagnostics.add('$providerKey: title not found');
            continue;
          }

          final episodes = await provider
              .getEpisodes(
                match!.id!,
                anilistId: providerKey == 'anikoto' ? '212888' : null,
              )
              .timeout(const Duration(seconds: 30));
          final episode =
              (episodes.episodes ?? const []).where((item) {
                return item.number.toString() == '10';
              }).firstOrNull;
          if (episode?.id == null) {
            diagnostics.add('$providerKey: episode 10 not found');
            continue;
          }

          final servers = await provider
              .getSupportedServers(
                metadata: {
                  'id': match.id,
                  'epId': episode!.id,
                  'epNumber': episode.number,
                },
              )
              .timeout(const Duration(seconds: 25));

          for (final server in servers.flatten().where((item) => !item.isDub)) {
            final resolved = await provider
                .getSources(match.id!, episode.id!, server.id, 'sub')
                .timeout(const Duration(seconds: 30));
            for (final source in resolved.sources) {
              final url = source.url;
              if (url == null || url.isEmpty) continue;
              final headerLines = <String>[
                ...resolved.headers.entries.map(
                  (entry) => '${entry.key}: ${entry.value}',
                ),
                ...?source.headers?.entries.map(
                  (entry) => '${entry.key}: ${entry.value}',
                ),
              ].join('\r\n');
              final probe = await Process.run('ffprobe', [
                '-v',
                'error',
                if (headerLines.isNotEmpty) ...['-headers', '$headerLines\r\n'],
                '-allowed_extensions',
                'ALL',
                '-allowed_segment_extensions',
                'ALL',
                '-extension_picky',
                '0',
                '-show_entries',
                'stream=codec_type',
                '-of',
                'csv=p=0',
                url,
              ]).timeout(const Duration(seconds: 40));
              final streams = probe.stdout.toString().toLowerCase();
              final uri = Uri.tryParse(url);
              final target =
                  uri == null
                      ? 'unparseable URL'
                      : '${uri.scheme}://${uri.host}${uri.path}';
              final stderr = probe.stderr.toString().trim();
              diagnostics.add(
                '$providerKey/${server.name ?? server.id}/${source.quality} '
                '($target): exit=${probe.exitCode}, streams=${streams.trim()}, '
                'stderr=$stderr',
              );
              if (probe.exitCode == 0 && streams.contains('audio')) return;
            }
          }
        } catch (error) {
          diagnostics.add('$providerKey: $error');
        }
      }

      fail('No audio-bearing stream resolved:\n${diagnostics.join('\n')}');
    },
    skip: _runLiveTests ? false : 'Set RUN_LIVE_SOURCE_TESTS=true',
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
