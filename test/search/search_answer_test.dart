import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_person.dart';
import 'package:plezy/search/search_answer.dart';
import 'package:plezy/search/title_index.dart';

MediaItem _item(String title, {MediaKind kind = MediaKind.movie, int? year}) => MediaItem(
  id: title,
  backend: MediaBackend.jellyfin,
  kind: kind,
  title: title,
  year: year,
  serverId: ServerId('home'),
);

SearchTitle _title(String title, List<String> genres, {MediaKind kind = MediaKind.movie, int? year}) => SearchTitle(
  _item(title, kind: kind, year: year),
  genres: genres,
);

MediaPerson _person(String name) =>
    MediaPerson(id: name, name: name, backend: MediaBackend.jellyfin, serverId: ServerId('home'));

final _index = TitleIndex([
  _title('Interstellar', ['science fiction', 'drama'], year: 2014),
  _title('Inception', ['science fiction', 'action'], year: 2010),
  _title('The Matrix', ['science fiction', 'action'], year: 1999),
  _title('Forrest Gump', ['comedy', 'drama'], year: 1994),
  _title('Toy Story', ['comedy', 'family'], year: 1995),
  _title('Superbad', ['comedy'], year: 2007),
  _title('Dune', ['science fiction'], year: 2021),
  _title('Dune: Part Two', ['science fiction'], year: 2024),
  _title('Family Guy', ['comedy'], kind: MediaKind.show, year: 1999),
]);

List<String?> _names(List<MediaItem> items) => [for (final item in items) item.title];

SearchAnswer _ask(String text, {ServerWord word = const ServerWord(), TitleIndex? index}) =>
    SearchAnswer.of(text, index: index ?? _index, word: word, now: DateTime(2026, 12, 31));

void main() {
  test('one title is lifted out before the server has said anything', () {
    final answer = _ask('dune');
    expect(answer.best?.title, 'Dune');
    expect(_names(answer.titles), ['Dune: Part Two']);
    expect(answer.nearly, isFalse);
    expect(answer.scene?.title, 'Dune');
  });

  test('a slip of the finger still finds it', () {
    final answer = _ask('interstelar');
    expect(answer.best?.title, 'Interstellar');
    expect(answer.nearly, isTrue);
  });

  test('near misses leave when the server knows the name', () {
    final answer = _ask('incepton', word: ServerWord(found: [_item('Incepton')]));
    expect(answer.best?.title, 'Incepton');
    expect(answer.items, hasLength(1));
    expect(answer.nearly, isFalse);
  });

  test('the server adds episodes and collections, not a second copy of a title', () {
    final answer = _ask(
      'dune',
      word: ServerWord(
        found: [
          _item('Dune'),
          _item('Dune Buggy', kind: MediaKind.episode),
          _item('Dune Collection', kind: MediaKind.collection),
        ],
      ),
    );
    expect(answer.best?.title, 'Dune');
    expect(_names(answer.titles), ['Dune: Part Two']);
    expect(_names(answer.episodes), ['Dune Buggy']);
    expect(_names(answer.others), ['Dune Collection']);
  });

  test('a wish is granted from the list of titles', () {
    final answer = _ask('comedies from the 90s');
    expect(answer.wish, isNotNull);
    expect(answer.best, isNull);
    expect(_names(answer.wished), unorderedEquals(['Forrest Gump', 'Toy Story', 'Family Guy']));
  });

  test('a title that reads like a wish is a title', () {
    final answer = _ask('family guy');
    expect(answer.wish, isNull);
    expect(answer.best?.title, 'Family Guy');
  });

  test('a person nobody shares a name with comes first, with their titles', () {
    final word = ServerWord(
      people: [_person('Tom Hanks'), _person('Colin Hanks')],
      person: _person('Tom Hanks'),
      personTitles: [_item('Forrest Gump'), _item('Toy Story')],
    );
    final answer = _ask('tom hanks', word: word);
    expect(answer.person?.name, 'Tom Hanks');
    expect(_names(answer.personTitles), ['Forrest Gump', 'Toy Story']);
    expect([for (final person in answer.people) person.name], ['Colin Hanks']);
    expect(answer.best, isNull);
  });

  test('a wish about a person keeps to what fits it', () {
    final word = ServerWord(
      person: _person('Tom Hanks'),
      personTitles: [_item('Forrest Gump'), _item('Toy Story'), _item('Interstellar')],
    );
    final answer = _ask('comedies with tom hanks', word: word);
    expect(answer.wishedPerson?.name, 'Tom Hanks');
    expect(_names(answer.wished), unorderedEquals(['Forrest Gump', 'Toy Story']));
  });

  test('titles like another begin with the ones closest to it', () {
    final word = ServerWord(alike: [_item('Superbad'), _item('Interstellar'), _item('The Matrix'), _item('Inception')]);
    final answer = _ask('something like inception', word: word);
    expect(answer.alikeTo?.title, 'Inception');
    expect(_names(answer.wished), ['The Matrix', 'Interstellar', 'Superbad']);
  });

  test('a name in another language finds the title', () {
    final index = TitleIndex([
      _title('The Lord of the Rings', ['fantasy']),
    ]);
    expect(_ask('o senhor dos aneis', index: index).isEmpty, isTrue);
    final answer = _ask(
      'o senhor dos aneis',
      index: index,
      word: ServerWord(alsoKnownAs: [_item('The Lord of the Rings')]),
    );
    expect(answer.best?.title, 'The Lord of the Rings');
  });

  test('works without the list of titles', () {
    final answer = SearchAnswer.of('dune', word: ServerWord(found: [_item('Dune')]));
    expect(answer.best?.title, 'Dune');
    expect(SearchAnswer.of('  ').isEmpty, isTrue);
  });

  test('what the server said about shorter words is kept as far as it is still true', () {
    final word = ServerWord(
      found: [
        _item('Dune Buggy', kind: MediaKind.episode),
        _item('Dunkirk'),
      ],
      people: [_person('Tom Hanks'), _person('Tim Allen')],
    );
    expect(_names(word.still('dune').found), ['Dune Buggy']);
    expect([for (final person in word.still('tom').people) person.name], ['Tom Hanks']);
  });
}
