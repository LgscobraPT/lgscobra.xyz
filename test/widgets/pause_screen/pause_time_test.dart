import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/mpv/player/player_stream_controllers.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_screen_controller.dart';
import 'package:plezy/widgets/video_controls/pause_screen/pause_time.dart';

import '../../test_helpers/prefs.dart';

// Nine in the evening, with fifty minutes left.
final DateTime _now = DateTime(2026, 10, 6, 21);
const PlayerState _paused = PlayerState(position: Duration(minutes: 5), duration: Duration(minutes: 55));

int get _stop => SettingsService.instance.read(SettingsService.pauseStopAt);

void main() {
  late PauseScreenController controller;
  late int left;

  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
  });
  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    controller = PauseScreenController();
    left = 0;
  });
  tearDown(() => controller.dispose());

  /// The time of a pause at nine, with [following] episodes of fifty minutes to
  /// go. Its line stands for 400 pixels.
  Future<void> show(
    WidgetTester tester, {
    int following = 0,
    bool isEpisode = false,
    PlayerState state = _paused,
    PauseTimeShape shape = PauseTimeShape.end,
    double width = 412,
  }) async {
    final player = _StillPlayer(state);
    addTearDown(player.closeStreamControllers);
    controller.sync(paused: true, allowed: true);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
        home: Center(
          child: SizedBox(
            width: width,
            child: PauseTime(
              controller: controller,
              player: player,
              arrival: const AlwaysStoppedAnimation(1),
              following: List.filled(following, const Duration(minutes: 50)),
              isEpisode: isEpisode,
              shape: shape,
              onLeave: () => left++,
              now: () => _now,
            ),
          ),
        ),
      ),
    );
    await tester.pump(PauseScreenController.delay);
    await tester.pumpAndSettle();
  }

  testWidgets('without an hour it tells what is left and when it ends', (tester) async {
    await show(tester);
    expect(find.text('50min left'), findsOneWidget);
    expect(find.text('Ends at 21:50'), findsOneWidget);
    expect(find.text('Hour to stop'), findsOneWidget);
  });

  testWidgets('a faster film ends sooner', (tester) async {
    await show(tester, state: _paused.copyWith(rate: 2));
    expect(find.text('25min left'), findsOneWidget);
    expect(find.text('Ends at 21:25'), findsOneWidget);
  });

  testWidgets('a stream without an end has nothing to tell', (tester) async {
    await show(tester, state: const PlayerState(position: Duration(minutes: 5)));
    expect(find.byType(Text), findsNothing);
    expect(controller.requestFocus(), isFalse);
  });

  testWidgets('a click asks for an hour to stop, another one takes it back', (tester) async {
    await show(tester, following: 5, isEpisode: true);
    // This one and two more, on the line.
    for (final hour in const ['21:50', '22:40', '23:30']) {
      expect(find.text(hour), findsOneWidget);
    }
    await tester.tap(find.text('Hour to stop'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_stop, 23 * 60);
    expect(find.text('Time for one more episode'), findsOneWidget);
    expect(find.text('Ends at 21:50 · 50min left'), findsOneWidget);
    expect(find.text('23:00'), findsOneWidget);
    expect(find.text('Hour to stop'), findsNothing);

    await tester.tap(find.byTooltip('Drag to change, click to remove'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(_stop, -1);
    expect(find.text('50min left'), findsOneWidget);
  });

  testWidgets('an episode counts how many more fit in before the hour', (tester) async {
    for (final (hour, words) in const [
      (24 * 60 - 20, 'Time for 2 more episodes'),
      (22 * 60 + 40, 'Time for one more episode'),
      (22 * 60 + 38, 'The last one for today'),
      (21 * 60 + 50, 'The last one for today'),
      (21 * 60 + 40, '50min left'),
    ]) {
      await SettingsService.instance.write(SettingsService.pauseStopAt, hour);
      await show(tester, following: 5, isEpisode: true);
      expect(find.text(words), findsOneWidget, reason: '$hour');
    }
    expect(find.text('Ends at 21:50 · 10min past your hour'), findsOneWidget);
  });

  testWidgets('a film tells how far from the hour it ends', (tester) async {
    for (final (hour, words) in const [
      (22 * 60 + 15, 'Ends at 21:50 · 25min before your hour'),
      (21 * 60 + 50, 'Ends at 21:50'),
      (21 * 60, 'Ends at 21:50 · 50min past your hour'),
      // Not an hour for tonight.
      (12 * 60, 'Ends at 21:50'),
    ]) {
      await SettingsService.instance.write(SettingsService.pauseStopAt, hour);
      await show(tester);
      expect(find.text('50min left'), findsOneWidget);
      expect(find.text(words), findsOneWidget, reason: '$hour');
    }
  });

  testWidgets('an hour that has gone by stands where the evening begins', (tester) async {
    final moon = find.byTooltip('Drag to change, click to remove');
    await SettingsService.instance.write(SettingsService.pauseStopAt, 20 * 60 + 15);
    await show(tester, following: 5, isEpisode: true);
    final line = tester.getRect(find.byType(PauseTime));
    expect(find.text('Ends at 21:50 · 1h 35min past your hour'), findsOneWidget);
    expect(tester.getCenter(moon).dx, closeTo(line.left, 0.5));

    // One for later has its place on the line.
    await SettingsService.instance.write(SettingsService.pauseStopAt, 22 * 60 + 15);
    await show(tester, following: 5, isEpisode: true);
    expect(tester.getCenter(moon).dx, closeTo(line.left + 300, 0.5));
  });

  testWidgets('the hour follows the mouse and is kept once it is let go', (tester) async {
    await SettingsService.instance.write(SettingsService.pauseStopAt, 23 * 60);
    await show(tester, following: 5, isEpisode: true);
    // The line stands for the two and a half hours to the first end past it.
    final moon = tester.getCenter(find.byTooltip('Drag to change, click to remove'));
    final mouse = await tester.startGesture(moon, kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(-40, 0));
    await tester.pump();
    await mouse.moveBy(const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(_stop, 23 * 60, reason: 'not yet');
    expect(find.text('The last one for today'), findsOneWidget);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(_stop, 22 * 60 + 30);
    expect(find.text('The last one for today'), findsOneWidget);
  });

  testWidgets('arrow keys move the hour five minutes at a time', (tester) async {
    await SettingsService.instance.write(SettingsService.pauseStopAt, 22 * 60 + 40);
    await show(tester, following: 5, isEpisode: true);
    expect(controller.requestFocus(), isTrue);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'PauseScreenHour');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_stop, 22 * 60 + 35);
    expect(find.text('The last one for today'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(_stop, 22 * 60 + 50);
    expect(find.text('Time for one more episode'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(left, 1, reason: 'nothing is below it but the buttons');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_stop, -1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_stop, 23 * 60, reason: 'the keyboard is still on it');
  });

  testWidgets('without an hour the arrow keys lead to the other end of the line', (tester) async {
    await show(tester, following: 5, isEpisode: true);
    var cast = 0;
    controller.attachSpot(PauseSpot.cast, () {
      cast++;
      return true;
    });
    expect(controller.focusSpot(PauseSpot.time), isTrue);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'PauseScreenHour', reason: 'it is the last one');
    expect(cast, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(cast, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(cast, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(left, 1, reason: 'the buttons are below it');
    expect(cast, 2);
  });

  testWidgets('where not every hour has room, the last one in time stays', (tester) async {
    await SettingsService.instance.write(SettingsService.pauseStopAt, 22 * 60 + 45);
    // The line ends with the first episode past the hour, at 23:30.
    await show(tester, following: 5, isEpisode: true, width: 92);
    expect(find.text('22:40'), findsOneWidget);
    expect(find.text('21:50'), findsNothing);
    expect(find.text('23:30'), findsNothing);

    await show(tester, following: 5, isEpisode: true, width: 162);
    expect(find.text('23:30'), findsNothing);
    final apart = tester.getCenter(find.text('22:40')).dx - tester.getCenter(find.text('21:50')).dx;
    expect(apart, greaterThanOrEqualTo(41));
  });

  testWidgets('the hours stay between the ends of the line', (tester) async {
    // This one ends in a minute.
    const over = PlayerState(position: Duration(minutes: 54), duration: Duration(minutes: 55));
    await show(tester, following: 5, isEpisode: true, state: over);
    final line = tester.getRect(find.byType(PauseTime));
    expect(tester.getCenter(find.text('21:01')).dx, closeTo(line.left + 17.5, 0.01));
    expect(tester.getCenter(find.text('22:41')).dx, closeTo(line.right - PauseTime.beyond - 17.5, 0.01));
  });

  testWidgets('a phone leaves out what stands next to its timeline', (tester) async {
    await SettingsService.instance.write(SettingsService.pauseStopAt, 23 * 60);
    for (final shape in [PauseTimeShape.stacked, PauseTimeShape.beside]) {
      await show(tester, following: 5, isEpisode: true, shape: shape);
      expect(find.text('Time for one more episode'), findsOneWidget);
      expect(find.textContaining('Ends at'), findsNothing);
      expect(find.textContaining('left'), findsNothing);
      expect(find.text('23:00'), findsOneWidget, reason: 'the hour can be moved there as well');
      expect(controller.requestFocus(), isTrue);

      await show(tester, shape: shape);
      expect(find.text('50min left'), findsOneWidget);
      expect(find.text('1h 10min before your hour'), findsOneWidget);
    }
  });

  testWidgets('a film alone on a phone has the hour to stop with its words', (tester) async {
    final hour = find.text('Hour to stop');
    await show(tester, shape: PauseTimeShape.beside);
    final beside = tester.getRect(find.text('50min left'));
    expect(tester.getRect(hour).left, inInclusiveRange(beside.right + 16, beside.right + 60));
    expect(tester.getRect(hour).center.dy, closeTo(beside.center.dy, 4));

    await show(tester, shape: PauseTimeShape.stacked);
    final above = tester.getRect(find.text('50min left'));
    expect(tester.getRect(hour).top, inInclusiveRange(above.bottom, above.bottom + 12));
    expect(tester.getRect(hour).left, lessThan(above.left + 24), reason: 'its moon begins where the words do');

    await tester.tap(hour);
    await tester.pumpAndSettle();
    expect(_stop, 22 * 60);
    expect(find.text('10min before your hour'), findsOneWidget);
  });

  testWidgets('without room for the line there are the words', (tester) async {
    await SettingsService.instance.write(SettingsService.pauseStopAt, 23 * 60);
    await show(tester, following: 5, isEpisode: true, shape: PauseTimeShape.words);
    expect(find.text('Time for one more episode'), findsOneWidget);
    expect(find.textContaining('Ends at'), findsOneWidget);
    expect(find.byType(CustomPaint).evaluate().where((e) => (e.widget as CustomPaint).painter != null), isEmpty);
    expect(controller.requestFocus(), isFalse);
  });

  testWidgets('words that need more room than there is get smaller', (tester) async {
    await SettingsService.instance.write(SettingsService.pauseStopAt, 23 * 60);
    await tester.runAsync(() => LocaleSettings.setLocale(AppLocale.pt));
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));
    for (final shape in PauseTimeShape.values) {
      await show(tester, following: 5, isEpisode: true, shape: shape, width: 210);
      expect(tester.takeException(), isNull);
      final words = tester.getRect(find.text('Dá tempo de mais um episódio'));
      expect(words.width, lessThanOrEqualTo(210), reason: '$shape');
    }
  });
}

class _StillPlayer with PlayerStreamControllersMixin implements Player {
  _StillPlayer(this.state);

  @override
  final PlayerState state;

  @override
  late final PlayerStreams streams = createStreams();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
