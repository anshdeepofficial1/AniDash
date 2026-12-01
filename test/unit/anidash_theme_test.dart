import 'package:ani_dash/core/theme/anidash_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ThemeData buildTheme(Brightness brightness) {
    return applyAniDashTheme(
      ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3457D5),
          brightness: brightness,
        ),
      ),
    );
  }

  test('shared component styling preserves the selected color scheme', () {
    final theme = buildTheme(Brightness.light);

    expect(theme.colorScheme.primary, isNot(Colors.transparent));
    expect(theme.cardTheme.elevation, 0);
    expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
    expect(theme.inputDecorationTheme.filled, isTrue);
    expect(theme.appBarTheme.scrolledUnderElevation, 0);
    expect(theme.bottomSheetTheme.showDragHandle, isTrue);
    expect(theme.navigationBarTheme.height, 72);
  });

  test('shared shapes use a restrained nested radius scale', () {
    final theme = buildTheme(Brightness.dark);
    final cardShape = theme.cardTheme.shape! as RoundedRectangleBorder;
    final inputBorder =
        theme.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
    final sheetShape = theme.bottomSheetTheme.shape! as RoundedRectangleBorder;

    expect(cardShape.borderRadius, BorderRadius.circular(20));
    expect(inputBorder.borderRadius, BorderRadius.circular(12));
    expect(
      sheetShape.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(28)),
    );
  });

  testWidgets('buttons keep a minimum accessible touch target', (tester) async {
    final theme = buildTheme(Brightness.light);

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: const Center(child: Text('Action')),
          floatingActionButton: FilledButton(
            onPressed: () {},
            child: const Text('Continue'),
          ),
        ),
      ),
    );

    final buttonSize = tester.getSize(find.byType(FilledButton));
    expect(buttonSize.height, greaterThanOrEqualTo(48));
  });
}
