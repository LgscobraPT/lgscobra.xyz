import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/watchlist/season_gaps.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  late List<Uri> asked;

  JellyfinClient holding(List<Map<String, Object?>> episodes) => JellyfinClient.forTesting(
    connection: testJellyfinConnection(),
    httpClient: MockClient((request) async {
      asked.add(request.url);
      final query = request.url.queryParameters;
      final page = episodes.skip(int.parse(query['StartIndex']!)).take(int.parse(query['Limit']!)).toList();
      return http.Response(
        jsonEncode({'Items': page, 'TotalRecordCount': 0}),
        200,
        headers: const {'content-type': 'application/json'},
      );
    }),
  );

  Map<String, Object?> episode(String series, int season, int number, {int? end, String? location}) => {
    'Id': '$series-$season-$number-$location',
    'Type': 'Episode',
    'SeriesId': series,
    'ParentIndexNumber': season,
    'IndexNumber': number,
    'IndexNumberEnd': ?end,
    'LocationType': ?location,
  };

  setUp(() {
    resetSharedPreferencesForTest();
    asked = [];
  });

  test('counts the episodes of each season, a file with two of them twice', () async {
    final owned = await holding([
      episode('a', 1, 1, end: 2),
      episode('a', 1, 3),
      episode('a', 2, 1),
      episode('b', 1, 1),
      // Jellyfin lists what it knows to be missing as well.
      episode('b', 2, 1, location: 'Virtual'),
      {'Id': 'stray', 'Type': 'Episode', 'ParentIndexNumber': 1, 'IndexNumber': 1},
    ]).fetchOwnedEpisodes();

    expect(owned.keys, ['a', 'b']);
    expect(OwnedEpisodes.count([(name: 'a', episodes: owned['a']!)]), {1: 3, 2: 1});
    expect(OwnedEpisodes.count([(name: 'b', episodes: owned['b']!)]), {1: 1});
    expect(asked.single.queryParameters['IncludeItemTypes'], 'Episode');
  });

  test('reads a large library to its end', () async {
    final owned = await holding([
      for (var season = 1; season <= 7; season++)
        for (var number = 1; number <= 1000; number++) episode('long', season, number),
    ]).fetchOwnedEpisodes();

    expect(asked, hasLength(2));
    expect(OwnedEpisodes.count([(name: 'long', episodes: owned['long']!)]), {
      for (var season = 1; season <= 7; season++) season: 1000,
    });
  });
}
