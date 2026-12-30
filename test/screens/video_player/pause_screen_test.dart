import 'dart:ui' show PointerDeviceKind, Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show FadeTransition, FocusManager, Text, TextSpan;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_scenes.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_controller.dart';
import 'package:plezy/widgets/video_controls/widgets/player_title_block.dart';
import 'package:plezy/widgets/video_controls/widgets/timeline_slider.dart';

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

/// How much is to be seen of [part].
double seenOf(WidgetTester tester, Finder part) => tester
    .widgetList<FadeTransition>(find.ancestor(of: part, matching: find.byType(FadeTransition)))
    .fold(1, (seen, fade) => seen * fade.opacity.value);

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
        final scenes = find.byType(PauseScenePicture);
        final marta = find.text('Marta Lindqvist');
        final tomas = find.text('Tomás Albers');
        final cast = find.text("Who's in it");
        final writes = pause.run.pauseWrites;
        Future<void> escape() async {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await pause.settle();
        }

        expect(pause.ready, [120, 300, 420, 540, 580], reason: 'a pause does not have to wait for its pictures');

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

        // The last scenes up to here, what is left, and nobody's face.
        expect(left, findsOneWidget);
        expect(find.textContaining('Ends at'), findsNWidgets(2));
        expect(endTimeOfTitle(tester), 0, reason: 'once is enough');
        expect(scenes, findsNWidgets(4), reason: 'as many as fit next to the title');
        expect(find.text('20s ago'), findsOneWidget);
        expect(cast, findsOneWidget);
        expect(marta, findsNothing);

        // The time under the mouse stands where the words below the scenes are.
        final hand = await tester.createGesture(kind: mouse);
        expect(seenOf(tester, find.text('20s ago')), 1);
        await hand.moveTo(tester.getCenter(find.byType(TimelineSlider)));
        await pause.settle();
        expect(find.text('45:00'), findsOneWidget);
        expect(seenOf(tester, find.text('20s ago')), 0);
        await hand.moveTo(picture);
        await pause.settle();
        expect(find.text('45:00'), findsNothing);
        expect(seenOf(tester, find.text('20s ago')), 1);

        // A click on the picture still plays it, also where words stand on it.
        await pause.press(tester.getCenter(left), pauses: false);
        expect(writes.last, 'no');
        await pause.settle();
        expect(left, findsNothing);
        expect(scenes, findsNothing);

        // A click on a scene goes back to it and plays on from there.
        await pause.press(picture, pauses: true);
        await pause.settle();
        await tester.tap(find.text('1min ago'), kind: mouse);
        await pause.settle();
        expect(pause.jumps, [const Duration(seconds: 540)]);
        expect(writes.last, 'no');
        expect(left, findsNothing, reason: 'all else goes before the film is there');
        expect(scenes, findsOneWidget, reason: 'the chosen one, in the place of the film');
        await pause.land(540);
        await pause.settle();
        expect(scenes, findsNothing);
        expect(left, findsNothing);

        // From there is a way back to where it was left.
        await pause.press(picture, pauses: true);
        await pause.settle();
        expect(find.text('1h 21min left'), findsOneWidget);
        await tester.tap(find.text('Where you were'), kind: mouse);
        await pause.settle();
        expect(pause.jumps.last, const Duration(seconds: 600));
        await pause.land(600);
        await pause.press(picture, pauses: true);
        await pause.settle();
        expect(find.text('Where you were'), findsNothing);

        // A pause while everything is still leaving shows how things are now.
        await tester.tap(find.text('1min ago'), kind: mouse);
        await tester.pump(const Duration(milliseconds: 60));
        await pause.land(540);
        await pause.press(picture, pauses: true);
        expect(find.text('Where you were'), findsOneWidget);
        expect(scenes, findsNWidgets(4), reason: 'the chosen one gives way');
        await pause.settle();
        expect(find.text('1h 21min left'), findsOneWidget);
        expect(find.text('Where you were'), findsOneWidget);
        await tester.tap(find.text('Where you were'), kind: mouse);
        await pause.settle();
        await pause.land(600);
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
        expect(scenes, findsNothing);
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
        expect(focused(), 'PauseScene0');
        await key(LogicalKeyboardKey.arrowDown);
        expect(focused(), 'PlayPause');
        await key(LogicalKeyboardKey.arrowUp);
        expect(focused(), 'Timeline');
        await key(LogicalKeyboardKey.arrowUp);
        expect(focused(), 'PauseScene0');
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

        // From one end of the line to the other, and down from there.
        await key(LogicalKeyboardKey.arrowRight);
        expect(focused(), 'PauseScreenClose');
        for (final next in ['PauseScene0', 'PauseScreenHour']) {
          await key(LogicalKeyboardKey.arrowRight);
          expect(focused(), next);
        }
        for (final next in ['PauseScene0', 'PauseScene1', 'PauseScene2', 'PauseScene3', 'PauseScreenCast']) {
          await key(LogicalKeyboardKey.arrowLeft);
          expect(focused(), next);
        }
        await key(LogicalKeyboardKey.arrowUp);
        expect(focused(), 'PauseScreenHour');
        await key(LogicalKeyboardKey.arrowDown);
        expect(focused(), 'PlayPause');
        await key(LogicalKeyboardKey.arrowUp);
        await key(LogicalKeyboardKey.arrowUp);
        expect(focused(), 'PauseScene3', reason: 'the one it was on before');
        await key(LogicalKeyboardKey.arrowRight);
        await key(LogicalKeyboardKey.arrowRight);
        expect(focused(), 'PauseScene1');
        await key(LogicalKeyboardKey.enter);
        expect(pause.jumps.last, const Duration(seconds: 540));
        expect(focused(), 'PlayPause');
        await pause.land(600);
        await pause.settle();
        await key(LogicalKeyboardKey.space);
        expect(writes.last, 'yes', reason: 'the player has the keyboard again');
        pause.player.handlePropertyChange('pause', true);
        await pause.settle();

        // It never falls to the way out of the film, however the pause ends.
        await key(LogicalKeyboardKey.arrowUp);
        await key(LogicalKeyboardKey.arrowUp);
        await key(LogicalKeyboardKey.arrowUp);
        expect(focused(), 'PauseScreenCast');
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

        // Switched off in the settings it goes, and stays away.
        await SettingsService.instance.write(SettingsService.pauseScreen, false);
        await pause.settle();
        expect(left, findsNothing);
        expect(scenes, findsNothing);
      },
    );
  });
}
