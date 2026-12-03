import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:ani_dash/features/ai/domain/ai_models.dart';
import 'package:ani_dash/features/ai/view/widgets/anidash_ai_emblem.dart';
import 'package:ani_dash/main.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class AskNiaButton extends StatelessWidget {
  const AskNiaButton({
    super.key,
    this.animeId,
    this.animeTitle,
    this.currentEpisode,
    this.compact = false,
  });
  final String? animeId;
  final String? animeTitle;
  final int? currentEpisode;
  final bool compact;

  void _open(BuildContext context) => context.push(
    '/ai',
    extra: AiContext(
      animeId: animeId,
      animeTitle: animeTitle,
      currentEpisode: currentEpisode,
      sourceRoute: GoRouterState.of(context).uri.toString(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!kAniCoreGloballyEnabled) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<int>(
      valueListenable: anyCoreSettingsRevision,
      builder: (context, _, __) {
        if (!(sharedPrefs.getBool(anyCoreEnabledKey) ?? true)) {
          return const SizedBox.shrink();
        }
        return compact
            ? IconButton(
              tooltip: 'Ask AnyCore',
              icon: const AniDashAiEmblem(size: 22),
              onPressed: () => _open(context),
            )
            : FilledButton.tonalIcon(
              onPressed: () => _open(context),
              icon: const AniDashAiEmblem(size: 20),
              label: const LocalizedText('Ask AnyCore'),
            );
      },
    );
  }
}
