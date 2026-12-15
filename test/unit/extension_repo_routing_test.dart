import 'package:dartotsu_extension_bridge/extension_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AniYomi / Mihon repository URL classification', () {
    test('detects index.min.json and index.pb repositories', () {
      expect(
        isAniyomiRepositoryUrl(
          'https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json',
        ),
        isTrue,
      );
      expect(
        isAniyomiRepositoryUrl(
          'https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb',
        ),
        isTrue,
      );
      expect(
        isAniyomiRepositoryUrl(
          'https://raw.githubusercontent.com/yuzono/anime-repo/repo/index.pb?raw=1',
        ),
        isTrue,
      );
      expect(
        isAniyomiRepositoryUrl(
          'https://raw.githubusercontent.com/msrofficial/anime-repo/repo/index.min.json',
        ),
        isTrue,
      );
    });

    test('leaves Mangayomi JSON repositories classified as non-AniYomi', () {
      expect(
        isAniyomiRepositoryUrl(
          'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/anime_index.json',
        ),
        isFalse,
      );
      expect(
        isAniyomiRepositoryUrl('https://example.com/custom/index.json'),
        isFalse,
      );
    });
  });
}
