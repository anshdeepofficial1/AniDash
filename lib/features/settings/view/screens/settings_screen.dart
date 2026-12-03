import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:ani_dash/features/settings/view/widgets/settings_item.dart';
import 'package:ani_dash/features/settings/view/widgets/settings_section.dart';
import 'package:ani_dash/features/ai/view/widgets/anidash_ai_emblem.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ani_dash/core/services/developer_access_service.dart';
import 'package:ani_dash/core/utils/env_loader.dart';
import 'package:ani_dash/shared/auth/providers/auth_notifier.dart';
import 'package:ani_dash/features/settings/view/settings_search_delegate.dart';
import 'package:ani_dash/features/settings/view/widgets/feedback_issue_sheet.dart';
import 'package:ani_dash/features/settings/view/widgets/language_picker_sheet.dart';
import 'package:ani_dash/shared/localization/app_localization_controller.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final auth = ref.watch(authProvider);
    final isDeveloper = auth.anilistUser?.id.toString() == ADMIN_ANILIST_ID;
    void leaveSettings() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/');
      }
    }

    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/');
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton.filledTonal(
            onPressed: leaveSettings,
            icon: const Icon(Iconsax.arrow_left_2),
          ),
          title: const LocalizedText('Settings'),
          forceMaterialTransparency: true,
          actions: [
            IconButton(
              tooltip: 'Search settings',
              icon: const Icon(Iconsax.search_normal_1),
              onPressed:
                  () => showSearch<void>(
                    context: context,
                    delegate: SettingsSearchDelegate(),
                  ),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              children: [
                SettingsSection(
                  title: 'Account',
                  titleColor: colorScheme.primary,
                  onTap: () {},
                  children: [
                    NormalSettingsItem(
                      icon: Icon(Iconsax.user, color: colorScheme.primary),
                      accent: colorScheme.primary,
                      title: 'Profile Settings',
                      description: 'AniList integration, account preferences',
                      onTap: () => context.push('/settings/account'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Icons.security_rounded,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Security & Privacy',
                      description: 'App lock, PIN options, screenshot privacy',
                      onTap: () => context.push('/settings/security'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Icons.devices_rounded,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Devices',
                      description: 'Connect AniDash Go on a browser or PC',
                      onTap: () => context.push('/settings/devices'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SettingsSection(
                  title: 'Content & Playback',
                  titleColor: colorScheme.primary,
                  onTap: () {},
                  children: [
                    NormalSettingsItem(
                      icon: Icon(Iconsax.setting_2, color: colorScheme.primary),
                      accent: colorScheme.primary,
                      title: 'Content Settings',
                      description: 'Adult content, smart source persistence',
                      onTap: () => context.push('/settings/content'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Icons.sync_rounded,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Tracking & Sync',
                      description: 'Manage tracking services and sync',
                      onTap: () => context.push('/settings/tracking'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Iconsax.document_download,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Download Settings',
                      description: 'Manage download paths and behavior',
                      onTap: () => context.push('/settings/downloads'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(Icons.data_object, color: colorScheme.primary),
                      accent: colorScheme.primary,
                      title: 'Data & Storage',
                      description: 'Clear cache, backup & restore',
                      onTap: () => context.push('/settings/data'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Icons.extension_outlined,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Extensions',
                      description: 'Manage your extensions',
                      onTap: () => context.push('/settings/extensions'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Iconsax.video_play,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Video Player',
                      description: 'Manage video player settings',
                      onTap: () => context.push('/settings/player'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Iconsax.notification,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Notifications',
                      description: 'News, episode releases, reminders',
                      onTap: () => context.push('/settings/notifications'),
                    ),
                    if (kAniCoreGloballyEnabled)
                      NormalSettingsItem(
                        leading: const AniDashAiEmblem(size: 34),
                        accent: colorScheme.primary,
                        title: 'AniCore',
                        description:
                            'AI visibility, names, instructions and privacy',
                        onTap: () => context.push('/settings/ai'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SettingsSection(
                  title: 'Appearance',
                  titleColor: colorScheme.primary,
                  onTap: () {},
                  children: [
                    ListenableBuilder(
                      listenable: AppLocalizationController.instance,
                      builder:
                          (context, _) => NormalSettingsItem(
                            icon: Icon(
                              Iconsax.language_square,
                              color: colorScheme.primary,
                            ),
                            accent: colorScheme.primary,
                            title: 'App Language',
                            description: AppLocalizationController.instance
                                .languageLabel(
                                  AppLocalizationController
                                      .instance
                                      .selectedCode,
                                ),
                            onTap: () => LanguagePickerSheet.show(context),
                          ),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Iconsax.paintbucket,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Theme Settings',
                      description: 'Customize app colors and appearance',
                      onTap: () => context.push('/settings/theme'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(Iconsax.home_2, color: colorScheme.primary),
                      accent: colorScheme.primary,
                      title: 'Home Layout',
                      description: 'Customize home screen sections',
                      onTap: () => context.push('/settings/home-layout'),
                    ),
                    NormalSettingsItem(
                      icon: Icon(Iconsax.mobile, color: colorScheme.primary),
                      accent: colorScheme.primary,
                      title: 'UI Settings',
                      description: 'Customize the interface and layout',
                      onTap: () => context.push('/settings/ui'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SettingsSection(
                  title: 'Support',
                  titleColor: colorScheme.primary,
                  onTap: () {},
                  children: [
                    NormalSettingsItem(
                      icon: Icon(Iconsax.coffee, color: colorScheme.primary),
                      accent: colorScheme.primary,
                      title: 'Buy Me a Coffee',
                      description: 'Support the developer directly',
                      onTap:
                          () => launchUrl(
                            Uri.parse(
                              'https://buymeacoffee.com/anshdeepofficial',
                            ),
                            mode: LaunchMode.externalApplication,
                          ),
                    ),
                    NormalSettingsItem(
                      icon: Icon(Iconsax.heart, color: colorScheme.primary),
                      accent: colorScheme.primary,
                      title: 'GitHub Sponsors',
                      description: 'Sponsor the development on GitHub',
                      onTap:
                          () => launchUrl(
                            Uri.parse(
                              'https://github.com/sponsors/anshdeepofficial1',
                            ),
                            mode: LaunchMode.externalApplication,
                          ),
                    ),
                    NormalSettingsItem(
                      icon: Icon(
                        Iconsax.message_question,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Report Issue / Feedback',
                      description: 'In-app report or GitHub issue',
                      onTap: () => FeedbackIssueSheet.show(context),
                    ),
                    if (!isDeveloper)
                      NormalSettingsItem(
                        icon: Icon(Iconsax.task, color: colorScheme.primary),
                        accent: colorScheme.primary,
                        title: 'Community Issues & Feedback',
                        description:
                            'View reported bugs, replies, and status in-app',
                        onTap: () => context.push('/settings/admin-issues'),
                      ),
                    NormalSettingsItem(
                      icon: Icon(
                        Iconsax.info_circle,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'About',
                      description: 'App information and licenses',
                      onTap: () => context.push('/settings/about'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (isDeveloper)
                  FutureBuilder<bool>(
                    future: const DeveloperAccessService().isBlocked(),
                    builder: (context, snapshot) {
                      if (snapshot.data == true) return const SizedBox.shrink();
                      return Column(
                        children: [
                          SettingsSection(
                            title: 'Developer',
                            titleColor: colorScheme.primary,
                            onTap: () {},
                            children: [
                              NormalSettingsItem(
                                icon: Icon(
                                  Iconsax.send_1,
                                  color: colorScheme.primary,
                                ),
                                accent: colorScheme.primary,
                                title: 'Broadcast & User Stats',
                                description:
                                    'Message every device and view active installs',
                                onTap:
                                    () => context.push(
                                      '/settings/admin-broadcast',
                                    ),
                              ),
                              NormalSettingsItem(
                                icon: Icon(
                                  Iconsax.task,
                                  color: colorScheme.primary,
                                ),
                                accent: colorScheme.primary,
                                title: 'User Feedback & Issues',
                                description:
                                    'Review in-app bug reports and live GitHub issues',
                                onTap:
                                    () =>
                                        context.push('/settings/admin-issues'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                        ],
                      );
                    },
                  ),
                SettingsSection(
                  title: 'Misc',
                  titleColor: colorScheme.primary,
                  onTap: () {},
                  children: [
                    if (!Platform.isWindows && !Platform.isLinux)
                      NormalSettingsItem(
                        icon: Icon(Iconsax.key, color: colorScheme.primary),
                        accent: colorScheme.primary,
                        title: 'Permissions',
                        description: 'Manage app permissions',
                        onTap: () => context.push('/settings/permissions'),
                      ),
                    NormalSettingsItem(
                      icon: Icon(
                        Icons.system_update_rounded,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Check for updates',
                      description:
                          'Release channel, auto-check & update settings',
                      onTap: () => context.push('/settings/update'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
