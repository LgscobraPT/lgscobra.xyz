import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/time_pick.dart';
import 'package:plezy/search/search_wish.dart';

String _say(WishPart part) => switch (part) {
  KindWish(:final kind) => kind.name,
  GenreWish(:final genre) => genre,
  MoodWish(:final mood) => 'mood ${mood.name}',
  YearsWish(:final from, :final to) => '${from ?? ''}-${to ?? ''}',
  LengthWish(:final least?) => '>${least.inMinutes}',
  LengthWish(:final most) => '<${most?.inMinutes}',
  UnseenWish() => 'unseen',
  BestWish() => 'best',
  LikeWish() => 'like',
};

void main() {
  final now = DateTime(2026, 12, 31);
  void reads(String text, List<String> parts, [String rest = '']) {
    final wish = SearchWish.of(text, now: now);
    expect([for (final words in wish.parts) _say(words.part)], parts, reason: text);
    expect(wish.rest, rest, reason: text);
  }

  test('English wishes', () {
    reads('comedies from the 90s', ['comedy', '1990-1999']);
    reads('Sci-Fi movies under 2 hours', ['science fiction', 'movie', '<120']);
    reads('something funny under 1h30', ['mood laugh', '<90']);
    reads('best thrillers I haven\u2019t seen', ['best', 'thriller', 'unseen']);
    reads('movies with Tom Hanks', ['movie'], 'Tom Hanks');
    reads('comedies jim carrey 1994', ['comedy', '1994-1994'], 'jim carrey');
    reads('films directed by Christopher Nolan after 2010', ['movie', '2011-'], 'Christopher Nolan');
    reads('something like Breaking Bad', ['like'], 'Breaking Bad');
    reads('anime 2010-2015', ['anime', '2010-2015']);
    reads('horror from the eighties', ['horror', '1980-1989']);
    reads('based on a true story', ['mood trueStory']);
    reads('movies from this year', ['movie', '2026-2026']);
    reads('romantic comedies', ['comedy', 'romance']);
    reads('more than 2 hours 30 minutes', ['>150']);
  });

  test('Portuguese wishes, with and without accents', () {
    reads('comédias dos anos 90', ['comedy', '1990-1999']);
    reads('comedias dos anos 90', ['comedy', '1990-1999']);
    reads('filmes de terror que ainda não vi', ['movie', 'horror', 'unseen']);
    reads('ficção científica com menos de 2 horas', ['science fiction', '<120']);
    reads('filmes com o Tom Hanks', ['movie'], 'Tom Hanks');
    reads('séries parecidas com Dark', ['show', 'like'], 'Dark');
    reads('os melhores filmes da década de 80', ['best', 'movie', '1980-1989']);
    reads('algo para rir até 90 minutos', ['mood laugh', '<90']);
    reads('filmes antes de 1980', ['movie', '-1979']);
    reads('anime por ver', ['anime', 'unseen']);
    reads('comédia romântica', ['comedy', 'romance']);
    reads('filmes de 2h e meia', ['movie', '<150']);
  });

  test('a genre by its bare name, also where both languages have the same one', () {
    for (final genre in ['drama', 'thriller', 'romance', 'western', 'crime', 'horror', 'comedy', 'action']) {
      reads(genre, [genre]);
      reads('$genre movies', [genre, 'movie']);
    }
    reads('filmes de drama', ['movie', 'drama']);
    reads('um thriller dos anos 90', ['thriller', '1990-1999']);
    reads('ação', ['action']);
    reads('filmes de acção', ['movie', 'action']);
  });

  test('hours written out', () {
    reads('movies under two hours', ['movie', '<120']);
    reads('something under an hour', ['<60']);
    reads('filmes com menos de uma hora', ['movie', '<60']);
    reads('menos de duas horas e meia', ['<150']);
    reads('One Hour Photo', [], 'One Hour Photo');
  });

  test('a name is no wish', () {
    for (final name in ['Interstellar', 'The Office', 'Breaking Bad', 'Tom Hanks', 'O Náufrago', 'Friends', 'Up']) {
      reads(name, [], name);
    }
    reads('dune 2021', ['2021-2021'], 'dune');
    reads('something like', ['like'].sublist(1), 'something like');
  });

  test('taking one part back leaves the rest of the words', () {
    final wish = SearchWish.of('comédias dos anos 90 por ver', now: now);
    expect(wish.without(wish.parts[0]), 'dos anos 90 por ver');
    expect(wish.without(wish.parts[1]), 'comédias por ver');
    expect(wish.without(wish.parts[2]), 'comédias dos anos 90');
    expect(SearchWish.of('comedy').without(SearchWish.of('comedy').parts.single), '');
  });

  test('moods are those of the page that picks by time', () {
    expect(SearchWish.of('chorar').parts.single.part, isA<MoodWish>().having((part) => part.mood, 'mood', Mood.cry));
  });
}
