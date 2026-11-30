import 'package:ani_dash/features/news/view/widgets/instagram_news_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Instagram news promotion fits a narrow phone layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(8),
            child: InstagramNewsCard(
              instagramUrl: 'https://www.instagram.com/anidash.official/',
              compact: true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('AniDash on Instagram'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
