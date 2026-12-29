import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/year_review.dart';
import 'package:plezy/screens/year_review/year_review_invite.dart';
import 'package:plezy/screens/year_review/year_review_screen.dart';

import '../../test_helpers/prefs.dart';

WatchDiary _diary() => WatchDiary([
  for (var i = 0; i < 9; i++)
    WatchedTitle(
      id: 'f$i',
      name: 'A film with quite a long name, part $i',
      kind: MediaKind.movie,
      runtime: const Duration(hours: 2),
      finished: true,
      at: DateTime(2026, 1 + i, 3),
      year: 2001,
      genres: const ['Science Fiction', 'Drama'],
    ),
  for (var i = 0; i < 40; i++)
    WatchedTitle(
      id: 'e$i',
      name: 'Chapter $i',
      kind: MediaKind.episode,
      runtime: const Duration(minutes: 50),
      finished: true,
      at: DateTime(2025, 11, 1 + i ~/ 3, 18 + i % 3),
      genres: const ['Comedy'],
      seriesId: 's${i % 6}',
      seriesName: 'Series ${i % 6}',
      season: 1,
      number: i,
    ),
]);

Future<void> _open(WidgetTester tester, {required Size size, required Future<WatchDiary> Function() load}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: YearReviewScreen(load: load, now: DateTime(2026, 12, 28)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  setUp(resetSharedPreferencesForTest);

  for (final size in const [Size(1280, 720), Size(1920, 1080), Size(360, 640), Size(740, 360)]) {
    testWidgets('every page fits ${size.width.toInt()} x ${size.height.toInt()}', (tester) async {
      await _open(tester, size: size, load: () async => _diary());
      expect(find.text('Your 2026'), findsOneWidget);
      for (final heading in ['January was your biggest month', 'Your films', 'Mostly Science Fiction', ', 2026']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(find.text(heading), findsOneWidget);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('Mostly Science Fiction'), findsOneWidget);
    });
  }

  testWidgets('another year is a menu away', (tester) async {
    await _open(tester, size: const Size(1280, 720), load: () async => _diary());
    await tester.tap(find.text('2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025').last);
    await tester.pumpAndSettle();
    expect(find.text('Your 2025'), findsOneWidget);
    expect(find.textContaining('40 episodes'), findsOneWidget);
  });

  testWidgets('says so when there is nothing, and offers another try after a failure', (tester) async {
    var fail = true;
    await _open(
      tester,
      size: const Size(1280, 720),
      load: () async => fail ? throw StateError('offline') : WatchDiary(const []),
    );
    expect(find.text('Your history could not be loaded.'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing here yet'), findsOneWidget);
  });

  testWidgets('the invitation goes away for good once closed', (tester) async {
    Widget home(DateTime now) => MaterialApp(
      home: Scaffold(
        body: YearReviewInvite(key: UniqueKey(), profileId: 'p', now: now),
      ),
    );
    await tester.pumpWidget(home(DateTime(2026, 11, 3)));
    await tester.pumpAndSettle();
    expect(find.text('See it'), findsNothing);
    await tester.pumpWidget(home(DateTime(2026, 12, 28)));
    await tester.pumpAndSettle();
    expect(find.text('Your 2026 is ready'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(home(DateTime(2027, 1, 4)));
    await tester.pumpAndSettle();
    expect(find.text('See it'), findsNothing);
  });

  testWidgets('a profile that has watched nothing is not invited', (tester) async {
    for (final hasWatched in [() async => false, () async => throw StateError('offline')]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: YearReviewInvite(
              key: UniqueKey(),
              profileId: 'p',
              hasWatched: hasWatched,
              now: DateTime(2026, 12, 28),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('See it'), findsNothing);
    }
  });
}
