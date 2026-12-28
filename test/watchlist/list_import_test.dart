import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/models/trackers/fribb_mapping_row.dart';
import 'package:plezy/watchlist/list_import.dart';
import 'package:plezy/watchlist/list_sites.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';

const _malXml = '''
<?xml version="1.0" encoding="UTF-8" ?>
<myanimelist>
  <myinfo><user_name>someone</user_name></myinfo>
  <anime>
    <series_animedb_id>52991</series_animedb_id>
    <series_title><![CDATA[Sousou no Frieren]]></series_title>
    <series_type>TV</series_type>
    <my_status>Plan to Watch</my_status>
  </anime>
  <anime>
    <series_animedb_id>199</series_animedb_id>
    <series_title><![CDATA[Sen to Chihiro no Kamikakushi]]></series_title>
    <series_type>Movie</series_type>
    <my_status>Completed</my_status>
  </anime>
  <anime>
    <series_animedb_id>5</series_animedb_id>
    <series_title><![CDATA[A song]]></series_title>
    <series_type>Music</series_type>
    <my_status>Watching</my_status>
  </anime>
</myanimelist>''';

Uint8List _bytes(String text) => utf8.encode(text);

List<String> _names(List<ImportedTitle> titles) => [for (final item in titles) item.title.title];

void main() {
  group('files', () {
    test('MyAnimeList, plain and compressed', () {
      for (final bytes in [_bytes(_malXml), Uint8List.fromList(gzip.encode(utf8.encode(_malXml)))]) {
        final titles = readListFile(bytes);
        expect(_names(titles), ['Sousou no Frieren', 'Sen to Chihiro no Kamikakushi']);
        expect(titles.map((item) => item.status), [ListStatus.planned, ListStatus.completed]);
        expect(titles.map((item) => item.title.kind), [MediaKind.show, MediaKind.movie]);
        expect(titles.first.title.ids.mal, 52991);
        expect(titles.first.title.anime, isTrue);
      }
    });

    test('IMDb', () {
      final titles = readListFile(
        _bytes(
          'Position,Const,Created,Modified,Description,Title,Original Title,URL,Title Type,IMDb Rating,Runtime (mins),Year\r\n'
          '1,tt1160419,2024-01-01,2024-01-01,,"Dune: Part One",Dune,https://www.imdb.com/title/tt1160419,Movie,8.0,155,2021\r\n'
          '2,tt0903747,2024-01-01,2024-01-01,"a ""note"", with\nlines",Breaking Bad,Breaking Bad,https://www.imdb.com/title/tt0903747,TV Series,9.5,45,2008\r\n'
          '3,tt1,2024-01-01,2024-01-01,,An episode,An episode,https://x,TV Episode,9.5,45,2008\r\n',
        ),
      );
      expect(_names(titles), ['Dune: Part One', 'Breaking Bad']);
      expect(titles.last.title.kind, MediaKind.show);
      expect(titles.last.title.ids.imdb, 'tt0903747');
      expect(titles.last.title.year, 2008);
    });

    test('the watchlist inside Letterboxd\'s zip', () {
      const list = 'Date,Name,Year,Letterboxd URI\n2024-01-01,Parasite,2019,https://boxd.it/hTha\n';
      final zip = Archive()
        ..addFile(ArchiveFile.string('ratings.csv', 'Date,Name,Year\n2024-01-01,Other,2000\n'))
        ..addFile(ArchiveFile.string('watchlist.csv', list));
      final titles = readListFile(ZipEncoder().encodeBytes(zip));
      expect(_names(titles), ['Parasite']);
      expect((titles.single.title.kind, titles.single.title.year), (MediaKind.movie, 2019));
    });

    test('Trakt', () {
      final titles = readListFile(
        _bytes(
          jsonEncode([
            {
              'type': 'movie',
              'movie': {
                'title': 'Dune',
                'year': 2021,
                'ids': {'trakt': 1, 'imdb': 'tt1160419', 'tmdb': 438631},
              },
            },
            {
              'type': 'show',
              'show': {
                'title': 'Severance',
                'year': 2022,
                'ids': {'tvdb': 371980},
              },
            },
          ]),
        ),
      );
      expect(_names(titles), ['Dune', 'Severance']);
      expect(titles.first.title.ids.tmdb, 438631);
      expect(titles.last.title.ids.tvdb, 371980);
    });

    test('a spreadsheet saved with semicolons', () {
      final titles = readListFile(_bytes('\u{feff}Title;Year;Type\nOs Maias;2014;Movie\n\nDark;2017;Series\n'));
      expect(_names(titles), ['Os Maias', 'Dark']);
      expect(titles.last.title.kind, MediaKind.show);
    });

    test('anything else is turned down', () {
      for (final bytes in [
        _bytes('hello'),
        _bytes('<html></html>'),
        _bytes('{"a": 1}'),
        _bytes('[{"a": 1}]'),
        _bytes('<myanimelist>'),
        Uint8List.fromList([0x1f, 0x8b, 1, 2, 3, 0, 0, 0, 0]),
        Uint8List.fromList([0x50, 0x4b, 3, 4, 5, 6]),
      ]) {
        expect(() => readListFile(bytes), throwsA(isA<UnreadableListException>()), reason: '$bytes');
      }
    });
  });

  group('sites', () {
    Map<String, Object?> row(int id, {int status = 6}) => {
      'status': status,
      'anime_id': id,
      'anime_title': id == 86 ? 86 : 'Title $id',
      'anime_title_eng': id == 1 ? 'Cowboy Bebop' : '',
      'anime_image_path': 'https://cdn.myanimelist.net/r/192x272/images/anime/4/19644.webp?s=abc',
      'anime_media_type_string': 'TV',
      'anime_start_date_string': '04-03-98',
    };

    test('MyAnimeList, page by page', () async {
      final asked = <Uri>[];
      final titles = await ListSite.myAnimeList.fetch(
        'some one',
        client: MockClient((request) async {
          asked.add(request.url);
          final offset = int.parse(request.url.queryParameters['offset']!);
          return http.Response(
            jsonEncode(offset == 0 ? [for (var id = 1; id <= 300; id++) row(id)] : [row(400, status: 1)]),
            200,
          );
        }),
      );
      expect(titles, hasLength(301));
      expect(asked.map((url) => url.path).toSet(), {'/animelist/some%20one/load.json'});
      expect(titles.first.title.title, 'Cowboy Bebop');
      expect(titles.first.title.year, 1998);
      expect(titles.first.title.posterUrl, 'https://cdn.myanimelist.net/images/anime/4/19644.webp');
      expect(titles[85].title.title, '86');
      expect(titles.last.status, ListStatus.watching);
    });

    test('AniList', () async {
      final titles = await ListSite.aniList.fetch(
        'someone',
        client: MockClient((request) async {
          expect(jsonDecode(request.body)['variables'], {'name': 'someone'});
          Map<String, Object?> entry(int id, String status) => {
            'status': status,
            'media': {
              'id': id,
              'idMal': id + 1,
              'format': 'TV',
              'title': {'english': null, 'romaji': 'Title $id'},
              'startDate': {'year': 2020},
              'coverImage': {'large': 'https://img/$id.jpg'},
            },
          };
          return http.Response(
            jsonEncode({
              'data': {
                'MediaListCollection': {
                  'lists': [
                    {
                      'isCustomList': false,
                      'entries': [entry(1, 'PLANNING'), entry(2, 'CURRENT')],
                    },
                    {
                      'isCustomList': true,
                      'entries': [entry(1, 'PLANNING')],
                    },
                  ],
                },
              },
            }),
            200,
          );
        }),
      );
      expect(_names(titles), ['Title 1', 'Title 2']);
      expect(titles.map((item) => item.status), [ListStatus.planned, ListStatus.watching]);
      expect((titles.first.title.ids.anilist, titles.first.title.ids.mal), (1, 2));
    });

    test('says whether the name or the site is the problem', () async {
      Future<ListSiteProblem> problemOf(http.Response response) async {
        try {
          await ListSite.myAnimeList.fetch('x', client: MockClient((_) async => response));
        } on ListSiteException catch (e) {
          return e.problem;
        }
        fail('nothing was thrown');
      }

      expect(await problemOf(http.Response('{"errors":[]}', 400)), ListSiteProblem.notFound);
      expect(await problemOf(http.Response('{"errors":[]}', 200)), ListSiteProblem.notFound);
      expect(await problemOf(http.Response('', 503)), ListSiteProblem.unavailable);
      expect(await problemOf(http.Response('<html>', 200)), ListSiteProblem.unavailable);
    });

    test('a pasted link counts as the name in it', () {
      expect(ListSite.userNameIn('https://myanimelist.net/animelist/Some_One?status=7'), 'Some_One');
      expect(ListSite.userNameIn('https://anilist.co/user/someone/animelist'), 'someone');
      expect(ListSite.userNameIn('  @someone '), 'someone');
    });
  });

  test('seasons of one series become one title', () async {
    WatchlistEntry season(int mal) => WatchlistEntry(
      kind: MediaKind.show,
      title: 'Season $mal',
      ids: CatalogItemIds(mal: mal),
      anime: true,
    );
    Future<FribbMappingRow?> rowOf(int mal) async => mal == 3 ? null : const FribbMappingRow(tmdbTvId: 9, tvdbId: 8);
    final titles = distinctTitles([
      for (final mal in [1, 2, 3]) await withDatabaseIds(season(mal), rowOf),
    ]);
    expect(titles.map((title) => title.title), ['Season 1', 'Season 3']);
    expect((titles.first.ids.tmdb, titles.first.ids.tvdb, titles.first.ids.mal), (9, 8, 1));
  });
}
