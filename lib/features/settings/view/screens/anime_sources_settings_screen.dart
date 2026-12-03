import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ani_dash/shared/providers/anime_source_provider.dart';
import 'package:ani_dash/shared/providers/settings/experimental_notifier.dart';
import 'package:iconsax/iconsax.dart';
import 'package:go_router/go_router.dart';
import 'package:ani_dash/features/settings/view/widgets/settings_item.dart';
import 'package:ani_dash/features/extensions/view/extension_catalog_screen.dart';
import 'package:ani_dash/shared/providers/settings/source_notifier.dart';
import 'package:ani_dash/shared/providers/anime_source_health_provider.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class AnimeSourcesSettingsScreen extends ConsumerWidget {
  const AnimeSourcesSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedAnimeSource = ref.watch(selectedAnimeProvider);
    final animeSources = ref.read(animeSourceRegistryProvider).keys;
    final providerStatus = ref.watch(animeSourceHealthProvider);
    final sourceState = ref.watch(sourceProvider);
    final installedExtensions = sourceState.installedAnimeExtensions;
    final useExtensions = ref.watch(experimentalProvider).useExtensions;
    final activeExt = sourceState.activeAnimeSource;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton.filledTonal(
          onPressed: () => context.pop(),
          icon: const Icon(Iconsax.arrow_left_2),
        ),
        title: const LocalizedText('Anime Sources'),
        forceMaterialTransparency: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LocalizedText(
              'Available Sources',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            LocalizedText(
              'Select a source to fetch anime from. The status indicates if the source is currently working.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: providerStatus.when(
                data:
                    (statusData) => ListView(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: LocalizedText(
                            'OFFICIAL BUILT-IN SOURCES',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.1,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                        for (final provider in animeSources) ...[
                          Builder(
                            builder: (context) {
                              final statusInfo = statusData[provider];
                              final status = statusInfo?['status'] as String?;
                              final latency = statusInfo?['latencyMs'] as int?;
                              final isSelected =
                                  !useExtensions &&
                                  selectedAnimeSource?.providerName ==
                                      provider.toLowerCase();
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8.0),
                                child: SelectableSettingsItem(
                                  icon: Icon(_getStatusIcon(status)),
                                  iconColor: _getStatusColor(status),
                                  accent: _getStatusColor(status),
                                  title: provider.toUpperCase(),
                                  description:
                                      'Status: ${_getFriendlyStatus(status)}${latency == null ? '' : ' (${latency}ms)'}\nAvailable: ${_getSubDub(provider)}',
                                  isInSelectionMode: true,
                                  isSelected: isSelected,
                                  onTap:
                                      status == 'offline'
                                          ? null
                                          : () {
                                            ref
                                                .read(
                                                  selectedProviderKeyProvider
                                                      .notifier,
                                                )
                                                .select(provider);
                                            ref
                                                .read(
                                                  experimentalProvider.notifier,
                                                )
                                                .toggleExtensions(false);
                                          },
                                ),
                              );
                            },
                          ),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            LocalizedText(
                              'EXTENSIONS AS PROVIDERS',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => context.push('/extensions'),
                              icon: const Icon(Icons.add, size: 16),
                              label: const LocalizedText('Manage Extensions'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        if (installedExtensions.isEmpty)
                          Card(
                            elevation: 0,
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest
                                .withValues(alpha: 0.4),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.extension_off,
                                    size: 36,
                                    color: Colors.grey,
                                  ),
                                  const SizedBox(height: 8),
                                  const LocalizedText(
                                    'No Anime Extensions Installed',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  LocalizedText(
                                    'Install Anikoto, Aniyomi, or custom repositories to stream directly through extensions.',
                                    textAlign: TextAlign.center,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.tonal(
                                    onPressed:
                                        () => context.push('/extensions'),
                                    child: const LocalizedText(
                                      'Explore Extension Repositories',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          for (final ext in installedExtensions) ...[
                            Builder(
                              builder: (context) {
                                final isSelected =
                                    useExtensions &&
                                    (activeExt?.id == ext.id ||
                                        activeExt?.name == ext.name);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8.0),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: SelectableSettingsItem(
                                          icon: const Icon(Icons.extension),
                                          iconColor:
                                              isSelected
                                                  ? Theme.of(
                                                    context,
                                                  ).colorScheme.primary
                                                  : Colors.grey,
                                          title:
                                              ext.name ?? 'Unknown Extension',
                                          description:
                                              'Installed • Checked when used • v${ext.version ?? "1.0"} • ${ext.lang ?? "en"}${isSelected ? " • Active Provider" : ""}',
                                          isInSelectionMode: true,
                                          isSelected: isSelected,
                                          onTap: () {
                                            ref
                                                .read(sourceProvider.notifier)
                                                .setActiveSource(ext);
                                            ref
                                                .read(
                                                  experimentalProvider.notifier,
                                                )
                                                .toggleExtensions(true);
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton.filledTonal(
                                        tooltip: 'Browse ${ext.name}',
                                        icon: const Icon(
                                          Iconsax.discover,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder:
                                                  (_) => ExtensionCatalogScreen(
                                                    source: ext,
                                                  ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        const SizedBox(height: 24),
                      ],
                    ),
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (error, stack) => Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            size: 48,
                            color: Colors.red,
                          ),
                          const SizedBox(height: 16),
                          const LocalizedText('Failed to load provider status'),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed:
                                () => ref.refresh(animeSourceHealthProvider),
                            child: const LocalizedText('Retry'),
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getStatusColor(String? status) {
    if (status == null) return Colors.grey;
    switch (status.toLowerCase()) {
      case 'online':
        return Colors.green;
      case 'degraded':
        return Colors.orange;
      case 'offline':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  IconData _getStatusIcon(String? status) {
    if (status == null) return Iconsax.info_circle;
    switch (status.toLowerCase()) {
      case 'online':
        return Iconsax.health;
      case 'degraded':
        return Iconsax.warning_2;
      case 'offline':
        return Iconsax.danger;
      default:
        return Iconsax.info_circle;
    }
  }

  String _getFriendlyStatus(String? status) {
    if (status == null) return 'Checking...';
    switch (status.toLowerCase()) {
      case 'online':
        return 'Working smoothly';
      case 'degraded':
        return 'Experiencing issues';
      case 'offline':
        return 'Currently down/failed';
      default:
        return status.toUpperCase();
    }
  }

  String _getSubDub(String provider) {
    final name = provider.toLowerCase();
    if (name.contains('hianime') ||
        name.contains('aniwatch') ||
        name.contains('kaido')) {
      return 'Sub & Dub';
    } else if (name.contains('animepahe') || name.contains('animekai')) {
      return 'Sub & Dub';
    } else if (name.contains('anikoto')) {
      return 'Sub & Dub'; // Assuming Anikoto has both based on homepage
    } else if (name.contains('gojo') || name.contains('anizone')) {
      return 'Sub only (Mostly)';
    }
    return 'Sub (Dub unconfirmed)';
  }
}
