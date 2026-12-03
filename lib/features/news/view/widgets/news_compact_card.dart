import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:ani_dash/core/models/universal/universal_news.dart';
import 'package:ani_dash/features/news/view/news_detail_screen.dart';
import 'package:ani_dash/features/news/view_model/news_provider.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class NewsCompactCard extends ConsumerWidget {
  final UniversalNews news;
  final bool comfortable;

  const NewsCompactCard({
    super.key,
    required this.news,
    this.comfortable = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Opacity(
      opacity: news.isRead ? 0.7 : 1.0,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: scheme.surfaceContainer.withValues(alpha: 0.78),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            ref.read(newsProvider.notifier).markAsRead(news);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => NewsDetailScreen(news: news),
              ),
            );
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: comfortable ? 132 : 104),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Image Section
                SizedBox(
                  width: comfortable ? 150 : 108,
                  child:
                      news.imageUrl != null
                          ? CachedNetworkImage(
                            imageUrl: news.imageUrl!,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            errorWidget:
                                (context, url, error) => Container(
                                  color: scheme.surfaceContainerHighest,
                                  child: Icon(
                                    Iconsax.image,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                          )
                          : Container(
                            color: scheme.surfaceContainerHighest,
                            child: Icon(
                              Iconsax.image,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                ),

                // Content Section
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(comfortable ? 16 : 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (news.category != null &&
                            news.category!.trim().isNotEmpty) ...[
                          LocalizedText(
                            news.category!.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        LocalizedText(
                          news.title ?? 'No Title',
                          maxLines: comfortable ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                        if (comfortable &&
                            news.excerpt != null &&
                            news.excerpt!.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          LocalizedText(
                            news.excerpt!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                        if (news.displayDate != null ||
                            news.sourceName != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                news.isRead
                                    ? Icons.done_rounded
                                    : Icons.fiber_manual_record_rounded,
                                size: 12,
                                color:
                                    news.isRead
                                        ? scheme.outline
                                        : scheme.primary,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: LocalizedText(
                                  [
                                    if (news.sourceName != null)
                                      news.sourceName!,
                                    if (news.displayDate != null)
                                      news.displayDate!,
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
