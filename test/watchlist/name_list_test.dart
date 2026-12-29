import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/watchlist/list_sites.dart';
import 'package:plezy/watchlist/name_list.dart';
import 'package:plezy/watchlist/name_match.dart';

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

    test('may be counted, have headings or several names on a line', () {
      expect(readNameList(_bytes('1 Naruto\n2 86\n3 91 Days\n4 Bleach')), ['Naruto', '86', '91 Days', 'Bleach']);
      expect(readNameList(_bytes('86\n91 Days\n5 Centimeters per Second')), [
        '86',
        '91 Days',
        '5 Centimeters per Second',
      ]);
      expect(readNameList(_bytes('To watch:\nNaruto, Bleach; Monster, Dororo\n#1 Akira\n2.Nana')), [
        'Naruto',
        'Bleach',
        'Monster',
        'Dororo',
        'Akira',
        'Nana',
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

  group('a name', () {
    test('is read without what was noted behind it', () {
      for (final (written, name) in [
        ('Naruto 10/10', 'Naruto'),
        ('Mushishi - 9.5', 'Mushishi'),
        ('Vinland Saga S2', 'Vinland Saga'),
        ('Attack on Titan season 4', 'Attack on Titan'),
        ('Dr. Stone 3rd season', 'Dr. Stone'),
        ('Bleach ep 12', 'Bleach'),
        ('Bleach (366 eps)', 'Bleach'),
        ('One Piece 1100/1155', 'One Piece'),
        ('Black Lagoon (watched) ⭐⭐', 'Black Lagoon'),
        ('86', '86'),
        ('Mob Psycho 100', 'Mob Psycho 100'),
        ('Kaiju No. 8', 'Kaiju No. 8'),
        ('[Oshi no Ko]', '[Oshi no Ko]'),
      ]) {
        expect(WrittenName(written).text, name, reason: written);
      }
      expect(WrittenName('Fruits Basket 2019').year, 2019);
      expect(WrittenName('Hunter x Hunter (2011)').year, 2011);
    });

    KnownAnime anime(String title, {int popularity = 100000, List<String> also = const [], int? year}) =>
        KnownAnime.fromAniList({
          ..._anime(title.length, title, popularity: popularity, also: also),
          'startDate': {'year': year},
        })!;
    String? meant(String name, List<KnownAnime> among) => bestAnime(WrittenName(name), among)?.entry.title;

    test('may be mistyped, short or a part', () {
      final titan = anime('Attack on Titan', also: ['AoT']);
      final all = [titan, anime('Dragon Ball Z'), anime('Pokémon'), anime('The Rising of the Shield Hero')];
      expect(meant('atack on titan', all), 'Attack on Titan');
      expect(meant('AOT', all), 'Attack on Titan');
      expect(meant('dbz', all), 'Dragon Ball Z');
      expect(meant('pokemon', all), 'Pokémon');
      expect(meant('shield hero', all), 'The Rising of the Shield Hero');
      expect(bestAnime(WrittenName('shield hero'), all)!.guessed, isTrue);
      expect(bestAnime(WrittenName('atack on titan'), all)!.guessed, isFalse);
      expect(meant('breaking bad', all), isNull);
      expect(meant('hero', [anime('An Unknown Hero', popularity: 300)]), isNull);
    });

    test('means the title over a better known one that starts so, and the year decides', () {
      expect(
        meant('Devilman', [anime('Devilman Crybaby', popularity: 500000), anime('Devilman', popularity: 3000)]),
        'Devilman',
      );
      expect(
        meant('Demon Slayer', [
          anime('Onigiri', popularity: 9000, also: ['Demon Slayer']),
          anime('Demon Slayer: Kimetsu no Yaiba', popularity: 1000000),
        ]),
        'Demon Slayer: Kimetsu no Yaiba',
      );
      final baskets = [
        anime('Fruits Basket', popularity: 90000, year: 2001),
        anime('Fruits Basket (2019)', year: 2019),
      ];
      expect(meant('fruits basket', baskets), 'Fruits Basket (2019)');
      expect(meant('fruits basket 2001', baskets), 'Fruits Basket');
    });
  });

  group('names', () {
    late List<String> asked;
    late int details;
    late List<int> searched;

    setUp(() {
      asked = [];
      details = 0;
      searched = [];
    });

    /// MyAnimeList suggesting [suggestions], and AniList knowing [anime] and
    /// finding [searches].
    MockClient sites({
      Map<String, List<int>> suggestions = const {},
      List<Map<String, Object?>> anime = const [],
      Map<String, List<Map<String, Object?>>> searches = const {},
      http.Response? Function(http.Request request)? instead,
    }) => MockClient((request) async {
      if (instead?.call(request) case final response?) return response;
      http.Response json(Object? body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      if (request.url.host == 'myanimelist.net') {
        final name = request.url.queryParameters['keyword']!;
        asked.add(name);
        return json({
          'categories': [
            {
              'type': 'anime',
              'items': [
                for (final id in suggestions[name] ?? const <int>[])
                  {
                    'id': id,
                    'name': 'Romaji $id',
                    'es_score': 80,
                    'payload': {'media_type': 'TV', 'start_year': 2000},
                  },
              ],
            },
          ],
        });
      }
      final variables = jsonDecode(request.body)['variables'] as Map<String, dynamic>;
      if (variables['ids'] case final List<dynamic> ids) {
        details++;
        return json({
          'data': {
            'Page': {
              'media': [
                for (final item in anime)
                  if (ids.contains(item['idMal'])) item,
              ],
            },
          },
        });
      }
      searched.add(variables.length);
      return json({
        'data': {
          for (final MapEntry(:key, :value) in variables.entries) key: {'media': searches[value] ?? const <Object>[]},
        },
      });
    });

    test('of a long list are all found, with few questions to AniList', () async {
      final names = [for (var i = 1; i <= 120; i++) 'Anime number$i'];
      final steps = <int>[];
      final found = await NameFinder(
        client: sites(
          suggestions: {
            for (final (index, name) in names.indexed) name: [index + 1],
          },
          anime: [for (final (index, name) in names.indexed) _anime(index + 1, name, popularity: 5000)],
        ),
        onProgress: steps.add,
      ).find(names);
      expect(found.titles, hasLength(120));
      expect(found.unknown, isEmpty);
      expect(details, 3);
      expect(searched, isEmpty);
      expect(steps, [40, 80, 120, 120]);
    });

    test('are searched on AniList when MyAnimeList has nothing that fits, and none is invented', () async {
      final found = await NameFinder(
        client: sites(
          suggestions: {
            'The Matrix': [1],
          },
          anime: [_anime(1, 'Armitage: Dual Matrix', popularity: 900)],
          searches: {
            'Monster X': [_anime(9, 'Monster X')],
          },
        ),
      ).find(['The Matrix', 'Monster X']);
      expect(found.titles.map((item) => item.title.ids.mal), [9]);
      expect(found.unknown, ['The Matrix']);
      expect(searched, [2]);
    });

    test('that are no anime come from the request page', () async {
      final found = await NameFinder(
        search: (name) async => switch (name) {
          'Dark' => [_item('Dark', language: 'de')],
          'Breaking Bad' => [_item('Breaking Bad', language: 'en')],
          'Frieren' => [_item('Frieren', kind: MediaKind.movie), _item('Frieren')],
          'Demon' => [_item('Demon Slayer'), _item('Demon', language: 'en')],
          _ => throw StateError('offline'),
        },
        client: sites(
          suggestions: {
            'Dark': [8],
            'Demon': [5],
          },
          anime: [_anime(8, 'Dark Gathering', popularity: 1500), _anime(5, 'Demon Slayer', popularity: 1500)],
        ),
      ).find(['Dark', 'Breaking Bad', 'Frieren', 'Demon', 'Nothing']);
      expect(found.titles.map((item) => item.title.title), ['Dark', 'Breaking Bad', 'Frieren', 'Demon Slayer']);
      expect(found.titles.map((item) => item.title.anime), [false, false, true, true]);
      expect(found.titles[2].title.kind, MediaKind.show);
      expect(found.unknown, ['Nothing']);
    });

    test('may stand together on a line, miss their spaces or have a remark', () async {
      final found = await NameFinder(
        client: sites(
          suggestions: {
            'Naruto': [1],
            'Bleach': [2],
            'chainsaw man': [3],
          },
          anime: [_anime(1, 'Naruto'), _anime(2, 'Bleach'), _anime(3, 'Chainsaw Man')],
        ),
      ).find(['Naruto, Bleach', 'chainsawman', 'Bleach - so good', 'Who, Knows']);
      expect(found.titles.map((item) => item.title.ids.mal), [1, 2, 3]);
      expect(found.unknown, ['Who, Knows']);
    });

    test('are found while one of the sites is down', () async {
      final names = [for (var i = 1; i <= 25; i++) 'Anime number$i'];
      final anime = [for (final (index, name) in names.indexed) _anime(index + 1, name)];
      final withoutMyAnimeList = await NameFinder(
        client: sites(
          searches: {
            for (final (index, name) in names.indexed) name: [anime[index]],
          },
          instead: (request) => request.url.host == 'myanimelist.net' ? http.Response('', 503) : null,
        ),
      ).find(names);
      expect(withoutMyAnimeList.titles, hasLength(25));

      final withoutAniList = await NameFinder(
        client: sites(
          suggestions: {
            for (final (index, name) in names.indexed) name: [index + 1],
          },
          instead: (request) => request.url.host == 'graphql.anilist.co' ? http.Response('', 500) : null,
        ),
      ).find(names);
      expect(withoutAniList.titles, hasLength(25));
      expect(withoutAniList.titles.first.title.title, 'Romaji 1');
      expect(withoutAniList.guessed, hasLength(25));
    });

    test('wait when AniList asks for it', () async {
      final waits = <Duration>[];
      var calls = 0;
      final found = await NameFinder(
        client: sites(
          suggestions: {
            'Naruto': [1],
          },
          anime: [_anime(1, 'Naruto')],
          instead: (request) => request.url.host == 'graphql.anilist.co' && ++calls == 1
              ? http.Response('', 429, headers: {'retry-after': '7'})
              : null,
        ),
        wait: (time) async => waits.add(time),
      ).find(['Naruto']);
      expect(waits, [const Duration(seconds: 7)]);
      expect(found.titles.single.title.title, 'Naruto');
      expect(found.guessed, isEmpty);
    });

    test('fail together when nobody answers', () async {
      await expectLater(
        NameFinder(client: MockClient((_) async => http.Response('', 503))).find(['Naruto']),
        throwsA(isA<ListSiteException>()),
      );
    });
  });
}
