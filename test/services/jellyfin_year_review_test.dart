import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/year_review.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

const _hourTicks = 36000000000;

Map<String, dynamic> _film(int i, {bool played = true, int position = 0}) => {
  'Id': 'f$i',
  'Name': 'Film $i',
  'Type': 'Movie',
  'ProductionYear': 1990,
  'RunTimeTicks': 2 * _hourTicks,
  'Genres': ['Drama'],
  'UserData': {
    'Played': played,
    'PlayCount': 2,
    'IsFavorite': i == 7,
    'PlaybackPositionTicks': position,
    // Days apart, so none look marked together.
    'LastPlayedDate': DateTime.utc(2026, 1, 1, 12).add(Duration(hours: 5 * i)).toIso8601String(),
  },
};

final _episode = {
  'Id': 'e1',
  'Name': 'Chapter 1',
  'Type': 'Episode',
  'SeriesId': 'show',
  'SeriesName': 'Show',
  'ParentIndexNumber': 1,
  'IndexNumber': 1,
  'RunTimeTicks': _hourTicks,
  'UserData': {'Played': true, 'PlayCount': 1, 'LastPlayedDate': '2025-06-01T20:00:00.0000000Z'},
};

void main() {
  late List<Uri> requests;
  late JellyfinClient client;

  setUp(() async {
    resetSharedPreferencesForTest();
    ViewerHistory.debugReset();
    ViewerHistory.attach(await BaseSharedPreferencesService.sharedCache());
    requests = [];
    final library = [for (var i = 0; i < 620; i++) _film(i), _episode];
    client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        final query = request.url.queryParameters;
        Object answer = {'Items': <Object>[]};
        if (request.url.path.startsWith('/DisplayPreferences/')) {
          answer = {'CustomPrefs': <String, String>{}};
        } else if (query['IncludeItemTypes'] == 'Series') {
          answer = {
            'Items': [
              {
                'Id': 'show',
                'Name': 'Show',
                'Type': 'Series',
                'Genres': ['Comedy'],
              },
            ],
          };
        } else if (query['Ids'] case final ids?) {
          final wanted = ids.split(',').toSet();
          answer = {'Items': library.where((row) => wanted.contains(row['Id'])).toList()};
        } else if (query['Filters'] == 'IsPlayed') {
          answer = {'Items': library.skip(int.parse(query['StartIndex']!)).take(int.parse(query['Limit']!)).toList()};
        } else if (query['Filters'] == 'IsResumable') {
          answer = {
            'Items': [_film(900, played: false, position: _hourTicks)],
          };
        }
        return http.Response(jsonEncode(answer), 200, headers: const {'content-type': 'application/json'});
      }),
    );
    addTearDown(client.close);
  });
  tearDown(ViewerHistory.debugReset);

  test("the account's own profile gets everything the server remembers", () async {
    final diary = await client.fetchWatchDiary();
    final all = YearReview.of(diary);
    expect(all.films, 620);
    expect(all.episodes, 1);
    expect(all.watched, const Duration(hours: 620 * 2 + 1 + 1));
    expect(all.topFilms.first.name, 'Film 7');
    expect([for (final genre in all.genres) genre.name], ['Drama', 'Comedy']);
    expect(diary.years, [2026, 2025]);
    expect(YearReview.of(diary, year: 2025).topSeries.single.name, 'Show');
  });

  test('a further profile gets only what it watched itself', () async {
    ViewerHistory.select('viewer-a');
    final history = ViewerHistory.active!;
    const length = Duration(hours: 2);
    history.report('f3', position: length * 0.5, duration: length);
    history.report('f3', position: length * 0.95, duration: length);
    history.report('f4', position: length * 0.25, duration: length);

    final review = YearReview.of(await client.fetchWatchDiary());
    expect(review.films, 1);
    expect(review.episodes, 0);
    expect(review.watched, length * 1.25);
    expect(requests.where((uri) => uri.queryParameters.containsKey('Filters')), isEmpty);
  });
}
