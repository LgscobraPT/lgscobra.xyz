import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/time_pick.dart';
import 'package:plezy/screens/time_pick/evening_line.dart';
import 'package:plezy/screens/time_pick/time_pick_invite.dart';
import 'package:plezy/screens/time_pick/time_pick_screen.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

class _Server implements TimedTitlesSource {
  static const _films = [
    ('Alpha', 80, 'Comedy'),
    ('Bravo', 85, 'Comedy'),
    ('Charlie', 88, 'Drama'),
    ('Delta', 90, 'Drama'),
    ('Echo with a name that goes on for a good while', 82, 'Action'),
    ('Foxtrot', 118, 'Romance'),
    ('Golf', 170, 'Action'),
  ];

  @override
  Future<List<TimedTitle>> fetchTimedTitles(List<String> libraryIds) async => [
    for (final (name, minutes, genre) in _films)
      TimedTitle(
        id: name,
        name: name,
        kind: MediaKind.movie,
        length: Duration(minutes: minutes),
        rating: 7,
        genres: [genre],
      ),
  ];

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => [
    for (final id in ids)
      testMediaItem(
        id: id,
        title: id,
        summary: 'Somebody wants something and somebody else is in the way, for most of an evening. ' * 3,
        year: 2020,
        rating: 7,
        genres: [_films.firstWhere((film) => film.$1 == id).$3],
        durationMs: Duration(minutes: _films.firstWhere((film) => film.$1 == id).$2).inMilliseconds,
      ),
  ];

  @override
  Future<MediaItem?> fetchEpisodeToPlay(String seriesId) async => null;
}

Future<TimePicker> _picker() async {
  final server = _Server();
  return TimePicker(source: server, titles: await server.fetchTimedTitles(const []));
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  setUp(resetSharedPreferencesForTest);

  Future<void> show(WidgetTester tester, Widget page, {Size size = const Size(1440, 810)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: InputModeTracker(child: child!),
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1440, 810),
    Duration available = const Duration(minutes: 90),
    Future<TimePicker> Function() load = _picker,
  }) => show(
    tester,
    TimePickScreen(available: available, load: load, now: () => DateTime(2026, 12, 30, 21), seed: 1),
    size: size,
  );

  for (final size in const [Size(1280, 720), Size(1920, 1080), Size(900, 600), Size(360, 640), Size(740, 360)]) {
    testWidgets('fits ${size.width.toInt()} x ${size.height.toInt()}', (tester) async {
      await open(tester, size: size);
      expect(find.textContaining('I have 1h 30min', findRichText: true), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Play'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Ends at 22:'), findsOneWidget);
    });
  }

  testWidgets('says when the film ends, and never after the time is up', (tester) async {
    await open(tester);
    expect(find.descendant(of: find.byType(EveningLine), matching: find.text('until 22:30')), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      final ends = tester.widget<Text>(find.textContaining('Ends at ')).data!;
      expect(ends.compareTo('Ends at 22:30'), lessThanOrEqualTo(0));
      await tester.tap(find.text(t.timePick.another));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('another one brings the next in line', (tester) async {
    await open(tester);
    final next = tester
        .widgetList<Text>(find.descendant(of: find.byType(ListView), matching: find.byType(Text)))
        .first
        .data!;
    await tester.tap(find.text(t.timePick.another));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(ListView), matching: find.text(next)), findsNothing);
    expect(find.text(next), findsOneWidget);
  });

  testWidgets('a mood changes the wish and the answer', (tester) async {
    await open(tester);
    await tester.tap(find.text('A laugh'));
    await tester.pumpAndSettle();
    expect(find.textContaining('and I feel like a laugh', findRichText: true), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Bravo'), findsOneWidget);
    expect(find.text('Charlie'), findsNothing);
    // Nothing here would scare anyone.
    expect(find.text('A scare'), findsNothing);
  });

  testWidgets('without a film that short it says how much time one takes', (tester) async {
    await open(tester);
    await tester.tap(find.text('Romance'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing like that ends before 22:30.'), findsOneWidget);
    await tester.tap(find.text('Make it 2h'));
    await tester.pumpAndSettle();
    expect(find.text('Foxtrot'), findsOneWidget);
    expect(find.text('Ends at 22:58'), findsOneWidget);
  });

  testWidgets('the line takes a drag, and arrows from the keyboard', (tester) async {
    await open(tester);
    final line = tester.getRect(find.byType(EveningLine));
    await tester.dragFrom(line.centerLeft + Offset(line.width * 90 / 240, 8), Offset(line.width * 60 / 240, 0));
    await tester.pumpAndSettle();
    expect(find.text('until 23:30'), findsOneWidget);
    expect(find.textContaining('I have 2h 30min', findRichText: true), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('until 23:25'), findsOneWidget);
  });

  testWidgets('arrows reach every part of the page', (tester) async {
    await open(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowRight);
    expect(find.text('until 22:35'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter);
    expect(find.textContaining('and I feel like anything', findRichText: true), findsNothing);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'TimePick:Play');
  });

  testWidgets('scrolling a phone from the line leaves the time alone, a tap sets it', (tester) async {
    await open(tester, size: const Size(360, 640));
    final line = tester.getRect(find.byType(EveningLine));
    final at = line.topLeft + Offset(line.width * 0.75, 53);
    final finger = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 200));
    await finger.moveBy(const Offset(0, -40));
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.textContaining('I have 1h 30min', findRichText: true), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(find.textContaining('I have 3h', findRichText: true), findsOneWidget);
  });

  testWidgets('Escape leaves the page', (tester) async {
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const TimePickScreen(load: _picker, seed: 1)),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickScreen), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TimePickScreen), findsNothing);
  });

  testWidgets('offers another try after a failure', (tester) async {
    var fail = true;
    await open(tester, load: () => fail ? Future.error(StateError('offline')) : _picker());
    expect(find.text(t.timePick.failed), findsOneWidget);
    fail = false;
    await tester.tap(find.text(t.common.retry));
    await tester.pumpAndSettle();
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('home asks how much time there is and says until when', (tester) async {
    await show(tester, Scaffold(body: TimePickInvite(now: () => DateTime(2026, 12, 30, 23, 15))));
    expect(find.text('How much time do you have?'), findsOneWidget);
    expect(find.text('1h 30min'), findsOneWidget);
    expect(find.text('until 00:45'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('home fits a narrow phone', (tester) async {
    await show(
      tester,
      Scaffold(body: TimePickInvite(now: () => DateTime(2026, 12, 30, 23, 15))),
      size: const Size(320, 640),
    );
    expect(find.text('30min'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
