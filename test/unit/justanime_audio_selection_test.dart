import 'package:ani_dash/core/registery/sources/anime/justanime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('JustAnime audio validation', () {
    test('rejects a copied SUB playlist advertised as DUB', () {
      expect(
        JustAnimeProvider.hasCredibleDubPayload({
          'sub': {
            'sources': [
              {'url': 'https://cdn.example/show/master.m3u8?token=sub'},
            ],
          },
          'dub': {
            'sources': [
              {'url': 'https://cdn.example/show/master.m3u8?token=dub'},
            ],
          },
        }),
        isFalse,
      );
    });

    test('accepts a distinct English DUB playlist', () {
      expect(
        JustAnimeProvider.hasCredibleDubPayload({
          'sub': {
            'sources': [
              {'url': 'https://cdn.example/show/sub/master.m3u8'},
            ],
          },
          'dub': {
            'sources': [
              {'url': 'https://cdn.example/show/dub/master.m3u8'},
            ],
          },
        }),
        isTrue,
      );
    });

    test('accepts DUB-only payloads', () {
      expect(
        JustAnimeProvider.hasCredibleDubPayload({
          'dub': {
            'sources': [
              {'url': 'https://cdn.example/show/dub/master.m3u8'},
            ],
          },
        }),
        isTrue,
      );
    });
  });
}
