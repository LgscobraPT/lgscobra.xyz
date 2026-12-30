import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/finish_line.dart';
import 'package:plezy/media/viewing_pace.dart';
import 'package:plezy/profiles/series_paces.dart';
import 'package:plezy/screens/finish_line/finish_line_controller.dart';
import 'package:plezy/screens/finish_line/finish_line_labels.dart';
import 'package:plezy/screens/finish_line/finish_line_panel.dart';
import 'package:plezy/services/storage_service.dart';

import '../../test_helpers/prefs.dart';
import '../../test_helpers/viewer_store.dart';

/// A Wednesday evening.
final _now = DateTime(2026, 12, 30, 21);

DateTime _ago(int days) => DateTime(2026, 12, 30 - days, 21);

/// Seasons of [sizes] episodes, the first of them watched one an evening.
SeriesProgress _series(List<int> sizes, {int watched = 0, int ago = 1, bool isAiring = false}) {
  var index = 0;
  return SeriesProgress([
    for (final (season, size) in sizes.indexed)
      for (var number = 1; number <= size; number++)
        SeriesEpisode(
          id: '$season-$number',
          season: season + 1,
          number: number,
          length: const Duration(minutes: 50),
          played: index < watched,
          at: index < watched ? _ago(ago + watched - 1 - index++) : null,
        ),
  ], isAiring: isAiring);
}

class _Server implements SeriesProgressSource {
  _Server(this.progress);

  SeriesProgress progress;
  Map<String, List<DateTime>> times = {};
  int asked = 0;

  @override
  Future<SeriesProgress> fetchSeriesProgress(String seriesId) async => progress;

  @override
  Future<Map<String, List<DateTime>>> fetchEpisodeTimes() async {
    asked++;
    return times;
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('pt_PT');
  });
  setUp(() {
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  group('words', () {
    String headline(SeriesProgress progress, {ViewingPace? pace, ViewingHabit? others}) =>
        FinishLine.of(progress, now: _now, pace: pace, otherSeries: others).headline(_now);
    final others = ViewingHabit.across([
      [_ago(3), _ago(2), _ago(1)],
    ]);

    test('say when the end is reached', () {
      expect(headline(_series([8], watched: 4)), 'You finish on January 2');
      expect(headline(_series([5], watched: 4)), 'You finish today');
      expect(headline(_series([6], watched: 4)), 'You finish tomorrow');
      expect(headline(_series([8], watched: 4, isAiring: true)), "You're caught up on January 2");
      expect(headline(_series([3], watched: 3)), 'You finished on December 29');
      expect(headline(_series([3], watched: 3, isAiring: true)), "You're all caught up");
    });

    test('say so where it depends on beginning', () {
      expect(headline(_series([4]), others: others), 'Start now and you finish on January 2');
      expect(headline(_series([8], watched: 4, ago: 30)), 'Pick it up now and you finish on January 2');
      expect(headline(_series([4]), pace: ViewingPace(episodes: 4)), 'You finish today');
    });

    test('name the year of a day that is far away', () {
      expect(headline(_series([900]), others: others), 'Start now and you finish on June 16, 2029');
    });

    test('say how much is left and where the pace is from', () {
      FinishLine line(SeriesProgress progress, {ViewingPace? pace, ViewingHabit? others}) =>
          FinishLine.of(progress, now: _now, pace: pace, otherSeries: others);
      expect(line(_series([100], watched: 4)).left, '96 episodes left, about 80 hours');
      expect(line(_series([6], watched: 4)).left, '2 episodes left, about 1h 40min');
      expect(line(_series([6], watched: 4)).paceNote(_now), 'You watch about 1 a day');
      expect(line(_series([6], watched: 4, ago: 30)).paceNote(_now), 'You used to watch about 1 a day');
      expect(line(_series([6]), others: others).paceNote(_now), 'Other series you watch at about 1 a day');
      expect(line(_series([6])).paceNote(_now), 'Set a pace to see when you finish');
      expect(line(_series([6]), pace: ViewingPace(episodes: 2)).paceNote(_now), 'Today: 2 episodes, 1h 40min');
      final watchedToday = _series([6], watched: 2, ago: 0);
      expect(line(watchedToday, pace: ViewingPace(episodes: 1)).paceNote(_now), 'Done for today');
      final saturdays = ViewingPace(episodes: 2, weekdays: const {DateTime.saturday});
      expect(line(_series([6]), pace: saturdays).paceNote(_now), 'Next ones: Saturday');
    });

    test('name the days of the week as the language orders them', () async {
      expect(weekdaysInOrder().map((day) => day.letter).join(), 'SMTWTFS');
      expect(weekdaysInOrder().first.weekday, DateTime.sunday);
      await LocaleSettings.setLocale(AppLocale.ptPt);
      expect(weekdaysInOrder().map((day) => day.letter).join(), 'STQQSSD');
      expect(weekdaysInOrder().first.weekday, DateTime.monday);
    });
  });

  Future<SeriesPaces> paces([MemoryViewerStore? store]) async =>
      SeriesPaces(profileId: 'viewer-1', prefs: (await StorageService.getInstance()).prefs, store: () => store);

  group('panel', () {
    Future<FinishLineController> show(WidgetTester tester, _Server server, {double width = 1200}) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final chosen = (await tester.runAsync(paces))!;
      final controller = FinishLineController(seriesId: 'show', source: server, paces: chosen);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => InputModeTracker(child: child!),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => controller.line == null
                    ? const SizedBox()
                    : FinishLinePanel(line: controller.line!, onPace: controller.choose),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    for (final width in [360.0, 1200.0]) {
      testWidgets('the date follows the pace that is chosen, $width wide', (tester) async {
        await withClock(Clock.fixed(_now), () async {
          await show(tester, _Server(_series([4, 8], watched: 4)), width: width);
          expect(find.text('You finish on January 6'), findsOneWidget);
          expect(find.text('Episodes a day'), findsNothing);

          await tester.tap(find.text('Set a pace'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('One episode more'));
          await tester.pumpAndSettle();
          expect(find.text('You finish on January 2'), findsOneWidget);
          expect(find.text('2 a day'), findsOneWidget);

          await tester.tap(find.byTooltip('Thursday'));
          await tester.pumpAndSettle();
          expect(find.text('You finish on January 3'), findsOneWidget);
          expect(find.text('2 a day, 6 days a week'), findsOneWidget);

          await tester.tap(find.text('Back to my own pace'));
          await tester.pumpAndSettle();
          expect(find.text('You finish on January 6'), findsOneWidget);
          expect(find.text('Episodes a day'), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(seconds: 3));
        });
      });
    }

    testWidgets('someone who has no pace yet starts from one a day', (tester) async {
      await withClock(Clock.fixed(_now), () async {
        final controller = await show(tester, _Server(_series([4])));
        expect(find.text('4 episodes left, about 3 hours'), findsOneWidget);

        await tester.tap(find.text('Set a pace'));
        await tester.pumpAndSettle();
        expect(controller.line!.pace, ViewingPace(episodes: 1));
        expect(find.text('You finish on January 2'), findsOneWidget);

        await tester.tap(find.text('Back to my own pace'));
        await tester.pumpAndSettle();
        expect(controller.line!.pace, isNull);
        await tester.pump(const Duration(seconds: 3));
      });
    });

    testWidgets('one day always stays on', (tester) async {
      await withClock(Clock.fixed(_now), () async {
        final controller = await show(tester, _Server(_series([8], watched: 4)));
        controller.choose(ViewingPace(episodes: 1, weekdays: const {DateTime.friday}));
        await tester.tap(find.byType(AnimatedRotation));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Friday'));
        await tester.pumpAndSettle();
        expect(controller.line!.pace!.weekdays, {DateTime.friday});
        await tester.pump(const Duration(seconds: 3));
      });
    });

    testWidgets('can be used with the keys', (tester) async {
      await withClock(Clock.fixed(_now), () async {
        final controller = await show(tester, _Server(_series([4, 8], watched: 4)));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(controller.line!.pace, ViewingPace(episodes: 2));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(controller.line!.pace!.weekdays, isNot(contains(DateTime.sunday)));
        await tester.pump(const Duration(seconds: 3));
      });
    });

    testWidgets('a long series fits a narrow page', (tester) async {
      await withClock(Clock.fixed(_now), () async {
        await show(tester, _Server(_series([for (var i = 0; i < 36; i++) 22], watched: 300)), width: 320);
        expect(find.textContaining('S36'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('other series are asked about only for a new one', (tester) async {
      await withClock(Clock.fixed(_now), () async {
        final known = _Server(_series([8], watched: 4));
        await show(tester, known);
        expect(known.asked, 0);

        final fresh = _Server(_series([4]))
          ..times = {
            'show': [_ago(9), _ago(1)],
            'other': [_ago(3), _ago(2), _ago(1)],
          };
        await show(tester, fresh);
        expect(fresh.asked, 1);
        expect(find.text('Start now and you finish on January 2'), findsOneWidget);
      });
    });

    testWidgets('the end moves once more was watched', (tester) async {
      await withClock(Clock.fixed(_now), () async {
        final server = _Server(_series([8], watched: 4));
        final controller = await show(tester, server);
        server.progress = _series([8], watched: 7);
        controller
          ..refresh()
          ..refresh();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('You finish today'), findsOneWidget);
      });
    });
  });
}
