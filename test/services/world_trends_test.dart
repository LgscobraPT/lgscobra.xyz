import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/world_trends.dart';

import '../test_helpers/prefs.dart';

void main() {
  setUp(() {
    resetSharedPreferencesForTest();
    WorldTrends.debugReset();
  });

  test('tells a film, a series and anything else apart', () {
    final trends = WorldTrends.of({
      'Main_Page': 9000000,
      'Special:Search': 800000,
      'Dune_(novel)': 50000,
      'Dune_(2021_film)': 7000,
      'Dune_(1984_film)': 300,
      'Fallout_(American_TV_series)': 6000,
      'Fallout_season_2': 1500,
      'List_of_One_Piece_episodes': 4000,
      'The_Batman': 2000,
      'Heat': 8000,
    });
    int movie(String name, [int? year]) => trends.readsOf(names: [name], kind: MediaKind.movie, year: year);
    int show(String name) => trends.readsOf(names: [name], kind: MediaKind.show);

    expect(movie('Dune', 2021), 7000);
    expect(movie('Dune', 1984), 300);
    expect(movie('Fallout'), 0);
    expect(show('Fallout'), 7500);
    expect(show('One Piece'), 4000);
    expect(movie('The Batman', 2022), 2000);
    expect(movie('Heat', 1995), 2000, reason: 'one plain word may be about anything');
    expect(movie('Main Page'), 0);
    expect(movie('Something nobody reads about'), 0);
    expect(trends.readsOf(names: ['Os Homens Bons', 'The Batman'], kind: MediaKind.movie), 2000);
  });

  http.Response day(List<(String, int)> articles) => http.Response(
    jsonEncode({
      'items': [
        {
          'articles': [
            for (final (name, views) in articles) {'article': name, 'views': views},
          ],
        },
      ],
    }),
    200,
  );

  test('adds up the last days, sends nothing about the library, and keeps the answer', () async {
    final asked = <http.Request>[];
    final client = MockClient((request) async {
      asked.add(request);
      if (request.url.path.endsWith('/2026/12/27')) return http.Response('not there yet', 404);
      return day([('The_Batman', 1000)]);
    });
    final now = DateTime.utc(2026, 12, 28, 6);
    final trends = await WorldTrends.current(client: client, now: now);

    expect(trends.readsOf(names: ['The Batman'], kind: MediaKind.movie), 2000);
    expect(
      [for (final request in asked) request.url.pathSegments.skip(7).join('-')],
      ['2026-12-27', '2026-12-26', '2026-12-25'],
    );
    expect(asked.first.headers['User-Agent'], 'lgscobra.xyz media player');

    WorldTrends.debugReset();
    await WorldTrends.current(client: client, now: now.add(const Duration(hours: 5)));
    expect(asked, hasLength(3), reason: 'still recent on this device');
    await WorldTrends.current(client: client, now: now.add(const Duration(hours: 13)));
    expect(asked, hasLength(6));
  });

  test('no connection means no trends, not an error', () async {
    final trends = await WorldTrends.current(client: MockClient((_) async => throw http.ClientException('offline')));
    expect(trends.readsOf(names: ['The Batman'], kind: MediaKind.movie), 0);
  });
}
