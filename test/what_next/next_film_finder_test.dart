import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_role.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';
import 'package:plezy/what_next/next_film_finder.dart';
import 'package:plezy/what_next/what_next.dart';

import '../test_helpers/media_items.dart';

final _films = {
  for (final (id, genres) in [
    ('tide', ['Drama']),
    ('undertow', ['Drama']),
    ('salt', ['Drama']),
    ('ferry', ['Mystery']),
    ('orbit', ['Thriller']),
    ('wanted', ['Comedy']),
  ])
    id: testMediaItem(
      id: id,
      title: id,
      genres: genres,
      roles: const [MediaRole(id: 'marta', tag: 'Marta Quill')],
      raw: const {
        'People': [
          {'Type': 'Actor', 'Id': 'marta', 'Name': 'Marta Quill'},
          {'Type': 'Director', 'Id': 'ines', 'Name': 'Ines Varela'},
        ],
      },
    ),
};

/// As a list has it: without the genres.
MediaItem _row(String id) => testMediaItem(id: id, title: id);

class _Client implements MediaServerClient {
  bool relatedFails = false;
  bool peopleHang = false;

  @override
  Future<MediaItem?> fetchItem(String id) async => _films[id];

  @override
  Future<List<MediaHub>> fetchRelatedHubs(String id, {int count = 10}) async {
    if (relatedFails) throw StateError('no answer');
    return [
      MediaHub(id: 'similar', title: 'Similar', type: 'movie', items: [_row('orbit')], size: 1),
    ];
  }

  @override
  Future<LibraryPage<MediaItem>> fetchPersonMediaPage(
    String personId, {
    int? start,
    int? size,
    AbortController? abort,
  }) {
    if (peopleHang) return Completer<LibraryPage<MediaItem>>().future;
    final items = [_row('tide'), _row(personId == 'ines' ? 'salt' : 'ferry')];
    return Future.value(LibraryPage(items: items, totalCount: items.length));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Titles implements LibraryTitlesSource {
  @override
  Future<List<LibraryTitle>> fetchLibraryTitles() async => [
    for (final (id, saga) in [('tide', '9001'), ('undertow', '9001'), ('orbit', null), ('wanted', null)])
      LibraryTitle(id: id, kind: MediaKind.movie, names: [id], year: 2020, ids: const CatalogItemIds(), saga: saga),
  ];

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => [for (final id in ids) _films[id]!];
}

void main() {
  NextFilmFinder finder(_Client client, {List<MediaItem> Function(List<MediaItem>)? freshen}) => NextFilmFinder(
    client: client,
    titles: ServerTitles(() => _Titles()),
    watchlist: [WatchlistEntry(kind: MediaKind.movie, title: 'Wanted', year: 2020, ids: const CatalogItemIds())],
    freshen: freshen,
  );

  List<(String, NextReason, String?)> told(WhatNext? next) => [
    for (final pick in next!.picks) (pick.film.id, pick.reason, pick.name),
  ];

  test('asks the saga, the alike, the watchlist and the director, and names the reasons', () async {
    final next = await finder(_Client()).after(_row('tide'));
    expect(told(next), [
      ('undertow', NextReason.sequel, null),
      ('orbit', NextReason.alike, 'tide'),
      ('wanted', NextReason.watchlist, null),
      ('salt', NextReason.director, 'Ines Varela'),
    ]);
    expect(next!.film.genres, ['Drama']);
    expect([for (final pick in next.picks) pick.film.genres], everyElement(isNotEmpty));
  });

  test('what was watched in this session is not offered again', () async {
    final next = await finder(
      _Client(),
      freshen: (films) => [
        for (final film in films) film.id == 'undertow' ? testMediaItem(id: film.id, viewCount: 1) : film,
      ],
    ).after(_row('tide'));
    expect(next!.picks.map((pick) => pick.film.id), isNot(contains('undertow')));
  });

  testWidgets('one source that fails and one that hangs do not hold back the rest', (tester) async {
    final client = _Client()
      ..relatedFails = true
      ..peopleHang = true;
    WhatNext? next;
    unawaited(finder(client).after(_row('tide')).then((found) => next = found));
    await tester.pump(const Duration(seconds: 7));
    expect(told(next), [('undertow', NextReason.sequel, null), ('wanted', NextReason.watchlist, null)]);
  });
}
