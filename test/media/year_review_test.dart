import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/year_review.dart';

const _hour = Duration(hours: 1);

WatchedTitle _film(
  String name, {
  DateTime? at,
  bool finished = true,
  Duration position = Duration.zero,
  int plays = 1,
  bool favorite = false,
  double? rating,
  int year = 2000,
  String? id,
}) => WatchedTitle(
  id: id ?? name,
  name: name,
  kind: MediaKind.movie,
  runtime: _hour * 2,
  finished: finished,
  position: position,
  at: at,
  plays: plays,
  favorite: favorite,
  rating: rating,
  year: year,
  genres: const ['Drama'],
);

WatchedTitle _episode(int number, {DateTime? at, String series = 'Show', String library = ''}) => WatchedTitle(
  id: '$library$series$number',
  name: 'Chapter $number',
  kind: MediaKind.episode,
  runtime: _hour,
  finished: true,
  at: at,
  genres: const ['Comedy'],
  seriesId: '$library$series',
  seriesName: series,
  season: 1,
  number: number,
);

void main() {
  test('a title that was only opened does not count', () {
    bool counts(Duration position, Duration runtime, {bool finished = false}) => WatchedTitle(
      id: 'a',
      name: 'A',
      kind: MediaKind.movie,
      runtime: runtime,
      finished: finished,
      position: position,
    ).counts;

    expect(counts(const Duration(minutes: 4, seconds: 59), _hour * 2), isFalse);
    expect(counts(const Duration(minutes: 5), _hour * 2), isTrue);
    expect(counts(const Duration(minutes: 2), _hour * 0.4), isFalse);
    expect(counts(const Duration(minutes: 3), _hour * 0.4), isTrue, reason: 'a tenth of something short');
    expect(counts(const Duration(minutes: 4), Duration.zero), isFalse, reason: 'the length is not known');
    expect(counts(Duration.zero, _hour), isFalse);
    expect(counts(Duration.zero, _hour, finished: true), isTrue);

    final diary = WatchDiary([
      _film('Slip', at: DateTime(2026, 5, 1), finished: false, position: const Duration(minutes: 2)),
      _film('Seen', at: DateTime(2026, 5, 2)),
    ]);
    expect(YearReview.of(diary, year: 2026).watched, _hour * 2);
  });

  test('adds up the year asked for', () {
    final diary = WatchDiary([
      _film('A', at: DateTime(2026, 3, 1)),
      _film('Old', at: DateTime(2025, 3, 1)),
      _film('Half', at: DateTime(2026, 5, 1), finished: false, position: _hour * 0.5),
      _film('Never', at: DateTime(2026, 5, 2), finished: false),
      for (var i = 1; i <= 5; i++) _episode(i, at: DateTime(2026, 7, i)),
    ]);
    expect(diary.years, [2026, 2025]);

    final review = YearReview.of(diary, year: 2026);
    expect(review.watched, _hour * 7.5);
    expect(review.films, 1);
    expect(review.episodes, 5);
    expect(review.busiestMonth, 6);
    expect(review.months[4], _hour * 0.5);
    expect(review.topSeries.single.episodes, 5);
    expect([for (final genre in review.genres) genre.name], ['Comedy', 'Drama']);

    expect(YearReview.of(diary).films, 2);
    expect(YearReview.of(diary, year: 2019).isEmpty, isTrue);
  });

  test('titles marked together count for all time, not for the year of the marking', () {
    final marking = DateTime(2026, 6, 1, 20);
    final diary = WatchDiary([
      for (var i = 1; i <= 30; i++) _episode(i, at: marking.add(Duration(milliseconds: 40 * i))),
      _film('A', at: DateTime(2026, 6, 2)),
    ]);
    expect(YearReview.of(diary, year: 2026).episodes, 0);
    expect(YearReview.of(diary, year: 2026).films, 1);
    expect(YearReview.of(diary).episodes, 30);
  });

  test('two copies of a title count once', () {
    final at = DateTime(2026, 2, 2);
    final diary = WatchDiary([
      _film('A', at: at),
      _film('A', id: 'A-4k', at: at),
      _film('A', id: 'remake', at: DateTime(2026, 2, 5), year: 2020),
      _episode(1, at: DateTime(2026, 2, 8)),
      _episode(1, at: DateTime(2026, 2, 8), library: '4k'),
    ]);
    final review = YearReview.of(diary, year: 2026);
    expect(review.films, 2);
    expect(review.episodes, 1);
  });

  test('ranks films by favourites, then by how often they were watched, then by rating', () {
    final diary = WatchDiary([
      _film('Rated', at: DateTime(2026, 1, 1), rating: 9),
      _film('Plain', at: DateTime(2026, 1, 2), rating: 5),
      _film('Again', at: DateTime(2026, 1, 3), plays: 3),
      _film('Loved', at: DateTime(2026, 1, 4), favorite: true),
    ]);
    expect([for (final film in YearReview.of(diary).topFilms) film.name], ['Loved', 'Again', 'Rated', 'Plain']);
  });

  test('opens with the year just ended through January', () {
    final diary = WatchDiary([
      _film('A', at: DateTime(2027, 1, 2)),
      _film('B', at: DateTime(2026, 3, 1)),
      _film('C', at: DateTime(2024, 3, 1)),
    ]);
    expect(diary.yearToShow(DateTime(2026, 12, 28)), 2026);
    expect(diary.yearToShow(DateTime(2027, 1, 5)), 2026);
    expect(diary.yearToShow(DateTime(2027, 2, 1)), 2027);
    expect(diary.yearToShow(DateTime(2029, 6, 1)), 2027);
    expect(WatchDiary([_film('A')]).yearToShow(DateTime(2027)), isNull);
  });
}
