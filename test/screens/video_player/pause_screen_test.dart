import 'dart:ui' show PointerDeviceKind, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show FocusManager, Text, TextSpan;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_controller.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_time.dart';
import 'package:plezy/widgets/video_controls/widgets/player_title_block.dart';
import 'package:plezy/widgets/video_controls/widgets/skip_marker_button.dart';

import '../../test_helpers/pause_screen_run.dart';
import '../../test_helpers/server_limit_harness.dart';

/// How much is to be seen of the time the film ends in the title's own line.
double endTimeOfTitle(WidgetTester tester) {
  var seen = -1.0;
  final line = tester.widget<Text>(
    find.descendant(of: find.byType(PlayerTitleBlock), matching: find.textContaining('Ends at')),
  );
  line.textSpan!.visitChildren((span) {
    if (span is TextSpan && (span.text?.contains('Ends at') ?? false)) seen = (span.style ?? line.style)!.color!.a;
    return true;
  });
  return seen;
}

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
      size: const Size(1920, 1080),
      body: (pause) async {
        const picture = Offset(400, 300);
        const mouse = PointerDeviceKind.mouse;
        final left = find.text('1h 20min left');
        final marta = find.text('Marta Lindqvist');
        final tomas = find.text('Tomás Albers');
        final cast = find.text("Who's in it");
        final writes = pause.run.pauseWrites;
        Future<void> escape() async {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await pause.settle();
        }

        // A stream that waits for data is not a pause.
        pause.player.handlePropertyChange('pause', true);
        await pause.settle();
        expect(left, findsNothing);
        pause.player.handlePropertyChange('pause', false);
        await tester.pump();

        // The pause goes out first, and nothing else is asked of the player.
        await tester.tapAt(picture, kind: mouse);
        await tester.pump();
        expect(writes, ['yes']);
        pause.player.handlePropertyChange('pause', true);
        await tester.pump(PauseScreenController.delay ~/ 2);
        await pause.press(picture, pauses: false);
        await pause.settle();
        expect(left, findsNothing, reason: 'a quick pause and play shows nothing');
        await pause.press(picture, pauses: true);
        await pause.settle();
        expect(pause.run.propertyWrites.map((write) => write.name).toSet(), {'pause'});

        // What is left and when it ends, on the line of the title.
        expect(left, findsOneWidget);
        expect(find.textContaining('Ends at'), findsNWidgets(2));
        expect(endTimeOfTitle(tester), 0, reason: 'once is enough');
        expect(cast, findsOneWidget);
        expect(marta, findsNothing);
        final title = tester.getRect(find.byType(PlayerTitleBlock));
        expect(tester.getRect(left).top, inInclusiveRange(title.top, title.bottom));
        expect(tester.getRect(left).right, 1920 - 40, reason: 'where the timeline ends');

        // A click on the picture still plays it, also where words stand on it.
        await pause.press(tester.getCenter(left), pauses: false);
        expect(writes.last, 'no');
        await tester.pump(const Duration(milliseconds: 60));
        expect(left, findsOneWidget, reason: 'it is on its way out');

        // A pause while everything is still leaving brings it all back.
        await pause.press(picture, pauses: true);
        await pause.settle();
        expect(left, findsOneWidget);
        expect(endTimeOfTitle(tester), 0);
        await pause.press(picture, pauses: false);
        await pause.settle();
        expect(left, findsNothing);
        expect(endTimeOfTitle(tester), greaterThan(0));
        await pause.press(picture, pauses: true);
        await pause.settle();
        expect(left, findsOneWidget);

        // Who is in it is behind a button, and what else of theirs there is.
        final before = writes.length;
        await tester.tap(cast, kind: mouse);
        await pause.settle();
        expect(marta, findsOneWidget, reason: 'once, whatever the number of parts');
        expect(tomas, findsOneWidget);
        expect(find.textContaining('Greta Holm'), findsOneWidget);
        await tester.tap(marta, kind: mouse);
        await pause.settle();
        expect(find.text('More with Marta Lindqvist'), findsOneWidget);
        expect(find.text('North of Winter'), findsOneWidget);
        expect(find.text('The film itself'), findsNothing);
        expect(find.textContaining('May 14, 1988'), findsOneWidget);
        expect(tomas, findsNothing);
        expect(writes, hasLength(before), reason: 'a click on the cast is not one on the film');

        // Escape goes back one step at a time.
        await escape();
        expect(tomas, findsOneWidget);
        await escape();
        expect(tomas, findsNothing);
        expect(left, findsOneWidget);
        await escape();
        expect(left, findsNothing);
        expect(pause.run.key.currentState, isNotNull, reason: 'still in the film');

        // The same with the keyboard, which goes up from the timeline.
        String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
        Future<void> key(LogicalKeyboardKey key) async {
          await tester.sendKeyEvent(key);
          await pause.settle();
        }

        await pause.press(picture, pauses: false);
        await pause.press(picture, pauses: true);
        await pause.settle();
        await key(LogicalKeyboardKey.tab);
        await key(LogicalKeyboardKey.tab);
        expect(focused(), 'PauseScreenCast');
        await key(LogicalKeyboardKey.arrowDown);
        expect(focused(), 'PlayPause');
        await key(LogicalKeyboardKey.arrowUp);
        expect(focused(), 'Timeline');
        await key(LogicalKeyboardKey.arrowUp);
        expect(focused(), 'PauseScreenCast');
        await key(LogicalKeyboardKey.enter);
        expect(focused(), 'PauseScreenFace0');
        await key(LogicalKeyboardKey.arrowDown);
        expect(focused(), 'PauseScreenFace1');
        await key(LogicalKeyboardKey.enter);
        expect(find.text('More with Tomás Albers'), findsOneWidget);
        expect(focused(), 'PauseScreenBack');
        await escape();
        expect(focused(), 'PauseScreenFace1');
        await escape();
        expect(focused(), 'PauseScreenCast');

        // From one end of the line to the other, and down from each.
        for (final (next, where) in const [
          (LogicalKeyboardKey.arrowRight, 'PauseScreenClose'),
          (LogicalKeyboardKey.arrowRight, 'PauseScreenHour'),
          (LogicalKeyboardKey.arrowRight, 'PauseScreenHour'),
          (LogicalKeyboardKey.arrowLeft, 'PauseScreenCast'),
          (LogicalKeyboardKey.arrowUp, 'PauseScreenHour'),
          (LogicalKeyboardKey.arrowUp, 'PauseScreenCast'),
          (LogicalKeyboardKey.arrowRight, 'PauseScreenClose'),
          (LogicalKeyboardKey.arrowDown, 'PlayPause'),
        ]) {
          await key(next);
          expect(focused(), where);
        }
        await key(LogicalKeyboardKey.space);
        expect(writes.last, 'no', reason: 'the player has the keyboard again');
        await pause.press(picture, pauses: false);
        await pause.press(picture, pauses: true);
        await pause.settle();

        // It never falls to the way out of the film, however the pause ends.
        await key(LogicalKeyboardKey.arrowUp);
        await key(LogicalKeyboardKey.arrowUp);
        await key(LogicalKeyboardKey.arrowRight);
        await key(LogicalKeyboardKey.arrowRight);
        expect(focused(), 'PauseScreenHour');
        await pause.press(picture, pauses: false);
        await pause.settle();
        expect(focused(), 'PlayPause');

        // Its own button closes it for this pause only.
        await pause.press(picture, pauses: true);
        await pause.settle();
        await tester.tap(find.byIcon(Symbols.crop_free_rounded), kind: mouse);
        await pause.settle();
        expect(left, findsNothing);
        expect(writes.last, 'yes');
        await pause.press(picture, pauses: false);
        await pause.press(picture, pauses: true);
        await pause.settle();
        expect(left, findsOneWidget);

        // A menu of the player has the picture to itself.
        await tester.tap(find.byIcon(Symbols.tune_rounded), kind: mouse);
        await pause.settle();
        expect(left, findsNothing);
        await escape();
        expect(left, findsOneWidget);

        // An intro can be skipped from above the time, but not from among the cast.
        final skip = find.byType(SkipMarkerButton);
        await pause.press(picture, pauses: false);
        await pause.goTo(20);
        await pause.press(picture, pauses: true);
        await pause.settle();
        final time = tester.getRect(find.byType(PauseTime));
        expect(tester.getRect(skip).bottom, inInclusiveRange(time.top - 40, time.top - 8));
        // Whatever stands where the picture of the timeline appears makes way.
        final hand = await tester.createGesture(kind: mouse);
        await hand.moveTo(pause.bar.centerRight - const Offset(20, 0));
        await pause.settle();
        expect((pause.madeWay(skip), pause.madeWay(find.byType(PauseTime))), (true, true));
        await hand.moveTo(pause.bar.center);
        await pause.settle();
        expect((pause.madeWay(skip), pause.madeWay(find.byType(PauseTime))), (false, false));
        await tester.tap(cast, kind: mouse);
        await pause.settle();
        expect(skip, findsNothing);
        expect(pause.madeWay(marta), isFalse);
        await hand.moveTo(pause.bar.centerRight - const Offset(20, 0));
        await pause.settle();
        expect(pause.madeWay(marta), isTrue);
        await hand.moveTo(picture);
        await pause.settle();
        expect(pause.madeWay(marta), isFalse);
        await escape();
        expect(skip, findsOneWidget);
        await tester.tap(skip, kind: mouse);
        await pause.settle();
        expect(skip, findsNothing);
        await pause.goTo(10);
        await pause.settle();
        expect(left, findsOneWidget);

        // Switched off in the settings it goes, and stays away.
        await SettingsService.instance.write(SettingsService.pauseScreen, false);
        await pause.settle();
        expect(left, findsNothing);
      },
    );
  });
}
