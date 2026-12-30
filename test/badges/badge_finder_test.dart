import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/badges/badge_case.dart';
import 'package:plezy/badges/badge_finder.dart';
import 'package:plezy/badges/badge_kind.dart';
import 'package:plezy/media/finish_line.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/year_review.dart';

const _minute = Duration(minutes: 1);

WatchedTitle _film(
  String name, {
  DateTime? at,
  int minutes = 100,
  int year = 2010,
  List<String> genres = const ['Drama'],
  bool finished = true,
  Duration position = Duration.zero,
  int plays = 1,
}) => WatchedTitle(
  id: name,
  name: name,
  kind: MediaKind.movie,
  runtime: _minute * minutes,
  finished: finished,
  position: position,
  at: at,
  year: year,
  genres: genres,
  plays: plays,
);

WatchedTitle _episode(int number, {DateTime? at, int season = 1}) => WatchedTitle(
  id: 's${season}e$number',
  name: 'Part $number',
  kind: MediaKind.episode,
  runtime: _minute * 45,
  finished: true,
  at: at,
  seriesId: 'show',
  seriesName: 'Show',
  season: season,
  number: number,
);

SeriesProgress _show(List<int> seasons, {bool airing = false, bool played = true}) => SeriesProgress([
  for (final (index, episodes) in seasons.indexed)
    for (var number = 1; number <= episodes; number++)
      SeriesEpisode(id: 's${index + 1}e$number', season: index + 1, number: number, played: played),
], isAiring: airing);

void main() {
  Future<List<BadgeFind>> find(
    Set<BadgeKind> wanted,
    List<WatchedTitle> titles, {
    SeriesProgress? show,
    List<String>? asked,
    Set<String>? ruledOut,
  }) => BadgeFinder(
    WatchDiary(titles),
    progressOf: (id) async {
      asked?.add(id);
      return show!;
    },
    ruledOut: ruledOut,
  ).find(wanted);

  group('a season in a day', () {
    List<WatchedTitle> evening(int episodes, {Duration apart = const Duration(minutes: 46)}) => [
      for (var i = 0; i < episodes; i++) _episode(i + 1, at: DateTime(2026, 3, 7, 14).add(apart * i)),
    ];

    test('is earned with all of its episodes, and says with which series and when', () async {
      final found = await find({BadgeKind.seasonInADay}, evening(8), show: _show([8, 8]));
      expect(found.single.title, 'Show');
      expect(found.single.at, DateTime(2026, 3, 7, 14).add(const Duration(minutes: 46 * 7)));
    });

    test('is not while some are left, and is not asked about twice', () async {
      final asked = <String>[];
      final ruledOut = <String>{};
      final show = _show([10]);
      expect(await find({BadgeKind.seasonInADay}, evening(8), show: show, asked: asked, ruledOut: ruledOut), isEmpty);
      expect(await find({BadgeKind.seasonInADay}, evening(8), show: show, asked: asked, ruledOut: ruledOut), isEmpty);
      expect(asked, hasLength(1));
      expect(
        await find({BadgeKind.seasonInADay}, evening(10), show: show, asked: asked, ruledOut: ruledOut),
        hasLength(1),
      );
    });

    test('is not when it took longer, or was ticked off', () async {
      final asked = <String>[];
      expect(await find({BadgeKind.seasonInADay}, evening(8, apart: const Duration(hours: 4)), asked: asked), isEmpty);
      expect(
        await find({BadgeKind.seasonInADay}, evening(8, apart: const Duration(minutes: 1)), asked: asked),
        isEmpty,
      );
      // In one go: these have no date at all.
      expect(
        await find({BadgeKind.seasonInADay}, evening(8, apart: const Duration(seconds: 1)), asked: asked),
        isEmpty,
      );
      expect(asked, isEmpty);
    });

    test('takes more of the season that is still coming out', () async {
      expect(await find({BadgeKind.seasonInADay}, evening(4), show: _show([4], airing: true)), isEmpty);
      expect(await find({BadgeKind.seasonInADay}, evening(4), show: _show([4, 2], airing: true)), hasLength(1));
      expect(await find({BadgeKind.seasonInADay}, evening(8), show: _show([8], airing: true)), hasLength(1));
    });
  });

  test('three films count when they fit into a day', () async {
    List<WatchedTitle> films(Duration apart) => [
      for (var i = 0; i < 3; i++) _film('Film $i', at: DateTime(2026, 3, 7, 14).add(apart * i)),
    ];
    final found = await find({BadgeKind.tripleBill}, films(const Duration(hours: 3)));
    expect(found.single.title, 'Film 2');
    expect(await find({BadgeKind.tripleBill}, films(const Duration(hours: 13))), isEmpty);
    expect(await find({BadgeKind.tripleBill}, films(const Duration(minutes: 5))), isEmpty);
  });

  test('the hour decides between the owl, the hens and the light', () async {
    const wanted = {BadgeKind.nightOwl, BadgeKind.earlyBird, BadgeKind.lightsOn};
    Future<Set<BadgeKind>> at(int hour, {List<String> genres = const ['Drama']}) async => {
      for (final find in await find(wanted, [_film('Film', at: DateTime(2026, 3, 7, hour, 30), genres: genres)]))
        find.kind,
    };
    expect(await at(1), isEmpty);
    expect(await at(2), {BadgeKind.nightOwl});
    expect(await at(5), {BadgeKind.earlyBird});
    expect(await at(8), isEmpty);
    expect(await at(23, genres: const ['Horror']), isEmpty);
    expect(await at(0, genres: const ['Terror']), {BadgeKind.lightsOn});
    expect(await at(3, genres: const ['Horror']), {BadgeKind.nightOwl, BadgeKind.lightsOn});
  });

  test('looking into something for a moment is not watching it', () async {
    final glimpse = _film('Film', at: DateTime(2026, 3, 7, 3), finished: false, position: _minute * 4);
    final half = _film('Half', at: DateTime(2026, 3, 8, 3), finished: false, position: _minute * 40);
    expect(await find({BadgeKind.nightOwl}, [glimpse]), isEmpty);
    expect((await find({BadgeKind.nightOwl}, [glimpse, half])).single.title, 'Half');
  });

  test('films tell by their length and their year', () async {
    const wanted = {BadgeKind.ironBladder, BadgeKind.olderThanTv};
    final films = [
      _film('Short', at: DateTime(2026, 3, 1), minutes: 179, year: 1970),
      _film('Long', at: DateTime(2026, 3, 2), minutes: 180),
      _film('Old', year: 1969),
    ];
    final found = {for (final find in await find(wanted, films)) find.kind: find};
    expect(found[BadgeKind.ironBladder]!.title, 'Long');
    expect(found[BadgeKind.olderThanTv]!.title, 'Old');
    expect(found[BadgeKind.olderThanTv]!.at, isNull);
  });

  test('Christmas Day lasts until the night is over', () async {
    Future<int> at(DateTime time) async =>
        (await find({BadgeKind.hidingFromTheFamily}, [_film('Film', at: time)])).length;
    expect(await at(DateTime(2026, 12, 25, 2)), 0);
    expect(await at(DateTime(2026, 12, 25, 15)), 1);
    expect(await at(DateTime(2026, 12, 26, 1)), 1);
    expect(await at(DateTime(2026, 12, 26, 9)), 0);
  });

  test('a long series counts once it is over and all of it was watched', () async {
    List<WatchedTitle> seen({required bool dated}) => [
      for (var i = 0; i < 40; i++) _episode(i + 1, at: dated ? DateTime(2026, 1, 1, 21).add(Duration(days: i)) : null),
    ];
    const wanted = {BadgeKind.nowWhat};
    expect((await find(wanted, seen(dated: true), show: _show([40]))).single.at, DateTime(2026, 2, 9, 21));
    expect(await find(wanted, seen(dated: true), show: _show([40], airing: true)), isEmpty);
    expect(await find(wanted, seen(dated: true), show: _show([40], played: false)), isEmpty);
    final asked = <String>[];
    expect(await find(wanted, seen(dated: false), asked: asked), isEmpty);
    expect(await find(wanted, seen(dated: true).take(39).toList(), asked: asked), isEmpty);
    expect(asked, isEmpty);
  });

  test('what is counted shows how far it is', () async {
    final films = [
      for (var i = 0; i < 99; i++)
        _film(
          'Film $i',
          at: DateTime(2026, 1, 1).add(Duration(days: i)),
          genres: ['Genre ${i % 20}'],
        ),
      for (var i = 0; i < 9; i++) _film('Half $i', finished: false, position: _minute * 30, plays: i),
    ];
    final finder = BadgeFinder(WatchDiary(films), progressOf: (_) async => _show([]));
    expect(finder.counts[BadgeKind.popcornForDinner], 99);
    expect(finder.counts[BadgeKind.eatsAnything], 20);
    expect(finder.counts[BadgeKind.finishItTomorrow], 9);
    expect(finder.counts[BadgeKind.theUsual], 8);
    final found = await finder.find(finder.counts.keys.toSet());
    expect([for (final find in found) find.kind], [BadgeKind.eatsAnything]);
  });

  test('the usual is named', () async {
    final found = await find({BadgeKind.theUsual}, [_film('Again', plays: 10), _film('Once')]);
    expect(found.single.title, 'Again');
  });

  test('an empty history is no trouble', () async {
    expect(await find(BadgeKind.values.toSet(), const []), isEmpty);
  });
}
