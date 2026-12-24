import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:batmobile/main.dart';
import 'package:batmobile/home_screen.dart';

void main() {
  testWidgets('Batmobile app smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const BatmobileApp());

    // Verify that our title is present.
    expect(find.text('BATMOBILE'), findsOneWidget);
    // D-Pad check
    expect(find.byIcon(Icons.arrow_upward), findsWidgets);
  });
}
