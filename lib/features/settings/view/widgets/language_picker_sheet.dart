import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import 'package:ani_dash/shared/localization/app_localization_controller.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class LanguagePickerSheet extends StatefulWidget {
  const LanguagePickerSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder:
        (_) => const FractionallySizedBox(
          heightFactor: .9,
          child: LanguagePickerSheet(),
        ),
  );

  @override
  State<LanguagePickerSheet> createState() => _LanguagePickerSheetState();
}

class _LanguagePickerSheetState extends State<LanguagePickerSheet> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final controller = AppLocalizationController.instance;
    final seen = <String>{};
    final locales = <Locale>[];
    for (final featured in AppLocalizationController.featuredLanguages) {
      if (seen.add(featured.code)) locales.add(Locale(featured.code));
    }
    for (final locale in AppLocalizationController.supportedLocales) {
      if (seen.add(locale.languageCode)) locales.add(locale);
    }
    final normalized = query.trim().toLowerCase();
    final filtered = locales
        .where((locale) {
          final label = controller.languageLabel(locale.toLanguageTag());
          return normalized.isEmpty ||
              label.toLowerCase().contains(normalized) ||
              locale.languageCode.toLowerCase().contains(normalized);
        })
        .toList(growable: false);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Row(
            children: [
              const Icon(Iconsax.language_square),
              const SizedBox(width: 12),
              Expanded(
                child: LocalizedText(
                  'App language',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            autofocus: false,
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: AppLocalizationController.instance.translate(
                'Search languages',
              ),
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => query = value),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: filtered.length + (normalized.isEmpty ? 1 : 0),
            itemBuilder: (context, index) {
              if (normalized.isEmpty && index == 0) {
                return ListTile(
                  selected: controller.followsSystem,
                  title: const LocalizedText('System language'),
                  subtitle: const LocalizedText('Follow your device language'),
                  leading: const Icon(Icons.phone_android_rounded),
                  trailing:
                      controller.followsSystem
                          ? const Icon(Icons.check_circle_rounded)
                          : null,
                  onTap: () async {
                    await controller.setLocale(null);
                    if (context.mounted) Navigator.pop(context);
                  },
                );
              }
              final locale = filtered[index - (normalized.isEmpty ? 1 : 0)];
              final code = locale.toLanguageTag();
              final selected = controller.selectedCode == code;
              return ListTile(
                selected: selected,
                title: LocalizedText(controller.languageLabel(code)),
                subtitle: LocalizedText(code),
                trailing:
                    selected ? const Icon(Icons.check_circle_rounded) : null,
                onTap: () async {
                  await controller.setLocale(locale);
                  if (context.mounted) Navigator.pop(context);
                },
              );
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: LocalizedText(
            'Anime, manga, episode, character, and source names stay in their original form.',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}
