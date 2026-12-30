import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/film_scenes/film_scene.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_layout.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_scenes.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_controller.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_scope.dart';

import '../../test_helpers/scene_pictures.dart';

const Duration _at = Duration(minutes: 10);
const Size _card = Size(160, 90);

String? _focused() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  late PauseScreenController controller;
  late List<ChosenScene> chosen;
  late int left;

  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));
  setUp(() {
    controller = PauseScreenController();
    chosen = [];
    left = 0;
  });
  tearDown(() => controller.dispose());

  /// The strip of a film paused at [_at], as the pause screen shows it.
  Future<void> show(
    WidgetTester tester,
    List<FilmScene> kept, {
    double width = 690,
    bool scrolls = false,
    bool mayMove = true,
    bool timeShown = false,
  }) async {
    controller.sync(paused: true, allowed: true, position: _at);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.bottomRight,
          child: SizedBox(
            width: width,
            child: TimelineTimeShown(
              shown: timeShown,
              child: PauseScenes(
                controller: controller,
                at: _at,
                kept: kept,
                cardOf: (_) => _card,
                arrival: const AlwaysStoppedAnimation(1),
                scrolls: scrolls,
                onChoose: mayMove ? chosen.add : null,
                onLeave: () => left++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(PauseScreenController.delay);
    await tester.pumpAndSettle();
  }

  double leftOf(WidgetTester tester, String label) => tester.getRect(find.text(label)).left;

  testWidgets('the newest scene is next to where the film stands, older ones before it', (tester) async {
    await show(tester, [
      for (final at in const [420, 540, 585]) sceneAt(at),
    ]);
    expect(leftOf(tester, '3min ago'), lessThan(leftOf(tester, '1min ago')));
    expect(leftOf(tester, '1min ago'), lessThan(leftOf(tester, '15s ago')));
    // The strip ends where its room does.
    expect(tester.getRect(find.text('15s ago')).center.dx, closeTo(800 - _card.width / 2, 1));
  });

  testWidgets('shows as many as fit whole', (tester) async {
    final kept = [for (var at = 0; at < 590; at += 12) sceneAt(at)];
    await show(tester, kept, width: 4 * _card.width + 3 * PauseLayout.sceneGap);
    expect(find.byType(PauseScenePicture), findsNWidgets(4));
    await show(tester, kept, width: 4 * _card.width + 3 * PauseLayout.sceneGap - 1);
    expect(find.byType(PauseScenePicture), findsNWidgets(3));
    await show(tester, kept, width: _card.width - 1);
    expect(find.byType(PauseScenePicture), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a click goes back to the scene under the mouse, whose time it tells', (tester) async {
    final kept = [
      for (final at in const [420, 540, 585]) sceneAt(at),
    ];
    await show(tester, kept);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final at = tester.getCenter(find.byType(PauseScenePicture).at(1));
    await mouse.moveTo(at);
    await tester.pumpAndSettle();
    expect(find.text('Back to 9:00'), findsOneWidget);
    expect(find.text('1min ago'), findsNothing);

    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    expect(chosen.single.time, const Duration(minutes: 9));
    expect(chosen.single.scene, same(kept[1]));
    expect(chosen.single.place.width, closeTo(_card.width, 0.01));
    expect(chosen.single.place.height, closeTo(_card.height, 0.01));
    expect(chosen.single.place.contains(at), isTrue, reason: 'the picture grows from where it stands');
  });

  testWidgets('arrow keys go through them, and up and down away from them', (tester) async {
    await show(tester, [
      for (final at in const [420, 540, 585]) sceneAt(at),
    ]);
    var above = 0;
    controller.attachSpot(PauseSpot.cast, () {
      above++;
      return true;
    });
    expect(controller.requestFocus(), isTrue);
    await tester.pump();
    expect(_focused(), 'PauseScene0');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_focused(), 'PauseScene0', reason: 'nothing newer');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_focused(), 'PauseScene1');
    expect(find.text('Back to 9:00'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(above, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(left, 1);

    // It comes back to the one it was on.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(controller.requestFocus(), isTrue);
    await tester.pump();
    expect(_focused(), 'PauseScene1');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(chosen.single.time, const Duration(minutes: 9));
  });

  testWidgets('past the last ones there is what stands at their sides', (tester) async {
    final kept = [
      for (final at in const [540, 585]) sceneAt(at),
    ];
    final reached = <PauseSpot>[];
    for (final spot in const [PauseSpot.cast, PauseSpot.time]) {
      controller.attachSpot(spot, () {
        reached.add(spot);
        return true;
      });
    }
    await show(tester, kept);
    expect(controller.requestFocus(), isTrue);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(reached, [PauseSpot.time]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(_focused(), 'PauseScene1');
    expect(reached, [PauseSpot.time]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(reached, [PauseSpot.time, PauseSpot.cast]);

    // An upright phone has nothing at their sides.
    reached.clear();
    await show(tester, kept, scrolls: true);
    expect(controller.requestFocus(), isTrue);
    await tester.pump();
    for (final key in const [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight]) {
      for (var press = 0; press < 3; press++) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
    }
    expect(_focused(), 'PauseScene0');
    expect(reached, isEmpty);
  });

  testWidgets('after going back there is the way to where the viewer was', (tester) async {
    final kept = [
      for (final at in const [420, 540, 585, 900, 912]) sceneAt(at),
    ];
    controller.leaveFor(_at, position: const Duration(seconds: 910));
    await show(tester, kept);
    expect(find.byType(PauseScenePicture), findsNWidgets(4));
    expect(leftOf(tester, '15s ago'), lessThan(leftOf(tester, 'Where you were')));
    await tester.tap(find.text('Where you were'));
    expect(chosen.single.time, const Duration(seconds: 910), reason: 'to the second, not to the scene kept near it');
    expect(chosen.single.scene, same(kept.last));
  });

  testWidgets('also from a long shot, whose scene is that of its start', (tester) async {
    controller.leaveFor(_at, position: const Duration(seconds: 910));
    await show(tester, [
      for (final at in const [540, 585, 855]) sceneAt(at),
    ]);
    expect(find.text('Where you were'), findsOneWidget);
  });

  testWidgets('the bar takes the words of all scenes but the one a remote stands on', (tester) async {
    await show(tester, [
      for (final at in const [540, 585]) sceneAt(at),
    ], timeShown: true);
    double seen(String words) => tester
        .widgetList<AnimatedOpacity>(find.ancestor(of: find.text(words), matching: find.byType(AnimatedOpacity)))
        .fold(1, (all, one) => all * one.opacity);
    expect(seen('15s ago'), 0);
    controller.requestFocus();
    await tester.pumpAndSettle();
    expect(seen('Back to 9:45'), 1);
    expect(seen('1min ago'), 0);
  });

  testWidgets('somebody who may not move the film only looks at them', (tester) async {
    await show(tester, [
      for (final at in const [420, 540, 585]) sceneAt(at),
    ], mayMove: false);
    expect(find.byType(PauseScenePicture), findsNWidgets(3));
    await tester.tap(find.byType(PauseScenePicture).first);
    expect(chosen, isEmpty);
    expect(controller.requestFocus(), isFalse);
  });

  testWidgets('on a phone there are more to the side', (tester) async {
    await show(tester, [for (var at = 0; at < 590; at += 12) sceneAt(at)], width: 390, scrolls: true);
    final newest = find.byType(PauseScenePicture).last;
    expect(tester.getRect(newest).right, closeTo(800, 1));
    expect(tester.getRect(find.byType(PauseScenePicture).first).left, lessThan(410));
    await tester.drag(newest, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(newest).left, greaterThan(800));
  });
}
