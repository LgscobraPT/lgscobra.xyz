import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/seerr/seerr_auth_service.dart';
import 'package:plezy/services/seerr/seerr_exceptions.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/watchlist/request_desk.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';

import '../test_helpers/http_fixtures.dart';
import '../test_helpers/prefs.dart';

class _Jellyfin implements JellyfinClient {
  final approved = <String>[];

  @override
  Future<void> approveQuickConnect(String code) async => approved.add(code);

  @override
  JellyfinConnection get connection => JellyfinConnection(
    id: 'srv/user',
    baseUrl: 'https://jf.example.com',
    serverName: 'Home',
    serverMachineId: 'srv',
    userId: 'user',
    userName: 'friend',
    accessToken: 'token',
    deviceId: 'device',
    createdAt: DateTime(2026),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _dune = WatchlistEntry(
  kind: MediaKind.movie,
  title: 'Dune',
  year: 2021,
  ids: CatalogItemIds(imdb: 'tt1160419'),
);

void main() {
  late _Jellyfin jellyfin;
  late List<http.Request> requests;
  late bool quickConnect;

  setUp(() {
    resetSharedPreferencesForTest();
    jellyfin = _Jellyfin();
    requests = [];
    quickConnect = true;
  });

  http.Response signedIn() => http.Response(
    '{"id": 3, "displayName": "friend", "permissions": 32}',
    200,
    headers: const {'content-type': 'application/json', 'set-cookie': 'connect.sid=abc; Path=/; HttpOnly'},
  );

  Map<String, Object?> asked(int id, {required int status, required int media, List<int>? seasons}) => {
    'id': id,
    'status': status,
    'type': seasons == null ? 'movie' : 'tv',
    'is4k': false,
    'media': {'id': id, 'tmdbId': 100 + id, 'status': media, 'status4k': 1},
    'seasons': [
      for (final season in seasons ?? const <int>[]) {'id': season, 'seasonNumber': season, 'status': 2},
    ],
  };

  Future<http.Response> answer(http.Request request) async {
    requests.add(request);
    return switch (request.url.path) {
      '/api/v1/settings/public' => jsonResponse({'initialized': true, 'mediaServerType': 2, 'mediaServerLogin': true}),
      '/api/v1/auth/jellyfin/quickconnect/initiate' when quickConnect => jsonResponse({
        'code': '123456',
        'secret': 's',
      }),
      '/api/v1/auth/jellyfin/quickconnect/check' => jsonResponse({'authenticated': jellyfin.approved.isNotEmpty}),
      '/api/v1/auth/jellyfin/quickconnect/authenticate' => signedIn(),
      '/api/v1/auth/jellyfin' =>
        request.body.contains('"right"') ? signedIn() : jsonResponse({'message': 'INVALID_CREDENTIALS'}, status: 401),
      '/api/v1/auth/me' => jsonResponse({'id': 3, 'displayName': 'friend', 'permissions': 32}),
      '/api/v1/search' => jsonResponse({
        'page': 1,
        'totalPages': 1,
        'totalResults': 1,
        'results': [
          {
            'id': 438631,
            'mediaType': 'movie',
            'title': 'Dune',
            'releaseDate': '2021-09-15',
            'posterPath': '/dune.jpg',
            'mediaInfo': {'status': 2, 'requests': <Object>[]},
          },
        ],
      }),
      '/api/v1/discover/tv' => jsonResponse({
        'page': 1,
        'totalPages': 3,
        'results': [
          {'id': 1, 'name': 'Frieren', 'firstAirDate': '2023-09-29'},
          {'id': 2, 'name': 'Bleach', 'firstAirDate': '2004-10-05'},
        ],
      }),
      '/api/v1/discover/movies' => jsonResponse({
        'page': 1,
        'totalPages': 1,
        'results': [
          {'id': 1, 'title': 'Akira', 'releaseDate': '1988-07-16'},
        ],
      }),
      '/api/v1/request' when request.method == 'POST' => jsonResponse({
        'id': 10,
        'status': 1,
        'type': 'tv',
      }, status: 201),
      '/api/v1/request' => jsonResponse({
        'pageInfo': {'page': 1, 'pages': 2, 'results': 21},
        'results': [
          asked(1, status: 1, media: 2),
          asked(2, status: 2, media: 3),
          asked(3, status: 2, media: 4, seasons: [2, 1]),
          asked(4, status: 2, media: 5),
          asked(5, status: 5, media: 4),
          asked(6, status: 3, media: 1),
          asked(7, status: 4, media: 3),
          {'id': 8, 'status': 1, 'type': 'movie', 'media': null},
        ],
      }),
      '/api/v1/request/1' when request.method == 'DELETE' => http.Response('', 204),
      _ => jsonResponse({'message': 'Not found'}, status: 404),
    };
  }

  Future<(RequestDesk, Watchlist)> open() async {
    final account = SeerrAccountProvider(authService: SeerrAuthService(httpClientFactory: () => MockClient(answer)));
    await account.onActiveProfileChanged('profile');
    final list = Watchlist(profileId: 'profile', prefs: (await StorageService.getInstance()).prefs, store: () => null);
    final desk = RequestDesk(
      account: account,
      list: list,
      jellyfin: () => jellyfin,
      url: 'https://requests.example.com',
    );
    addTearDown(() {
      desk.dispose();
      list.dispose();
      account.dispose();
    });
    return (desk, list);
  }

  test('connects by itself with the session the app already has', () async {
    final (desk, _) = await open();
    expect(await desk.connect(), isTrue);
    expect(jellyfin.approved, ['123456']);
    expect(desk.isConnected, isTrue);
  });

  test('asks for the password only where that is not possible, and not over and over', () async {
    quickConnect = false;
    final (desk, _) = await open();
    expect(await desk.connect(), isFalse);
    final asked = requests.length;
    expect(await desk.connect(), isFalse);
    expect(requests, hasLength(asked));

    await expectLater(desk.connectWithPassword('wrong'), throwsA(isA<SeerrAuthException>()));
    expect(desk.isConnected, isFalse);
    await desk.connectWithPassword('right');
    expect(desk.isConnected, isTrue);
    expect(requests.last.url.host, 'requests.example.com');
  });

  test('looks a title up by its id, once, and keeps its picture on the list', () async {
    final (desk, list) = await open();
    list.addAll([_dune]);
    await desk.connect();
    final both = await (desk.lookUp(_dune), desk.lookUp(_dune)).wait;
    expect(both.$1?.ids.tmdb, 438631);
    expect(identical(both.$1, both.$2), isTrue);
    await desk.lookUp(_dune);
    expect(requests.where((request) => request.url.path.endsWith('/search')).map((request) => request.url.query), [
      contains('tt1160419'),
    ]);
    expect(standingOf(desk.known(_dune)?.serverState), RequestStanding.requested);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(list.entries.single.posterUrl, contains('dune.jpg'));
    expect(list.entries.single.ids.tmdb, 438631);
  });

  test('a title with another name or year is not taken for the wanted one', () async {
    final (desk, _) = await open();
    await desk.connect();
    expect(await desk.lookUp(const WatchlistEntry(kind: MediaKind.movie, title: 'Dune', year: 1984)), isNull);
    expect(await desk.lookUp(const WatchlistEntry(kind: MediaKind.show, title: 'Dune')), isNull);
    expect((await desk.lookUp(const WatchlistEntry(kind: MediaKind.movie, title: 'dune')))?.ids.tmdb, 438631);
  });

  test('anime are series and films by turns, marked as anime', () async {
    final (desk, _) = await open();
    await desk.connect();
    final found = await desk.browse(BrowseKind.anime, page: 2);
    expect(found.items.map((item) => item.title), ['Frieren', 'Akira', 'Bleach']);
    expect(found.more, isTrue);
    expect(found.items.map(WatchlistEntry.fromCatalogItem).every((entry) => entry.anime), isTrue);
    final asked = requests.where((request) => request.url.path.contains('/discover/'));
    expect(asked, hasLength(2));
    for (final request in asked) {
      expect(request.url.queryParameters, {'page': '2', 'keywords': '210024'});
    }
  });

  test('lists what this account asked for and how far it is', () async {
    final (desk, _) = await open();
    await desk.connect();
    final found = await desk.ownRequests(page: 2);
    expect(found.more, isTrue);
    expect(requests.last.url.queryParameters, containsPair('requestedBy', '3'));
    expect(requests.last.url.queryParameters, containsPair('skip', '20'));
    expect(found.items.map((request) => request.progress), [
      RequestProgress.waiting,
      RequestProgress.onItsWay,
      RequestProgress.partlyOnServer,
      RequestProgress.onServer,
      RequestProgress.onServer,
      RequestProgress.declined,
      RequestProgress.failed,
    ]);
    expect(found.items[2].seasons, [1, 2]);
    expect(found.items[2].entry.kind, MediaKind.show);
    expect(found.items[0].entry.ids.tmdb, 101);
  });

  test('asks for every season of a series, and names none for a film', () async {
    final (desk, _) = await open();
    await desk.connect();
    await desk.ask(const WatchlistEntry(kind: MediaKind.show, title: 'Bleach', ids: CatalogItemIds(tmdb: 30984)));
    await desk.ask(const WatchlistEntry(kind: MediaKind.movie, title: 'Akira', ids: CatalogItemIds(tmdb: 149)));
    final sent = [
      for (final request in requests)
        if (request.method == 'POST' && request.url.path == '/api/v1/request')
          jsonDecode(request.body) as Map<String, Object?>,
    ];
    expect(sent, hasLength(2));
    expect(sent.first, allOf(containsPair('mediaType', 'tv'), containsPair('seasons', 'all')));
    expect(sent.last, containsPair('mediaType', 'movie'));
    expect(sent.last, isNot(contains('seasons')));
  });

  test('takes a request back', () async {
    final (desk, _) = await open();
    await desk.connect();
    final request = (await desk.ownRequests()).items.first;
    await desk.cancel(request);
    expect(requests.where((request) => request.method == 'DELETE').single.url.path, '/api/v1/request/1');
  });
}
