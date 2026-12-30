import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/time_pick.dart';
import 'package:plezy/screens/swipe/swipe_invite.dart';
import 'package:plezy/screens/swipe/swipe_page.dart';
import 'package:plezy/screens/swipe/swipe_screen.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/swipe/clip_player.dart';
import 'package:plezy/theme/aurora.dart';

import '../../swipe/fake_clip_player.dart';
import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

const _connectivity = MethodChannel('dev.fluttercommunity.plus/connectivity');

class _Server implements TimedTitlesSource {
  _Server({this.count = 30});

  final int count;
  bool down = false;
  final List<String> asked = [];

  @override
  Future<List<TimedTitle>> fetchTimedTitles(List<String> libraryIds) async {
    if (down) throw StateError('down');
    asked.addAll(libraryIds);
    return [
      for (var i = 0; i < count; i++)
        TimedTitle(id: '${libraryIds.single} $i', name: '${libraryIds.single} $i', kind: MediaKind.movie),
    ];
  }

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => [
    for (final id in ids)
      testMediaItem(
        id: id,
        title: id.endsWith('3') ? '$id with a name that goes on for a good while longer than most' : id,
        summary: 'Somebody wants something and somebody else is in the way, for most of an evening. ' * 6,
        year: 2020,
        rating: 7,
        contentRating: 'PG-13',
        genres: ['Science Fiction', 'Drama'],
        durationMs: 7200000,
        artPath: '/art/$id',
      ),
  ];

  @override
  Future<MediaItem?> fetchEpisodeToPlay(String seriesId) async => null;
}

void main() {
  late List<FakeClipPlayer> players;
  late String link;

  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    players = [];
    link = 'wifi';
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_connectivity, (call) async => call.method == 'check' ? [link] : null);
    addTearDown(() => messenger.setMockMethodCallHandler(_connectivity, null));
  });

  Future<_Server> show(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double text = 1,
    _Server? server,
    bool clips = true,
  }) async {
    final source = server ?? _Server();
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 32, bottom: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: SwipeScreen(
          random: Random(1),
          createPlayer: !clips
              ? null
              : () async {
                  final player = FakeClipPlayer();
                  players.add(player);
                  return player;
                },
          load: () async => (
            source: source,
            client: null,
            libraries: [(id: 'films', name: 'Movies'), (id: 'series', name: 'TV Shows')],
            streamsOf: (title, {required smallKbps}) async => <PreviewStream>[
              (url: title.id, start: const Duration(minutes: 9), kind: PreviewKind.original, kbps: 1500),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    return source;
  }

  Future<void> swipe(WidgetTester tester) async {
    await tester.fling(find.byType(PageView), const Offset(0, -300), 1500);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  String titleInFront(WidgetTester tester) {
    final centre = tester.getCenter(find.byType(PageView));
    return tester
        .widgetList<SwipePage>(find.byType(SwipePage))
        .firstWhere((page) => tester.getRect(find.byWidget(page)).contains(centre))
        .title
        .id;
  }

  for (final (size, text) in const [
    (Size(320, 568), 1.0),
    (Size(360, 640), 1.0),
    (Size(360, 640), 1.6),
    (Size(390, 844), 1.0),
    (Size(412, 915), 1.3),
    (Size(640, 360), 1.0),
    (Size(760, 360), 1.0),
    (Size(844, 390), 1.3),
    (Size(800, 1280), 1.0),
    (Size(1280, 800), 1.0),
  ]) {
    testWidgets('fits on ${size.width.round()}x${size.height.round()} with text at $text', (tester) async {
      link = 'mobile';
      await show(tester, size: size, text: text);
      expect(tester.takeException(), isNull);
      final screen = Offset.zero & size;
      final front = find.byWidgetPredicate((widget) => widget is SwipePage && widget.index == 0);
      final play = tester.getRect(find.descendant(of: front, matching: find.byType(AuroraButton)));
      expect(screen.contains(play.topLeft) && screen.contains(play.bottomRight), isTrue);
      final page = tester.widget<SwipePage>(front);
      expect(play.overlaps(page.layout.picture), isFalse, reason: 'nothing lies on the picture');
      expect(page.layout.bar.overlaps(page.layout.picture), isFalse);
      final story = find.descendant(of: front, matching: find.text(page.title.summary!));
      if (story.evaluate().isNotEmpty) {
        expect(tester.getRect(story).bottom, lessThanOrEqualTo(play.top), reason: 'no line is cut in half');
      }
      await swipe(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('every swipe plays a piece of another title', (tester) async {
    await show(tester);
    final first = titleInFront(tester);
    expect(players.single.url, first);
    expect(find.byKey(const ValueKey('film')), findsNothing, reason: 'the still stays until there is a picture');
    players.single
      ..tell(const ClipShape(2.39))
      ..tell(const ClipPicture(Duration(minutes: 9)));
    await tester.pump();
    expect(find.byKey(const ValueKey('film')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    // Nearly all of the film's width is in sight.
    final shown = tester.getSize(
      find.ancestor(of: find.byKey(const ValueKey('film')), matching: find.byType(ClipRRect)).first,
    );
    final film = tester.getSize(find.byKey(const ValueKey('film')));
    expect(shown.width / film.width, greaterThan(0.85));

    expect(find.text(t.swipe.next), findsOneWidget);
    await swipe(tester);
    final second = titleInFront(tester);
    expect(second, isNot(first));
    expect(players.where((player) => player.playing).single.url, second);
    expect(SettingsService.instance.read(SettingsService.swipeKnown), isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(players.every((player) => player.disposed), isTrue);
    await tester.pump();
    expect(SettingsService.instance.read(SettingsService.swipeShown), [first, second]);
  });

  testWidgets('starts silent, and a tap on the picture pauses it', (tester) async {
    await show(tester);
    players.single.tell(const ClipPicture(Duration(minutes: 9)));
    await tester.pump();
    expect(players.single.sound, isFalse);
    await tester.tap(find.byTooltip(t.swipe.soundOn).first);
    await tester.pump();
    expect(players.single.sound, isTrue);
    expect(find.byTooltip(t.swipe.soundOff), findsWidgets);
    final front = find.byWidgetPredicate((widget) => widget is SwipePage && widget.index == 0);
    await tester.tapAt(tester.widget<SwipePage>(front).layout.picture.center);
    expect(players.single.playing, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on mobile data it shows stills, until one allows more', (tester) async {
    link = 'mobile';
    await show(tester);
    expect(players, isEmpty);
    expect(find.text(t.swipe.picturesOnly), findsWidgets);
    expect(find.byTooltip(t.swipe.soundOn), findsNothing);
    await tester.tap(find.text(t.swipe.playAnyway).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(players.single.playing, isTrue);
    expect(find.text(t.swipe.picturesOnly), findsNothing);
    expect(SettingsService.instance.read(SettingsService.swipeOnMobileData), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a library keeps it to that library', (tester) async {
    final server = await show(tester);
    expect(server.asked, ['films', 'series']);
    await swipe(tester);
    await tester.tap(find.text('TV Shows'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.asked, ['films', 'series', 'series']);
    expect(titleInFront(tester), startsWith('series'));
    expect(tester.widgetList<SwipePage>(find.byType(SwipePage)).map((page) => page.index), contains(0));
    await swipe(tester);
    expect(titleInFront(tester), startsWith('series'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('where no pieces play it is still there to look through', (tester) async {
    await show(tester, clips: false);
    final first = titleInFront(tester);
    expect(find.text(t.swipe.picturesOnly), findsNothing);
    await swipe(tester);
    expect(titleInFront(tester), isNot(first));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('says when the server does not answer, and tries again', (tester) async {
    final server = _Server()..down = true;
    await show(tester, server: server);
    expect(find.text(t.timePick.failed), findsOneWidget);
    server.down = false;
    await tester.tap(find.text(t.common.retry));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SwipePage), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('says when there is nothing to show', (tester) async {
    await show(tester, server: _Server(count: 0));
    expect(find.text(t.swipe.nothing), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('the invitation at home', () {
    final titles = [for (var i = 0; i < 40; i++) testMediaItem(id: '$i', title: '$i', artPath: '/art/$i')];

    Future<void> invite(WidgetTester tester, {List<MediaItem>? of, double text = 1, bool still = false}) async {
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), disableAnimations: still),
              child: Scaffold(
                body: ListView(
                  children: [SwipeInvite(titles: of ?? titles, clientFor: (_) => null)],
                ),
              ),
            ),
          ),
        ),
      );
    }

    double page(WidgetTester tester) => tester.widget<PageView>(find.byType(PageView)).controller!.page!;

    testWidgets('moves on by itself, and holds large text', (tester) async {
      await invite(tester, text: 1.6);
      expect(tester.takeException(), isNull);
      final before = page(tester);
      await tester.pump(const Duration(milliseconds: 2700));
      await tester.pump(const Duration(seconds: 1));
      expect(page(tester), before + 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stands still for those who want that', (tester) async {
      await invite(tester, still: true);
      final before = page(tester);
      await tester.pump(const Duration(seconds: 6));
      expect(page(tester), before);
    });

    testWidgets('is not there without anything to show', (tester) async {
      await invite(
        tester,
        of: [testMediaItem(id: 'a', title: 'a')],
      );
      expect(find.text(t.swipe.title), findsNothing);
    });
  });
}
