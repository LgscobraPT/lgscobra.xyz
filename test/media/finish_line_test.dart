import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/finish_line.dart';
import 'package:plezy/media/viewing_pace.dart';

/// A Wednesday evening.
final _now = DateTime(2026, 12, 30, 21);

DateTime _ago(int days, {int hour = 21, int minute = 0}) =>
    DateTime(_now.year, _now.month, _now.day - days, hour, minute);

DateTime _day(int month, int day, {int year = 2027}) => DateTime.utc(year, month, day);

SeriesEpisode _episode(int season, int number, {DateTime? at, bool? played, Duration position = Duration.zero}) =>
    SeriesEpisode(
      id: '$season-$number',
      season: season,
      number: number,
      length: const Duration(minutes: 50),
      played: played ?? at != null,
      position: position,
      at: at,
    );

/// Seasons of [sizes] episodes of which the first were watched at [times].
SeriesProgress _series(List<int> sizes, List<DateTime> times, {bool isAiring = false}) {
  final left = [...times];
  return SeriesProgress([
    for (final (season, size) in sizes.indexed)
      for (var number = 1; number <= size; number++)
        _episode(season + 1, number, at: left.isEmpty ? null : left.removeAt(0)),
  ], isAiring: isAiring);
}

/// Two an evening on each of the last [evenings], today left out.
List<DateTime> _twoADay(int evenings) => [
  for (var days = evenings; days >= 1; days--) ...[_ago(days, hour: 20), _ago(days)],
];

void main() {
  group('habit', () {
    ViewingHabit? habit(List<DateTime> times) => ViewingHabit.of(times, now: _now);

    test('is told from one evening to another', () {
      expect(habit(_twoADay(5))!.perDay, 2);
      // Three on each of three Saturdays are three a week, not nine in 15 days.
      final saturdays = [
        for (final days in [18, 11, 4])
          for (var i = 0; i < 3; i++) _ago(days, hour: 18 + i),
      ];
      expect(habit(saturdays)!.perDay, closeTo(3 / 7, 0.001));
    });

    test('needs two evenings', () {
      expect(habit([]), isNull);
      expect(habit([_ago(1, hour: 19), _ago(1, hour: 20), _ago(1)]), isNull);
      // One in the morning still belongs to the evening before.
      expect(habit([_ago(1), _ago(0, hour: 1)]), isNull);
    });

    test('slows down with a break, and forgets one that was too long', () {
      expect(habit([for (final time in _twoADay(5)) time.subtract(const Duration(days: 4))])!.perDay, 1);
      final before = [for (final time in _twoADay(3)) time.subtract(const Duration(days: 30))];
      expect(habit([...before, _ago(2), _ago(1)])!.perDay, 1);
      expect(habit(before)!.perDay, 2, reason: 'the pace they had before putting it down');
    });

    test('of several series is measured in each by itself', () {
      final both = ViewingHabit.across([
        _twoADay(3),
        [_ago(9), _ago(8), _ago(7)],
        [_ago(3)],
      ])!;
      expect(both.perDay, (4 + 2) / (2 + 2));
      expect(ViewingHabit.across([]), isNull);
    });
  });

  group('progress', () {
    test('leaves out specials and second copies', () {
      final progress = SeriesProgress([
        _episode(0, 1),
        _episode(1, 2),
        _episode(1, 1),
        SeriesEpisode(id: 'copy', season: 1, number: 1, played: true, at: _ago(1)),
      ]);
      expect(progress.episodes.map((episode) => episode.id), ['copy', '1-2']);
      expect(progress.ahead.single.number, 2);
      expect(SeriesProgress([_episode(0, 1)]).ahead, hasLength(1), reason: 'specials are all there is');
    });

    test('goes on from the last one watched, as Next Up does', () {
      final skipped = SeriesProgress([
        for (var i = 1; i <= 6; i++) _episode(1, i, at: i == 1 || i == 4 ? _ago(1) : null),
      ]);
      expect(skipped.ahead.map((episode) => episode.number), [5, 6]);
      final onlyTheLast = SeriesProgress([for (var i = 1; i <= 3; i++) _episode(1, i, at: i == 3 ? _ago(1) : null)]);
      expect(onlyTheLast.ahead.map((episode) => episode.number), [1, 2]);
    });

    test('takes unknown lengths to be like the others', () {
      final progress = SeriesProgress([
        _episode(1, 1, at: _ago(1)),
        _episode(1, 2, position: const Duration(minutes: 20)),
        const SeriesEpisode(id: 'unknown', season: 1, number: 3),
      ]);
      expect(FinishLine.of(progress, now: _now).timeLeft, const Duration(minutes: 80));
    });
  });

  group('finish line', () {
    test('follows the pace the series is watched at', () {
      final line = FinishLine.of(_series([8, 10], _twoADay(5)), now: _now);
      expect(line.origin, PaceOrigin.thisSeries);
      expect(line.episodesLeft, 8);
      // Two today, then two on each of three more days.
      expect(line.endsOn, _day(1, 2));
      expect(line.isPutDown, isFalse);
      expect(line.seasons.map((season) => season.done), [8, 2]);
      expect(line.seasons.map((season) => season.endsOn), [null, _day(1, 2)]);
    });

    test('does not count on an evening that is used up', () {
      final line = FinishLine.of(_series([14], [..._twoADay(5), _ago(0, hour: 19), _ago(0, hour: 20)]), now: _now);
      expect(line.episodesLeft, 2);
      expect(line.endsOn, _day(12, 31, year: 2026));
    });

    test('takes the pace of other series for one that is new', () {
      final other = ViewingHabit.across([_twoADay(4)]);
      final line = FinishLine.of(_series([6], []), now: _now, otherSeries: other);
      expect(line.origin, PaceOrigin.otherSeries);
      expect(line.progress.isStarted, isFalse);
      expect(line.endsOn, _day(1, 1));
    });

    test('names no date without a pace', () {
      final line = FinishLine.of(_series([6], []), now: _now);
      expect(line.origin, PaceOrigin.unknown);
      expect(line.endsOn, isNull);
      expect(line.timeLeft, const Duration(hours: 5));
    });

    test('episodes marked in one go tell no pace', () {
      final marked = [for (var i = 0; i < 6; i++) _ago(3).add(Duration(seconds: i))];
      expect(FinishLine.of(_series([10], marked), now: _now).origin, PaceOrigin.unknown);
    });

    test('knows a series that was put down', () {
      final times = [for (final time in _twoADay(5)) time.subtract(const Duration(days: 30))];
      final line = FinishLine.of(_series([18], times), now: _now);
      expect(line.isPutDown, isTrue);
      expect(line.endsOn, _day(1, 2));
      final chosen = FinishLine.of(_series([18], times), now: _now, pace: ViewingPace(episodes: 1));
      expect(chosen.isPutDown, isFalse);
    });

    test('keeps to the chosen evenings', () {
      final weekend = ViewingPace(episodes: 3, weekdays: const {DateTime.saturday, DateTime.sunday});
      final line = FinishLine.of(_series([4, 4], []), now: _now, pace: weekend);
      expect(line.origin, PaceOrigin.chosen);
      expect(line.tonight, isEmpty);
      expect(line.nextEvening, _day(1, 2));
      expect(line.seasons.map((season) => season.endsOn), [_day(1, 3), _day(1, 9)]);
      expect(line.endsOn, _day(1, 9));
    });

    test('says what is left for today', () {
      final pace = ViewingPace(episodes: 3);
      final line = FinishLine.of(_series([9], [_ago(1), _ago(0, hour: 19)]), now: _now, pace: pace);
      expect(line.tonight.map((episode) => episode.number), [3, 4]);
      expect(line.timeTonight, const Duration(minutes: 100));
      expect(line.nextEvening, _day(12, 31, year: 2026));
      expect(line.endsOn, _day(1, 1));
    });

    test('has an end behind it once everything was watched', () {
      final line = FinishLine.of(_series([4], _twoADay(2)), now: _now);
      expect(line.isFinished, isTrue);
      expect(line.finishedOn, _day(12, 29, year: 2026));
      expect(line.endsOn, isNull);
      final marked = [for (var i = 0; i < 4; i++) _ago(3)];
      expect(FinishLine.of(_series([4], marked), now: _now).finishedOn, isNull);
      expect(FinishLine.of(_series([8], [..._twoADay(2), ...marked]), now: _now).finishedOn, isNull);
    });
  });

  test('a pace always has an episode and an evening', () {
    expect(ViewingPace(episodes: 0, weekdays: const {}), ViewingPace(episodes: 1));
    expect(ViewingPace(episodes: 99).episodes, ViewingPace.mostEpisodes);
  });
}
