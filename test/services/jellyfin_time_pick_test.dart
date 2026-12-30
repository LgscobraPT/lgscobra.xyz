import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  const minute = 60 * 10000000;
  late List<Uri> asked;
  late JellyfinClient client;

  setUp(() {
    resetSharedPreferencesForTest();
    asked = [];
    client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient((request) async {
        asked.add(request.url);
        final rows = switch (request.url.path) {
          final path when path.endsWith('/Shows/NextUp') => [
            {'Id': 'e3', 'Name': 'Three', 'Type': 'Episode', 'SeriesId': 's', 'RunTimeTicks': 24 * minute},
          ],
          _ => [
            {
              'Id': 'm',
              'Name': 'A film',
              'Type': 'Movie',
              'RunTimeTicks': 100 * minute,
              'CommunityRating': 7.5,
              'Genres': ['Ação', 'Drama'],
              'UserData': {'Played': false, 'PlaybackPositionTicks': 30 * minute},
            },
            {
              'Id': 's',
              'Name': 'A series',
              'Type': 'Series',
              'UserData': {'Played': true},
            },
          ],
        };
        return http.Response(
          jsonEncode({'Items': rows}),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  tearDown(ViewerHistory.debugReset);

  test('says how long everything takes, in one request for each library', () async {
    final titles = await client.fetchTimedTitles(['films', 'series']);
    expect([for (final url in asked) url.queryParameters['ParentId']], ['films', 'series']);
    expect(asked.first.queryParameters['EnableImages'], 'false');

    final [film, series, ...] = titles;
    expect(
      (film.kind, film.length, film.left),
      (MediaKind.movie, const Duration(minutes: 100), const Duration(minutes: 70)),
    );
    expect(film.genres, ['action', 'drama']);
    expect((series.kind, series.length, series.watched), (MediaKind.show, Duration.zero, true));
  });

  test('a further profile on the account has seen only what it watched itself', () async {
    ViewerHistory.select(ViewerHistory.newProfileId('one'));
    final titles = await client.fetchTimedTitles(['films']);
    expect(titles.first.left, const Duration(minutes: 100));
    expect(titles.last.watched, isFalse);
  });

  test('the titles come in the order they were asked for, with their genres', () async {
    final items = await client.fetchTitlesById(['s', 'm']);
    expect([for (final item in items) item.id], ['s', 'm']);
    expect(asked.single.queryParameters['Fields'], contains('Genres'));
  });

  test('a series answers with the episode that comes next', () async {
    final episode = await client.fetchEpisodeToPlay('s');
    expect((episode?.id, episode?.durationMs), ('e3', const Duration(minutes: 24).inMilliseconds));
    expect(asked.single.queryParameters['seriesId'], 's');
  });
}
