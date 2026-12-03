import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:ani_dash/features/settings/view/widgets/settings_item.dart';
import 'package:ani_dash/features/settings/view/widgets/settings_section.dart';
import 'package:ani_dash/shared/providers/settings/update_settings_notifier.dart';
import 'package:ani_dash/shared/providers/permissions_provider.dart';
import 'package:ani_dash/core/models/settings/update_settings_model.dart';
import 'package:ani_dash/core/services/update_service.dart';
import 'package:ani_dash/core/services/notification_service.dart';
import 'package:ani_dash/core/utils/updater.dart';
import 'package:ani_dash/shared/ui/brand_logo.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class UpdateScreen extends ConsumerStatefulWidget {
  const UpdateScreen({super.key});

  @override
  ConsumerState<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends ConsumerState<UpdateScreen> {
  final UpdateService _updateService = UpdateService();
  bool _isChecking = false;
  UpdateInfo? _availableUpdate;
  DateTime? _lastCheckedTime;
  String _currentVersion = '...';

  @override
  void initState() {
    super.initState();
    _loadCurrentVersion();
  }

  Future<void> _loadCurrentVersion() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (mounted) {
      setState(() {
        _currentVersion = packageInfo.version;
      });
    }
  }

  Future<void> _checkForUpdate() async {
    setState(() {
      _isChecking = true;
    });

    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = packageInfo.version;
    final updateInfo = await _updateService.checkForUpdate();

    if (!mounted) return;
    setState(() {
      _isChecking = false;
      _currentVersion = currentVersion;
      _lastCheckedTime = DateTime.now();
      _availableUpdate = updateInfo;
    });

    if (updateInfo != null) {
      try {
        await NotificationService().showUpdateAvailableNotification(
          updateInfo.version,
        );
      } catch (_) {}
      if (!mounted) return;
      showUpdateBottomSheet(
        context,
        updateInfo.version,
        currentVersion,
        UpdateType.stable,
        releaseNotes: updateInfo.releaseNotes,
        apkDownloadUrl: updateInfo.downloadUrl,
        apkSha256: updateInfo.sha256,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LocalizedText('AniDash is completely up to date!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _getPlatformName() {
    if (Platform.isWindows) return 'Windows (x64)';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return 'Desktop';
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(updateSettingsProvider);
    final notifier = ref.read(updateSettingsProvider.notifier);
    final permissionsState = ref.watch(permissionsProvider);
    final permissionsNotifier = ref.read(permissionsProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final isDesktop =
        MediaQuery.sizeOf(context).width > 700 ||
        Platform.isWindows ||
        Platform.isMacOS ||
        Platform.isLinux;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar:
          isDesktop
              ? null
              : AppBar(
                leading: IconButton.filledTonal(
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/');
                    }
                  },
                  icon: const Icon(Iconsax.arrow_left_2),
                ),
                title: const LocalizedText('Check for Updates'),
                forceMaterialTransparency: true,
              ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isDesktop ? 960 : 600),
          child: ListView(
            padding: EdgeInsets.symmetric(
              horizontal: isDesktop ? 28 : 12,
              vertical: isDesktop ? 20 : 8,
            ),
            children: [
              if (isDesktop) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              LocalizedText(
                                'Software Update',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: colorScheme.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                    width: 1,
                                  ),
                                ),
                                child: LocalizedText(
                                  'DESKTOP CLIENT',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          LocalizedText(
                            'Manage system updates, background checks, and hardware acceleration updates.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: _isChecking ? null : _checkForUpdate,
                        icon:
                            _isChecking
                                ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                                : const Icon(Icons.refresh_rounded, size: 16),
                        label: LocalizedText(
                          _isChecking ? 'Checking...' : 'Check for Updates',
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // 1. Desktop-grade Hero Card
              _buildDesktopHeroCard(context, colorScheme, isDesktop),

              const SizedBox(height: 20),

              // 2. Available Update Card (if one was discovered)
              if (_availableUpdate != null) ...[
                _buildAvailableUpdateCard(context, colorScheme),
                const SizedBox(height: 20),
              ],

              // Mobile-only Android permission banner
              if (Platform.isAndroid && !permissionsState.notification) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Iconsax.warning_2,
                        color: Colors.amber,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LocalizedText(
                              'Notification Permission Needed',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            SizedBox(height: 2),
                            LocalizedText(
                              'Allow notifications so AniDash can alert you when updates are ready.',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          await permissionsNotifier
                              .requestNotificationPermission();
                        },
                        child: const LocalizedText('Allow'),
                      ),
                    ],
                  ),
                ),
              ],

              // 3. Automation and Schedule Section
              if (isDesktop)
                _buildDesktopPreferences(
                  context,
                  colorScheme,
                  isDark,
                  settings,
                  notifier,
                )
              else
                SettingsSection(
                  title: 'Background Update Automation',
                  titleColor: colorScheme.primary,
                  children: [
                    ToggleableSettingsItem(
                      icon: Icon(
                        Icons.system_update_alt_rounded,
                        color: colorScheme.primary,
                      ),
                      accent: colorScheme.primary,
                      title: 'Auto-Check for Updates',
                      description:
                          'Periodically check GitHub releases for new updates',
                      value: settings.autoCheckEnabled,
                      onChanged: (value) async {
                        if (value &&
                            Platform.isAndroid &&
                            !permissionsState.notification) {
                          await permissionsNotifier
                              .requestNotificationPermission();
                        }
                        notifier.updateSettings(
                          (state) => state.copyWith(autoCheckEnabled: value),
                        );
                      },
                    ),
                    if (settings.autoCheckEnabled) ...[
                      ToggleableSettingsItem(
                        icon: Icon(Iconsax.clock, color: colorScheme.primary),
                        accent: colorScheme.primary,
                        title: 'Run 24 Hours',
                        description:
                            settings.fullDay
                                ? 'Checking continuously throughout the day (Custom window disabled)'
                                : 'Continuously check for updates round the clock',
                        value: settings.fullDay,
                        onChanged: (value) {
                          notifier.updateSettings(
                            (state) => state.copyWith(
                              fullDay: value,
                              startHour:
                                  state.startHour == state.endHour
                                      ? 20
                                      : state.startHour,
                              endHour:
                                  state.startHour == state.endHour
                                      ? 6
                                      : state.endHour,
                            ),
                          );
                        },
                      ),
                      SliderSettingsItem(
                        icon: Icon(Iconsax.timer_1, color: colorScheme.primary),
                        accent: colorScheme.primary,
                        title: 'Check Interval',
                        description:
                            'Checks approximately every ${settings.checkIntervalMinutes} minutes',
                        value: settings.checkIntervalMinutes.toDouble(),
                        min: 5,
                        max: 60,
                        divisions: 11,
                        onChanged: (value) {
                          notifier.updateSettings(
                            (state) => state.copyWith(
                              checkIntervalMinutes: value.toInt(),
                            ),
                          );
                        },
                      ),
                      _buildCustomTimeItem(
                        context: context,
                        colorScheme: colorScheme,
                        title: 'Custom Window: Start Hour',
                        hour: settings.startHour,
                        is24HourMode: settings.fullDay,
                        onTap:
                            () => _pickStartHour(context, settings, notifier),
                      ),
                      _buildCustomTimeItem(
                        context: context,
                        colorScheme: colorScheme,
                        title: 'Custom Window: End Hour',
                        hour: settings.endHour,
                        is24HourMode: settings.fullDay,
                        onTap: () => _pickEndHour(context, settings, notifier),
                      ),
                    ],
                  ],
                ),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopPreferences(
    BuildContext context,
    ColorScheme colorScheme,
    bool isDark,
    UpdateSettingsModel settings,
    UpdateSettingsNotifier notifier,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left Column: Automation & Background Checking
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color:
                  isDark
                      ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.5)
                      : colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Iconsax.refresh_square_2,
                      size: 20,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    const LocalizedText(
                      'Background Automation',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LocalizedText(
                  'Automate version checking in the background while running on your laptop.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const LocalizedText(
                    'Auto-Check for Updates',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: const LocalizedText(
                    'Query GitHub releases silently in the background',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: settings.autoCheckEnabled,
                  onChanged: (val) {
                    notifier.updateSettings(
                      (s) => s.copyWith(autoCheckEnabled: val),
                    );
                  },
                ),
                const Divider(height: 20),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const LocalizedText(
                    '24-Hour Continuous Checking',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: const LocalizedText(
                    'Checks stay active round the clock without quiet hours',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: settings.fullDay,
                  onChanged: (val) {
                    notifier.updateSettings((s) => s.copyWith(fullDay: val));
                  },
                ),
                const Divider(height: 20),
                LocalizedText(
                  'Check Frequency',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const LocalizedText('15 Min'),
                      selected: settings.checkIntervalMinutes == 15,
                      onSelected:
                          (_) => notifier.updateSettings(
                            (s) => s.copyWith(checkIntervalMinutes: 15),
                          ),
                    ),
                    ChoiceChip(
                      label: const LocalizedText('1 Hour'),
                      selected: settings.checkIntervalMinutes == 60,
                      onSelected:
                          (_) => notifier.updateSettings(
                            (s) => s.copyWith(checkIntervalMinutes: 60),
                          ),
                    ),
                    ChoiceChip(
                      label: const LocalizedText('6 Hours'),
                      selected: settings.checkIntervalMinutes == 360,
                      onSelected:
                          (_) => notifier.updateSettings(
                            (s) => s.copyWith(checkIntervalMinutes: 360),
                          ),
                    ),
                    ChoiceChip(
                      label: const LocalizedText('Daily'),
                      selected: settings.checkIntervalMinutes == 1440,
                      onSelected:
                          (_) => notifier.updateSettings(
                            (s) => s.copyWith(checkIntervalMinutes: 1440),
                          ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 18),
        // Right Column: System Diagnostics & Release Channel
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color:
                  isDark
                      ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.5)
                      : colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Iconsax.cpu_setting,
                      size: 20,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    const LocalizedText(
                      'System & Diagnostics',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LocalizedText(
                  'Verified laptop environment parameters and hardware decoding status.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                _buildDiagnosticItem(
                  'Platform',
                  '${_getPlatformName()} (${Platform.operatingSystemVersion.split(' ').first})',
                  colorScheme,
                ),
                const SizedBox(height: 8),
                _buildDiagnosticItem(
                  'Architecture',
                  Platform.isMacOS
                      ? 'Universal (Apple Silicon / Intel)'
                      : (Platform.isWindows ? 'x86_64 Native' : 'Linux x64'),
                  colorScheme,
                ),
                const SizedBox(height: 8),
                _buildDiagnosticItem(
                  'Release Channel',
                  'Official GitHub Releases (Stable)',
                  colorScheme,
                ),
                const SizedBox(height: 8),
                _buildDiagnosticItem(
                  'Video Engine',
                  'MPV Multi-Threaded HW Decoding',
                  colorScheme,
                ),
                const Divider(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final diag =
                          'AniDash Desktop Edition v$_currentVersion\n'
                          'OS: ${Platform.operatingSystem} (${Platform.operatingSystemVersion})\n'
                          'Platform: ${_getPlatformName()}\n'
                          'Video Engine: MPV Hardware Decoding (High Performance)\n'
                          'Release Channel: Stable';
                      Clipboard.setData(ClipboardData(text: diag));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: LocalizedText(
                            'System diagnostics copied to clipboard!',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    icon: const Icon(Iconsax.copy, size: 16),
                    label: const LocalizedText('Copy Diagnostics'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDiagnosticItem(
    String label,
    String value,
    ColorScheme colorScheme,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        LocalizedText(
          label,
          style: TextStyle(fontSize: 12.5, color: colorScheme.onSurfaceVariant),
        ),
        Flexible(
          child: LocalizedText(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopHeroCard(
    BuildContext context,
    ColorScheme colorScheme,
    bool isDesktop,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.all(isDesktop ? 22 : 16),
      decoration: BoxDecoration(
        color:
            isDark
                ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.6)
                : colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.3),
                    width: 1.5,
                  ),
                ),
                child: Center(
                  child: BrandLogo(
                    size: 48,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        LocalizedText(
                          'AniDash for ${_getPlatformName()}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontSize: isDesktop ? 18 : 16,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: LocalizedText(
                            'Stable Channel',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LocalizedText(
                      'Installed Version: v$_currentVersion • Native Release',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color:
                                _availableUpdate != null
                                    ? Colors.amber
                                    : Colors.greenAccent.shade700,
                            shape: BoxShape.circle,
                          ),
                        ),
                        LocalizedText(
                          _availableUpdate != null
                              ? 'Update available (v${_availableUpdate!.version})'
                              : 'System is up to date',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color:
                                _availableUpdate != null
                                    ? Colors.amber
                                    : Colors.greenAccent.shade700,
                          ),
                        ),
                        if (_lastCheckedTime != null) ...[
                          LocalizedText(
                            ' • Checked ${_lastCheckedTime!.hour}:${_lastCheckedTime!.minute.toString().padLeft(2, '0')}',
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.7,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: OutlinedButton.icon(
                    onPressed:
                        () => launchUrl(
                          Uri.parse(
                            'https://github.com/anshdeepofficial1/AniDash/releases',
                          ),
                        ),
                    icon: const Icon(Icons.code_rounded, size: 15),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: LocalizedText('View Release on GitHub'),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: FilledButton.icon(
                    onPressed: _isChecking ? null : _checkForUpdate,
                    icon:
                        _isChecking
                            ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                            : const Icon(Icons.refresh_rounded, size: 15),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: LocalizedText(
                        _isChecking ? 'Checking...' : 'Check for Updates',
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAvailableUpdateCard(
    BuildContext context,
    ColorScheme colorScheme,
  ) {
    final theme = Theme.of(context);
    final update = _availableUpdate!;
    final isWindows = Platform.isWindows;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.4),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Iconsax.direct_up, color: colorScheme.primary, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: LocalizedText(
                  'AniDash ${update.version} Ready for Installation',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: LocalizedText(
                  isWindows ? 'Windows .exe verified' : 'Official Update',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LocalizedText(
            "What's New in this Release:",
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            constraints: const BoxConstraints(maxHeight: 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.surface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: SingleChildScrollView(
              child: MarkdownBody(
                data:
                    update.releaseNotes.isNotEmpty
                        ? update.releaseNotes
                        : 'Performance improvements and bug fixes.',
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              FilledButton.icon(
                onPressed: () {
                  showUpdateBottomSheet(
                    context,
                    update.version,
                    _currentVersion,
                    UpdateType.stable,
                    releaseNotes: update.releaseNotes,
                    apkDownloadUrl: update.downloadUrl,
                    apkSha256: update.sha256,
                  );
                },
                icon: const Icon(Icons.download_rounded, size: 18),
                label: LocalizedText(
                  isWindows
                      ? 'Download & Install Windows .exe'
                      : 'Install Update Now',
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatHour(int hour) {
    final period = hour >= 12 ? 'PM' : 'AM';
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h:00 $period (${hour.toString().padLeft(2, '0')}:00)';
  }

  Widget _buildCustomTimeItem({
    required BuildContext context,
    required ColorScheme colorScheme,
    required String title,
    required int hour,
    required bool is24HourMode,
    required VoidCallback? onTap,
  }) {
    final timeStr = _formatHour(hour);
    final desc = is24HourMode ? '$timeStr • Disabled in 24-Hour mode' : timeStr;

    return Opacity(
      opacity: is24HourMode ? 0.45 : 1.0,
      child: IgnorePointer(
        ignoring: is24HourMode,
        child: NormalSettingsItem(
          icon: Icon(
            Iconsax.clock,
            color: is24HourMode ? Colors.grey : colorScheme.primary,
          ),
          accent: is24HourMode ? Colors.grey : colorScheme.primary,
          title: title,
          description: desc,
          onTap: is24HourMode ? null : onTap,
        ),
      ),
    );
  }

  Future<void> _pickStartHour(
    BuildContext context,
    UpdateSettingsModel settings,
    UpdateSettingsNotifier notifier,
  ) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: settings.startHour, minute: 0),
      helpText: 'SELECT AUTO-CHECK START HOUR',
    );
    if (time == null || !context.mounted) return;

    if (time.hour == settings.endHour) {
      notifier.updateSettings(
        (state) => state.copyWith(fullDay: true, startHour: 20, endHour: 6),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LocalizedText(
            '24-Hour schedule selected. Switched to 24-Hour Checking mode.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      notifier.updateSettings(
        (state) => state.copyWith(startHour: time.hour, fullDay: false),
      );
    }
  }

  Future<void> _pickEndHour(
    BuildContext context,
    UpdateSettingsModel settings,
    UpdateSettingsNotifier notifier,
  ) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: settings.endHour, minute: 0),
      helpText: 'SELECT AUTO-CHECK END HOUR',
    );
    if (time == null || !context.mounted) return;

    if (time.hour == settings.startHour) {
      notifier.updateSettings(
        (state) => state.copyWith(fullDay: true, startHour: 20, endHour: 6),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LocalizedText(
            '24-Hour schedule selected. Switched to 24-Hour Checking mode.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      notifier.updateSettings(
        (state) => state.copyWith(endHour: time.hour, fullDay: false),
      );
    }
  }
}
