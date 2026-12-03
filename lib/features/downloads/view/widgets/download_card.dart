import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:ani_dash/features/downloads/model/download_status.dart';
import 'package:ani_dash/features/downloads/model/download_item.dart';
import 'package:ani_dash/features/downloads/view/local_player_screen.dart';
import 'package:ani_dash/features/downloads/view_model/downloads_notifier.dart';
import 'package:ani_dash/core/utils/formatter.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class DownloadCard extends ConsumerWidget {
  final DownloadItem item;

  const DownloadCard({super.key, required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final downloadNotifier = ref.read(downloadsProvider.notifier);

    final isDownloading = item.state == DownloadStatus.downloading;
    final isPaused = item.state == DownloadStatus.paused;
    final isCompleted = item.state == DownloadStatus.downloaded;
    final isFailed = item.state == DownloadStatus.failed;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap:
            isCompleted
                ? () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute(
                    builder: (context) => LocalPlayerScreen(item: item),
                  ),
                )
                : null,
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            children: [
              _buildThumbnail(theme, isCompleted),
              const SizedBox(width: 12),
              Expanded(
                child: _buildInfoSection(
                  theme,
                  isDownloading,
                  isPaused,
                  isCompleted,
                  isFailed,
                ),
              ),
              _buildActionButtons(
                context,
                theme,
                downloadNotifier,
                isDownloading,
                isPaused,
                isCompleted,
                isFailed,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThumbnail(ThemeData theme, bool isCompleted) {
    Widget imageWidget;
    final thumb = item.thumbnail.trim();

    if (thumb.startsWith('http://') || thumb.startsWith('https://')) {
      imageWidget = CachedNetworkImage(
        imageUrl: thumb,
        height: 64,
        width: 64,
        fit: BoxFit.cover,
        placeholder:
            (_, _) => Container(color: theme.colorScheme.surfaceContainerHigh),
        errorWidget:
            (_, _, _) => Container(
              height: 64,
              width: 64,
              color: theme.colorScheme.surfaceContainerHigh,
              child: const Icon(Iconsax.image, size: 24),
            ),
      );
    } else if (thumb.isNotEmpty && File(thumb).existsSync()) {
      imageWidget = Image.file(
        File(thumb),
        height: 64,
        width: 64,
        fit: BoxFit.cover,
      );
    } else {
      imageWidget = Container(
        height: 64,
        width: 64,
        color: theme.colorScheme.surfaceContainerHigh,
        child: const Icon(Iconsax.video_play, size: 24),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(8), child: imageWidget),
        if (isCompleted)
          Container(
            decoration: const BoxDecoration(
              color: Colors.black54,
              shape: BoxShape.circle,
            ),
            padding: const EdgeInsets.all(4),
            child: const Icon(Iconsax.play5, color: Colors.white, size: 20),
          ),
      ],
    );
  }

  Widget _buildInfoSection(
    ThemeData theme,
    bool isDownloading,
    bool isPaused,
    bool isCompleted,
    bool isFailed,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        LocalizedText(
          item.animeTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        LocalizedText(
          item.episodeTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Iconsax.volume_high,
              size: 13,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 4),
            LocalizedText(
              item.audioLanguage,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        if (isCompleted)
          _buildCompletedStatus(theme)
        else if (isFailed)
          _buildFailedStatus(theme)
        else if (isPaused)
          _buildPausedStatus(theme)
        else if (isDownloading)
          _buildProgressSection(theme),
      ],
    );
  }

  Widget _buildCompletedStatus(ThemeData theme) {
    final sizeMB = ((item.size ?? 0) / 1024 / 1024).toStringAsFixed(1);
    final seconds = item.durationSeconds;
    final durationText =
        seconds != null && seconds > 0
            ? ' • ${formatDuration(Duration(seconds: seconds))}'
            : '';
    return LocalizedText(
      '$sizeMB MB$durationText • Downloaded',
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.primary,
      ),
    );
  }

  Widget _buildFailedStatus(ThemeData theme) {
    return LocalizedText(
      item.error == null
          ? 'Download failed — tap Resume to retry'
          : 'Failed: ${item.error}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.error,
      ),
    );
  }

  Widget _buildPausedStatus(ThemeData theme) {
    return LocalizedText(
      'Paused • ${item.getProgressText()}',
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildProgressSection(ThemeData theme) {
    final progressValue = item.progressPercentage;
    final isIndeterminate = !item.hasByteSize && !item.hasSegmentCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: isIndeterminate ? null : progressValue,
            backgroundColor: theme.colorScheme.surfaceContainerHigh,
            minHeight: 4,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: _buildStatusText(theme)),
            LocalizedText(
              '${(progressValue * 100).toStringAsFixed(0)}%',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatusText(ThemeData theme) {
    // Check if we're in stitching phase
    if (item.hasSegmentCount &&
        item.progress >= item.totalSegments! &&
        item.state == DownloadStatus.downloading) {
      return LocalizedText(
        'Merging segments...',
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      );
    }

    final textStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: 11,
      fontWeight: FontWeight.w500,
    );

    // Show speed and ETA if available
    if (item.speed > 0) {
      final speedMB = (item.speed / 1024 / 1024).toStringAsFixed(1);
      final etaText = item.eta != null ? formatDuration(item.eta!) : '--:--';
      final currentMB = ((item.downloadedBytes ?? item.progress) / 1024 / 1024)
          .toStringAsFixed(1);
      final totalMB =
          (item.size != null && item.size! > 0)
              ? ((item.size!) / 1024 / 1024).toStringAsFixed(1)
              : null;
      final sizePart =
          totalMB != null ? '$currentMB / $totalMB MB • ' : '$currentMB MB • ';
      return LocalizedText(
        '$sizePart$speedMB MB/s • $etaText',
        style: textStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    // Show progress text without duplicate percentage
    return LocalizedText(
      item.getProgressText(includePercent: false),
      style: textStyle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildActionButtons(
    BuildContext context,
    ThemeData theme,
    DownloadsNotifier downloadNotifier,
    bool isDownloading,
    bool isPaused,
    bool isCompleted,
    bool isFailed,
  ) {
    if (isCompleted) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: () async {
              final file = File(item.filePath);
              if (await file.exists()) {
                await SharePlus.instance.share(
                  ShareParams(
                    files: [
                      XFile(item.filePath, name: p.basename(item.filePath)),
                    ],
                    text: '${item.animeTitle} - ${item.episodeTitle}',
                  ),
                );
              } else {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: LocalizedText('File not found on disk'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              }
            },
            icon: Icon(
              Iconsax.export_1,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            iconSize: 18,
            constraints: const BoxConstraints(),
            padding: const EdgeInsets.all(8),
            tooltip: 'Export / Share',
          ),
          IconButton(
            onPressed: () => downloadNotifier.deleteDownload(item),
            icon: Icon(
              Iconsax.trash,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            iconSize: 18,
            constraints: const BoxConstraints(),
            padding: const EdgeInsets.all(8),
            tooltip: 'Delete',
          ),
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isDownloading)
          IconButton(
            onPressed: () => downloadNotifier.pauseDownload(item),
            icon: const Icon(Iconsax.pause),
            iconSize: 20,
            constraints: const BoxConstraints(),
            padding: const EdgeInsets.all(8),
            tooltip: 'Pause',
          )
        else if (isPaused || isFailed)
          IconButton(
            onPressed: () => downloadNotifier.resumeDownload(item),
            icon: const Icon(Iconsax.play),
            iconSize: 20,
            constraints: const BoxConstraints(),
            padding: const EdgeInsets.all(8),
            tooltip: 'Resume',
          ),
        IconButton(
          onPressed: () => downloadNotifier.deleteDownload(item),
          icon: Icon(Iconsax.close_circle, color: theme.colorScheme.error),
          iconSize: 20,
          constraints: const BoxConstraints(),
          padding: const EdgeInsets.all(8),
          tooltip: 'Cancel',
        ),
      ],
    );
  }
}
