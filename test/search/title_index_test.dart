import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/search/title_index.dart';

SearchTitle _title(String name, {String? original, int? year, double? rating}) => SearchTitle(
  MediaItem(
    id: name,
    backend: MediaBackend.jellyfin,
    kind: MediaKind.movie,
    title: name,
    year: year,
  ).copyWith(rating: rating, originalTitle: original),
  genres: const [],
);

void main() {
  final index = TitleIndex([
    _title('Interstellar', rating: 8.4),
    _title('Spider-Man: No Way Home', rating: 7.9),
    _title('WALL·E'),
    _title('Rocky II'),
    _title('Dune: Part Two'),
    _title('Dune'),
    _title('Amélie', original: 'Le Fabuleux Destin d\'Amélie Poulain'),
    _title('The Lord of the Rings: The Return of the King'),
    _title('Game of Thrones'),
    _title('The Dark Knight', rating: 8.5),
    _title('Dark', rating: 8.4),
    _title('Attack on Titan', original: '進撃の巨人'),
    _title('Mrs. Doubtfire'),
    _title('Se7en'),
    _title('Schindler\'s List'),
    _title('Up'),
    _title('Alien'),
    _title('Aliens'),
    _title('Fast & Furious'),
    _title('Ocean\'s Eleven'),
  ]);
  List<String> find(String text) => [for (final find in index.find(SearchText(text))) find.title.item.id];

  test('finds a title the way people type it', () {
    for (final (typed, wanted) in const [
      ('interstellar', 'Interstellar'),
      ('Interstelar', 'Interstellar'),
      ('intersteler', 'Interstellar'),
      ('intrest', 'Interstellar'),
      ('spiderman', 'Spider-Man: No Way Home'),
      ('spider man', 'Spider-Man: No Way Home'),
      ('no way home spider', 'Spider-Man: No Way Home'),
      ('walle', 'WALL·E'),
      ('wall e', 'WALL·E'),
      ('rocky 2', 'Rocky II'),
      ('dune 2', 'Dune: Part Two'),
      ('amelie', 'Amélie'),
      ('fabuleux destin', 'Amélie'),
      ('lord of the rings', 'The Lord of the Rings: The Return of the King'),
      ('return of king', 'The Lord of the Rings: The Return of the King'),
      ('lotr', 'The Lord of the Rings: The Return of the King'),
      ('got', 'Game of Thrones'),
      ('gameofthrones', 'Game of Thrones'),
      ('game of trones', 'Game of Thrones'),
      ('進撃', 'Attack on Titan'),
      ('atack on titan', 'Attack on Titan'),
      ('mrs doubtfire', 'Mrs. Doubtfire'),
      ('mrs doutfire', 'Mrs. Doubtfire'),
      ('seven', 'Se7en'),
      ('schindlers list', 'Schindler\'s List'),
      ('shindler list', 'Schindler\'s List'),
      ('fast and furious', 'Fast & Furious'),
      ('up', 'Up'),
    ]) {
      expect(find(typed).firstOrNull, wanted, reason: typed);
    }
  });

  test('the exact name comes first, others that hold it follow', () {
    expect(find('dark'), ['Dark', 'The Dark Knight']);
    expect(find('dune'), ['Dune', 'Dune: Part Two']);
    expect(find('alien'), ['Alien', 'Aliens']);
  });

  test('says nothing about what is not there', () {
    for (final typed in ['', '   ', 'xqzt', 'oppenheimer', 'the', 'tom hanks', 'barbie']) {
      expect(find(typed).where((name) => !name.startsWith('The')), isEmpty, reason: typed);
    }
  });

  test('letters apart', () {
    expect(lettersApart('kitten', 'sitting'), 3);
    expect(lettersApart('teh', 'the'), 1);
    expect(lettersApart('interst', 'interstellar', begun: true), 0);
    expect(lettersApart('abc', 'xyzxyz', most: 2), 3);
  });

  test('is quick with a large server', () {
    final large = TitleIndex([for (var i = 0; i < 6000; i++) _title('The ${i * 7919 % 10007} Wonders of Place $i')]);
    final watch = Stopwatch()..start();
    for (final typed in ['w', 'wo', 'wonder', 'wondrs of plce', 'interstellar']) {
      large.find(SearchText(typed));
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
