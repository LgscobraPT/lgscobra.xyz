import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/screens/what_next/film_case.dart';
import 'package:plezy/screens/what_next/film_ticket.dart';
import 'package:plezy/screens/what_next/what_next_screen.dart';
import 'package:plezy/theme/aurora.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/what_next/what_next.dart';

import '../../test_helpers/media_items.dart';

void main() {
  // Its words are longer than the English ones.
  setUpAll(() async {
    await initializeDateFormatting();
    await LocaleSettings.setLocale(AppLocale.ptPt);
  });
  tearDownAll(() => LocaleSettings.setLocale(AppLocale.en));

  const longTitle = 'The Extraordinary Voyage of the Northern Lighthouse Keepers and Their Impossible Signal';
  NextPick pick(String title, NextReason reason, [String? name]) => (
    film: testMediaItem(
      id: title,
      title: title,
      year: 2021,
      rating: 8.1,
      contentRating: 'PG-13',
      durationMs: 7200000,
      genres: ['Science Fiction', 'Adventure'],
      summary: 'A lighthouse keeper intercepts a signal that should not exist. ' * 5,
    ),
    reason: reason,
    name: name,
  );
  final next = WhatNext(
    film: testMediaItem(id: 'film', title: longTitle, durationMs: 7200000),
    picks: [
      pick(longTitle, NextReason.sequel),
      pick('Undertow', NextReason.alike, longTitle),
      pick('Salt and Iron', NextReason.director, 'Ines Varela'),
      pick('Night Ferry', NextReason.genre, 'Science Fiction'),
    ],
  );

  Future<void> open(WidgetTester tester, Size size, {bool still = false, double textScale = 1, WhatNext? of}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          navigatorKey: navigator,
          theme: monoTheme(MonoPalette.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still, textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: Text('Browse')),
        ),
      ),
    );
    navigator.currentState!.push(WhatNextScreen.route(of ?? next)).ignore();
    await tester.pump();
    await tester.pump();
  }

  Finder chosen(String title) =>
      find.byWidgetPredicate((widget) => widget is FilmCase && widget.chosen && widget.film.id == title);

  for (final (size, textScale) in const [
    (Size(1920, 1080), 1.0),
    (Size(1440, 810), 1.3),
    (Size(1024, 600), 1.0),
    (Size(844, 390), 1.0),
    (Size(740, 360), 1.2),
    (Size(720, 900), 1.0),
    (Size(412, 880), 1.0),
    (Size(360, 640), 1.3),
  ]) {
    testWidgets('fits ${size.width} by ${size.height}, text $textScale', (tester) async {
      await open(tester, size, textScale: textScale);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final window = Offset.zero & size;
      final buttons = [
        tester.getRect(find.byType(AuroraButton)),
        tester.getRect(find.widgetWithText(GlassButton, t.cinema.moreInfo)),
      ];
      final cases = [for (final it in find.byType(FilmCase).evaluate()) tester.getRect(find.byWidget(it.widget))];
      expect(cases, hasLength(4));
      expect(tester.getRect(find.byType(FilmTicket)).right, lessThanOrEqualTo(size.width));
      for (final button in buttons) {
        expect(button.left >= 0 && button.right <= size.width, isTrue);
        for (final it in cases) {
          expect(button.overlaps(it), isFalse, reason: '$button under $it');
        }
      }
      if (size.width >= 720) {
        for (final it in cases) {
          expect(window.contains(it.topLeft) && it.right <= size.width, isTrue, reason: '$it outside $window');
        }
      }
    });
  }

  testWidgets('everything is there at once without animations', (tester) async {
    await open(tester, const Size(1440, 810), still: true);
    expect(find.text(t.whatNext.watched), findsOneWidget);
    expect(tester.widget<FilmTicket>(find.byType(FilmTicket)).hasPicture, isTrue);
    expect(tester.widget<FilmTicket>(find.byType(FilmTicket)).printed.value, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a pressed poster is shown, with its own reason', (tester) async {
    await open(tester, const Size(1440, 810));
    await tester.pumpAndSettle();
    expect(chosen(longTitle), findsOneWidget);
    await tester.tap(find.byWidgetPredicate((widget) => widget is FilmCase && widget.film.id == 'Salt and Iron'));
    await tester.pumpAndSettle();
    expect(chosen('Salt and Iron'), findsOneWidget);
    // On its poster, and above its name.
    expect(find.text(t.whatNext.director(name: 'Ines Varela')), findsNWidgets(2));
    expect(find.text('Salt and Iron'), findsOneWidget);
  });

  testWidgets('keys go from Play to the posters, and Escape goes back', (tester) async {
    await open(tester, const Size(1440, 810));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6 && chosen('Undertow').evaluate().isEmpty; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    expect(chosen('Undertow'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(WhatNextScreen), findsNothing);
    expect(find.text('Browse'), findsOneWidget);
  });

  testWidgets('one film alone is enough', (tester) async {
    await open(
      tester,
      const Size(1440, 810),
      of: WhatNext(film: next.film, picks: [next.picks[1]]),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(chosen('Undertow'), findsOneWidget);
  });
}
