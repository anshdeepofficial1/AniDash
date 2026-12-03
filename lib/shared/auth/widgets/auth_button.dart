import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:ani_dash/core/services/auth_provider_enum.dart';
import 'package:ani_dash/core/utils/env_loader.dart';
import '../providers/auth_notifier.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class AccountAuthenticationSection extends ConsumerWidget {
  const AccountAuthenticationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authProvider);

    return Column(
      children: [
        _ServiceCard(
          platform: AuthPlatform.anilist,
          name: 'AniList',
          description: 'Track, discover, and share anime',
          logoUrl: 'https://anilist.co/img/icons/android-chrome-512x512.png',
          brandColor: const Color(0xFF02A9FF),
          state: state,
        ),
        const SizedBox(height: 12),
        _ServiceCard(
          platform: AuthPlatform.mal,
          name: 'MyAnimeList',
          description: 'Sync your anime list and watch progress',
          logoUrl:
              'https://cdn.myanimelist.net/img/sp/icon/apple-touch-icon-256.png',
          brandColor: const Color(0xFF2E51A2),
          state: state,
          isConfigured: MAL_CLIENT_ID.trim().isNotEmpty,
        ),
      ],
    );
  }
}

class _ServiceCard extends ConsumerWidget {
  final AuthPlatform platform;
  final String name;
  final String description;
  final String logoUrl;
  final Color brandColor;
  final AuthState state;
  final bool isConfigured;

  const _ServiceCard({
    required this.platform,
    required this.name,
    required this.description,
    required this.logoUrl,
    required this.brandColor,
    required this.state,
    this.isConfigured = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final isAuthenticated = state.isAuthenticatedFor(platform);
    final isActive = state.activePlatform == platform;
    final user = state.userFor(platform);
    final isLoading = state.isLoadingFor(platform);

    return Material(
      color:
          isAuthenticated
              ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
              : colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side:
            isActive
                ? BorderSide(color: brandColor, width: 2)
                : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => ref.read(authProvider.notifier).changePlatform(platform),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              _ServiceLogo(url: logoUrl, color: brandColor, size: 50),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: LocalizedText(
                            name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isActive)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: brandColor.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: LocalizedText(
                              'ACTIVE',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: brandColor,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (isAuthenticated && user != null)
                      LocalizedText(
                        '@${user.name}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      LocalizedText(
                        isConfigured
                            ? description
                            : 'Ready after AniDash adds its MAL Client ID',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (isLoading)
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: brandColor,
                  ),
                )
              else if (isAuthenticated)
                IconButton.filledTonal(
                  onPressed:
                      () => _showDisconnectDialog(context, ref, name, platform),
                  icon: const Icon(Iconsax.logout),
                  style: IconButton.styleFrom(
                    backgroundColor: colorScheme.errorContainer,
                    foregroundColor: colorScheme.onErrorContainer,
                  ),
                )
              else
                FilledButton.tonal(
                  onPressed: () {
                    if (!isConfigured) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: LocalizedText(
                            'MyAnimeList login will be enabled after the AniDash MAL Client ID is configured.',
                          ),
                        ),
                      );
                      return;
                    }
                    ref.read(authProvider.notifier).login(platform);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: brandColor.withValues(alpha: 0.1),
                    foregroundColor: brandColor,
                    textStyle: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  child: LocalizedText(
                    isConfigured ? 'Connect' : 'Setup pending',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDisconnectDialog(
    BuildContext context,
    WidgetRef ref,
    String name,
    AuthPlatform platform,
  ) {
    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            icon: const Icon(Iconsax.warning_2),
            title: LocalizedText('Disconnect $name?'),
            content: const LocalizedText(
              'Syncing will stop immediately. Local data will remain intact.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const LocalizedText('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  ref.read(authProvider.notifier).logout(platform);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                child: const LocalizedText('Disconnect'),
              ),
            ],
          ),
    );
  }
}

class _ServiceLogo extends StatelessWidget {
  final String url;
  final Color color;
  final double size;

  const _ServiceLogo({
    required this.url,
    required this.color,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CachedNetworkImage(
          imageUrl: url,
          errorWidget: (_, _, _) => Icon(Iconsax.image, color: color),
        ),
      ),
    );
  }
}
