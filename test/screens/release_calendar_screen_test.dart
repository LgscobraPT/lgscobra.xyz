import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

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
import 'package:plezy/screens/calendar/day_schedule.dart';
import 'package:plezy/screens/calendar/day_stack.dart';
import 'package:plezy/screens/calendar/month_mosaic.dart';
import 'package:plezy/screens/calendar/release_calendar_screen.dart';
import 'package:plezy/screens/calendar/week_wall.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';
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

  Finder onWall(String text) => find.descendant(of: find.byType(WeekWall), matching: find.text(text));
  Finder large(String text) => find.descendant(of: find.byType(DaySchedule), matching: find.text(text));

  Future<TestGesture> mouse(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  testWidgets('a wide window has the days side by side, with today open', (tester) async {
    follow([1, 2, 3, 4]);
    await open(tester, const Size(1280, 1600));

    expect(large('Tonight'), findsWidgets);
    expect(large('Wednesday show'), findsNothing);
    expect(find.textContaining('in 6h'), findsWidgets);
    double placeOf(String title) => tester.getTopLeft(onWall(title).first).dx;
    expect(placeOf('Wednesday show'), lessThan(placeOf('Tonight')));
    // Half past midnight on Saturday in Japan is Saturday, whatever it is here.
    expect(placeOf('Night owls'), greaterThan(placeOf('Tonight')));
    expect(find.text('April 2027'), findsOneWidget);
    expect(find.text('Not followed'), findsNothing);

    // What is on the server and airs soon can be followed from here.
    final follows = find.descendant(of: find.byType(FollowCard), matching: find.text(t.calendar.follow));
    await tester.ensureVisible(follows);
    await tester.pump();
    await tester.tap(follows);
    await settle(tester);
    expect(list.entries.map((entry) => entry.title), contains('Here already'));
    expect(onWall('Here already'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip(t.calendar.later));
    await tester.pump();
    await tester.tap(find.byTooltip(t.calendar.later));
    await settle(tester);
    expect(large('Night owls'), findsWidgets);
    expect(onWall('Tonight'), findsNothing);
    await close(tester);
  });

  testWidgets('the day under the mouse opens, and the title under it gets large', (tester) async {
    follow([1, 2, 5]);
    await open(tester, const Size(1280, 1000));
    final pointer = await mouse(tester);

    // Only passing by opens nothing.
    await pointer.moveTo(tester.getCenter(onWall('Wednesday show')));
    await tester.pump(const Duration(milliseconds: 20));
    await pointer.moveTo(Offset.zero);
    await settle(tester);
    expect(large('Wednesday show'), findsNothing);

    final wednesday = tester.getCenter(onWall('Wednesday show'));
    await pointer.moveTo(wednesday);
    await settle(tester);
    expect(large('Wednesday show'), findsWidgets);
    expect(large('Tonight'), findsNothing);
    expect(large(t.calendar.onServer), findsOneWidget);

    // It is still the one under the mouse, and so is every other that opens.
    await pointer.moveTo(tester.getCenter(onWall('Tonight')));
    await settle(tester);
    expect(tester.widget<DaySchedule>(find.byType(DaySchedule)).picked, 0);
    await pointer.moveTo(tester.getCenter(large('Not followed').first));
    await settle(tester);
    expect(tester.widget<DaySchedule>(find.byType(DaySchedule)).picked, 1);
    await close(tester);
  });

  testWidgets('a phone starts at today, and the days gone by come last', (tester) async {
    follow([1, 2, 3]);
    await open(tester, const Size(390, 2400));
    Finder inStack(String text) => find.descendant(of: find.byType(DayStack), matching: find.text(text));
    double heightOf(String title) => tester.getTopLeft(inStack(title).last).dy;
    expect(heightOf('Tonight'), lessThan(heightOf('Night owls')));
    expect(heightOf('Night owls'), lessThan(heightOf(t.calendar.earlierThisWeek)));
    expect(heightOf(t.calendar.earlierThisWeek), lessThan(heightOf('Wednesday show')));
    expect(large('Tonight'), findsWidgets);

    await tester.tap(inStack('Night owls'));
    await settle(tester);
    expect(large('Night owls'), findsWidgets);
    expect(large('Tonight'), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  for (final size in const [Size(390, 1600), Size(1280, 1400)]) {
    testWidgets('the month opens the week of a day, ${size.width.round()} wide', (tester) async {
      follow([1, 2, 3, 5, 6]);
      await open(tester, size);
      await tester.tap(find.text(t.calendar.month));
      await settle(tester);
      expect(find.byType(MonthMosaic), findsOneWidget);
      expect(find.text('January 2027'), findsOneWidget);
      expect(SettingsService.instance.read(SettingsService.calendarByMonth), isTrue);

      await tester.tap(find.descendant(of: find.byType(MonthMosaic), matching: find.text('9')));
      await settle(tester);
      expect(find.byType(MonthMosaic), findsNothing);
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

    // The best known stands for the day, and all of them are below it.
    Finder card(String text) => find.descendant(of: find.byType(FollowCard), matching: find.text(text));
    expect(large('Tonight'), findsWidgets);
    expect(onWall('Not followed'), findsNothing);
    expect(card('Tonight'), findsOneWidget);
    expect(card('Not followed'), findsOneWidget);
    expect(card('Night owls'), findsNothing);
    await tester.tap(onWall('Night owls'));
    await settle(tester);
    expect(card('Night owls'), findsOneWidget);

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
    bool isIn<T extends Widget>() =>
        FocusManager.instance.primaryFocus!.context!.findAncestorWidgetOfExactType<T>() != null;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
    }

    await press(LogicalKeyboardKey.arrowDown);
    expect(isIn<WeekWall>(), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    expect(large('Night owls'), findsWidgets);
    await press(LogicalKeyboardKey.arrowLeft);
    // Nothing is on Thursday.
    await press(LogicalKeyboardKey.arrowLeft);
    expect(large('Wednesday show'), findsWidgets);
    await press(LogicalKeyboardKey.arrowDown);
    expect(isIn<FollowCard>(), isTrue);
    await press(LogicalKeyboardKey.arrowUp);
    expect(isIn<WeekWall>(), isTrue);
    await press(LogicalKeyboardKey.arrowUp);
    expect(isIn<WeekWall>(), isFalse);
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
