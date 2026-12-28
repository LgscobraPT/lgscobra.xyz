import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/screens/watchlist/requests_screen.dart';
import 'package:plezy/services/seerr/seerr_auth_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/request_desk.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:provider/provider.dart';

import '../test_helpers/http_fixtures.dart';
import '../test_helpers/prefs.dart';

/// A server that already has one of the popular films.
class _Server implements LibraryTitlesSource {
  @override
  Future<List<LibraryTitle>> fetchLibraryTitles() async => const [
    LibraryTitle(id: 'a', kind: MediaKind.movie, names: ['Film 1'], ids: CatalogItemIds(tmdb: 1)),
  ];

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => const [];
}

void main() {
  late List<http.Request> requests;
  late bool pending;
  late Watchlist list;
  late SeerrAccountProvider account;

  Map<String, Object?> film(int id) => {'id': id, 'mediaType': 'movie', 'title': 'Film $id', 'overview': 'About $id'};

  Future<http.Response> answer(http.Request request) async {
    requests.add(request);
    final path = request.url.path.replaceFirst('/api/v1', '');
    final page = int.parse(request.url.queryParameters['page'] ?? '1');
    return switch (path) {
      '/settings/public' => jsonResponse({'initialized': true, 'mediaServerType': 2, 'mediaServerLogin': true}),
      '/auth/jellyfin' => http.Response(
        '{"id": 3, "displayName": "friend", "permissions": 32}',
        200,
        headers: const {'content-type': 'application/json', 'set-cookie': 'connect.sid=abc; Path=/; HttpOnly'},
      ),
      '/auth/me' => jsonResponse({'id': 3, 'displayName': 'friend', 'permissions': 32}),
      '/discover/trending' => jsonResponse({
        'page': page,
        'totalPages': 2,
        'results': [for (var i = 0; i < 4; i++) film((page - 1) * 4 + i + 1)],
      }),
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
  setUp(() async {
    resetSharedPreferencesForTest();
    requests = [];
    pending = true;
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

  Future<RequestDesk> open(WidgetTester tester, {bool connected = true}) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final desk = RequestDesk(account: account, list: list, jellyfin: () => null, url: 'https://requests.example.com');
    addTearDown(() {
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
            Provider(create: (_) => ServerTitles(_Server.new)),
          ],
          child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const RequestsScreen()),
        ),
      ),
    );
    await settle(tester);
    return desk;
  }

  testWidgets('shows popular titles, loads more, and knows what the server has', (tester) async {
    await open(tester);
    expect(find.text('Film 1'), findsOneWidget);
    expect(find.text(t.watchlist.availableNow), findsOneWidget);
    expect(find.text(t.seerr.request), findsWidgets);
    await tester.scrollUntilVisible(find.text('Film 8'), 300, scrollable: find.byType(Scrollable).first);
    expect(requests.where((request) => request.url.path.endsWith('/trending')), hasLength(2));
  });

  testWidgets('narrows a search down to anime', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(EditableText), 'something');
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
    expect(find.text('Film 50'), findsOneWidget);
    expect(find.text('An anime'), findsOneWidget);
    await tester.ensureVisible(find.text(t.watchlist.anime).first);
    await tester.tap(find.text(t.watchlist.anime).first);
    await settle(tester);
    expect(find.text('Film 50'), findsNothing);
    expect(find.text('A drama'), findsNothing);
    expect(find.text('An anime'), findsOneWidget);
  });

  testWidgets('shows how requests are going and takes a waiting one back', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text(t.requests.mine));
    await tester.tap(find.text(t.requests.mine));
    await settle(tester);
    expect(find.text('Film 7'), findsOneWidget);
    expect(find.text(t.requests.waiting), findsOneWidget);

    await tester.tap(find.byTooltip(t.requests.cancel));
    await settle(tester);
    expect(find.text(t.requests.cancelMessage(title: 'Film 7')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, t.requests.cancel));
    await settle(tester);
    expect(requests.where((request) => request.method == 'DELETE'), hasLength(1));
    expect(find.text('Film 7'), findsNothing);
    expect(find.text(t.requests.empty), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('offers to turn requests on, and starts once they are', (tester) async {
    final desk = await open(tester, connected: false);
    expect(find.text(t.watchlist.connectAction), findsOneWidget);
    await tester.runAsync(() => desk.connectWithPassword('right'));
    await settle(tester);
    expect(find.text('Film 2'), findsOneWidget);
  });
}
