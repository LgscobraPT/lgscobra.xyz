import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/library_shelves.dart';
import 'package:plezy/media/media_kind.dart';

const _comedy = (id: 'g-comedy', name: 'Comedy');
const _drama = (id: 'g-drama', name: 'Drama');
const _horror = (id: 'g-horror', name: 'Horror');

ShelfTitle _title(String id, {double? rating, int? year, List<ShelfGenre> genres = const []}) =>
    ShelfTitle(id: id, names: [id], kind: MediaKind.movie, rating: rating, year: year, genres: genres);

void main() {
  final now = DateTime(2026, 12, 28);
  List<String> ids(Iterable<ShelfTitle> titles) => [for (final title in titles) title.id];

  test('what the world reads about leads, then recent and well rated titles', () {
    final popular = pickPopular(
      [
        _title('classic', rating: 9, year: 1972),
        _title('fresh', rating: 7, year: 2026),
        _title('last year', rating: 7.5, year: 2025),
        _title('talked about', rating: 5, year: 1995),
        _title('most talked about', year: 2010),
      ],
      readsOf: (title) => switch (title.id) {
        'talked about' => 1000,
        'most talked about' => 90000,
        _ => 0,
      },
      now: now,
      limit: 4,
    );
    expect(ids(popular.titles), ['most talked about', 'talked about', 'last year', 'fresh']);
    expect(popular.trending, 2);
  });

  test('genres come biggest first, without tiny ones or one that says nothing', () {
    final everything = (id: 'g-all', name: 'Everything');
    final titles = [
      for (var i = 0; i < 6; i++) _title('c$i', genres: [everything, _comedy]),
      for (var i = 0; i < 5; i++) _title('d$i', genres: [everything, _drama]),
      for (var i = 0; i < 2; i++) _title('h$i', genres: [everything, _horror]),
    ];
    final rows = pickGenres(titles, now: now, limit: 5);
    expect([for (final row in rows) row.genre.name], ['Comedy', 'Drama']);
    expect([for (final row in rows) row.more], [true, false]);
    expect(rows.first.titles, hasLength(5));
  });

  test('the same title does not lead every row, and a day keeps its order', () {
    final star = _title('star', rating: 9.5, genres: [_comedy, _drama]);
    final titles = [
      star,
      for (var i = 0; i < 9; i++) _title('c$i', rating: 6.5, genres: [_comedy]),
      for (var i = 0; i < 8; i++) _title('d$i', rating: 6.5, genres: [_drama]),
    ];
    final rows = pickGenres(titles, now: now);
    expect(rows[0].titles.first, star);
    expect(rows[1].titles.first, isNot(star));
    expect(ids(rows[0].titles), ids(pickGenres(titles, now: now)[0].titles));
    expect(ids(rows[0].titles), isNot(ids(pickGenres(titles, now: now.add(const Duration(days: 1)))[0].titles)));
  });
}
