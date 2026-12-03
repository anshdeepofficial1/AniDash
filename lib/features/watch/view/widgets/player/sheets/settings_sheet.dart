// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:ani_dash/features/watch/view_model/player/player_provider.dart';

import 'package:ani_dash/features/watch/view_model/episode_stream_provider.dart';
import 'package:ani_dash/features/watch/view/widgets/player/dialogs/jump_to_time_dialog.dart';
import 'package:ani_dash/shared/providers/settings/player_notifier.dart';
import 'package:ani_dash/features/watch/view_model/player/pip_controller.dart';
import 'package:ani_dash/shared/ui/sponsor/sponsor_dialog.dart';
import 'package:ani_dash/helpers/show_subtitle_sidebar.dart';
import 'package:ani_dash/core/utils/video_quality_label.dart';
import 'package:ani_dash/core/utils/language_utils.dart';
import 'package:ani_dash/shared/providers/settings/source_notifier.dart';
import 'package:ani_dash/features/watch/view_model/episode_list_provider.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class SettingsSheetContent extends ConsumerWidget {
  final VoidCallback onDismiss;
  final VoidCallback? onSubtitlesPressed;
  final bool isLocal;
  const SettingsSheetContent({
    super.key,
    required this.onDismiss,
    this.onSubtitlesPressed,
    this.isLocal = false,
  });

  void _showDialog(
    BuildContext context, {
    required Widget Function(BuildContext) builder,
  }) {
    showDialog(context: context, builder: builder).then((_) {
      if (!context.mounted) return;
      if (Navigator.of(context).canPop()) onDismiss();
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streamData = ref.watch(episodeDataProvider);
    final streamNotifier = ref.read(episodeDataProvider.notifier);
    final playerSettings = ref.watch(playerSettingsProvider);
    final playerNotifier = ref.read(playerSettingsProvider.notifier);
    final currentQuality =
        streamData.selectedQualityIdx != null &&
                streamData.qualityOptions.isNotEmpty &&
                streamData.selectedQualityIdx! <
                    streamData.qualityOptions.length
            ? normalizeVideoQualityLabel(
              streamData.qualityOptions[streamData
                  .selectedQualityIdx!]['quality'],
            )
            : 'Auto';

    final isDub = streamData.selectedServer?.isDub == true;
    final animeTitle = ref.watch(episodeListProvider).animeTitle;
    final sourceLang = LanguageUtils.detectLanguage(
      sourceLang: ref.watch(sourceProvider).activeAnimeSource?.lang,
      title: animeTitle,
    );
    final subLabel = LanguageUtils.getSubLabel(sourceLang);
    final dubLabel = LanguageUtils.getDubLabel(sourceLang);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 8, 10),
        child: ListTileTheme(
          dense: true,
          minVerticalPadding: 2,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LocalizedText(
                  "More",
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (onSubtitlesPressed != null)
                  ListTile(
                    leading: const Icon(Icons.subtitles_rounded),
                    title: const LocalizedText('Subtitles'),
                    onTap: () {
                      Navigator.pop(context);
                      Future<void>.delayed(Duration.zero, onSubtitlesPressed);
                    },
                  ),
                ListTile(
                  leading: const Icon(Iconsax.textalign_justifycenter),
                  title: const LocalizedText('Subtitle appearance & size'),
                  onTap: () {
                    Navigator.pop(context);
                    showSubtitleSettings(context);
                  },
                ),
                if (!isLocal)
                  ListTile(
                    leading: const Icon(Icons.high_quality_rounded),
                    title: const LocalizedText("Quality"),
                    trailing: LocalizedText(currentQuality),
                    onTap: () {
                      if (streamData.qualityOptions.isNotEmpty) {
                        _showDialog(
                          context,
                          builder:
                              (ctx) => AlertDialog(
                                title: const LocalizedText("Select Quality"),
                                content: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: List.generate(
                                      streamData.qualityOptions.length,
                                      (index) {
                                        final opt =
                                            streamData.qualityOptions[index];
                                        final isSelected =
                                            streamData.selectedQualityIdx ==
                                            index;
                                        return ListTile(
                                          title: LocalizedText(
                                            normalizeVideoQualityLabel(
                                              opt['quality'],
                                            ),
                                          ),
                                          trailing:
                                              isSelected
                                                  ? const Icon(
                                                    Icons.check,
                                                    color: Colors.green,
                                                  )
                                                  : null,
                                          onTap: () {
                                            Navigator.pop(ctx);
                                            streamNotifier.changeQuality(index);
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                        );
                      }
                    },
                  ),
                if (!isLocal)
                  ListTile(
                    leading: const Icon(Icons.record_voice_over_rounded),
                    title: const LocalizedText("Audio"),
                    trailing: LocalizedText(isDub ? 'DUB' : 'SUB'),
                    onTap: () {
                      _showDialog(
                        context,
                        builder:
                            (ctx) => AlertDialog(
                              title: const LocalizedText("Select Audio Track"),
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(
                                    title: LocalizedText(subLabel),
                                    trailing:
                                        playerSettings.preferredAudioLanguage ==
                                                'sub'
                                            ? const Icon(
                                              Icons.check,
                                              color: Colors.green,
                                            )
                                            : null,
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      streamNotifier.switchAudioLanguage('sub');
                                    },
                                  ),
                                  ListTile(
                                    title: LocalizedText(dubLabel),
                                    trailing:
                                        playerSettings.preferredAudioLanguage ==
                                                'dub'
                                            ? const Icon(
                                              Icons.check,
                                              color: Colors.green,
                                            )
                                            : null,
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      streamNotifier.switchAudioLanguage('dub');
                                    },
                                  ),
                                ],
                              ),
                            ),
                      );
                    },
                  ),
                if (!isLocal)
                  ListTile(
                    leading: const Icon(Icons.dns_rounded),
                    title: const LocalizedText("Server"),
                    trailing: LocalizedText(
                      streamData.selectedServer?.name ??
                          streamData.selectedServer?.id?.toUpperCase() ??
                          'Auto',
                    ),
                    onTap:
                        streamData.servers.isEmpty
                            ? null
                            : () => _showDialog(
                              context,
                              builder:
                                  (ctx) => AlertDialog(
                                    title: const LocalizedText("Select Server"),
                                    content: SingleChildScrollView(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children:
                                            streamData.servers
                                                .map(
                                                  (server) => ListTile(
                                                    title: LocalizedText(
                                                      server.name ??
                                                          (server.id ??
                                                                  'Server')
                                                              .toUpperCase(),
                                                    ),
                                                    subtitle: LocalizedText(
                                                      server.isDub
                                                          ? 'DUB'
                                                          : 'SUB',
                                                    ),
                                                    onTap: () {
                                                      Navigator.pop(ctx);
                                                      streamNotifier
                                                          .changeServer(server);
                                                    },
                                                  ),
                                                )
                                                .toList(),
                                      ),
                                    ),
                                  ),
                            ),
                  ),
                SwitchListTile(
                  secondary: const Icon(Icons.fast_forward_rounded),
                  title: const LocalizedText("Auto skip"),
                  value: playerSettings.enableAutoSkip,
                  onChanged: (val) {
                    playerNotifier.updateSettings(
                      (prev) => prev.copyWith(enableAutoSkip: val),
                    );
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.skip_next_rounded),
                  title: const LocalizedText('Skip fillers'),
                  value: playerSettings.skipFillerEpisodes,
                  onChanged: (val) {
                    playerNotifier.updateSettings(
                      (prev) => prev.copyWith(skipFillerEpisodes: val),
                    );
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.stop_circle_outlined),
                  title: const LocalizedText('Stop after episode'),
                  value: playerSettings.stopAfterCurrentEpisode,
                  onChanged: (val) {
                    playerNotifier.updateSettings(
                      (prev) => prev.copyWith(stopAfterCurrentEpisode: val),
                    );
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.upcoming_rounded),
                  title: const LocalizedText('Next episode prompt'),
                  value: playerSettings.showNextEpisodePrompt,
                  onChanged: (val) {
                    playerNotifier.updateSettings(
                      (prev) => prev.copyWith(showNextEpisodePrompt: val),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.speedometer),
                  title: const LocalizedText("Speed"),
                  trailing: LocalizedText(
                    "${ref.watch(playerStateProvider.select((p) => p.playbackSpeed))}x",
                  ),
                  onTap:
                      () => _showDialog(
                        context,
                        builder: (ctx) => const SpeedDialog(),
                      ),
                ),
                ListTile(
                  leading: const Icon(Iconsax.crop),
                  title: const LocalizedText("Video Fit"),
                  trailing: LocalizedText(
                    ref.watch(
                      playerStateProvider.select((p) => p.fitMode.label),
                    ),
                  ),
                  onTap:
                      () => _showDialog(
                        context,
                        builder: (ctx) => const FitDialog(),
                      ),
                ),
                ListTile(
                  leading: const Icon(Iconsax.timer_1),
                  title: const LocalizedText("Jump to time"),
                  trailing: LocalizedText(
                    _formatDuration(
                      ref.watch(playerStateProvider.select((p) => p.position)),
                    ),
                  ),
                  onTap: () {
                    final player = ref.read(playerStateProvider);
                    _showDialog(
                      context,
                      builder:
                          (ctx) => JumpToTimeDialog(
                            currentPosition: player.position,
                            totalDuration: player.duration,
                            title: 'Jump to Time',
                            actionLabel: 'Jump',
                            onJump: (targetDuration) {
                              ref
                                  .read(playerStateProvider.notifier)
                                  .seek(targetDuration);
                              if (context.mounted &&
                                  Navigator.of(context).canPop()) {
                                Navigator.of(context).pop();
                              }
                            },
                          ),
                    );
                  },
                ),
                ListTile(
                  dense: true,
                  leading: Icon(
                    ref.watch(playerStateProvider.select((p) => p.isRepeating))
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                  ),
                  title: const LocalizedText('Repeat'),
                  trailing: LocalizedText(
                    ref.watch(playerStateProvider.select((p) => p.isRepeating))
                        ? 'Episode'
                        : 'Off',
                  ),
                  onTap:
                      () =>
                          ref.read(playerStateProvider.notifier).toggleRepeat(),
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.picture_in_picture_alt_rounded),
                  title: const LocalizedText('Pop-up player'),
                  onTap: () async {
                    Navigator.pop(context);
                    await ref.read(pipProvider.notifier).enterPiP();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const LocalizedText('Video info'),
                  onTap: () {
                    final player = ref.read(playerStateProvider);
                    _showDialog(
                      context,
                      builder:
                          (ctx) => AlertDialog(
                            title: const LocalizedText('Video information'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LocalizedText(
                                  'Audio: ${LanguageUtils.formatAudioLanguage(isDub ? 'dub' : 'sub', sourceLang)}',
                                ),
                                LocalizedText('Quality: $currentQuality'),
                                LocalizedText(
                                  'Position: ${_formatDuration(player.position)}',
                                ),
                                LocalizedText(
                                  'Duration: ${_formatDuration(player.duration)}',
                                ),
                                LocalizedText(
                                  'Buffered: ${_formatDuration(player.buffer)}',
                                ),
                                LocalizedText(
                                  'Speed: ${player.playbackSpeed}x',
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const LocalizedText('Close'),
                              ),
                            ],
                          ),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  dense: true,
                  leading: const Icon(
                    Icons.favorite_rounded,
                    color: Colors.pinkAccent,
                  ),
                  title: const LocalizedText('Sponsor AniDash 💖'),
                  subtitle: const LocalizedText(
                    'Keep AniDash 100% free & ad-free',
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    SponsorDialog.show(context);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SpeedDialog extends ConsumerStatefulWidget {
  const SpeedDialog({super.key});

  @override
  ConsumerState<SpeedDialog> createState() => _SpeedDialogState();
}

class _SpeedDialogState extends ConsumerState<SpeedDialog> {
  late double _selectedSpeed;

  @override
  void initState() {
    super.initState();
    _selectedSpeed = ref.read(playerStateProvider).playbackSpeed;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const LocalizedText("Playback Speed"),
      content: Wrap(
        spacing: 8.0,
        runSpacing: 4.0,
        children:
            [0.5, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0]
                .map(
                  (speed) => ChoiceChip(
                    label: LocalizedText("${speed}x"),
                    selected: _selectedSpeed == speed,
                    onSelected: (isSelected) {
                      if (isSelected) setState(() => _selectedSpeed = speed);
                    },
                  ),
                )
                .toList(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText("Cancel"),
        ),
        TextButton(
          onPressed: () {
            ref.read(playerStateProvider.notifier).setSpeed(_selectedSpeed);
            Navigator.pop(context);
          },
          child: const LocalizedText("OK"),
        ),
      ],
    );
  }
}

class FitDialog extends ConsumerStatefulWidget {
  const FitDialog({super.key});

  @override
  ConsumerState<FitDialog> createState() => _FitDialogState();
}

class _FitDialogState extends ConsumerState<FitDialog> {
  late VideoFitMode _selectedFit;
  static const fitModes = VideoFitMode.values;

  @override
  void initState() {
    super.initState();
    _selectedFit = ref.read(playerStateProvider).fitMode;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const LocalizedText("Video Fit"),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children:
            fitModes
                .map(
                  (fit) => RadioListTile<VideoFitMode>(
                    title: LocalizedText(fit.label),
                    value: fit,
                    groupValue: _selectedFit,
                    onChanged: (value) {
                      if (value != null) setState(() => _selectedFit = value);
                    },
                  ),
                )
                .toList(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText("Cancel"),
        ),
        TextButton(
          onPressed: () {
            ref.read(playerStateProvider.notifier).setFitMode(_selectedFit);
            Navigator.pop(context);
          },
          child: const LocalizedText("OK"),
        ),
      ],
    );
  }
}

String _formatDuration(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}
