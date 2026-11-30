import 'package:ani_dash/core/models/universal/universal_news.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ani_dash/hive/hive_adapters.dart';
import 'dart:io';

void main() {
  test('parses and preserves aggregated news metadata', () {
    final news = UniversalNews.fromJson(const {
      'title': 'New season announced',
      'url': 'https://example.com/news',
      'imageUrl': 'https://example.com/image.jpg',
      'date': '2026-11-30T10:00:00.000Z',
      'excerpt': 'Announcement details',
      'sourceId': 'official-source',
      'sourceName': 'Official Source',
      'sourceKind': 'official',
      'language': 'en',
      'category': 'release',
    });

    expect(news.sourceId, 'official-source');
    expect(news.sourceName, 'Official Source');
    expect(news.sourceKind, 'official');
    expect(news.language, 'en');
    expect(news.category, 'release');
    expect(news.toJson()['sourceName'], 'Official Source');

    final read = news.copyWith(isRead: true);
    expect(read.isRead, isTrue);
    expect(read.sourceName, news.sourceName);
  });

  test('remains compatible with legacy single-source JSON', () {
    final news = UniversalNews.fromJson(const {
      'title': 'Legacy article',
      'url': 'https://example.com/legacy',
    });

    expect(news.title, 'Legacy article');
    expect(news.sourceId, isNull);
    expect(news.sourceName, isNull);
    expect(news.isRead, isFalse);
  });

  test(
    'persists aggregated metadata without changing the adapter type',
    () async {
      final directory = await Directory.systemTemp.createTemp('anidash_news_');
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      if (!Hive.isAdapterRegistered(16)) {
        Hive.registerAdapter(UniversalNewsAdapter());
      }
      final box = await Hive.openBox<UniversalNews>('news');
      const news = UniversalNews(
        title: 'Source-aware news',
        url: 'https://example.com/article',
        sourceId: 'ann',
        sourceName: 'Anime News Network',
        category: 'news',
      );

      await box.put('article', news);
      final restored = box.get('article');

      expect(restored?.sourceId, 'ann');
      expect(restored?.sourceName, 'Anime News Network');
      expect(restored?.category, 'news');
    },
  );
}
