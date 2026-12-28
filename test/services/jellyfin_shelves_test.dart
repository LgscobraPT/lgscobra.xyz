import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/world_trends.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  const names = ['Alpha Dog', 'Blue Moon', 'City Lights', 'Dark Waters', 'Early Man', 'Free Fire', 'Good Time'];
  late List<Uri> asked;
  late JellyfinClient client;

  Map<String, dynamic> film(int i) => {
    'Id': 'm$i',
    'Name': names[i],
    'Type': 'Movie',
    'ProductionYear': 2026 - i,
    'GenreItems': [
      {'Id': i.isEven ? 'even' : 'odd', 'Name': i.isEven ? 'Comedy' : 'Drama'},
    ],
  };

  setUp(() async {
    resetSharedPreferencesForTest();
    WorldTrends.debugReset();
    asked = [];
    client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient((request) async {
        asked.add(request.url);
        final query = request.url.queryParameters;
        final ids = query['Ids']?.split(',');
        final rows = [
          for (var i = 0; i < names.length; i++)
            if (ids == null || ids.contains('m$i')) film(i),
        ];
        return http.Response(
          jsonEncode({'Items': rows, 'TotalRecordCount': rows.length}),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );
  });

  Future<void> theWorldReads(List<int> films) async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    await prefs.setString(
      'world_trends',
      jsonEncode({
        'at': DateTime.now().millisecondsSinceEpoch,
        'reads': {for (final (i, film) in films.indexed) names[film].replaceAll(' ', '_'): 1000 - i},
      }),
    );
  }

  test('the popular row leads, in the order the world reads, then a row for each genre', () async {
    await theWorldReads([5, 0, 3, 6, 1]);
    final shelves = await client.fetchShelves(['lib']);

    expect([for (final hub in shelves) hub.title], [t.cinema.popularNow, 'Comedy']);
    expect(shelves.first.id, 'library.lib.popular');
    expect(shelves.first.isPopularHub, isTrue);
    expect(
      [for (final item in shelves.first.items) item.title],
      [
        for (final i in [5, 0, 3, 6, 1]) names[i],
      ],
    );
    expect(shelves.last.id, 'library.lib.genre-even');

    // Everything the rows show comes in one request, and the choice is kept.
    expect(asked, hasLength(2));
    await client.fetchShelves(['lib']);
    expect(asked.where((url) => url.queryParameters.containsKey('ParentId')), hasLength(1));
  });

  test('without enough of them the row does not claim the world', () async {
    await theWorldReads([5]);
    final shelves = await client.fetchShelves(['lib']);
    expect(shelves.first.title, t.cinema.highlights);
    expect(shelves.first.items.first.title, names[5]);
    expect(shelves.first.items, hasLength(names.length));
  });

  test('a genre row goes on where it stopped', () async {
    await client.fetchMoreHubItemsPage('library.lib.genre-even', start: 20, size: 20);
    final query = asked.single.queryParameters;
    expect(query['GenreIds'], 'even');
    expect(query['ParentId'], 'lib');
    expect(query['StartIndex'], '20');
  });
}
