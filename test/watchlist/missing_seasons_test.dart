import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/alerts/episode_numbers.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/services/seerr/seerr_auth_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/missing_seasons.dart';
import 'package:plezy/watchlist/request_desk.dart';
import 'package:plezy/watchlist/season_gaps.dart';
import 'package:plezy/watchlist/watchlist.dart';

import '../test_helpers/http_fixtures.dart';
import '../test_helpers/io_fakes.dart';
import '../test_helpers/prefs.dart';

class _Server implements LibraryTitlesSource, OwnedEpisodesSource {
  final List<LibraryTitle> titles = [];
  final Map<String, OwnedEpisodes> owned = {};

  void has(String name, {int? tmdb, int? tvdb, required Map<int, int> episodes}) {
    titles.add(
      LibraryTitle(
        id: name,
        kind: MediaKind.show,
        names: [name],
        ids: CatalogItemIds(tmdb: tmdb, tvdb: tvdb),
      ),
    );
    final held = owned[name] = OwnedEpisodes();
    for (final MapEntry(key: season, value: count) in episodes.entries) {
      for (var number = 1; number <= count; number++) {
        held.add(ServerEpisode(id: '$name $season $number', season: season, number: number));
      }
    }
  }

  @override
  Future<List<LibraryTitle>> fetchLibraryTitles() async => titles;

  @override
  Future<Map<String, OwnedEpisodes>> fetchOwnedEpisodes() async => owned;

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => const [];
}

void main() {
  late _Server server;
  late List<http.Request> requests;
  late Map<int, List<int>> series;
  late int permissions;
  late http.Response? Function(int tmdb) refusal;
  late bool offline;
  late Set<int> askedByOthers;
  late DateTime now;
  late RequestDesk desk;

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    requests.add(request);
    if (offline && path.startsWith('/tv/')) return jsonResponse({'message': 'Down'}, status: 500);
    return switch (path) {
      '/settings/public' => jsonResponse({'initialized': true, 'mediaServerType': 2, 'mediaServerLogin': true}),
      '/auth/jellyfin' => http.Response(
        '{"id": 3, "displayName": "friend", "permissions": $permissions}',
        200,
        headers: const {'content-type': 'application/json', 'set-cookie': 'connect.sid=abc; Path=/; HttpOnly'},
      ),
      '/auth/me' => jsonResponse({'id': 3, 'displayName': 'friend', 'permissions': permissions}),
      '/search' => jsonResponse({
        'page': 1,
        'totalPages': 1,
        'results': [
          if (request.url.queryParameters['query'] == 'tvdb:77') {'id': 7, 'mediaType': 'tv', 'name': 'By number'},
        ],
      }),
      '/request' => () {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return refusal(body['mediaId'] as int) ?? jsonResponse({'id': 1, 'status': 1, 'type': 'tv'}, status: 201);
      }(),
      _ when path.startsWith('/tv/') => () {
        final id = int.parse(path.split('/').last);
        final sizes = series[id];
        if (sizes == null) return jsonResponse({'message': 'Unable to retrieve series.'}, status: 500);
        return jsonResponse({
          'id': id,
          'name': 'Series $id',
          'status': 'Ended',
          'posterPath': '/p$id.jpg',
          'seasons': [
            {'seasonNumber': 0, 'episodeCount': 2},
            for (final (index, size) in sizes.indexed)
              {'seasonNumber': index + 1, 'episodeCount': size, 'airDate': '20${10 + index}-01-01'},
          ],
          if (askedByOthers.contains(id))
            'mediaInfo': {
              'id': 1,
              'tmdbId': id,
              'status': 4,
              'seasons': const <Object>[],
              'requests': [
                {
                  'id': 5,
                  'status': 2,
                  'type': 'tv',
                  'seasons': [
                    for (var number = 1; number <= sizes.length; number++)
                      {'id': number, 'seasonNumber': number, 'status': 2},
                  ],
                },
              ],
            },
        });
      }(),
      _ => jsonResponse({'message': 'Not found'}, status: 404),
    };
  }

  late SeerrAccountProvider account;
  late Watchlist list;

  setUp(() async {
    resetSharedPreferencesForTest();
    final original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = FakePathProvider(Directory.systemTemp.createTempSync('missing_seasons_test_'));
    addTearDown(() => PathProviderPlatform.instance = original);
    server = _Server();
    requests = [];
    series = {};
    permissions = 2;
    refusal = (_) => null;
    offline = false;
    askedByOthers = {};
    now = DateTime(2026, 12, 31);
    await SettingsService.getInstance();
    list = Watchlist(profileId: 'viewer-1', prefs: (await StorageService.getInstance()).prefs, store: () => null);
    account = SeerrAccountProvider(authService: SeerrAuthService(httpClientFactory: () => MockClient(answer)));
    await account.onActiveProfileChanged('viewer-1');
    desk = RequestDesk(account: account, list: list, jellyfin: () => null, url: 'https://requests.example.com');
    addTearDown(() {
      desk.dispose();
      account.dispose();
      list.dispose();
    });
  });

  MissingSeasons finder({String user = 'me'}) {
    final finder = MissingSeasons(
      desk: desk,
      titles: ServerTitles(() => server),
      server: () => server,
      account: () => user,
      now: () => now,
    );
    addTearDown(finder.dispose);
    return finder;
  }

  Future<MissingSeasons> looked() async {
    await desk.connectWithPassword('right');
    final found = finder();
    await found.check();
    return found;
  }

  int asksAbout(int tmdb) => requests.where((request) => request.url.path.endsWith('/tv/$tmdb')).length;
  List<Object?> asked() => [
    for (final request in requests)
      if (request.url.path.endsWith('/request')) jsonDecode(request.body),
  ];
  List<List<int>> missing(MissingSeasons finder) => [
    for (final each in finder.series) [for (final season in each.missing) season.number],
  ];

  test('finds the series with seasons missing, by name', () async {
    server
      ..has('Zorro', tmdb: 1, episodes: {1: 10})
      ..has('andor', tmdb: 2, episodes: {2: 12})
      ..has('Whole', tmdb: 3, episodes: {1: 6})
      ..has('By number', tvdb: 77, episodes: {1: 3})
      ..has('Nobody knows it', episodes: {1: 3})
      ..has('Only specials', tmdb: 4, episodes: {0: 3});
    series.addAll({
      1: [10, 10, 10],
      2: [12, 12],
      3: [6],
      4: [6],
      7: [3, 3],
    });
    final found = await looked();
    expect(found.series.map((each) => each.name), ['andor', 'By number', 'Zorro']);
    expect(missing(found), [
      [1],
      [2],
      [2, 3],
    ]);
    expect(found.completeCount, 1);
    expect(found.unknown, ['Nobody knows it']);
    expect((found.checked, found.total), (4, 4));
    expect(found.failed, isFalse);
  });

  test('keeps what it found and only asks again when something may have changed', () async {
    server
      ..has('Gap', tmdb: 1, episodes: {1: 10})
      ..has('Whole', tmdb: 3, episodes: {1: 6});
    series.addAll({
      1: [10, 10],
      3: [6],
    });
    await looked();

    final later = finder();
    await later.restore();
    expect(missing(later), [
      [2],
    ]);
    now = now.add(const Duration(hours: 1));
    await later.check();
    expect((asksAbout(1), asksAbout(3)), (2, 1));
    await later.check(again: true);
    expect((asksAbout(1), asksAbout(3)), (3, 2));
    await later.lookNowAndThen();
    expect(asksAbout(1), 3);

    final somebodyElse = finder(user: 'somebody else');
    await somebodyElse.restore();
    expect(somebodyElse.series, isEmpty);
    await MissingSeasons.forgetAll();
    final signedOut = finder();
    await signedOut.restore();
    expect(signedOut.checkedAt, isNull);
  });

  test('says so when nobody answers, and keeps what it knew', () async {
    for (var id = 1; id <= 9; id++) {
      server.has('Series $id', tmdb: id, episodes: {1: 10});
      series[id] = [10, 10];
    }
    final found = await looked();
    expect(found.series, hasLength(9));
    offline = true;
    now = now.add(const Duration(hours: 1));
    await found.check();
    expect(found.failed, isTrue);
    expect(found.series, hasLength(9));
  });

  group('asking', () {
    late MissingSeasons found;

    Future<void> gaps(int count) async {
      for (var id = 1; id <= count; id++) {
        server.has('Series $id', tmdb: id, episodes: {1: 10});
        series[id] = [10, 10, 10];
      }
      found = await looked();
    }

    test('waits, then asks for the missing seasons alone', () async {
      await gaps(1);
      final ask = found.ask(found.series.single);
      expect(found.askOf(found.series.single), ask);
      expect(asked(), isEmpty);
      found.sendWaiting();
      final outcome = await ask.outcome;
      expect(asked(), [
        {
          'mediaType': 'tv',
          'mediaId': 1,
          'seasons': [2, 3],
          'is4k': false,
        },
      ]);
      expect((outcome!.series, outcome.seasons), (1, 2));
      expect(found.wanted, isEmpty);
      expect(found.series.single.asked, hasLength(2));
      expect(found.isJustAsked(found.series.single), isTrue);
      found.settle();
      expect(found.isJustAsked(found.series.single), isFalse);
    });

    test('can be taken back', () async {
      await gaps(1);
      final ask = found.ask(found.series.single);
      found.takeBack(ask);
      expect(await ask.outcome, isNull);
      found.sendWaiting();
      await pumpEventQueue();
      expect(asked(), isEmpty);
      expect(found.wanted, hasLength(1));
    });

    test('everything, without what was left out', () async {
      await gaps(3);
      found.leaveOut(found.series[1], leftOut: true);
      final ask = found.everything()!;
      expect(found.askForAll, ask);
      found.sendWaiting();
      final outcome = await ask.outcome;
      expect(asked().map((each) => (each! as Map)['mediaId']), [1, 3]);
      expect(outcome!.seasons, 4);
      expect(found.askForAll, isNull);
      expect(found.everything(), isNull);
    });

    test('everything is for those whose requests need no approval', () async {
      permissions = 32;
      await gaps(2);
      expect(found.canAsk, isTrue);
      expect(found.canAskForAll, isFalse);
      expect(found.everything(), isNull);
    });

    test('goes on after one that was turned down', () async {
      refusal = (tmdb) => tmdb == 2 ? jsonResponse({'message': 'Broken'}, status: 500) : null;
      await gaps(3);
      final ask = found.everything()!;
      found.sendWaiting();
      final outcome = await ask.outcome;
      expect(outcome!.turnedDown.map((each) => each.tmdb), [2]);
      expect(outcome.series, 2);
      expect(found.wanted.map((each) => each.tmdb), [2]);
    });

    test('ends where the account may not ask for more', () async {
      refusal = (tmdb) => tmdb == 2 ? jsonResponse({'message': 'Series Quota exceeded.'}, status: 403) : null;
      await gaps(3);
      final ask = found.everything()!;
      found.sendWaiting();
      final outcome = await ask.outcome;
      expect(outcome!.limited, isTrue);
      expect(outcome.series, 1);
      expect(asked(), hasLength(2));
    });

    test('takes the answer that there is nothing left to ask for as one', () async {
      refusal = (_) => jsonResponse({'message': 'No seasons available to request'}, status: 202);
      await gaps(1);
      final ask = found.ask(found.series.single);
      found.sendWaiting();
      expect((await ask.outcome)!.turnedDown, hasLength(1));
    });

    test('is content when somebody else asked first', () async {
      refusal = (_) => jsonResponse({'message': 'No seasons available to request'}, status: 202);
      await gaps(1);
      final ask = found.ask(found.series.single);
      askedByOthers = {1};
      found.sendWaiting();
      final outcome = await ask.outcome;
      expect(outcome!.turnedDown, isEmpty);
      expect(outcome.seasons, 0);
      expect(found.wanted, isEmpty);
      expect(found.series.single.asked, hasLength(2));
      expect(found.isJustAsked(found.series.single), isTrue);
    });
  });
}
