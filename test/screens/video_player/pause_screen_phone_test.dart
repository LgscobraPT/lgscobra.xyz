import 'dart:ui' show PointerDeviceKind, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/pause_screen_run.dart';
import '../../test_helpers/server_limit_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final harness = ServerLimitHarness();
  setUp(() async {
    await harness.setUp();
    PlatformDetector.debugSetIsDesktopOSOverride(false);
  });
  tearDown(() async {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    await harness.tearDown();
  });

  testWidgets('a pause on a phone', (tester) async {
    await runPauseScreen(
      tester,
      harness: harness,
      platform: TargetPlatform.android,
      size: const Size(915, 412),
      body: (pause) async {
        final marta = find.text('Marta Lindqvist').hitTestable();
        await pause.press(
          tester.getCenter(find.byIcon(Symbols.pause_rounded)),
          pauses: true,
          kind: PointerDeviceKind.touch,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(marta, findsOneWidget);
        expect(tester.getRect(marta).left, greaterThan(915 / 2));

        // It comes and goes with the buttons.
        await tester.pump(const Duration(seconds: 6));
        await pause.settle();
        expect(marta, findsNothing);
        await tester.tapAt(const Offset(460, 330));
        await pause.settle();
        expect(marta, findsOneWidget);

        // Looking through a person's titles keeps both.
        await tester.tap(marta);
        await tester.pump(const Duration(seconds: 6));
        await pause.settle();
        expect(find.text('North of Winter').hitTestable(), findsOneWidget);

        // Upright, the cast stands below the picture.
        tester.view.physicalSize = const Size(412, 915);
        await pause.settle();
        expect(find.text('North of Winter').hitTestable(), findsOneWidget);
        expect(tester.getRect(find.text('North of Winter')).top, greaterThan(915 / 2));
      },
    );
  });
}
