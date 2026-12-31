import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/alerts/episode_numbers.dart';
import 'package:plezy/badges/badge_case.dart';
import 'package:plezy/badges/badge_kind.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/screens/watchlist/missing_seasons_view.dart';
import 'package:plezy/screens/watchlist/request_pile.dart';
import 'package:plezy/screens/watchlist/request_stage.dart';
import 'package:plezy/screens/watchlist/request_top_ten.dart';
import 'package:plezy/screens/watchlist/requests_screen.dart';
import 'package:plezy/screens/watchlist/wanted_title.dart';
import 'package:plezy/services/seerr/seerr_auth_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/missing_seasons.dart';
import 'package:plezy/watchlist/request_desk.dart';
import 'package:plezy/watchlist/season_gaps.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:plezy/widgets/focusable_tab_chip.dart';
import 'package:provider/provider.dart';

import '../test_helpers/http_fixtures.dart';
import '../test_helpers/io_fakes.dart';
import '../test_helpers/prefs.dart';

/// A server that already has one of the popular films, and the first season of
/// each series named.
class _Server implements LibraryTitlesSource, OwnedEpisodesSource {
  _Server(this.shows);

  final Map<int, String> shows;

  @override
  Future<List<LibraryTitle>> fetchLibraryTitles() async => [
    const LibraryTitle(id: 'a', kind: MediaKind.movie, names: ['Film 1'], ids: CatalogItemIds(tmdb: 1)),
    for (final MapEntry(key: tmdb, value: name) in shows.entries)
      LibraryTitle(
        id: 's$tmdb',
        kind: MediaKind.show,
        names: [name],
        ids: CatalogItemIds(tmdb: tmdb),
      ),
  ];

  @override
  Future<Map<String, OwnedEpisodes>> fetchOwnedEpisodes() async => {
    for (final tmdb in shows.keys)
      's$tmdb': OwnedEpisodes()..add(ServerEpisode(id: '$tmdb', season: 1, number: 1, lastNumber: 8)),
  };

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => const [];
}

void main() {
  late List<http.Request> requests;
  late bool pending;
  late int pages;
  late bool offline;
  late int permissions;
  late Watchlist list;
  late SeerrAccountProvider account;

  Map<String, Object?> film(int id) => {
    'id': id,
    'mediaType': 'movie',
    'title': 'Film $id',
    'overview': 'About $id',
    'posterPath': '/p$id.jpg',
    'backdropPath': '/$id.jpg',
  };

  Future<http.Response> answer(http.Request request) async {
    requests.add(request);
    final path = request.url.path.replaceFirst('/api/v1', '');
    final page = int.parse(request.url.queryParameters['page'] ?? '1');
    if (offline) return jsonResponse({'message': 'Down'}, status: 500);
    if (pages > 1 && path.startsWith('/discover/') && (path.endsWith('/movies') || path.endsWith('/tv'))) {
      // Anime and each order have titles of their own.
      final query = request.url.queryParameters;
      final list = 1 + (query.containsKey('keywords') ? 1 : 0) + 2 * ('${query['sortBy']}'.length % 3);
      return jsonResponse({
        'page': page,
        'totalPages': pages,
        'results': [
          for (var i = 0; i < 20; i++)
            {...film(list * 100000 + page * 20 + i), if (path.endsWith('/tv')) 'name': 'Series $list $page $i'},
        ],
      });
    }
    return switch (path) {
      '/settings/public' => jsonResponse({'initialized': true, 'mediaServerType': 2, 'mediaServerLogin': true}),
      '/auth/jellyfin' => http.Response(
        '{"id": 3, "displayName": "friend", "permissions": $permissions}',
        200,
        headers: const {'content-type': 'application/json', 'set-cookie': 'connect.sid=abc; Path=/; HttpOnly'},
      ),
      '/auth/me' => jsonResponse({'id': 3, 'displayName': 'friend', 'permissions': permissions}),
      '/discover/trending' => jsonResponse({
        'page': page,
        'totalPages': 2,
        'results': [for (var i = 0; i < 12; i++) film((page - 1) * 12 + i + 1)],
      }),
      '/discover/movies' => jsonResponse({
        'page': page,
        'totalPages': 1,
        'results': [film(request.url.queryParameters['genre'] == '27' ? 61 : 60)],
      }),
      '/discover/tv' => jsonResponse({
        'page': page,
        'totalPages': 1,
        'results': [
          {'id': 80, 'name': 'Series 80', 'posterPath': '/p80.jpg', 'backdropPath': '/80.jpg'},
        ],
      }),
      '/discover/movies/upcoming' => jsonResponse({
        'page': 1,
        'totalPages': 1,
        'results': [
          {...film(70), 'releaseDate': '2020-01-01'},
          {...film(71), 'releaseDate': '2999-03-04'},
        ],
      }),
      '/discover/genreslider/tv' => jsonResponse(const <Object>[]),
      '/discover/genreslider/movie' => jsonResponse([
        {
          'id': 27,
          'name': 'Horror',
          'backdrops': ['/h.jpg'],
        },
        {'id': 'broken'},
      ]),
      '/search' => jsonResponse({
        'page': 1,
        'totalPages': 1,
        'results': [
          film(50),
          {
            'id': 51,
            'mediaType': 'tv',
            'name': 'A drama',
            'originalLanguage': 'ja',
            'genreIds': [18],
          },
          {
            'id': 52,
            'mediaType': 'tv',
            'name': 'An anime',
            'originalLanguage': 'ja',
            'genreIds': [16],
          },
        ],
      }),
      '/request' when request.method == 'POST' => jsonResponse({'id': 10, 'status': 1, 'type': 'movie'}, status: 201),
      '/tv/80' || '/tv/81' => jsonResponse({
        'id': int.parse(path.split('/').last),
        'name': 'Series ${path.split('/').last}',
        'seasons': [
          for (final season in [0, 1, 2])
            {'id': season, 'seasonNumber': season, 'episodeCount': 8, 'airDate': '202$season-01-01'},
        ],
      }),
      '/request' => jsonResponse({
        'pageInfo': {'page': 1, 'pages': 1, 'results': 1},
        'results': [
          if (pending)
            {
              'id': 9,
              'status': 1,
              'type': 'movie',
              'media': {'id': 1, 'tmdbId': 7, 'status': 2},
            },
          {
            'id': 8,
            'status': 2,
            'type': 'movie',
            'media': {
              'id': 2,
              'tmdbId': 6,
              'status': 3,
              'downloadStatus': [
                {'size': 1000, 'sizeLeft': 250},
                {'size': 1000, 'sizeLeft': 750},
              ],
            },
          },
        ],
      }),
      '/request/9' => () {
        pending = false;
        return http.Response('', 204);
      }(),
      _ when path.startsWith('/movie/') => jsonResponse(film(int.parse(path.split('/').last))),
      _ => jsonResponse({'message': 'Not found'}, status: 404),
    };
  }

  // Outside the tests' own zones: what is shared by all of them would wait for
  // a clock that stopped with the first one.
  setUpAll(initializeDateFormatting);

  // Pictures are cached on the disk.
  late Directory disk;
  setUp(() {
    final original = PathProviderPlatform.instance;
    disk = Directory.systemTemp.createTempSync('requests_screen_test_');
    PathProviderPlatform.instance = FakePathProvider(disk);
    addTearDown(() => PathProviderPlatform.instance = original);
  });

  setUp(() async {
    resetSharedPreferencesForTest();
    requests = [];
    pending = true;
    pages = 1;
    offline = false;
    permissions = 32;
    await SettingsService.getInstance();
    final prefs = (await StorageService.getInstance()).prefs;
    list = Watchlist(profileId: 'viewer-1', prefs: prefs, store: () => null);
    account = SeerrAccountProvider(authService: SeerrAuthService(httpClientFactory: () => MockClient(answer)));
    await account.onActiveProfileChanged('viewer-1');
  });

  /// Answers arrive in real time, frames in the test's.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<RequestDesk> open(
    WidgetTester tester, {
    bool connected = true,
    Size size = const Size(420, 900),
    BadgeCase? badges,
    Map<int, String> shows = const {},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final desk = RequestDesk(account: account, list: list, jellyfin: () => null, url: 'https://requests.example.com');
    final titles = ServerTitles(() => _Server(shows));
    final missing = MissingSeasons(desk: desk, titles: titles, server: () => _Server(shows), account: () => 'viewer-1');
    addTearDown(() {
      missing.dispose();
      desk.dispose();
      account.dispose();
      list.dispose();
    });
    if (connected) await tester.runAsync(() => desk.connectWithPassword('right'));
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: list),
            ChangeNotifierProvider.value(value: desk),
            if (badges != null) ChangeNotifierProvider.value(value: badges),
            Provider.value(value: titles),
            ChangeNotifierProvider.value(value: missing),
          ],
          child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const RequestsScreen()),
        ),
      ),
    );
    await settle(tester);
    return desk;
  }

  Future<void> choose(WidgetTester tester, String view) async {
    final chip = find.widgetWithText(FocusableTabChip, view);
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await settle(tester);
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) => tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
  );

  testWidgets('puts the most popular title that is not on the server on stage', (tester) async {
    await open(tester);
    final stage = find.byType(RequestStage);
    expect(find.descendant(of: stage, matching: find.text('Film 2')), findsOneWidget);
    expect(find.descendant(of: stage, matching: find.text(t.requests.rank(n: 2))), findsOneWidget);
    expect(find.descendant(of: stage, matching: find.text(t.seerr.request)), findsOneWidget);
  });

  testWidgets('holds the title on stage while the mouse is on it', (tester) async {
    await open(tester);
    final stage = find.byType(RequestStage);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(stage));
    await tester.pump(const Duration(seconds: 12));
    expect(find.descendant(of: stage, matching: find.text('Film 2')), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pump(const Duration(seconds: 12));
    await tester.pump(const Duration(seconds: 1));
    expect(find.descendant(of: stage, matching: find.text('Film 2')), findsNothing);
  });

  testWidgets('opens one of the most popular titles at a time', (tester) async {
    await open(tester);
    await scrollTo(tester, find.byType(RequestTopTen));
    await settle(tester);
    final topTen = find.byType(RequestTopTen);
    Finder within(Finder finder) => find.descendant(of: topTen, matching: finder);
    // The first is open, and on the server already.
    expect(within(find.text('About 1')), findsNothing);
    expect(within(find.byType(RequestButton)), findsOneWidget);
    expect(within(find.text(t.watchlist.availableNow)), findsOneWidget);
    final closed = tester.getSize(within(find.byType(ClipRRect)).at(1)).width;

    await tester.tap(within(find.text('Film 2')));
    await settle(tester);
    expect(within(find.text(t.watchlist.availableNow)), findsNothing);
    expect(within(find.text(t.seerr.request)), findsOneWidget);
    expect(tester.getSize(within(find.byType(ClipRRect)).at(0)).width, closed);
    expect(tester.getSize(within(find.byType(ClipRRect)).at(1)).width, greaterThan(closed * 3));
  });

  testWidgets('shows all ten side by side in a window and follows the mouse', (tester) async {
    await open(tester, size: const Size(1500, 1000));
    await scrollTo(tester, find.byType(RequestTopTen));
    await settle(tester);
    final topTen = find.byType(RequestTopTen);
    Finder slice(int place) => find.descendant(of: topTen, matching: find.byType(ClipRRect)).at(place - 1);
    expect(tester.getRect(slice(10)).right, lessThanOrEqualTo(1500));
    final end = tester.getRect(slice(10)).right;

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(slice(9)));
    // Just passing by.
    await tester.pump(const Duration(milliseconds: 40));
    await mouse.moveTo(tester.getCenter(slice(6)));
    await tester.pump(const Duration(milliseconds: 100));
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(slice(10)).right, closeTo(end, 0.01));
    }
    expect(tester.getSize(slice(6)).width, greaterThan(tester.getSize(slice(9)).width * 3));
    expect(find.descendant(of: topTen, matching: find.text('About 6')), findsOneWidget);
  });

  Future<Finder> showPile(WidgetTester tester) async {
    await scrollTo(tester, find.byType(RequestPile));
    await settle(tester);
    await Scrollable.ensureVisible(tester.element(find.byTooltip(t.requests.takeBack)), alignment: 0.9);
    await settle(tester);
    return find.byType(RequestPile);
  }

  Finder cardOf(Finder pile) => find.descendant(
    of: pile,
    matching: find.byWidgetPredicate((widget) => widget is GestureDetector && widget.onHorizontalDragUpdate != null),
  );

  Iterable<Map<String, Object?>> asked() => requests
      .where((request) => request.method == 'POST' && request.url.path.endsWith('/request'))
      .map((request) => jsonDecode(request.body) as Map<String, Object?>);

  List<String> answered() => SettingsService.instance.read(SettingsService.answeredTitles);

  testWidgets('asks for a card thrown to the right, but not at once', (tester) async {
    await open(tester);
    final pile = await showPile(tester);
    final card = cardOf(pile);
    await tester.drag(card, const Offset(220, 0));
    await settle(tester);
    expect(asked(), isEmpty);
    await tester.pump(RequestPile.patience);
    await settle(tester);
    expect(asked(), hasLength(1));
    final body = asked().single;
    expect(body['is4k'], false);
    // Of a series, all of it.
    if (body['mediaType'] == 'tv') expect(body['seasons'], 'all');
    // Turned down or not, it is not dealt again.
    expect(answered(), hasLength(1));
  });

  testWidgets('answers count towards a badge until they are taken back', (tester) async {
    final badges = BadgeCase(
      profileId: 'viewer-1',
      prefs: (await StorageService.getInstance()).prefs,
      store: () => null,
    );
    addTearDown(badges.dispose);
    await open(tester, badges: badges);
    await showPile(tester);
    Future<void> press(String button) async {
      await tester.tap(find.byTooltip(button));
      await settle(tester);
    }

    await press(t.requests.pass);
    await press(t.requests.pass);
    expect(badges.countOf(BadgeKind.yesOrNo), 2);
    await press(t.requests.takeBack);
    expect(badges.countOf(BadgeKind.yesOrNo), 1);
    await press(t.seerr.request);
    expect(badges.countOf(BadgeKind.yesOrNo), 1, reason: 'it can still be taken back');
    await tester.pump(RequestPile.patience);
    await settle(tester);
    expect(badges.countOf(BadgeKind.yesOrNo), 2);
    // The server hears of it a little later.
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a card that was thrown by mistake can be taken back', (tester) async {
    await open(tester);
    await showPile(tester);
    await tester.tap(find.byTooltip(t.seerr.request));
    await settle(tester);
    await tester.tap(find.byTooltip(t.requests.takeBack).first);
    await tester.pump(RequestPile.patience * 2);
    await settle(tester);
    expect(asked(), isEmpty);

    await tester.tap(find.byTooltip(t.requests.pass));
    await settle(tester);
    expect(answered(), hasLength(1));
    await tester.tap(find.byTooltip(t.requests.takeBack));
    await settle(tester);
    expect(answered(), isEmpty);
    await tester.pump(RequestPile.patience);
    expect(asked(), isEmpty);
  });

  testWidgets('a card that is only nudged stays, and a tap turns it over', (tester) async {
    await open(tester);
    final pile = await showPile(tester);
    final card = cardOf(pile);
    await tester.timedDrag(card, const Offset(40, 0), const Duration(milliseconds: 600));
    await settle(tester);
    expect(answered(), isEmpty);
    expect(find.descendant(of: pile, matching: find.text(t.cinema.moreInfo)), findsNothing);
    await tester.tap(card);
    await settle(tester);
    expect(find.descendant(of: pile, matching: find.text(t.cinema.moreInfo)), findsOneWidget);
    await tester.pump(RequestPile.patience);
    expect(asked(), isEmpty);
  });

  testWidgets('what was thrown is still asked for when the page is left', (tester) async {
    await open(tester);
    await showPile(tester);
    await tester.tap(find.byTooltip(t.seerr.request));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(asked(), hasLength(1));
  });

  testWidgets('says when the pile is through and deals the skipped cards again', (tester) async {
    await open(tester);
    await showPile(tester);
    for (var card = 0; card < 12 && find.text(t.requests.pileEmpty).evaluate().isEmpty; card++) {
      await tester.tap(find.byTooltip(t.requests.pass), warnIfMissed: false);
      await settle(tester);
    }
    expect(find.text(t.requests.pileEmpty), findsOneWidget);
    expect(answered(), isNotEmpty);
    await tester.tap(find.text(t.requests.pileAgain));
    await settle(tester);
    expect(answered(), isEmpty);
    expect(find.text(t.requests.pileEmpty), findsNothing);
  });

  testWidgets('the pile can be narrowed to films and to a genre, and stays so', (tester) async {
    pages = 500;
    await open(tester);
    final pile = await showPile(tester);
    Future<void> tap(Finder finder) async {
      final target = find.descendant(of: pile, matching: finder).first;
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target);
      await settle(tester);
    }

    await tap(find.text(t.libraries.groupings.movies));
    for (var card = 0; card < 30; card++) {
      await tap(find.byTooltip(t.requests.pass));
    }
    expect(answered(), hasLength(30));
    expect(answered().every((key) => key.startsWith('movie/')), isTrue);

    requests.clear();
    await tap(find.text(t.requests.allGenres));
    await tap(find.text('Horror'));
    final genres = requests.map((request) => request.url.queryParameters['genre']);
    expect(genres, contains('27'));
    expect(requests.every((request) => !request.url.path.endsWith('/discover/tv')), isTrue);
    expect(SettingsService.instance.read(SettingsService.pileChoice), ['movies', 'm27']);
  });

  testWidgets('hundreds of cards in a row, none of them twice', (tester) async {
    pages = 500;
    await open(tester);
    await showPile(tester);
    for (var card = 0; card < 400; card++) {
      await tester.tap(find.byTooltip(t.requests.pass), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      if (card % 10 == 0) await settle(tester);
    }
    await settle(tester);
    expect(find.text(t.requests.pileEmpty), findsNothing);
    expect(answered().length, greaterThan(390));
    expect(answered().toSet(), hasLength(answered().length));
  });

  testWidgets('says when the pile gets no answer, and goes on after another try', (tester) async {
    pages = 500;
    await open(tester);
    await showPile(tester);
    offline = true;
    for (var card = 0; card < 150 && find.text(t.common.retry).evaluate().isEmpty; card++) {
      await tester.tap(find.byTooltip(t.requests.pass), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      if (card > 50) await settle(tester);
    }
    expect(find.text(t.requests.pileEmpty), findsNothing);
    expect(find.text(t.requests.loadFailed), findsOneWidget);
    final before = answered().length;
    offline = false;
    await tester.tap(find.text(t.common.retry));
    await settle(tester);
    expect(find.text(t.common.retry), findsNothing);
    await tester.tap(find.byTooltip(t.requests.pass));
    await settle(tester);
    expect(answered(), hasLength(before + 1));
  });

  testWidgets('fits a phone: the chosen view is in sight and the buttons share a line', (tester) async {
    await open(tester);
    final stage = find.byType(RequestStage);
    double middle(Finder finder) => tester.getCenter(find.descendant(of: stage, matching: finder)).dy;
    expect(middle(find.byType(WatchlistToggle)), middle(find.text(t.cinema.moreInfo)));
    await tester.tap(find.text(t.common.viewAll).first);
    await settle(tester);
    final chip = tester.getRect(find.widgetWithText(FocusableTabChip, t.requests.mine));
    expect(chip.left, greaterThanOrEqualTo(0));
    expect(chip.right, lessThanOrEqualTo(420));
  });

  testWidgets('goes on with popular titles for as long as there are any', (tester) async {
    await open(tester);
    await scrollTo(tester, find.text('Film 12'));
    await settle(tester);
    await scrollTo(tester, find.text('Film 24'));
    expect(requests.where((request) => request.url.path.endsWith('/trending')), hasLength(2));
  });

  testWidgets('announces only what is still to come', (tester) async {
    await open(tester);
    await scrollTo(tester, find.text(t.requests.comingSoon));
    await settle(tester);
    expect(find.text('Film 71'), findsOneWidget);
    expect(find.textContaining(t.requests.outOn(date: 'Mar 4')), findsOneWidget);
    expect(find.text('Film 70'), findsNothing);
  });

  testWidgets('opens a genre, and the order can be changed', (tester) async {
    await open(tester);
    await scrollTo(tester, find.text('Horror'));
    await tester.ensureVisible(find.text('Horror'));
    await tester.pump();
    await tester.tap(find.text('Horror'));
    await settle(tester);
    expect(find.text('Film 61'), findsOneWidget);
    expect(find.text('Film 60'), findsNothing);
    await tester.tap(find.text(t.requests.bestRated));
    await settle(tester);
    final asked = requests.lastWhere((request) => request.url.path.endsWith('/discover/movies')).url.queryParameters;
    expect(asked['genre'], '27');
    expect(asked['sortBy'], 'vote_average.desc');
    expect(asked['voteCountGte'], isNotNull);
    await tester.ensureVisible(find.text(t.requests.allGenres));
    await tester.tap(find.text(t.requests.allGenres));
    await settle(tester);
    expect(find.text('Film 60'), findsOneWidget);
  });

  testWidgets('draws a title nobody asked for', (tester) async {
    await open(tester);
    await tester.tap(find.text(t.requests.surprise).first);
    for (var i = 0; i < 6; i++) {
      await settle(tester);
    }
    expect(tester.takeException(), isNull);
    expect(find.text(t.requests.surpriseFound), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('narrows a search down to anime', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(EditableText), 'something');
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
    expect(find.text('Film 50'), findsOneWidget);
    expect(find.text('An anime'), findsOneWidget);
    await choose(tester, t.watchlist.anime);
    expect(find.text('Film 50'), findsNothing);
    expect(find.text('A drama'), findsNothing);
    expect(find.text('An anime'), findsOneWidget);
  });

  testWidgets('shows how requests are going and takes a waiting one back', (tester) async {
    await open(tester);
    await choose(tester, t.requests.mine);
    expect(find.text('Film 7'), findsOneWidget);
    expect(find.text(t.requests.waiting), findsOneWidget);
    expect(find.text(t.requests.downloading(percent: 50)), findsOneWidget);

    await tester.tap(find.byTooltip(t.requests.cancel));
    await settle(tester);
    expect(find.text(t.requests.cancelMessage(title: 'Film 7')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, t.requests.cancel));
    await settle(tester);
    expect(requests.where((request) => request.method == 'DELETE'), hasLength(1));
    expect(find.text('Film 7'), findsNothing);
    expect(find.text('Film 6'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('offers to turn requests on, and starts once they are', (tester) async {
    final desk = await open(tester, connected: false);
    expect(find.text(t.watchlist.connectAction), findsOneWidget);
    await tester.runAsync(() => desk.connectWithPassword('right'));
    await settle(tester);
    expect(find.text('Film 2'), findsWidgets);
  });

  List<Object?> askedFor() => [
    for (final request in requests)
      if (request.method == 'POST' && request.url.path.endsWith('/request')) jsonDecode(request.body),
  ];

  testWidgets('one press asks for every season that is missing', (tester) async {
    permissions = 2;
    await open(tester, size: const Size(1400, 1000), shows: const {80: 'Series 80', 81: 'Series 81'});
    await choose(tester, t.missingSeasons.title);
    expect(find.byType(GapCard), findsNWidgets(2));
    expect(find.text(t.missingSeasons.missing(n: 1, list: '2')), findsNWidgets(2));
    // There is nothing to look for on this view.
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text(t.missingSeasons.requestAll));
    await settle(tester);
    expect(askedFor(), isEmpty);
    expect(find.text(t.requests.takeBack), findsWidgets);
    await tester.pump(MissingSeasons.patienceForAll);
    await settle(tester);
    expect(askedFor(), [
      for (final tmdb in [80, 81])
        {
          'mediaType': 'tv',
          'mediaId': tmdb,
          'seasons': [2],
          'is4k': false,
        },
    ]);
    // They stay where they are, now asked for.
    expect(find.byType(GapCard), findsNWidgets(2));
    expect(find.text(t.missingSeasons.allAsked), findsOneWidget);
    expect(find.text(t.missingSeasons.requestAll), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an account that waits for approval asks for one series at a time', (tester) async {
    await open(tester, shows: const {80: 'Series 80', 81: 'Series 81'});
    await choose(tester, t.missingSeasons.title);
    expect(find.text(t.missingSeasons.requestAll), findsNothing);
    final request = find.text(t.missingSeasons.request(n: 1)).first;
    await tester.tap(request);
    await settle(tester);
    // Changed their mind, then again.
    await tester.tap(find.text(t.requests.takeBack));
    await settle(tester);
    await tester.pump(MissingSeasons.patience);
    expect(askedFor(), isEmpty);
    await tester.tap(request);
    await tester.pump();
    await tester.pump(MissingSeasons.patience);
    await settle(tester);
    expect(askedFor(), hasLength(1));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a series can be left out and brought back', (tester) async {
    permissions = 2;
    await open(tester, size: const Size(1400, 1000), shows: const {80: 'Series 80', 81: 'Series 81'});
    await choose(tester, t.missingSeasons.title);
    await tester.tap(find.byTooltip(t.missingSeasons.leaveOut).first);
    await settle(tester);
    expect(find.byType(GapCard), findsOneWidget);
    expect(find.textContaining(t.missingSeasons.leftOut, findRichText: true), findsOneWidget);
    await tester.tap(find.text('Series 80'));
    await settle(tester);
    expect(find.byType(GapCard), findsNWidgets(2));
  });

  testWidgets('the front page tells of missing seasons by itself', (tester) async {
    await open(tester, shows: const {80: 'Series 80'});
    expect(requests.where((request) => request.url.path.endsWith('/tv/80')), isEmpty);
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    await scrollTo(tester, find.byType(GapCard));
    expect(find.descendant(of: find.byType(GapCard), matching: find.text('Series 80')), findsOneWidget);
  });
}
