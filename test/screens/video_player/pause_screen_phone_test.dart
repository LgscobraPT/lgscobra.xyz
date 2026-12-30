import 'dart:ui' show PointerDeviceKind, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_extras.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_time.dart';
import 'package:plezy/widgets/video_controls/widgets/skip_marker_button.dart';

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
        final left = find.text('1h 20min left');
        final hour = find.text('Hour to stop').hitTestable();
        final cast = find.byType(PauseExtras).hitTestable();
        final marta = find.text('Marta Lindqvist').hitTestable();
        final winter = find.text('North of Winter').hitTestable();
        Future<void> press(IconData button, {required bool pauses}) =>
            pause.press(tester.getCenter(find.byIcon(button)), pauses: pauses, kind: PointerDeviceKind.touch);

        await press(Symbols.pause_rounded, pauses: true);
        await pause.settle();
        expect(cast, findsOneWidget);
        expect(marta, findsNothing);
        expect(tester.getRect(left).bottom, lessThan(412 / 2), reason: 'below the title, and off the subtitles');
        expect(tester.getRect(hour).left, greaterThan(tester.getRect(left).right), reason: 'next to the words');
        expect(tester.getRect(hour).left, lessThan(tester.getRect(cast).left));

        // It comes and goes with the buttons.
        await tester.pump(const Duration(seconds: 6));
        await pause.settle();
        expect(cast, findsNothing);
        await tester.tapAt(const Offset(460, 300));
        await pause.settle();
        expect(cast, findsOneWidget);

        // Looking through a person's titles keeps both.
        await tester.tap(cast);
        await pause.settle();
        expect(cast, findsNothing);
        expect(tester.getRect(marta).left, greaterThan(915 / 2));
        await tester.tap(marta);
        await tester.pump(const Duration(seconds: 6));
        await pause.settle();
        expect(winter, findsOneWidget);

        // Upright, the cast stands below the picture, and so does the time.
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
        expect(cast, findsOneWidget);
        expect(tester.getRect(left).top, greaterThan(915 / 2));
        expect(tester.getRect(hour).top, greaterThanOrEqualTo(tester.getRect(left).bottom), reason: 'below the words');

        // There the picture of the timeline takes its place for a moment.
        final finger = await tester.startGesture(pause.bar.center);
        await finger.moveBy(const Offset(40, 0));
        await pause.settle();
        expect(pause.madeWay(find.byType(PauseTime)), isTrue);
        await finger.moveBy(const Offset(-40, 0));
        await finger.up();
        await pause.settle();
        expect(pause.madeWay(find.byType(PauseTime)), isFalse);

        await press(Symbols.play_arrow_rounded, pauses: false);
        await pause.settle();
        expect(pause.run.pauseWrites.last, 'no');
        expect(left, findsNothing);

        // An intro can be skipped from above the time.
        await pause.goTo(20);
        await press(Symbols.pause_rounded, pauses: true);
        await pause.settle();
        expect(
          tester.getRect(find.byType(SkipMarkerButton)).bottom,
          lessThan(tester.getRect(find.byType(PauseTime)).top),
        );
      },
    );
  });
}
