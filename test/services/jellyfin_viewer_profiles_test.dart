import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/sign_in_posters.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

Map<String, dynamic> _episode(int number) => {
  'Id': 'e$number',
  'Name': 'Chapter $number',
  'Type': 'Episode',
  'SeriesId': number < 10 ? 'show' : 'other',
  'SeasonId': 'season',
  'SeriesName': number < 10 ? 'Show' : 'Other',
  'ParentIndexNumber': 1,
  'IndexNumber': number,
  // The account has seen them all; no viewer should inherit that.
  'UserData': {'Played': true, 'PlaybackPositionTicks': 0},
};

class _Server {
  final List<(String, Uri, Map<String, dynamic>)> requests = [];
  Map<String, dynamic> branding = {'CustomCss': 'body{}', 'LoginDisclaimer': 'Hi', 'SplashscreenEnabled': false};

  late final client = JellyfinClient.forTesting(
    connection: testJellyfinConnection(isAdministrator: true),
    httpClient: MockClient((request) async {
      final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
      requests.add((request.method, request.url, body));
      final path = request.url.path;
      final query = request.url.queryParameters;
      Object answer = {'Items': <dynamic>[], 'TotalRecordCount': 0};
      if (path == '/System/Configuration/branding') {
        if (request.method == 'POST') branding = body;
        answer = branding;
      } else if (path.startsWith('/DisplayPreferences/')) {
        answer = {'CustomPrefs': <String, String>{}};
      } else if (path == '/Shows/show/Episodes') {
        final from = int.parse((query['StartItemId'] ?? 'e1').substring(1));
        answer = {
          'Items': [for (var i = from; i <= 4; i++) _episode(i)],
        };
      } else if (path == '/Items' && query['Ids'] != null) {
        answer = {
          // In library order, not in the order asked for.
          'Items': [for (final id in query['Ids']!.split(',').toList()..sort()) _episode(int.parse(id.substring(1)))],
        };
      } else if (path == '/Items' && query['ParentId'] == 'show') {
        answer = {
          'Items': [for (var i = 1; i <= 4; i++) _episode(i)],
        };
      } else if (path.endsWith('/Items/show')) {
        answer = {'Id': 'show', 'Name': 'Show', 'Type': 'Series', 'RecursiveItemCount': 4};
      }
      return http.Response(jsonEncode(answer), 200, headers: const {'content-type': 'application/json'});
    }),
  );

  Iterable<String> get paths => requests.map((r) => r.$2.path);
}

void main() {
  const hour = Duration(hours: 1);
  late _Server server;

  setUp(() async {
    resetSharedPreferencesForTest();
    ViewerHistory.debugReset();
    ViewerHistory.attach(await BaseSharedPreferencesService.sharedCache());
    server = _Server();
    addTearDown(server.client.close);
  });
  tearDown(ViewerHistory.debugReset);

  Future<void> watch(String id, double fraction) async {
    final client = server.client;
    await client.reportPlaybackStarted(itemId: id, position: Duration.zero, duration: hour);
    await client.reportPlaybackProgress(itemId: id, position: hour * fraction, duration: hour);
    await client.reportPlaybackStopped(itemId: id, position: hour * fraction, duration: hour);
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }

  test('what a viewer watches never touches the history of the account', () async {
    ViewerHistory.select('viewer-a');
    await watch('e1', 0.5);

    expect(server.paths, isNot(contains('/Sessions/Playing')));
    expect(server.paths, isNot(contains('/Sessions/Playing/Progress')));
    final stopped = server.requests.singleWhere((r) => r.$2.path == '/Sessions/Playing/Stopped').$3;
    expect(stopped['Failed'], isTrue);
    expect(stopped, isNot(contains('PositionTicks')));
    expect(ViewerHistory.active!['e1']!.positionMs, hour.inMilliseconds ~/ 2);
  });

  test('the profile of the account itself still reports to the server', () async {
    ViewerHistory.select('local-main');
    await watch('e1', 0.5);

    expect(server.paths, containsAll(['/Sessions/Playing', '/Sessions/Playing/Progress']));
    final stopped = server.requests.singleWhere((r) => r.$2.path == '/Sessions/Playing/Stopped').$3;
    expect(stopped['Failed'], isFalse);
    expect(stopped['PositionTicks'], isNotNull);
  });

  test('continue watching holds the titles of the viewer, latest first', () async {
    ViewerHistory.select('viewer-a');
    await watch('e13', 0.4);
    await watch('e2', 0.6);

    final items = await server.client.fetchContinueWatching(count: 10);
    expect(items.map((item) => item.id), ['e2', 'e13']);
    expect(items.first.viewOffsetMs, (hour * 0.6).inMilliseconds);
    expect(server.paths, isNot(contains('/UserItems/Resume')));
    expect(server.paths, isNot(contains('/Shows/NextUp')));
  });

  test('a finished episode is followed by the next one they have not seen', () async {
    ViewerHistory.select('viewer-a');
    final show = (await server.client.fetchItemWithOnDeck('show'));
    expect(show.onDeckEpisode?.id, 'e1', reason: 'nothing watched yet');

    ViewerHistory.active!.mark('e2', played: true, seriesId: 'show', seasonId: 'season');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await watch('e1', 1);
    expect((await server.client.fetchContinueWatching(count: 10)).map((item) => item.id), ['e3']);
    expect((await server.client.fetchItemWithOnDeck('show')).onDeckEpisode?.id, 'e3');
  });

  test('marking a series marks its episodes, for this viewer only', () async {
    ViewerHistory.select('viewer-a');
    final show = MediaItem.jellyfin(id: 'show', kind: MediaKind.show, serverId: 'srv-1');
    await server.client.markWatched(show);

    expect([for (var i = 1; i <= 4; i++) ViewerHistory.active!['e$i']!.played], everyElement(isTrue));
    expect(server.requests.where((r) => r.$1 != 'GET'), isEmpty);
  });

  test('sharing sign-in posters leaves the rest of the branding alone', () async {
    await server.client.shareSignInPosters(['a1', 'b2']);
    expect(server.branding['LoginDisclaimer'], 'Hi');
    expect(server.branding['CustomCss'], endsWith('body{}'));
    expect(SignInPosters.readFrom(server.branding['CustomCss'] as String), ['a1', 'b2']);

    await server.client.shareSignInPosters(['c3']);
    expect(SignInPosters.readFrom(server.branding['CustomCss'] as String), ['c3']);
    await server.client.shareSignInPosters(const []);
    expect(server.branding['CustomCss'], 'body{}');
  });
}
