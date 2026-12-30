import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/what_next/what_next.dart';

import '../test_helpers/media_items.dart';

void main() {
  MediaItem film(String id, {int? year, double? rating, List<String>? genres, bool seen = false}) =>
      testMediaItem(id: id, title: id, year: year, rating: rating, genres: genres, viewCount: seen ? 1 : 0);

  final tide = film('tide', year: 2021, genres: ['Science Fiction', 'Drama']);
  final before = film('before', year: 2015);
  final after = film('after', year: 2023);
  final later = film('later', year: 2025);

  List<(String, NextReason, String?)> told(List<NextPick> picks) => [
    for (final pick in picks) (pick.film.id, pick.reason, pick.name),
  ];

  test('the story goes on with the part that came out next', () {
    expect(told(pickNextFilms(tide, saga: [later, before, tide, after])), [('after', NextReason.sequel, null)]);
  });

  test('a part already seen is passed over, and an earlier one is no sequel', () {
    final seen = film('after', year: 2023, seen: true);
    expect(told(pickNextFilms(tide, saga: [seen, tide, later])), [('later', NextReason.sequel, null)]);
    expect(told(pickNextFilms(tide, saga: [seen, tide, before])), [('before', NextReason.saga, null)]);
  });

  test('each film comes for a reason of its own, and only once', () {
    final picks = pickNextFilms(
      tide,
      saga: [tide, after],
      alike: [
        after,
        film('alike'),
        film('drama', genres: ['Drama']),
      ],
      watchlist: [
        film('comedy', genres: ['Comedy']),
        film('wanted', genres: ['Drama']),
      ],
      director: (name: 'Ines Varela', films: [tide, film('good', rating: 7), film('best', rating: 9)]),
      limit: 5,
    );
    expect(told(picks), [
      ('after', NextReason.sequel, null),
      ('alike', NextReason.alike, 'tide'),
      ('wanted', NextReason.watchlist, null),
      ('best', NextReason.director, 'Ines Varela'),
      ('drama', NextReason.genre, 'Drama'),
    ]);
  });

  test('a genre is a reason once', () {
    final picks = pickNextFilms(
      tide,
      alike: [
        for (final id in ['a', 'b', 'c']) film(id, genres: ['Drama']),
      ],
    );
    expect(told(picks), [
      ('a', NextReason.alike, 'tide'),
      ('b', NextReason.genre, 'Drama'),
      ('c', NextReason.alike, 'tide'),
    ]);
  });

  test('who has seen it all gets films to see again', () {
    final picks = pickNextFilms(tide, alike: [tide, film('a', seen: true)]);
    expect(told(picks), [('a', NextReason.alike, 'tide')]);
    expect(pickNextFilms(tide), isEmpty);
  });
}
