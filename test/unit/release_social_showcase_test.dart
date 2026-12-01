import 'package:flutter_test/flutter_test.dart';

import 'package:ani_dash/features/settings/view/widgets/release_social_showcase_dialog.dart';

void main() {
  group('4.1.0 release showcase', () {
    test('shows once on the intended version', () {
      expect(
        ReleaseSocialShowcaseDialog.shouldShowForVersion(
          installedVersion: '4.1.0',
          alreadySeen: false,
        ),
        isTrue,
      );
      expect(
        ReleaseSocialShowcaseDialog.shouldShowForVersion(
          installedVersion: '4.1.0',
          alreadySeen: true,
        ),
        isFalse,
      );
    });

    test('does not leak into later or earlier versions', () {
      for (final version in ['4.0.0', '4.1.1', '5.0.0']) {
        expect(
          ReleaseSocialShowcaseDialog.shouldShowForVersion(
            installedVersion: version,
            alreadySeen: false,
          ),
          isFalse,
        );
      }
    });
  });
}
