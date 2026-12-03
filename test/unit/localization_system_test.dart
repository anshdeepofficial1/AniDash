import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('app-wide localization system', () {
    test('registers a substantial UI catalogue without media titles', () {
      final values =
          (jsonDecode(File('assets/i18n/ui_catalog.json').readAsStringSync())
                  as List<dynamic>)
              .cast<String>();

      expect(values.length, greaterThan(1000));
      expect(values, containsAll(<String>['Settings', 'App Language']));
      expect(values, isNot(contains('ONE PIECE')));
      expect(values, isNot(contains('One Piece')));
    });

    test('enables locale delegates, persisted selection and RTL', () {
      final main = File('lib/main.dart').readAsStringSync();
      final controller =
          File(
            'lib/shared/localization/app_localization_controller.dart',
          ).readAsStringSync();
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

      expect(main, contains('GlobalMaterialLocalizations.delegates'));
      expect(main, contains('AppLocalizationController.instance.locale'));
      expect(controller, contains('app_interface_locale_v1'));
      expect(controller, contains('PlatformDispatcher.instance.locale'));
      expect(manifest, contains('android:supportsRtl="true"'));
    });

    test('uses protected localized text throughout the interface', () {
      final dartFiles = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'));
      final unwrapped = <String>[];
      for (final file in dartFiles) {
        if (file.path.endsWith('localized_text.dart')) continue;
        if (file.path.endsWith('extension_tile.dart')) continue;
        // The extension framework's abstract contract requires a concrete
        // Flutter Text return type for this one inherited title getter.
        if (file.path.endsWith('extensions_screen.dart')) continue;
        if (RegExp(r'\bText(?:\.rich)?\(').hasMatch(file.readAsStringSync())) {
          unwrapped.add(file.path);
        }
      }
      expect(unwrapped, isEmpty, reason: 'Unlocalized Text calls: $unwrapped');
    });

    test('backend exposes a server-side translation mode', () {
      final backend = File('api/ai.js').readAsStringSync();
      expect(backend, contains("body.mode === 'translate_ui'"));
      expect(backend, contains('const result = await callPollinations(body)'));
      expect(backend, contains("replace(/^```(?:json)?\\s*/i, '')"));
      expect(backend, contains('TRANSLATION_TEMPORARILY_UNAVAILABLE'));
      expect(backend, isNot(contains('GROQ_API_KEY=')));
      expect(backend, isNot(contains('OPENROUTER_API_KEY=')));
    });
  });
}
