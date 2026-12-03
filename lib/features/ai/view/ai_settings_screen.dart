import 'package:flutter/material.dart';
import 'package:ani_dash/features/ai/domain/assistant_registry.dart';
import 'package:ani_dash/features/ai/view/widgets/assistant_avatar.dart';
import 'package:ani_dash/features/ai/view/widgets/anidash_ai_emblem.dart';
import 'package:ani_dash/main.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key});
  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  final _registry = AssistantRegistry();
  late bool _animateLogo = sharedPrefs.getBool(anyCoreLogoAnimationKey) ?? true;
  late bool _enabled = sharedPrefs.getBool(anyCoreEnabledKey) ?? true;

  Future<String?> _editText(
    String title,
    String initial, {
    bool singleLine = false,
  }) => showDialog<String>(
    context: context,
    builder: (context) {
      final controller = TextEditingController(text: initial);
      return AlertDialog(
        title: LocalizedText(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: singleLine ? 24 : 1000,
          maxLines: singleLine ? 1 : 7,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const LocalizedText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const LocalizedText('Save'),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final profiles = _registry.load();
    return Scaffold(
      appBar: AppBar(title: const LocalizedText('AnyCore')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.auto_awesome_rounded),
              title: const LocalizedText('AnyCore assistant'),
              subtitle: const LocalizedText(
                'Show AI shortcuts throughout AniDash',
              ),
              value: _enabled,
              onChanged: (value) async {
                await sharedPrefs.setBool(anyCoreEnabledKey, value);
                if (mounted) setState(() => _enabled = value);
                anyCoreSettingsRevision.value++;
              },
            ),
          ),
          Card(
            child: SwitchListTile(
              secondary: AniDashAiEmblem(
                key: ValueKey(_animateLogo),
                size: 38,
                animate: _animateLogo,
              ),
              title: const LocalizedText('Logo animation'),
              subtitle: const LocalizedText(
                'Keep the AnyCore logo gently rotating',
              ),
              value: _animateLogo,
              onChanged: (value) async {
                await sharedPrefs.setBool(anyCoreLogoAnimationKey, value);
                if (mounted) setState(() => _animateLogo = value);
                anyCoreSettingsRevision.value++;
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.tune_rounded),
              title: const LocalizedText('Global Instructions'),
              subtitle: LocalizedText(
                _registry.globalInstructions.isEmpty
                    ? 'Not set'
                    : _registry.globalInstructions,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () async {
                final value = await _editText(
                  'Global Instructions',
                  _registry.globalInstructions,
                );
                if (value != null) {
                  await _registry.setGlobalInstructions(value);
                  setState(() {});
                }
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
            child: LocalizedText(
              'AI Team',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          ...profiles.map(
            (profile) => Card(
              child: Column(
                children: [
                  ListTile(
                    leading: AssistantAvatar(
                      assistantId: profile.id,
                      size: 48,
                      showStatus: true,
                    ),
                    title: LocalizedText(profile.displayName),
                    subtitle: LocalizedText(
                      AssistantVisual.forId(profile.id).role,
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        final value = await _editText(
                          'Rename ${profile.displayName}',
                          profile.displayName,
                          singleLine: true,
                        );
                        if (value != null) {
                          await _registry.rename(profile.id, value);
                          setState(() {});
                        }
                      },
                      child: const LocalizedText('Rename'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.notes_rounded),
                    title: const LocalizedText('Custom Instructions'),
                    subtitle: LocalizedText(
                      profile.customInstructions.isEmpty
                          ? 'Not set'
                          : profile.customInstructions,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () async {
                      final value = await _editText(
                        '${profile.displayName} Instructions',
                        profile.customInstructions,
                      );
                      if (value != null) {
                        await _registry.setInstructions(profile.id, value);
                        setState(() {});
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LocalizedText(
                    'Personalization Sources',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 8),
                  LocalizedText(
                    'AniDash History • Ratings • Activity • MyAnimeList • AniList',
                  ),
                  SizedBox(height: 6),
                  LocalizedText(
                    'Only relevant summaries are shared. Login tokens, passwords and API keys are never sent.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
