import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ani_dash/core/constants/anidash_social.dart';
import 'package:ani_dash/shared/ui/instagram_logo.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class InstagramNewsCard extends StatelessWidget {
  const InstagramNewsCard({
    super.key,
    this.instagramUrl = AniDashSocial.instagramUrl,
    this.compact = false,
  });

  final String instagramUrl;
  final bool compact;

  Future<void> _openInstagram(BuildContext context) async {
    final uri = Uri.tryParse(instagramUrl);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: LocalizedText('Could not open Instagram.')),
        );
      }
    }
  }

  Future<void> _share() => SharePlus.instance.share(
    ShareParams(
      subject: 'AniDash on Instagram',
      text:
          'Follow AniDash for instant anime news, release updates, and new app features.\n$instagramUrl',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: colors.primaryContainer.withValues(alpha: 0.48),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openInstagram(context),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 430;
            return Padding(
              padding: EdgeInsets.all(compact ? 14 : 18),
              child: Row(
                children: [
                  Container(
                    width: compact ? 44 : 52,
                    height: compact ? 44 : 52,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: colors.primary.withValues(alpha: 0.25),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: InstagramLogo(size: compact ? 28 : 36),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LocalizedText(
                          'AniDash on Instagram',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        LocalizedText(
                          'Follow for instant anime news and AniDash feature updates.',
                          maxLines: compact ? 2 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isNarrow)
                    IconButton(
                      onPressed: _share,
                      tooltip: 'Share Instagram profile',
                      icon: const Icon(Icons.share_outlined),
                    ),
                  if (isNarrow)
                    FilledButton(
                      onPressed: () => _openInstagram(context),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(64, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: const LocalizedText('Follow'),
                    )
                  else
                    FilledButton(
                      onPressed: () => _openInstagram(context),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      child: const LocalizedText('Follow'),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
