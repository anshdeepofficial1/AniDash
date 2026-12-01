import 'package:ani_dash/features/watch/view/widgets/player/sheets/settings_sheet.dart';
import 'package:ani_dash/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform
        .instance = InMemorySharedPreferencesAsync.withData({});
    app.sharedPrefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    );
  });

  Future<void> pumpSettings(WidgetTester tester, {required bool isLocal}) {
    return tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SettingsSheetContent(isLocal: isLocal, onDismiss: () {}),
          ),
        ),
      ),
    );
  }

  testWidgets('downloaded playback hides network-only stream controls', (
    tester,
  ) async {
    await pumpSettings(tester, isLocal: true);
    await tester.pump();

    expect(find.text('Quality'), findsNothing);
    expect(find.text('Audio'), findsNothing);
    expect(find.text('Server'), findsNothing);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('Video Fit'), findsOneWidget);
  });

  testWidgets('online playback keeps stream controls', (tester) async {
    await pumpSettings(tester, isLocal: false);
    await tester.pump();

    expect(find.text('Quality'), findsOneWidget);
    expect(find.text('Audio'), findsOneWidget);
    expect(find.text('Server'), findsOneWidget);
  });
}
