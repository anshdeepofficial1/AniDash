import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ani_dash/core/constants/anidash_go.dart';
import 'package:ani_dash/core/constants/anidash_social.dart';
import 'package:ani_dash/main.dart';
import 'package:ani_dash/shared/ui/instagram_logo.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

/// A one-time, release-specific introduction to AniDash's official channels.
///
/// This intentionally runs only on 4.1.0 so the release introduction appears
/// once for users receiving the public build that contains this feature.
class ReleaseSocialShowcaseDialog extends StatefulWidget {
  const ReleaseSocialShowcaseDialog({super.key});

  static const releaseVersion = '4.1.0';
  static const _preferenceKey = 'release_social_showcase_4_1_0_seen';

  static bool shouldShowForVersion({
    required String installedVersion,
    required bool alreadySeen,
  }) => installedVersion == releaseVersion && !alreadySeen;

  static Future<void> showIfNeeded(BuildContext context) async {
    final package = await PackageInfo.fromPlatform();
    if (!shouldShowForVersion(
          installedVersion: package.version,
          alreadySeen: sharedPrefs.getBool(_preferenceKey) == true,
        ) ||
        !context.mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ReleaseSocialShowcaseDialog(),
    );
    await sharedPrefs.setBool(_preferenceKey, true);
  }

  @override
  State<ReleaseSocialShowcaseDialog> createState() =>
      _ReleaseSocialShowcaseDialogState();
}

class _ReleaseSocialShowcaseDialogState
    extends State<ReleaseSocialShowcaseDialog> {
  final PageController _controller = PageController();
  int _page = 0;

  Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  Future<void> _next() async {
    if (_page == 0) {
      await _controller.nextPage(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dialogHeight =
        (MediaQuery.sizeOf(context).height - 48).clamp(320.0, 720.0).toDouble();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: SizedBox(
          height: dialogHeight,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Expanded(
                child: PageView(
                  controller: _controller,
                  onPageChanged: (value) => setState(() => _page = value),
                  children: [
                    _InstagramPage(
                      onOpen: () => _open(AniDashSocial.instagramUrl),
                    ),
                    _WebsitePage(onOpen: () => _open(AniDashGo.websiteUrl)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Row(
                  children: [
                    if (_page == 1)
                      TextButton.icon(
                        onPressed:
                            () => _controller.previousPage(
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeOutCubic,
                            ),
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: const LocalizedText('Back'),
                      )
                    else
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const LocalizedText('Not now'),
                      ),
                    const Spacer(),
                    Row(
                      children: List.generate(
                        2,
                        (index) => AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          width: index == _page ? 22 : 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color:
                                index == _page
                                    ? colors.primary
                                    : colors.outlineVariant,
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _next,
                      icon: Icon(
                        _page == 0
                            ? Icons.arrow_forward_rounded
                            : Icons.check_rounded,
                      ),
                      label: LocalizedText(_page == 0 ? 'Next' : 'Done'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InstagramPage extends StatelessWidget {
  const _InstagramPage({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
      child: Column(
        children: [
          const InstagramLogo(size: 92),
          const SizedBox(height: 18),
          LocalizedText(
            'Follow AniDash Official',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          LocalizedText(
            AniDashSocial.instagramHandle,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const LocalizedText(
              'Get instant anime news, release announcements, AniDash feature previews, update details, and community posts from the official account.',
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onOpen,
              icon: const InstagramLogo(size: 20),
              label: const LocalizedText('Open Instagram Profile'),
            ),
          ),
          const SizedBox(height: 8),
          LocalizedText(
            'Swipe or tap Next to discover AniDash Go.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _WebsitePage extends StatelessWidget {
  const _WebsitePage({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocalizedText(
            'AniDash Go on the web',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          const LocalizedText(
            'Your AniDash experience on desktop and modern browsers.',
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF121212),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.outlineVariant),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 18,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  height: 30,
                  alignment: Alignment.center,
                  child: const LocalizedText(
                    'anidashgo.vercel.app',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
                AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Image.asset(
                    'assets/images/anidash_go_desktop.png',
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          LocalizedText(
            'Connect the same tracker account or pair the browser from Settings → Devices to keep supported lists and watch progress aligned.',
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const LocalizedText('Go to AniDash Go'),
            ),
          ),
        ],
      ),
    );
  }
}
