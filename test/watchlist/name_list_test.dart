import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/watchlist/list_sites.dart';
import 'package:plezy/watchlist/name_list.dart';

Uint8List _bytes(String text) => utf8.encode(text);

Map<String, Object?> _anime(int id, String english, {String format = 'TV', int popularity = 1, List<String>? also}) => {
  'id': id,
  'idMal': id,
  'format': format,
  'popularity': popularity,
  'synonyms': also ?? const <String>[],
  'title': {'english': english, 'romaji': null, 'native': null},
};

CatalogItem _item(String title, {MediaKind kind = MediaKind.show, String language = 'ja'}) => CatalogItem(
  source: CatalogSourceId.seerr,
  kind: kind,
  title: title,
  languages: [language],
  ids: const CatalogItemIds(tmdb: 7),
);

void main() {
  group('a text file', () {
    test('is one name on each line, without what people put in front', () {
      expect(
        readNameList(
          _bytes('\u{feff}Naruto\r\n\r\n- One Piece\r\n2. Bleach\r\n[x] Monster\r\n86\r\n  naruto  \r\n---\r\n'),
        ),
        ['Naruto', 'One Piece', 'Bleach', 'Monster', '86'],
      );
      expect(readNameList(_bytes('Re:Zero, Starting Life\nKaguya-sama: Love is War')), [
        'Re:Zero, Starting Life',
        'Kaguya-sama: Love is War',
      ]);
    });

    test('is read whichever way Notepad saved it', () {
      final utf16 = BytesBuilder()..add([0xff, 0xfe]);
      for (final unit in 'Pokémon\r\nDororo'.codeUnits) {
        utf16.add([unit & 0xff, unit >> 8]);
      }
      expect(readNameList(utf16.toBytes()), ['Pokémon', 'Dororo']);
      expect(readNameList(latin1.encode('Pokémon\r\nDororo')), ['Pokémon', 'Dororo']);
    });

    test('is not mistaken for an exported list or another kind of file', () {
      for (final bytes in [
        _bytes('Title,Year\nNaruto,2002\n'),
        _bytes('<myanimelist></myanimelist>'),
        _bytes('[{"type":"movie"}]'),
        Uint8List.fromList([0x50, 0x4b, 3, 4, 0, 0]),
      ]) {
        expect(readNameList(bytes), isNull, reason: '$bytes');
      }
    });
  });

  group('names', () {
    late List<int> asked;
    MockClient aniList(Map<String, List<Map<String, Object?>>> answers) => MockClient((request) async {
      final names = (jsonDecode(request.body)['variables'] as Map).cast<String, String>();
      asked.add(names.length);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'data': {
              for (final MapEntry(:key, :value) in names.entries) key: {'media': answers[value] ?? const <Object>[]},
            },
          }),
        ),
        200,
      );
    });

    setUp(() => asked = []);

    test('mean the anime called that, or the best known one that starts so', () async {
      final found = await NameFinder(
        client: aniList({
          'aot': [
            _anime(1, 'Another'),
            _anime(2, 'Attack on Titan', also: ['AoT']),
          ],
          'demon slayer': [
            _anime(3, 'Onigiri', also: ['Demon Slayer']),
            _anime(4, 'Demon Slayer: Mugen Train', format: 'MOVIE', popularity: 5),
            _anime(5, 'Demon Slayer: Kimetsu no Yaiba', popularity: 9),
          ],
          '86': [_anime(10, '1986', popularity: 99), _anime(11, '86 EIGHTY-SIX')],
          'qwerty': [_anime(6, 'Something else')],
        }),
      ).find(['aot', 'demon slayer', '86', 'qwerty']);
      expect(found.titles.map((item) => item.title.ids.mal), [2, 5, 11]);
      expect(found.unknown, ['qwerty']);
      expect(asked, [4]);
    });

    test('are looked up on the request page first, which leaves less for AniList', () async {
      final found = await NameFinder(
        search: (name) async => switch (name) {
          'Frieren' => [_item('Frieren', kind: MediaKind.movie), _item('Frieren')],
          'Dark' => [_item('Dark', language: 'de')],
          _ => throw StateError('offline'),
        },
        client: aniList({
          'Dark': [_anime(8, 'Dark Gathering', popularity: 50)],
          'Monster': [_anime(9, 'Monster')],
        }),
      ).find(['Frieren', 'Dark', 'Monster']);
      expect(found.titles.map((item) => item.title.title), ['Frieren', 'Dark', 'Monster']);
      expect(found.titles.map((item) => item.title.anime), [true, false, true]);
      expect(found.titles.first.title.kind, MediaKind.show);
      expect(asked, [2]);
    });

    test('wait when AniList asks for it, and keep what was found when it fails', () async {
      final waits = <Duration>[];
      var calls = 0;
      final names = [for (var i = 0; i < 12; i++) 'Name $i'];
      final answers = aniList({
        for (final (index, name) in names.indexed) name: [_anime(index + 1, name)],
      });
      final found = await NameFinder(
        client: MockClient((request) async {
          calls++;
          if (calls == 1) return http.Response('', 429, headers: {'retry-after': '7'});
          if (calls == 3) return http.Response('', 500);
          return http.Response.fromStream(await answers.send(http.Request('POST', request.url)..body = request.body));
        }),
        wait: (time) async => waits.add(time),
      ).find(names);
      expect(waits, [const Duration(seconds: 7)]);
      expect(found.titles, hasLength(10));
      expect(found.unknown, ['Name 10', 'Name 11']);
    });

    test('fail together when nobody answers', () async {
      await expectLater(
        NameFinder(client: MockClient((_) async => http.Response('', 503))).find(['Naruto']),
        throwsA(isA<ListSiteException>()),
      );
    });
  });
}
