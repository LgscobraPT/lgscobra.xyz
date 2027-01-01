import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  test('asks each library for a few films and series that have a backdrop, never for episodes', () async {
    final asked = <Uri>[];
    final client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient((request) async {
        asked.add(request.url);
        final library = request.url.queryParameters['ParentId'];
        return http.Response(
          jsonEncode({
            'Items': [
              {
                'Id': '$library-1',
                'Name': 'One',
                'Type': library == 'films' ? 'Movie' : 'Series',
                'ProductionYear': 2021,
                'Genres': ['Drama'],
                'BackdropImageTags': ['x', 'y'],
              },
            ],
          }),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final titles = await client.fetchRandomTitles(['films', 'series'], limit: 24);

    expect([for (final url in asked) url.queryParameters['ParentId']], ['films', 'series']);
    for (final url in asked) {
      expect(url.queryParameters, containsPair('SortBy', 'Random'));
      expect(url.queryParameters, containsPair('ImageTypes', 'Backdrop'));
      expect(url.queryParameters, containsPair('IncludeItemTypes', 'Movie,Series'));
      expect(url.queryParameters, containsPair('Limit', '24'));
    }
    expect([for (final library in titles) library.single.id], ['films-1', 'series-1']);
    expect(titles.first.single.heroBackdropPaths, hasLength(2));
    expect(titles.first.single.genres, ['Drama']);
  });
}
