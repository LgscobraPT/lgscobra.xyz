import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/badges/badge_shelf.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/people/people_board.dart';
import 'package:plezy/people/person_look.dart';
import 'package:plezy/people/scenes.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/screens/people/page/person_pair.dart';
import 'package:plezy/screens/people/page/person_picks.dart';
import 'package:plezy/screens/people/page/person_ring.dart';
import 'package:plezy/screens/people/page/person_stage.dart';
import 'package:plezy/screens/people/page/rolling_number.dart';
import 'package:plezy/screens/people/owner_tag.dart';
import 'package:plezy/screens/people/people_screen.dart';
import 'package:plezy/screens/people/people_set_up.dart';
import 'package:plezy/screens/people/person_face.dart';
import 'package:plezy/screens/people/person_screen.dart';
import 'package:plezy/screens/people/person_tiles.dart';
import 'package:plezy/screens/people/public_profile_switch.dart';
import 'package:plezy/screens/people/watching_row.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/people_fakes.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/viewer_store.dart';

final _now = DateTime.now();

const _alex = Person(id: 'a', name: 'Alex', isMe: true, isOwner: true, isOnline: true);
final _rita = Person(
  id: 'r',
  name: 'Rita',
  isOnline: true,
  now: const NowWatching(itemId: 'e1', position: Duration(minutes: 15), runtime: Duration(minutes: 45)),
  latest: LastWatched(itemId: 'e1', finished: false, at: _now),
);
final _duarte = Person(
  id: 'd',
  name: 'Duarte',
  latest: LastWatched(itemId: 'f1', finished: true, at: _now.subtract(const Duration(hours: 3))),
);
const _hidden = Person(id: 'h', name: 'Hugo', isPrivate: true);

/// [isOld]: as an add-on before 1.1 tells of it.
PersonProfile _profile(Person person, {bool rows = true, bool isOld = false}) => PersonProfile(
  person: person,
  watched: const Duration(hours: 26),
  thisWeek: const Duration(minutes: 50),
  films: 5,
  episodes: 26,
  series: [
    SeriesPlace(
      seriesId: 's1',
      episodeId: 'e1',
      season: 1,
      number: 6,
      seen: 5,
      episodes: 16,
      seasons: [
        if (!isOld)
          SeasonMarks(
            number: 1,
            seen: [for (var i = 0; i < 16; i++) i < 5],
            mine: person.isMe ? null : [for (var i = 0; i < 16; i++) i < 3],
          ),
      ],
    ),
    const SeriesPlace(seriesId: 'not on this account', episodeId: 'x', season: 1, number: 1),
  ],
  recent: [
    if (rows) LastWatched(itemId: 'f1', finished: true, at: _now),
    for (var i = 0; i < 3; i++)
      LastWatched(
        itemId: 'g$i',
        finished: i > 0,
        at: _now.subtract(Duration(days: i + 1)),
      ),
  ],
  days: [
    for (var i = 0; i < 40; i++)
      (day: DateUtils.dateOnly(_now).subtract(Duration(days: 3 * i)), watched: Duration(minutes: 40 + i)),
  ],
  hours: isOld ? const [] : [for (var i = 0; i < 24; i++) Duration(minutes: i * 7)],
  picks: isOld ? const [] : const ['g0', 'g1'],
  alike: person.isMe ? null : 76,
  commonGenres: person.isMe ? const [] : const ['Crime', 'Drama'],
  sharedFilms: person.isMe ? 0 : 1,
  tips: person.isMe || !rows ? const [] : const ['g2'],
  favorites: [if (rows) 'f1'],
  genres: const [(name: 'Crime', watched: Duration(hours: 10))],
  shared: person.isMe || !rows ? const [] : const ['f1'],
  since: DateTime(2026, 11, 2),
  badges: '{"night-owl":[1],"triple-bill":[2,"Film"]}',
);

List<String> _numbers(WidgetTester tester) =>
    [for (final number in tester.widgetList<RollingNumber>(find.byType(RollingNumber))) number.text].take(4).toList();

void main() {
  late FakePeopleSource source;
  late MemoryViewerStore store;
  late PeopleBoard board;

  setUpAll(initializeDateFormatting);

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    source = FakePeopleSource()..people = [_duarte, _hidden, _alex, _rita];
    store = MemoryViewerStore();
  });

  Future<void> show(WidgetTester tester, Widget page, {Size size = const Size(1280, 900), double text = 1}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    board = PeopleBoard(profileId: 'local-main', source: () => source, store: () => store);
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: board),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: _NoAccount()),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.cobra),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
              child: child!,
            ),
            home: page,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Closed inside the test: an open board has a timer running.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    board.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  void pageTest(String what, Future<void> Function(WidgetTester tester) body) => testWidgets(what, (tester) async {
    await body(tester);
    await close(tester);
  });

  group('Friends', () {
    pageTest('who watches comes first, and private people say nothing', (tester) async {
      await show(tester, const PeopleScreen());
      expect(find.byType(WatchingCard), findsOneWidget);
      expect(find.text('Harbour Lights · S1 E6'), findsOneWidget);
      expect(find.text('30min left'), findsOneWidget);
      final rows = [for (final row in tester.widgetList<PersonRow>(find.byType(PersonRow))) row.person.name];
      expect(rows, ['Rita', 'Alex', 'Duarte', 'Hugo']);
      expect(find.text('Watched Film · 3h ago'), findsOneWidget);
      expect(find.text('Private profile'), findsOneWidget);
      expect(find.byType(OwnerTag), findsOneWidget, reason: 'the server is of one');
      expect(find.textContaining('Chapter 1'), findsNothing, reason: 'the name of an episode gives things away');
    });

    pageTest('says so when nobody is watching', (tester) async {
      source.people = [_alex, _duarte];
      await show(tester, const PeopleScreen());
      expect(find.text(t.people.nobodyWatching), findsOneWidget);
    });

    pageTest('tells each profile once that others can see it', (tester) async {
      await show(tester, const PeopleScreen());
      expect(find.text(t.people.notice), findsOneWidget);
      await tester.tap(find.text(t.common.ok));
      await tester.pump();
      expect(find.text(t.people.notice), findsNothing);
      expect(find.byType(PublicProfileSwitch), findsOneWidget);
      await close(tester);
      await show(tester, const PeopleScreen());
      expect(find.text(t.people.notice), findsNothing);
    });

    pageTest('leads to a page of someone', (tester) async {
      source.profile = _profile(_rita);
      await show(tester, const PeopleScreen());
      await tester.tap(find.byType(WatchingCard));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PersonScreen), findsOneWidget);
    });

    pageTest('someone who starts to watch does not take the keys from the page on top', (tester) async {
      source
        ..people = [_alex, _duarte]
        ..profile = _profile(_duarte);
      await show(tester, const PeopleScreen());
      await tester.tap(find.widgetWithText(PersonRow, 'Duarte'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PersonScreen), findsOneWidget);

      // The list under the page changes: its first row is another one now, and
      // there is a card above it.
      source.people = [_alex, _duarte, _rita];
      await board.refresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PersonScreen), findsNothing, reason: 'Escape goes back');
      expect(find.byType(WatchingCard), findsOneWidget);
    });

    pageTest('the row one is on stays the one when the order changes', (tester) async {
      source.people = [_alex, _duarte, _hidden];
      await show(tester, const PeopleScreen());
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      Element row(String name) => tester.element(find.widgetWithText(PersonRow, name));
      Focus.of(
        tester.element(
          find.descendant(of: find.widgetWithText(PersonRow, 'Duarte'), matching: find.byType(PersonFace)),
        ),
      ).requestFocus();
      await tester.pump();
      final before = row('Duarte');
      source.people = [_alex, _duarte, _hidden, _rita];
      await board.refresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(row('Duarte'), same(before));
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<PersonRow>()?.person.name,
        'Duarte',
      );
    });

    for (final (size, text) in const [
      (Size(320, 640), 1.0),
      (Size(390, 844), 1.6),
      (Size(844, 390), 1.0),
      (Size(1920, 1080), 1.3),
    ]) {
      pageTest('fits ${size.width.round()}x${size.height.round()} with text at $text', (tester) async {
        source.people = [_alex, _hidden, for (var i = 0; i < 4; i++) _rita.named('Someone with a rather long name $i')];
        await show(tester, const PeopleScreen(), size: size, text: text);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('A server without the add-on', () {
    setUp(() => source.people = null);

    pageTest('its administrator turns it on', (tester) async {
      var installed = 0;
      await show(
        tester,
        Scaffold(
          body: PeopleSetUp(
            isAdministrator: true,
            install: () async {
              installed++;
              source.people = [_alex];
            },
          ),
        ),
      );
      await tester.tap(find.text(t.people.setUp));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(installed, 0, reason: 'the server restarts, so it asks first');
      expect(find.text(t.people.setUpWarning), findsOneWidget);
      await tester.tap(find.text(t.people.setUp).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(installed, 1);
      expect(find.text(t.people.restarting), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(board.isAvailable, isTrue);
    });

    pageTest('and can try again when that fails', (tester) async {
      await show(
        tester,
        Scaffold(body: PeopleSetUp(isAdministrator: true, install: () async => throw StateError('no internet'))),
      );
      await tester.tap(find.text(t.people.setUp));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(t.people.setUp).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(t.people.setUpFailed), findsOneWidget);
      expect(find.text(t.people.setUp), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    pageTest('everyone else reads who can', (tester) async {
      await show(tester, const Scaffold(body: PeopleSetUp(isAdministrator: false)));
      expect(find.text(t.people.notReadyHint), findsOneWidget);
      expect(find.text(t.people.setUp), findsNothing);
    });
  });

  group('A profile page', () {
    pageTest('shows hours, badges, series and where they are', (tester) async {
      source.profile = _profile(_rita);
      await show(tester, PersonScreen(person: _rita));
      expect(_numbers(tester), ['26', '50', '5', '26']);
      expect(find.text(t.people.minutesThisWeek(n: 50)), findsOneWidget);
      expect(find.byType(BadgeSpot), findsNWidgets(2));
      expect(find.text('S1 E6'), findsOneWidget);
      expect(find.text('5 of 16 episodes'), findsOneWidget);
      expect(find.text('You are 2 episodes behind'), findsOneWidget);
      expect(find.byType(PersonPicks), findsOneWidget);
      expect(find.byType(PersonPair), findsOneWidget);
      expect(find.text(t.people.tips(name: 'Rita')), findsOneWidget);
      expect(find.text(t.people.both), findsOneWidget);
      expect(find.text(t.people.favorites), findsOneWidget);
      expect(find.text('Watching since November 2026'), findsOneWidget);
      expect(find.byType(PublicProfileSwitch), findsNothing);
    });

    pageTest('a private one shows nothing but the person', (tester) async {
      source.profile = const PersonProfile(person: _hidden);
      await show(tester, const PersonScreen(person: _hidden));
      expect(find.text('Hugo'), findsOneWidget);
      expect(find.byType(PersonFace), findsOneWidget);
      expect(find.text(t.people.privateHint(name: 'Hugo')), findsOneWidget);
      expect(find.byType(RollingNumber), findsNothing);
    });

    pageTest('my own has the switch', (tester) async {
      source.profile = _profile(_alex);
      await show(tester, const PersonScreen(person: _alex));
      expect(find.text(t.people.publicOn), findsOneWidget);
      source.people = [const Person(id: 'a', name: 'Alex', isMe: true, isPrivate: true)];
      await tester.ensureVisible(find.byType(PublicProfileSwitch));
      await tester.tap(find.byType(PublicProfileSwitch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(store.rows['privacy-main'], {'public': 'false'});
      expect(find.text(t.people.publicOff), findsWidgets);
      expect(_numbers(tester).first, '26', reason: 'they still see their own');
    });

    pageTest('the switch goes back when the server was not told', (tester) async {
      store = MemoryViewerStore(broken: true);
      source.profile = _profile(_alex);
      await show(tester, const PersonScreen(person: _alex));
      await tester.ensureVisible(find.byType(PublicProfileSwitch));
      await tester.tap(find.byType(PublicProfileSwitch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(t.people.publicOn), findsOneWidget);
      expect(find.text(t.people.publicFailed), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    pageTest('can be tried again', (tester) async {
      await show(tester, const Scaffold());
      source.broken = true;
      await close(tester);
      await show(tester, PersonScreen(person: _rita));
      expect(find.text(t.people.failed), findsOneWidget);
      source
        ..broken = false
        ..profile = _profile(_rita);
      await tester.tap(find.text(t.common.retry));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_numbers(tester).first, '26');
    });

    pageTest('the ring turns by the arrows and opens what is in front', (tester) async {
      source.profile = _profile(_rita);
      await show(tester, PersonScreen(person: _rita));
      await tester.pump(const Duration(seconds: 3));
      final names = [for (final title in tester.widget<PersonRing>(find.byType(PersonRing)).titles) title.name];
      expect(names, ['Harbour Lights', 'Film', 'Film with a name 0', 'Film with a name 1', 'Film with a name 2']);
      expect(find.text('S1 E6 · Watching now'), findsOneWidget);
      await tester.tap(find.byTooltip(t.people.older));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('just now'), findsOneWidget);
      await tester.tap(find.byTooltip(t.people.older));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Not finished · 1d ago'), findsOneWidget);
      expect(find.byTooltip(t.people.takeOff), findsNothing, reason: 'it is not my page');
    });

    pageTest('I can take a title off my page, and put it back', (tester) async {
      source.profile = _profile(_alex);
      await show(tester, const PersonScreen(person: _alex));
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.byTooltip(t.people.takeOff));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(PersonLook.fromRow(store.rows['look-main']!).removed.keys, ['f1']);
      expect(find.text(t.people.takenOff(title: 'Film')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(t.people.putBack));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(PersonLook.fromRow(store.rows['look-main']!).removed, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    pageTest('I can make it mine', (tester) async {
      source.profile = _profile(_alex);
      store.rows['look-main'] = {'picks': 'g0', 'removed': '{"f1":5}'};
      await show(tester, const PersonScreen(person: _alex));
      await tester.tap(find.text(t.people.look.open));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(find.byType(TextField), 'One more episode');
      await tester.tap(find.byTooltip(t.people.look.amber));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('One more episode'), findsNWidgets(2), reason: 'the page shows it at once');
      expect(store.writes, 0);
      await tester.tap(find.text(t.common.save));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(store.rows['look-main'], {
        'line': 'One more episode',
        'light': 'amber',
        'picks': 'g0',
        'removed': '{"f1":5}',
      });
    });

    pageTest('with an older add-on it is the page of before, and its administrator can renew it', (tester) async {
      source
        ..peopleVersion = '1.0.0'
        ..profile = _profile(_alex, isOld: true);
      await show(tester, const PersonScreen(person: _alex));
      expect(_numbers(tester).first, '26');
      expect(find.text(t.people.look.open), findsNothing);
      expect(find.text(t.people.addPicks), findsNothing);
      expect(find.text(t.people.updateReady), findsNothing, reason: 'this one is no administrator');
      await close(tester);

      await show(
        tester,
        Scaffold(
          body: PeopleUpdate(
            isAdministrator: true,
            install: () async => source.peopleVersion = PeopleBoard.addOnVersion,
          ),
        ),
      );
      await board.refresh();
      await tester.pump();
      await tester.tap(find.text(t.people.update));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(t.people.update).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(t.people.restarting), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 500));
      expect(board.isOutdated, isFalse);
      expect(find.text(t.people.updateReady), findsNothing);
    });

    pageTest('nothing moves for those who want it still', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      source.profile = _profile(_rita);
      await show(tester, PersonScreen(person: _rita));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.text('5 of 16 episodes'), findsOneWidget);
    });

    pageTest('the arrow keys go all the way down, and back up', (tester) async {
      source.profile = _profile(_rita);
      await show(tester, PersonScreen(person: _rita));
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      Future<void> press(LogicalKeyboardKey key) async {
        for (var i = 0; i < 12; i++) {
          await tester.sendKeyEvent(key);
          await tester.pump(const Duration(milliseconds: 400));
        }
      }

      await press(LogicalKeyboardKey.arrowDown);
      expect(page.pixels, greaterThan(page.maxScrollExtent - 60));
      await press(LogicalKeyboardKey.arrowUp);
      expect(page.pixels, lessThan(40));
    });

    for (final (size, text) in const [
      (Size(320, 640), 1.0),
      (Size(390, 844), 1.6),
      (Size(844, 390), 1.0),
      (Size(960, 540), 1.0),
      (Size(1920, 1080), 1.3),
    ]) {
      for (final person in [_alex, _rita]) {
        pageTest('of ${person.name} fits ${size.width.round()}x${size.height.round()} with text at $text', (
          tester,
        ) async {
          // The rows are the app's own, and too low for large text everywhere.
          source.profile = _profile(person, rows: text == 1);
          await show(
            tester,
            PersonScreen(person: person),
            size: size,
            text: text,
          );
          expect(tester.takeException(), isNull);
          for (var i = 0; i < 4; i++) {
            await tester.drag(find.byType(PersonScreen), Offset(0, -size.height), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 500));
            await tester.pump(const Duration(seconds: 2));
            expect(tester.takeException(), isNull);
          }
        });
      }
    }
  });

  group('A moving banner', () {
    const scene = Scene(itemId: 'f1', at: Duration(minutes: 3));

    // Pictures are not to be had here, so what stands in for them is seen.
    setUp(() {
      for (final piece in ['still', 'draft', 'loop']) {
        source.states[piece] = SceneState.failed;
      }
    });

    Person withBanner(Person person, {Scene banner = scene}) => Person(
      id: person.id,
      name: person.name,
      isMe: person.isMe,
      isPrivate: person.isPrivate,
      isOnline: person.isOnline,
      now: person.now,
      latest: person.latest,
      banner: banner,
    );

    void tell(Person person) => source
      ..people = [person, if (!person.isMe) _alex]
      ..profile = _profile(person);

    pageTest('stands at the top, and leads to what it is from', (tester) async {
      final rita = withBanner(_rita);
      tell(rita);
      await show(tester, PersonScreen(person: rita));
      await tester.pump(const Duration(seconds: 1));
      final stage = tester.widget<PersonStage>(find.byType(PersonStage));
      expect(stage.film!.scene, scene);
      expect(stage.title!.title, 'Film');
      expect(stage.onOpen, isNotNull);
      expect(find.bySemanticsLabel(t.people.banner.from(title: 'Film')), findsOneWidget);
      expect(find.byType(PersonRing), findsOneWidget, reason: 'what they watched last is further down');
      expect(
        tester.getTopLeft(find.byType(PersonRing)).dy,
        greaterThan(tester.getBottomLeft(find.byType(PersonStage)).dy),
      );
      expect(source.piecesAsked, contains('f1/loop-180000'));
      final shades = [
        for (final element
            in find.descendant(of: find.byType(PersonStage), matching: find.byType(DecoratedBox)).evaluate())
          if ((element.widget as DecoratedBox).decoration case BoxDecoration(gradient: LinearGradient())) element.size!,
      ];
      expect(
        shades.where((shade) => shade.width == 1280 && shade.height == 120),
        hasLength(1),
        reason: 'behind the buttons of the window',
      );
    });

    pageTest('a page without one is as before', (tester) async {
      tell(_rita);
      await show(tester, PersonScreen(person: _rita));
      expect(find.byType(PersonStage), findsNothing);
      expect(find.text(t.people.banner.add), findsNothing, reason: 'it is not my page');
      expect(source.piecesAsked, isEmpty);
    });

    pageTest('an episode I have not seen stays a secret where I hide those', (tester) async {
      await SettingsService.instance.write(SettingsService.hideSpoilers, true);
      final rita = withBanner(
        _rita,
        banner: const Scene(itemId: 'e1', at: Duration(minutes: 3)),
      );
      tell(rita);
      await show(tester, PersonScreen(person: rita));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<PersonStage>(find.byType(PersonStage)).film, isNull);
      expect(source.piecesAsked, isEmpty);
    });

    pageTest('I am asked for one on my page, unless the add-on is too old', (tester) async {
      tell(_alex);
      await show(tester, const PersonScreen(person: _alex));
      expect(find.text(t.people.banner.add), findsOneWidget);
      await close(tester);
      source.peopleVersion = '1.2.0.0';
      await show(tester, const PersonScreen(person: _alex));
      expect(find.text(t.people.banner.add), findsNothing);
      expect(find.text(t.people.look.open), findsOneWidget);
    });

    pageTest('I can take it down again', (tester) async {
      store.rows['look-main'] = {'line': 'Hello', 'banner': '$scene'};
      final alex = withBanner(_alex);
      tell(alex);
      await show(tester, PersonScreen(person: alex));
      expect(find.text(t.people.banner.add), findsNothing);
      await tester.tap(find.text(t.people.look.open));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.ensureVisible(find.text(t.people.banner.remove));
      await tester.tap(find.text(t.people.banner.remove));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PersonStage), findsNothing, reason: 'the page shows it at once');
      expect(store.writes, 0);
      tell(_alex);
      await tester.tap(find.text(t.common.save));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(store.rows['look-main'], {'line': 'Hello'});
    });

    pageTest('nothing moves for those who want it still', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final rita = withBanner(_rita);
      tell(rita);
      await show(tester, PersonScreen(person: rita));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
      expect(source.piecesAsked, isNot(contains('f1/loop-180000')));
    });

    for (final (size, text) in const [
      (Size(320, 640), 1.0),
      (Size(390, 844), 1.6),
      (Size(844, 390), 1.0),
      (Size(960, 540), 1.0),
      (Size(1280, 720), 1.0),
      (Size(1920, 1080), 1.3),
    ]) {
      for (final person in [_alex, _rita]) {
        pageTest('of ${person.name} fits ${size.width.round()}x${size.height.round()} with text at $text', (
          tester,
        ) async {
          final shown = withBanner(person);
          tell(shown);
          source.profile = _profile(shown, rows: text == 1);
          await show(
            tester,
            PersonScreen(person: shown),
            size: size,
            text: text,
          );
          await tester.pump(const Duration(seconds: 2));
          expect(tester.takeException(), isNull);
          expect(find.byType(PersonStage), findsOneWidget);
          await tester.drag(find.byType(PersonScreen), Offset(0, -size.height), warnIfMissed: false);
          await tester.pump(const Duration(seconds: 2));
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('Watching now on Home', () {
    pageTest('is there only while someone else watches', (tester) async {
      source.people = [_alex, _duarte];
      await show(tester, const Scaffold(body: WatchingRow()));
      expect(find.text(t.people.watchingNow), findsNothing);
      source.people = [_alex, _rita];
      await board.refresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Rita'), findsOneWidget);
      expect(find.text('Harbour Lights · S1 E6'), findsOneWidget);
    });
  });
}

/// Whoever watches runs no server.
class _NoAccount extends ChangeNotifier implements ActiveProfileProvider {
  @override
  List<Profile> get profiles => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

extension on Person {
  Person named(String name) =>
      Person(id: name, name: name, account: 'Someone else', isOnline: isOnline, now: now, latest: latest);
}
