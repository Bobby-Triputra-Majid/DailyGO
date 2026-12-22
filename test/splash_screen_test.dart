import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manajemen_keuangan/screens/splash_screen.dart';

void main() {
  testWidgets('animasi pembuka berjalan tanpa error', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
    for (var i = 0; i < 29; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }
    // Leave before it hands off to the app, which needs the providers.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
