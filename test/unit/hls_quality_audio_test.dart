import 'dart:io';

import 'package:ani_dash/core/utils/extractors.dart' as extractor;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('external-audio HLS keeps master URL instead of silent variants', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((request) async {
      request.response.headers.contentType = ContentType.parse(
        'application/vnd.apple.mpegurl',
      );
      request.response.write(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Japanese",URI="audio/index.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=4500000,RESOLUTION=1920x1080,AUDIO="audio"\n'
        'video/1080.m3u8\n',
      );
      await request.response.close();
    });
    final masterUrl = 'http://127.0.0.1:${server.port}/master.m3u8';

    try {
      final qualities = await extractor.extractQualities(
        masterUrl,
        const {},
        true,
      );

      expect(qualities, hasLength(1));
      expect(qualities.single['quality'], 'Auto');
      expect(qualities.single['url'], masterUrl);
    } finally {
      await subscription.cancel();
      await server.close(force: true);
    }
  });

  test('muxed HLS still exposes selectable quality variants', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((request) async {
      request.response.headers.contentType = ContentType.parse(
        'application/vnd.apple.mpegurl',
      );
      request.response.write(
        '#EXTM3U\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=4500000,RESOLUTION=1920x1080\n'
        'video/1080.m3u8\n',
      );
      await request.response.close();
    });
    final masterUrl = 'http://127.0.0.1:${server.port}/master.m3u8';

    try {
      final qualities = await extractor.extractQualities(
        masterUrl,
        const {},
        true,
      );

      expect(qualities.map((item) => item['quality']), contains('1080p'));
      expect(
        qualities.firstWhere((item) => item['quality'] == '1080p')['url'],
        'http://127.0.0.1:${server.port}/video/1080.m3u8',
      );
    } finally {
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}
