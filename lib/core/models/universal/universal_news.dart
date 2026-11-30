import 'package:intl/intl.dart';

class UniversalNews {
  final String? title;
  final String? url;
  final String? imageUrl;
  final String? date;
  final String? excerpt;
  final String? body;
  final String? sourceId;
  final String? sourceName;
  final String? sourceKind;
  final String? language;
  final String? category;
  final bool isRead;

  String? get displayDate {
    if (date == null || date!.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(date!);
    if (parsed == null) return date;
    return DateFormat('MMM d, y').format(parsed.toLocal());
  }

  const UniversalNews({
    this.title,
    this.url,
    this.imageUrl,
    this.date,
    this.excerpt,
    this.body,
    this.sourceId,
    this.sourceName,
    this.sourceKind,
    this.language,
    this.category,
    this.isRead = false,
  });

  factory UniversalNews.fromJson(Map<String, dynamic> json) {
    return UniversalNews(
      title: json['title'],
      url: json['url'],
      imageUrl: json['imageUrl'],
      date: json['date'],
      excerpt: json['excerpt'],
      body: json['body'],
      sourceId: json['sourceId'],
      sourceName: json['sourceName'],
      sourceKind: json['sourceKind'],
      language: json['language'],
      category: json['category'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'url': url,
      'imageUrl': imageUrl,
      'date': date,
      'excerpt': excerpt,
      'body': body,
      'sourceId': sourceId,
      'sourceName': sourceName,
      'sourceKind': sourceKind,
      'language': language,
      'category': category,
    };
  }

  UniversalNews copyWith({
    String? title,
    String? url,
    String? imageUrl,
    String? date,
    String? excerpt,
    String? body,
    String? sourceId,
    String? sourceName,
    String? sourceKind,
    String? language,
    String? category,
    bool? isRead,
  }) {
    return UniversalNews(
      title: title ?? this.title,
      url: url ?? this.url,
      imageUrl: imageUrl ?? this.imageUrl,
      date: date ?? this.date,
      excerpt: excerpt ?? this.excerpt,
      body: body ?? this.body,
      sourceId: sourceId ?? this.sourceId,
      sourceName: sourceName ?? this.sourceName,
      sourceKind: sourceKind ?? this.sourceKind,
      language: language ?? this.language,
      category: category ?? this.category,
      isRead: isRead ?? this.isRead,
    );
  }
}
