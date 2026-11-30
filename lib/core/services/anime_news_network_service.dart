import 'dart:convert';
import 'package:html/parser.dart' as html;
import 'package:ani_dash/core/network/http_client.dart';
import 'package:ani_dash/core/models/universal/universal_news.dart';

class NewsSourceInfo {
  const NewsSourceInfo({
    required this.id,
    required this.name,
    required this.status,
    required this.itemCount,
  });

  final String id;
  final String name;
  final String status;
  final int itemCount;

  factory NewsSourceInfo.fromJson(Map<String, dynamic> json) => NewsSourceInfo(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    status: json['status']?.toString() ?? 'unknown',
    itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
  );
}

class AnimeNewsNetworkService {
  static const String _newsApiUrl = 'https://anidashweb.vercel.app/api/news';
  static const String _baseUrl = 'https://animenewsnetwork.com';
  static const String _cdnUrl = 'https://cdn.animenewsnetwork.com';

  final UniversalHttpClient _client = UniversalHttpClient.instance;

  List<NewsSourceInfo> sourceStatus = const [];
  String? instagramUrl;

  Future<String> _fetch(String url) async {
    final res = await _client.get(Uri.parse(url));
    if (res.statusCode != 200) {
      throw Exception('Failed to load news page: ${res.statusCode}');
    }
    return res.body;
  }

  Future<List<UniversalNews>> getNews() async {
    final aggregated = await _getAggregatedNews();
    if (aggregated.isNotEmpty) return aggregated;

    return _getAnimeNewsNetworkFallback();
  }

  Future<List<UniversalNews>> _getAggregatedNews() async {
    try {
      final response = await _client.get(
        Uri.parse(_newsApiUrl),
        headers: const {'Accept': 'application/json'},
        cacheConfig: const CacheConfig(duration: Duration(minutes: 5)),
      );
      if (response.statusCode != 200) return [];
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> || decoded['items'] is! List) {
        return [];
      }
      sourceStatus = (decoded['sources'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (source) =>
                NewsSourceInfo.fromJson(Map<String, dynamic>.from(source)),
          )
          .where((source) => source.id.isNotEmpty)
          .toList(growable: false);
      final social = decoded['social'];
      if (social is Map && social['instagramUrl'] is String) {
        instagramUrl = social['instagramUrl'] as String;
      }
      return (decoded['items'] as List)
          .whereType<Map>()
          .map(
            (item) => UniversalNews.fromJson(Map<String, dynamic>.from(item)),
          )
          .where((item) => item.title?.isNotEmpty == true && item.url != null)
          .toList(growable: false);
    } catch (_) {
      return [];
    }
  }

  Future<List<UniversalNews>> _getAnimeNewsNetworkFallback() async {
    try {
      final url = '$_baseUrl/news';
      final htmlBody = await _fetch(url);
      final document = html.parse(htmlBody);
      final List<UniversalNews> newsList = [];

      document.querySelectorAll('.herald.box.news.t-news').forEach((element) {
        final src = element.querySelector('.thumbnail')?.attributes['data-src'];
        var image = src != null ? _cdnUrl + src : null;
        if (image != null) {
          // Upgrade ANN crop/fit small thumbnails (e.g. crop120x120) to full HD max1200x1200
          image = image.replaceAll(
            RegExp(r'/thumbnails/(crop|fit|max)\d+x\d+/'),
            '/thumbnails/max1200x1200/',
          );
        }

        final wrapDiv = element.querySelector('.wrap > div');
        final titleElement = wrapDiv?.querySelector('h3')?.children.firstOrNull;

        final href = titleElement?.attributes['href'];
        final ref = href != null ? _baseUrl + href : null;

        final title = titleElement?.text.trim();

        final dateAndTime =
            wrapDiv?.querySelector('time')?.attributes['datetime'];
        String? date;
        if (dateAndTime != null) {
          try {
            final dt = DateTime.parse(dateAndTime);
            date =
                "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
          } catch (_) {
            date = dateAndTime;
          }
        }

        final snippet = wrapDiv?.querySelector('.snippet > span.full')?.text;

        if (title != null && ref != null) {
          newsList.add(
            UniversalNews(
              title: title,
              url: ref,
              imageUrl: image,
              date: date,
              excerpt: snippet,
              sourceId: 'ann',
              sourceName: 'Anime News Network',
              sourceKind: 'editorial',
              language: 'en',
              category: 'news',
            ),
          );
        }
      });

      return newsList;
    } catch (e) {
      return [];
    }
  }

  Future<UniversalNews?> getDetailedNews(UniversalNews news) async {
    if (news.url == null) return news;
    final host = Uri.tryParse(news.url!)?.host.toLowerCase();
    if (host != 'animenewsnetwork.com' && host != 'www.animenewsnetwork.com') {
      return news.copyWith(body: news.body ?? news.excerpt);
    }
    try {
      final htmlBody = await _fetch(news.url!);
      final document = html.parse(htmlBody);

      final details = document.querySelector(
        'div.text-zone.easyread-width > div.KonaBody > div.meat',
      );

      final List<String> texts = [];
      details?.children.forEach((element) {
        if (element.localName == 'p') {
          texts.add(element.text.trim());
          texts.add('\n\n');
        } else {
          texts.add(element.text.trim());
          texts.add('\n');
        }
      });

      final fullInfo = texts.join();

      return UniversalNews(
        title: news.title,
        url: news.url,
        imageUrl: news.imageUrl,
        date: news.date,
        excerpt: news.excerpt,
        body: fullInfo,
        sourceId: news.sourceId,
        sourceName: news.sourceName,
        sourceKind: news.sourceKind,
        language: news.language,
        category: news.category,
      );
    } catch (e) {
      return news;
    }
  }
}
