import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/profiles/avatar_gallery.dart';

Map<String, Object?> _character(int id, String name, {String? picture}) => {
  'id': id,
  'name': {'full': name},
  'image': {'large': picture ?? '${AvatarGallery.charactersFrom}large/b$id.png'},
};

Map<String, Object?> _anime(int id, String title, List<Map<String, Object?>> characters, {int year = 2014}) => {
  'id': id,
  'idMal': id,
  'format': 'TV',
  'popularity': 500000,
  'synonyms': <String>[],
  'startDate': {'year': year},
  'title': {'english': title, 'romaji': title, 'native': null},
  'characters': {'nodes': characters},
};

void main() {
  const actor = AvatarChoice(name: 'Bryan Cranston', value: 'https://media.example/bryan');
  const voice = AvatarChoice(name: 'Ayumu Murase', value: 'https://media.example/ayumu');
  const scene = AvatarChoice(name: 'Breaking Bad', value: 'https://media.example/scene');
  const library = [
    AvatarTitle(name: 'Breaking Bad', year: 2008, scene: scene, actors: [actor]),
    AvatarTitle(name: 'Haikyu!!', year: 2014, drawn: true, actors: [voice]),
    AvatarTitle(name: 'Arcane', year: 2021, drawn: true),
  ];
  final haikyu = _anime(20464, 'HAIKYU!!', [
    _character(1, 'Shouyou Hinata'),
    _character(2, 'Tobio Kageyama'),
    _character(3, 'Nobody', picture: '${AvatarGallery.charactersFrom}large/default.jpg'),
    _character(4, 'Someone', picture: 'https://elsewhere.example/b4.png'),
    _character(5, 'Narrator'),
  ]);

  late List<Map<String, dynamic>> asked;
  setUp(() => asked = []);

  /// AniList with [haikyu], [known] and nothing else.
  http.Client aniList({List<Map<String, Object?>> known = const []}) => MockClient((request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    asked.add(body);
    final variables = body['variables'] as Map<String, dynamic>;
    final data = variables.containsKey('ids')
        ? {
            'known': {
              'media': [
                for (final anime in known)
                  if ((variables['ids'] as List).contains(anime['id'])) anime,
              ],
            },
          }
        : {
            for (final MapEntry(:key, :value) in variables.entries)
              'a${key.substring(1)}': {
                'media': [
                  if (value == 'Haikyu!!') haikyu,
                  if (value == 'Arcane') _anime(7, 'Arcana Famiglia', [_character(70, 'Felicita')]),
                ],
              },
          };
    return http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  });

  test('anime shows its characters, never the voices behind them', () async {
    final gallery = AvatarGallery(titles: () async => library, client: aniList());
    await gallery.load();

    expect(gallery.actors, [actor]);
    expect(gallery.scenes, [scene]);
    final shelf = gallery.characters.single;
    expect(shelf.title, 'Haikyu!!');
    expect(shelf.choices.map((choice) => choice.name), ['Shouyou Hinata', 'Tobio Kageyama']);
    expect(asked.first['variables'], {'n0': 'Haikyu!!', 'n1': 'Arcane'});
  });

  test('well known anime follow, and none comes twice', () async {
    final gallery = AvatarGallery(
      titles: () async => library,
      client: aniList(
        known: [
          _anime(21, 'ONE PIECE', [_character(40, 'Luffy Monkey'), _character(62, 'Zoro Roronoa')]),
          haikyu,
        ],
      ),
    );
    await gallery.load();
    while (gallery.hasMoreCharacters) {
      await gallery.loadMoreCharacters();
    }
    expect(gallery.characters.map((shelf) => shelf.title), ['Haikyu!!', 'ONE PIECE']);
  });

  test('without the library there are still the well known ones', () async {
    final gallery = AvatarGallery(
      titles: () async => throw StateError('away'),
      client: aniList(
        known: [
          _anime(21, 'ONE PIECE', [_character(40, 'Luffy Monkey'), _character(62, 'Zoro Roronoa')]),
        ],
      ),
    );
    await gallery.load();
    expect(gallery.libraryRead, isTrue);
    expect(gallery.scenes, isEmpty);
    expect(gallery.characters.single.title, 'ONE PIECE');
  });

  test('when AniList is away it is not asked again', () async {
    var requests = 0;
    final gallery = AvatarGallery(
      titles: () async => library,
      client: MockClient((_) async {
        requests++;
        return http.Response('', 503);
      }),
    );
    await gallery.load();
    await gallery.loadMoreCharacters();
    expect(requests, 1);
    expect(gallery.characters, isEmpty);
    expect(gallery.hasMoreCharacters, isFalse);
    expect(gallery.scenes, [scene]);
  });
}
