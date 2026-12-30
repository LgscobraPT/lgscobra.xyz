import 'dart:ui' show PointerDeviceKind, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_scenes.dart';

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
        final scene = find.text('20s ago').hitTestable();
        final cast = find.text("Who's in it").hitTestable();
        final marta = find.text('Marta Lindqvist').hitTestable();
        final winter = find.text('North of Winter').hitTestable();
        Future<void> pressPause() => pause.press(
          tester.getCenter(find.byIcon(Symbols.pause_rounded)),
          pauses: true,
          kind: PointerDeviceKind.touch,
        );

        await pressPause();
        await pause.settle();
        expect(scene, findsOneWidget);
        expect(cast, findsOneWidget);
        expect(find.text('1h 20min left'), findsOneWidget);
        expect(marta, findsNothing);

        // It comes and goes with the buttons.
        await tester.pump(const Duration(seconds: 6));
        await pause.settle();
        expect(scene, findsNothing);
        await tester.tapAt(const Offset(460, 120));
        await pause.settle();
        expect(scene, findsOneWidget);

        // Looking through a person's titles keeps both.
        await tester.tap(cast);
        await pause.settle();
        expect(scene, findsNothing);
        expect(tester.getRect(marta).left, greaterThan(915 / 2));
        await tester.tap(marta);
        await tester.pump(const Duration(seconds: 6));
        await pause.settle();
        expect(winter, findsOneWidget);

        // Upright, the cast stands below the picture, and so do the scenes.
        tester.view.physicalSize = const Size(412, 915);
        await pause.settle();
        expect(winter, findsOneWidget);
        expect(tester.getRect(winter).top, greaterThan(915 / 2));
        await tester.binding.handlePopRoute();
        await pause.settle();
        expect(marta, findsOneWidget);
        await tester.binding.handlePopRoute();
        await pause.settle();
        expect(marta, findsNothing);
        expect(scene, findsOneWidget);
        expect(tester.getRect(scene).top, greaterThan(915 / 2));

        await tester.tap(find.byType(PauseScenePicture).last);
        await pause.settle();
        expect(pause.jumps, [const Duration(seconds: 580)]);
        expect(pause.run.pauseWrites.last, 'no');
        await pause.land(580);
        await pause.settle();
        expect(find.byType(PauseScenePicture), findsNothing);
      },
    );
  });
}
