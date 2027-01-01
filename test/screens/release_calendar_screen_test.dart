import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/calendar/airing.dart';
import 'package:plezy/calendar/release_calendar.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/screens/calendar/airing_cards.dart';
import 'package:plezy/screens/calendar/month_grid.dart';
import 'package:plezy/screens/calendar/next_release.dart';
import 'package:plezy/screens/calendar/release_calendar_screen.dart';
import 'package:plezy/screens/calendar/week_board.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';
import 'package:plezy/widgets/focusable_tab_chip.dart';
import 'package:provider/provider.dart';

import '../calendar/calendar_fakes.dart';
import '../test_helpers/io_fakes.dart';
import '../test_helpers/prefs.dart';

void main() {
  // Friday at three in the afternoon in Japan.
  final now = japan(2027, 1, 1, 15);

  late Directory folder;
  late Watchlist list;
  late FakeAiring source;
  late FakeServer server;
  late ReleaseCalendar calendar;

  setUp(() async {
    await initializeDateFormatting();
    resetSharedPreferencesForTest();
    folder = Directory.systemTemp.createTempSync('calendar');
    PathProviderPlatform.instance = FakePathProvider(folder);
    await SettingsService.getInstance();
    list = Watchlist(profileId: 'p', prefs: (await StorageService.getInstance()).prefs, store: () => null);
    source = FakeAiring()
      ..add(1, 'Wednesday show', shown: {7: japan(2026, 12, 30, 21)})
      ..add(2, 'Tonight', popularity: 9, count: 12, shown: {12: japan(2027, 1, 1, 21)})
      ..add(3, 'Night owls', shown: {1: japan(2027, 1, 2, 0, 30), 2: japan(2027, 1, 9, 0, 30)})
      ..add(4, 'Someday', state: AnimeState.upcoming, start: const RoughDate(2027, 4))
      ..add(5, 'Not followed', shown: {3: japan(2027, 1, 1, 22)})
      ..add(6, 'Here already', shown: {3: japan(2027, 1, 3, 22)});
    server = FakeServer()
      ..has('Wednesday show', episodes: [DateTime.utc(2026, 12, 30)])
      ..has('Here already');
  });

  tearDown(() => folder.deleteSync(recursive: true));

  void follow(List<int> ids) => list.addAll([
    for (final id in ids)
      WatchlistEntry(
        kind: MediaKind.show,
        title: source.anime[id]!.title,
        ids: CatalogItemIds(anilist: id),
        anime: true,
      ),
  ]);

  Future<void> settle(WidgetTester tester) async {
    // The files of the calendar are real ones.
    for (var turn = 0; turn < 6; turn++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final titles = ServerTitles(() => server);
    calendar = ReleaseCalendar(
      profileId: 'p',
      list: list,
      titles: titles,
      server: () => server,
      source: source,
      mappings: FakeMappings(),
      now: () => now,
    );
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: list),
            ChangeNotifierProvider.value(value: calendar),
            Provider.value(value: titles),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.dark),
            home: ReleaseCalendarScreen(now: () => now),
          ),
        ),
      ),
    );
    await settle(tester);
    addTearDown(() {
      calendar.dispose();
      list.dispose();
    });
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  testWidgets('a wide window has a column for each day, with what is next on top', (tester) async {
    follow([1, 2, 3, 4]);
    await open(tester, const Size(1280, 1600));

    expect(find.byType(WeekBoard), findsOneWidget);
    expect(find.descendant(of: find.byType(NextRelease), matching: find.text('Tonight')), findsOneWidget);
    expect(find.textContaining('in 6h'), findsWidgets);
    double columnOf(String title) =>
        tester.getTopLeft(find.descendant(of: find.byType(WeekBoard), matching: find.text(title))).dx;
    expect(columnOf('Wednesday show'), lessThan(columnOf('Tonight')));
    // Half past midnight on Saturday in Japan is Saturday, whatever it is here.
    expect(columnOf('Night owls'), greaterThan(columnOf('Tonight')));
    expect(columnOf('Night owls'), tester.getTopLeft(find.textContaining('Sat', findRichText: true).first).dx - 2);
    expect(find.text(t.calendar.onServer), findsOneWidget);
    expect(find.text('April 2027'), findsOneWidget);
    expect(find.text('Not followed'), findsNothing);

    // What is on the server and airs soon can be followed from here.
    final follows = find.descendant(of: find.byType(FollowCard), matching: find.text(t.calendar.follow));
    await tester.ensureVisible(follows);
    await tester.pump();
    await tester.tap(follows);
    await settle(tester);
    expect(list.entries.map((entry) => entry.title), contains('Here already'));
    expect(find.descendant(of: find.byType(WeekBoard), matching: find.text('Here already')), findsOneWidget);

    await tester.ensureVisible(find.byTooltip(t.calendar.later));
    await tester.pump();
    await tester.tap(find.byTooltip(t.calendar.later));
    await settle(tester);
    expect(find.byType(NextRelease), findsNothing);
    expect(find.descendant(of: find.byType(WeekBoard), matching: find.text('Night owls')), findsOneWidget);
    expect(find.descendant(of: find.byType(WeekBoard), matching: find.text('Tonight')), findsNothing);
    await close(tester);
  });

  testWidgets('a phone starts at today, and the days gone by come last', (tester) async {
    follow([1, 2, 3]);
    await open(tester, const Size(390, 2400));
    double heightOf(String title) =>
        tester.getTopLeft(find.descendant(of: find.byType(WeekList), matching: find.text(title))).dy;
    expect(heightOf('Tonight'), lessThan(heightOf('Night owls')));
    expect(heightOf('Night owls'), lessThan(heightOf(t.calendar.earlierThisWeek)));
    expect(heightOf(t.calendar.earlierThisWeek), lessThan(heightOf('Wednesday show')));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  for (final size in const [Size(390, 1600), Size(1280, 1400)]) {
    testWidgets('the month opens the week of a day, ${size.width.round()} wide', (tester) async {
      follow([1, 2, 3, 5, 6]);
      await open(tester, size);
      await tester.tap(find.text(t.calendar.month));
      await settle(tester);
      expect(find.byType(MonthGrid), findsOneWidget);
      expect(find.text('January 2027'), findsOneWidget);
      expect(SettingsService.instance.read(SettingsService.calendarByMonth), isTrue);

      await tester.tap(find.descendant(of: find.byType(MonthGrid), matching: find.text('9')));
      await settle(tester);
      expect(find.byType(MonthGrid), findsNothing);
      expect(find.text('Jan 4 – Jan 10'), findsOneWidget);
      expect(find.text('Night owls'), findsWidgets);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('without any anime it leads to all of them, where they are followed', (tester) async {
    await open(tester, const Size(1280, 1000));
    expect(find.text(t.calendar.empty), findsOneWidget);
    await tester.tap(find.text(t.calendar.pick));
    await settle(tester);

    // Only the day that is chosen.
    expect(find.text('Tonight'), findsOneWidget);
    expect(find.text('Not followed'), findsOneWidget);
    expect(find.text('Night owls'), findsNothing);
    await tester.tap(find.byWidgetPredicate((widget) => widget is FocusableTabChip && widget.label == 'Sat 2'));
    await settle(tester);
    expect(find.text('Night owls'), findsOneWidget);

    await tester.tap(find.text(t.calendar.follow));
    await settle(tester);
    expect(list.entries.single.title, 'Night owls');
    expect(find.text(t.calendar.following), findsOneWidget);

    await tester.tap(find.text(t.calendar.following));
    await settle(tester);
    expect(list.entries, isEmpty);
    await close(tester);
  });

  testWidgets('the page can be walked with the arrow keys', (tester) async {
    follow([1, 2, 3]);
    await open(tester, const Size(1280, 1600));
    Focus.of(tester.element(find.text(t.calendar.mine))).requestFocus();
    await tester.pump();
    final seen = <String>{};
    // Nothing is on Monday, which is where the keys come down, and go up again.
    for (var press = 0; press < 16; press++) {
      if (press == 8) expect(seen, {'next', 'week', 'suggestions'});
      if (press == 8) seen.clear();
      await tester.sendKeyEvent(press < 8 ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 300));
      final at = FocusManager.instance.primaryFocus!.context!;
      if (at.findAncestorWidgetOfExactType<NextRelease>() != null) seen.add('next');
      if (at.findAncestorWidgetOfExactType<WeekBoard>() != null) seen.add('week');
      if (at.findAncestorWidgetOfExactType<FollowCard>() != null) seen.add('suggestions');
    }
    expect(seen, {'next', 'week', 'suggestions'});
    await close(tester);
  });

  testWidgets('says so when the dates could not be loaded, and tries again', (tester) async {
    follow([2]);
    source.offline = true;
    await open(tester, const Size(1280, 1000));
    expect(find.text(t.calendar.failed), findsOneWidget);
    source.offline = false;
    await tester.tap(find.text(t.common.retry));
    await settle(tester);
    expect(find.text(t.calendar.failed), findsNothing);
    expect(find.text('Tonight'), findsWidgets);
    await close(tester);
  });
}
