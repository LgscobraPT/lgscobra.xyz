import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/profiles/avatar_gallery.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';

Map<String, Object?> _actor(String id, String name, String role, {bool pictured = true}) => {
  'Id': id,
  'Name': name,
  'Role': role,
  'Type': 'Actor',
  if (pictured) 'PrimaryImageTag': 'p$id',
};

void main() {
  test('titles come with a scene, and with actors the first of whom have a picture', () async {
    final asked = <Map<String, String>>[];
    final connection = testJellyfinConnection();
    final client = JellyfinClient.forTesting(
      connection: connection,
      httpClient: MockClient((request) async {
        final query = request.url.queryParameters;
        asked.add(query);
        final breakingBad = {
          'Id': 'bb',
          'Name': 'Breaking Bad',
          'ProductionYear': 2008,
          'Genres': ['Drama'],
          'BackdropImageTags': ['b1', 'b2'],
          'People': [
            {'Id': 'd', 'Name': 'Vince Gilligan', 'Type': 'Director', 'PrimaryImageTag': 'x'},
            _actor('1', 'Bryan Cranston', 'Walter White'),
            _actor('2', 'Aaron Paul', 'Jesse Pinkman', pictured: false),
            _actor('3', 'Anna Gunn', 'Skyler White'),
          ],
        };
        final arcane = {
          'Id': 'ar',
          'Name': 'Arcane',
          // No genre says so, the cast does.
          'Genres': ['Fantasy'],
          'BackdropImageTags': <String>[],
          'People': [_actor('4', 'Hailee Steinfeld', 'Vi (voice)')],
        };
        final haikyu = {
          'Id': 'hq',
          'Name': 'Haikyu!!',
          'Genres': ['Animation'],
        };
        return http.Response(
          jsonEncode({
            'Items': query.containsKey('Genres') ? [arcane, haikyu] : [breakingBad, arcane],
          }),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );

    final titles = await client.fetchAvatarTitles();

    expect(titles.map((title) => (title.name, title.drawn)), [
      ('Breaking Bad', false),
      ('Arcane', true),
      ('Haikyu!!', true),
    ]);
    final AvatarTitle(:scene, :actors, :year) = titles.first;
    expect(year, 2008);
    expect(actors.map((actor) => actor.name), ['Bryan Cranston', 'Anna Gunn']);
    expect(scene!.value, startsWith('${connection.baseUrl}/Items/bb/Images/Backdrop/0?maxHeight=720&'));
    expect(scene.preview, contains('maxHeight=420'));
    expect(titles[1].scene, isNull);
    expect(asked.where((query) => query['Genres'] == null).single['Fields'], contains('People'));
  });
}
