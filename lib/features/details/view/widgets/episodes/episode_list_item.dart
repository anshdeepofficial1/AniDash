import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:ani_dash/core/models/anime/episode_model.dart';
import 'package:ani_dash/data/hive/models/anime_watch_progress_model.dart';
import 'package:ani_dash/features/downloads/model/download_item.dart';
import 'package:ani_dash/features/downloads/model/download_status.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class EpisodeListItem extends StatelessWidget {
  final EpisodeDataModel episode;
  final int index;
  final bool isWatched;
  final double watchProgress;
  final DownloadItem? download;
  final EpisodeProgress? episodeProgress;
  final String fallbackCover;
  final Function() onTap;
  final Function() onMoreOptions;
  final VoidCallback? onDownload;
  final VoidCallback? onLongPress;
  final bool isSelected;
  final bool isSelectionMode;
  final bool isMovie;
  final bool isHindi;
  final int? runtimeMinutes;

  const EpisodeListItem({
    super.key,
    required this.episode,
    required this.index,
    required this.isWatched,
    required this.watchProgress,
    this.download,
    this.episodeProgress,
    required this.fallbackCover,
    required this.onTap,
    required this.onMoreOptions,
    this.onDownload,
    this.onLongPress,
    this.isSelected = false,
    this.isSelectionMode = false,
    this.isMovie = false,
    this.isHindi = false,
    this.runtimeMinutes,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0.0),
      child: Column(
        children: [
          ListTile(
            tileColor:
                episode.isMixed == true
                    ? theme.colorScheme.primary.withValues(alpha: 0.16)
                    : (episode.isFiller == true
                        ? theme.colorScheme.primary.withValues(alpha: 0.08)
                        : null),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10.0),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSelectionMode)
                  Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: Icon(
                      isSelected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      color:
                          isSelected
                              ? theme.colorScheme.primary
                              : theme.hintColor,
                    ),
                  ),
                SizedBox(
                  width: 90,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: _buildThumbnail(context),
                  ),
                ),
              ],
            ),
            title: LocalizedText(
              (isMovie &&
                      (episode.title == null ||
                          episode.title!.isEmpty ||
                          episode.title!.startsWith('Episode ')))
                  ? 'Movie'
                  : (episode.title ?? 'Episode ${episode.number ?? index + 1}'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: isWatched ? theme.hintColor : null,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if ((episodeProgress?.durationInSeconds ?? 0) > 0 ||
                    (runtimeMinutes ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 2),
                    child: LocalizedText(
                      _formatRuntime(
                        episodeProgress?.durationInSeconds ??
                            runtimeMinutes! * 60,
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                _buildBadges(context, theme),
                if (download != null) ...[
                  const SizedBox(height: 4),
                  _buildDownloadStatus(theme, download!),
                ],
              ],
            ),
            trailing:
                isSelectionMode
                    ? null
                    : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildDownloadButton(context, theme),
                        IconButton(
                          icon: const Icon(Icons.more_vert),
                          tooltip: 'More options',
                          onPressed: onMoreOptions,
                        ),
                      ],
                    ),
            onTap: onTap,
            onLongPress: onLongPress,
          ),
          if (watchProgress > 0 && !isWatched)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10.0),
              child: LinearProgressIndicator(
                value: watchProgress,
                backgroundColor: theme.colorScheme.primaryContainer.withValues(
                  alpha: 0.2,
                ),
                color:
                    isWatched
                        ? theme.colorScheme.tertiaryContainer
                        : theme.colorScheme.primaryContainer,
                minHeight: isWatched ? 3 : 2,
              ),
            ),
        ],
      ),
    );
  }

  String _formatRuntime(int seconds) {
    final minutes = seconds ~/ 60;
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }

  Widget _buildThumbnail(BuildContext context) {
    final theme = Theme.of(context);
    final episodeNumber = episode.number ?? index + 1;
    final thumbnail = episodeProgress?.episodeThumbnail;
    final fallbackUrl = episode.thumbnail ?? fallbackCover;

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (thumbnail != null)
            thumbnail.startsWith('http')
                ? CachedNetworkImage(
                  imageUrl: thumbnail,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => _buildFallbackIcon(theme),
                )
                : Image.memory(
                  base64Decode(thumbnail),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _buildFallbackIcon(theme),
                )
          else if (fallbackUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: fallbackUrl,
              fit: BoxFit.cover,
              httpHeaders: {
                "Referer": fallbackUrl.split('#').last,
                "User-Agent":
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36",
              },
              errorWidget: (_, _, _) => _buildFallbackIcon(theme),
            )
          else
            Container(color: theme.colorScheme.surfaceContainer),
          if (!isMovie)
            Positioned(
              left: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: LocalizedText(
                  '$episodeNumber',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          if (isWatched)
            Container(
              color: Colors.black.withValues(alpha: 0.6),
              child: Center(
                child: Icon(
                  Icons.check_circle_outline_rounded,
                  color: Colors.white.withValues(alpha: 0.8),
                  size: 30,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFallbackIcon(ThemeData theme) {
    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Icon(Icons.image_not_supported, color: theme.colorScheme.outline),
    );
  }

  Widget _buildDownloadButton(BuildContext context, ThemeData theme) {
    if (download == null) {
      if (onDownload == null) return const SizedBox.shrink();
      return IconButton(
        icon: const Icon(Icons.download_rounded),
        tooltip: 'Download',
        onPressed: onDownload,
      );
    }

    switch (download!.state) {
      case DownloadStatus.downloading:
        final progress = (download!.progressPercentage * 100).toStringAsFixed(
          0,
        );
        return IconButton(
          icon: SizedBox(
            width: 22,
            height: 22,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value:
                      download!.progressPercentage > 0
                          ? download!.progressPercentage
                          : null,
                  strokeWidth: 2.5,
                  color: theme.colorScheme.primary,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
                Icon(
                  Icons.pause_rounded,
                  size: 13,
                  color: theme.colorScheme.primary,
                ),
              ],
            ),
          ),
          tooltip: 'Pause Download ($progress%)',
          onPressed: onDownload,
        );
      case DownloadStatus.paused:
        return IconButton(
          icon: Icon(
            Icons.play_arrow_rounded,
            color: theme.colorScheme.tertiary,
          ),
          tooltip: 'Resume Download',
          onPressed: onDownload,
        );
      case DownloadStatus.queued:
        return IconButton(
          icon: Icon(
            Icons.hourglass_top_rounded,
            color: theme.colorScheme.secondary,
          ),
          tooltip: 'Queued (Tap to cancel)',
          onPressed: onDownload,
        );
      case DownloadStatus.failed || DownloadStatus.error:
        return IconButton(
          icon: Icon(Icons.replay_rounded, color: theme.colorScheme.error),
          tooltip: 'Retry Download',
          onPressed: onDownload,
        );
      case DownloadStatus.downloaded:
        return IconButton(
          icon: Icon(
            Icons.download_done_rounded,
            color: theme.colorScheme.primary,
          ),
          tooltip: 'Downloaded',
          onPressed: onMoreOptions,
        );
    }
  }

  Widget _buildDownloadStatus(ThemeData theme, DownloadItem download) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (download.state == DownloadStatus.downloading)
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: download.progressPercentage,
            ),
          )
        else if (download.state == DownloadStatus.downloaded)
          Icon(
            Icons.download_done_rounded,
            size: 14,
            color: theme.colorScheme.primary,
          )
        else if (download.state == DownloadStatus.paused)
          Icon(
            Icons.pause_circle_outline,
            size: 14,
            color: theme.colorScheme.tertiary,
          ),
        const SizedBox(width: 6),
        LocalizedText(
          download.state == DownloadStatus.downloaded
              ? 'Downloaded'
              : download.state == DownloadStatus.downloading
              ? '${(download.progressPercentage * 100).toStringAsFixed(0)}%'
              : download.state.name,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.hintColor,
            fontSize: 10,
          ),
        ),
      ],
    );
  }

  Widget _buildBadges(BuildContext context, ThemeData theme) {
    final titleLower = (episode.title ?? '').toLowerCase();
    final isHindiEp =
        isHindi ||
        titleLower.contains('hindi') ||
        titleLower.contains('hin dub') ||
        titleLower.contains('[hin]') ||
        titleLower.contains('(hin)');
    final isDubEp =
        !isHindiEp && (episode.dub == true || titleLower.contains('dub'));
    final isSubEp = episode.sub == true || titleLower.contains('sub');

    final badges = <Widget>[
      if (isHindiEp)
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.18),
            border: Border.all(color: Colors.orange, width: 0.9),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const LocalizedText(
            'HINDI DUB',
            style: TextStyle(
              color: Colors.orange,
              fontWeight: FontWeight.bold,
              fontSize: 9,
              letterSpacing: 0.4,
            ),
          ),
        )
      else if (isDubEp)
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: BoxDecoration(
            color: Colors.blue.withValues(alpha: 0.15),
            border: Border.all(color: Colors.blue, width: 0.8),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const LocalizedText(
            'DUB',
            style: TextStyle(
              color: Colors.blue,
              fontWeight: FontWeight.bold,
              fontSize: 9,
              letterSpacing: 0.4,
            ),
          ),
        ),
      if (isSubEp && !isHindiEp)
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: BoxDecoration(
            color: Colors.teal.withValues(alpha: 0.15),
            border: Border.all(color: Colors.teal, width: 0.8),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const LocalizedText(
            'SUB',
            style: TextStyle(
              color: Colors.teal,
              fontWeight: FontWeight.bold,
              fontSize: 9,
              letterSpacing: 0.4,
            ),
          ),
        ),
      if (episode.isMixed == true)
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.25),
            border: Border.all(color: theme.colorScheme.primary, width: 1.0),
            borderRadius: BorderRadius.circular(4),
          ),
          child: LocalizedText(
            'MIXED',
            style: TextStyle(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
              fontSize: 10,
              letterSpacing: 0.5,
            ),
          ),
        )
      else if (episode.isFiller == true)
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.10),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: 0.5),
              width: 0.9,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: LocalizedText(
            'FILLER',
            style: TextStyle(
              color: theme.colorScheme.primary.withValues(alpha: 0.85),
              fontWeight: FontWeight.bold,
              fontSize: 10,
              letterSpacing: 0.5,
            ),
          ),
        ),
    ];

    if (badges.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 4, children: badges);
  }
}
