import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

const _minute = 60 * 10000000;

Map<String, dynamic> _episode(int number, {bool played = false, int position = 0, String? place}) => {
  'Id': 'e$number',
  'Name': 'Chapter $number',
  'Type': 'Episode',
  'SeriesId': 'show',
  'ParentIndexNumber': 1,
  'IndexNumber': number,
  'RunTimeTicks': 50 * _minute,
  'LocationType': ?place,
  'UserData': {
    'Played': played,
    'PlaybackPositionTicks': position * _minute,
    if (played) 'LastPlayedDate': '2026-12-${10 + number}T21:00:00.0000000Z',
  },
};

void main() {
  late List<Uri> asked;
  late JellyfinClient client;

  setUp(() {
    resetSharedPreferencesForTest();
    ViewerHistory.debugReset();
    asked = [];
    client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient((request) async {
        asked.add(request.url);
        final rows = switch ((request.url.path, request.url.queryParameters)) {
          (final path, _) when path.endsWith('/Shows/show/Episodes') => [
            _episode(1, played: true),
            _episode(2, position: 20),
            _episode(3),
            _episode(4, place: 'Virtual'),
          ],
          (_, {'Ids': 'show'}) => [
            {'Id': 'show', 'Name': 'Show', 'Type': 'Series', 'Status': 'Continuing'},
          ],
          (_, {'Filters': 'IsPlayed'}) => [
            _episode(2, played: true),
            _episode(1, played: true),
            {..._episode(3, played: true), 'SeriesId': 'other'},
          ],
          _ => <Map<String, dynamic>>[],
        };
        return http.Response(jsonEncode({'Items': rows}), 200, headers: const {'content-type': 'application/json'});
      }),
    );
    addTearDown(client.close);
  });

  tearDown(ViewerHistory.debugReset);

  test('a series comes with every episode there is to watch, and whether more are coming', () async {
    final progress = await client.fetchSeriesProgress('show');
    expect([for (final episode in progress.episodes) episode.id], ['e1', 'e2', 'e3']);
    expect([for (final episode in progress.episodes) episode.played], [true, false, false]);
    expect(progress.episodes[1].position, const Duration(minutes: 20));
    expect(progress.episodes.first.length, const Duration(minutes: 50));
    expect(progress.watchedAt, [DateTime.utc(2026, 12, 11, 21).toLocal()]);
    expect(progress.isAiring, isTrue);
  });

  test('the pace at which other series are watched takes one request', () async {
    final times = await client.fetchEpisodeTimes();
    expect(times.map((series, watched) => MapEntry(series, watched.length)), {'show': 2, 'other': 1});
    expect(asked, hasLength(1));
  });

  test('a further profile on the account stands where it left off itself', () async {
    ViewerHistory.select(ViewerHistory.newProfileId('one'));
    const length = Duration(minutes: 50);
    ViewerHistory.active!.report('e3', position: length * 0.5, duration: length);

    final progress = await client.fetchSeriesProgress('show');
    expect(progress.episodes.any((episode) => episode.played), isFalse);
    expect([for (final episode in progress.episodes) episode.position], [Duration.zero, Duration.zero, length * 0.5]);

    asked.clear();
    expect(await client.fetchEpisodeTimes(), isEmpty);
    expect(asked.where((url) => url.queryParameters['Filters'] == 'IsPlayed'), isEmpty);
  });
}
