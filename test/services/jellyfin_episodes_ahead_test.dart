import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/episodes_ahead.dart';
import 'package:plezy/media/media_part.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

const _minute = 60 * 10000000;

Map<String, dynamic> _episode(
  String series,
  int number, {
  int season = 1,
  bool played = false,
  int position = 0,
  String? watched,
  String? place,
  String? file,
}) => {
  'Id': '$series-$season-$number',
  'Name': 'Chapter $number',
  'Type': 'Episode',
  'SeriesId': series,
  'SeriesName': series,
  'SeasonId': '$series-$season',
  'ParentIndexNumber': season,
  'IndexNumber': number,
  'RunTimeTicks': 50 * _minute,
  'LocationType': ?place,
  'MediaSources': [
    {'Id': '$series-$season-$number', 'Path': file ?? '/media/$series-$season-$number.mkv', 'Size': 1000 * number},
  ],
  'UserData': {'Played': played, 'PlaybackPositionTicks': position * _minute, 'LastPlayedDate': ?watched},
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
        final query = request.url.queryParameters;
        final rows = switch (request.url.path) {
          final path when path.endsWith('/Resume') => [
            _episode('dark', 3, position: 20, watched: '2026-12-30T21:00:00.0000000Z'),
            {
              'Id': 'film',
              'Name': 'Film',
              'Type': 'Movie',
              'UserData': {'PlaybackPositionTicks': 5 * _minute},
            },
          ],
          final path when path.endsWith('/NextUp') => [
            _episode('lost', 8, watched: '2026-12-29T21:00:00.0000000Z'),
            _episode('old', 2, watched: '2026-06-01T21:00:00.0000000Z'),
          ],
          final path when path.endsWith('/Shows/dark/Episodes') => [
            _episode('dark', 3, position: 20),
            _episode('dark', 1, season: 0),
            _episode('dark', 4, played: true),
            _episode('dark', 5, file: '/media/double.mkv'),
            _episode('dark', 6, file: '/media/double.mkv'),
            _episode('dark', 7, place: 'Virtual'),
            _episode('dark', 8),
            _episode('dark', 9),
          ],
          final path when path.endsWith('/Shows/lost/Episodes') => [_episode('lost', 8)],
          _ when query['Ids'] != null => [
            _episode('dark', 3, played: true),
            _episode('dark', 4, played: true, position: 10),
            _episode('dark', 5),
          ],
          _ => <Map<String, dynamic>>[],
        };
        return http.Response(jsonEncode({'Items': rows}), 200, headers: const {'content-type': 'application/json'});
      }),
    );
    addTearDown(client.close);
  });

  tearDown(ViewerHistory.debugReset);

  Future<List<SeriesAhead>> ahead({int mostSeries = 8}) =>
      client.fetchEpisodesAhead(perSeries: 3, mostSeries: mostSeries, since: DateTime.utc(2026, 11));

  test('each series under way comes with what is in front of it', () async {
    final series = await ahead();
    expect(
      {for (final one in series) one.title: one.episodes.map((episode) => episode.id)},
      {
        // No special, nothing seen, one file only once, and nothing that is missing.
        'dark': ['dark-1-3', 'dark-1-5', 'dark-1-8'],
        'lost': ['lost-1-8'],
      },
    );
    expect(series.first.episodes.first.bytesToTakeAlong, 3000);
    final request = asked.firstWhere((url) => url.path.endsWith('/Shows/dark/Episodes'));
    expect(request.queryParameters['StartItemId'], 'dark-1-3');
  });

  test('asks for no more series than wanted', () async {
    expect((await ahead(mostSeries: 1)).map((one) => one.id), ['dark']);
    expect(asked.where((url) => url.path.endsWith('/Episodes')), hasLength(1));
  });

  test('only what was watched to its end is finished', () async {
    expect(await client.fetchFinished(['dark-1-3', 'dark-1-4', 'dark-1-5', 'gone']), {'dark-1-3'});
  });

  test('takes the smallest version that still looks good', () {
    final item = testMediaItem(
      durationMs: 60 * 1000,
      mediaVersions: [
        for (final (height, size) in [(2160, 9000), (1080, 4000), (480, 500)])
          MediaVersion(
            id: '$height',
            height: height,
            parts: [MediaPart(id: '$height', sizeBytes: size)],
          ),
      ],
    );
    expect(item.lightestVersion, 1);
    expect(item.bytesToTakeAlong, 4000);
    final unknown = testMediaItem(
      durationMs: 60 * 1000,
      mediaVersions: [MediaVersion(id: 'a', bitrate: 8000)],
    );
    expect(unknown.bytesToTakeAlong, 60 * 1000 * 1000);
  });
}
