import 'dart:ui' show PointerDeviceKind, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show FocusManager;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_controller.dart';
import 'package:plezy/widgets/video_controls/pause_screen/picture_shift.dart';

import '../../test_helpers/pause_screen_run.dart';
import '../../test_helpers/server_limit_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final harness = ServerLimitHarness();
  setUp(() async {
    await harness.setUp();
    PlatformDetector.debugSetIsDesktopOSOverride(true);
  });
  tearDown(() async {
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    await harness.tearDown();
  });

  testWidgets('a pause on a computer', (tester) async {
    await runPauseScreen(
      tester,
      harness: harness,
      platform: TargetPlatform.windows,
      size: const Size(1200, 800),
      body: (pause) async {
        const picture = Offset(400, 300);
        final marta = find.text('Marta Lindqvist');
        final tomas = find.text('Tomás Albers');
        final writes = pause.run.pauseWrites;

        // A stream that waits for data is not a pause.
        pause.player.handlePropertyChange('pause', true);
        await pause.settle();
        expect(marta, findsNothing);
        pause.player.handlePropertyChange('pause', false);
        await tester.pump();

        // The pause goes out first; the picture steps aside afterwards.
        await tester.tapAt(picture, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(writes, ['yes']);
        pause.player.handlePropertyChange('pause', true);
        await tester.pump(PauseScreenController.delay - const Duration(milliseconds: 50));
        expect(pause.margins, isEmpty, reason: 'nothing else touches the player before the picture stands still');
        expect(marta, findsNothing);
        await pause.settle();
        expect(marta, findsOneWidget, reason: 'once, whatever the number of parts');
        expect(tomas, findsOneWidget);
        expect(find.textContaining('Greta Holm'), findsOneWidget);
        if (PictureShift.supported) {
          expect(pause.margins, isNotEmpty);
          expect(pause.margins, isNot(contains('0.00000')));
        }

        // The picture, small now, still plays it, and gets its window back.
        await pause.press(picture, pauses: false);
        expect(writes, ['yes', 'no']);
        await pause.settle();
        expect(marta, findsNothing);
        if (PictureShift.supported) expect(pause.margins, {'0.00000'});

        // Somebody of the cast, and what else of theirs there is.
        await pause.press(picture, pauses: true);
        await pause.settle();
        await tester.tap(marta, kind: PointerDeviceKind.mouse);
        await pause.settle();
        expect(find.text('More with Marta Lindqvist'), findsOneWidget);
        expect(find.text('North of Winter'), findsOneWidget);
        expect(find.text('The film itself'), findsNothing);
        expect(find.textContaining('May 14, 1988'), findsOneWidget);
        expect(tomas, findsNothing);
        expect(writes, ['yes', 'no', 'yes'], reason: 'a click on the cast is not one on the film');

        // Escape goes back one step at a time.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pause.settle();
        expect(tomas, findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pause.settle();
        expect(tomas, findsNothing);
        expect(pause.run.key.currentState, isNotNull, reason: 'still in the film');

        // The same with the keyboard, which stays in the list it is in.
        String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
        await pause.press(picture, pauses: false);
        await pause.press(picture, pauses: true);
        await pause.settle();
        for (var i = 0; i < 8 && focused() != 'PauseScreenFace0'; i++) {
          await tester.sendKeyEvent(i.isEven ? LogicalKeyboardKey.tab : LogicalKeyboardKey.arrowUp);
          await tester.pump();
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(focused(), 'PauseScreenFace1');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await pause.settle();
        expect(find.text('More with Tomás Albers'), findsOneWidget);
        expect(focused(), 'PauseScreenBack');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pause.settle();
        expect(focused(), 'PauseScreenFace1');

        // Its own button closes it for this pause only.
        await pause.press(picture, pauses: false);
        await pause.press(picture, pauses: true);
        await pause.settle();
        await tester.tap(find.byIcon(Symbols.close_rounded), kind: PointerDeviceKind.mouse);
        await pause.settle();
        expect(marta, findsNothing);
        expect(writes.last, 'yes');
        await pause.press(picture, pauses: false);
        await pause.press(picture, pauses: true);
        await pause.settle();
        expect(marta, findsOneWidget);

        // A menu of the player has the picture to itself.
        await tester.tap(find.byIcon(Symbols.tune_rounded), kind: PointerDeviceKind.mouse);
        await pause.settle();
        expect(marta, findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pause.settle();
        expect(marta, findsOneWidget);

        // Switched off in the settings it goes, and stays away.
        await SettingsService.instance.write(SettingsService.pauseScreen, false);
        await pause.settle();
        expect(marta, findsNothing);
      },
    );
  });
}
