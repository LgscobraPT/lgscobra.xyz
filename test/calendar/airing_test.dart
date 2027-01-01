import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/calendar/airing.dart';

CalendarAnime anime(int id, {bool movie = false, int? episodes, int popularity = 0}) => CalendarAnime(
  id: id,
  title: 'Anime $id',
  names: ['Anime $id'],
  state: AnimeState.airing,
  isMovie: movie,
  episodes: episodes,
  popularity: popularity,
);

/// A moment on the clock of Japan.
DateTime japan(int year, int month, int day, [int hour = 0, int minute = 0]) =>
    DateTime.utc(year, month, day, hour, minute).subtract(const Duration(hours: 9));

void main() {
  List<Airing> days(List<CalendarAnime> known, List<AiringEpisode> episodes) => airingsOf(
    episodes,
    animeOf: (id) => known.where((each) => each.id == id).firstOrNull,
    clock: CalendarClock.japan,
  );

  test('the clock of Japan shows the day it is there', () {
    final moment = DateTime.utc(2026, 12, 31, 15, 30);
    expect(CalendarClock.japan.read(moment), DateTime.utc(2027, 1, 1, 0, 30));
    expect(CalendarClock.japan.dayOf(moment), DateTime.utc(2027));
    expect(startInJapan(DateTime.utc(2027)), DateTime.utc(2026, 12, 31, 15));
  });

  test('a week starts on Monday, also across a new year', () {
    for (var day = 28; day <= 34; day++) {
      expect(weekOf(DateTime.utc(2026, 12, day)), DateTime.utc(2026, 12, 28));
    }
    expect(weekOf(DateTime.utc(2027, 1, 4)), DateTime.utc(2027, 1, 4));
  });

  test('a date known only in part comes after one that is known', () {
    final dates = [
      const RoughDate(2027),
      const RoughDate(2027, 4),
      const RoughDate(2027, 4, 2),
      const RoughDate(2026, 12, 31),
    ]..sort();
    expect(
      [for (final date in dates) date.toJson()],
      [
        [2026, 12, 31],
        [2027, 4, 2],
        [2027, 4],
        [2027],
      ],
    );
    expect(RoughDate.fromAniList({'year': null, 'month': null, 'day': null}), isNull);
    expect(RoughDate.fromAniList({'year': 2027, 'month': 4, 'day': null})!.exact, isNull);
  });

  test('episodes shown together are one entry, and the days are in order', () {
    final known = [anime(1, popularity: 5), anime(2, popularity: 9), anime(3, movie: true)];
    final found = days(known, [
      AiringEpisode(anime: 1, number: 2, at: japan(2027, 1, 2, 18, 30)),
      AiringEpisode(anime: 1, number: 1, at: japan(2027, 1, 2, 18)),
      AiringEpisode(anime: 1, number: 1, at: japan(2027, 1, 2, 18)),
      AiringEpisode(anime: 2, number: 7, at: japan(2027, 1, 2, 18)),
      AiringEpisode(anime: 3, number: 1, at: japan(2027, 1, 2)),
      AiringEpisode(anime: 2, number: 6, at: japan(2027, 1, 1, 23, 59)),
      AiringEpisode(anime: 99, number: 1, at: japan(2027, 1, 1)),
    ]);
    expect(
      [for (final each in found) '${each.key} ${each.numbers.length} on ${each.day.day}'],
      ['2/6 1 on 1', '3/1 1 on 2', '2/7 1 on 2', '1/1 2 on 2'],
    );
    expect(found.last.at, japan(2027, 1, 2, 18));
  });

  test('first and last episodes are told apart from films and single ones', () {
    final found = days(
      [anime(1, episodes: 12), anime(2, movie: true, episodes: 1), anime(3, episodes: 1), anime(4)],
      [
        AiringEpisode(anime: 1, number: 1, at: japan(2027, 1, 1)),
        AiringEpisode(anime: 1, number: 12, at: japan(2027, 3, 20)),
        AiringEpisode(anime: 2, number: 1, at: japan(2027, 1, 1)),
        AiringEpisode(anime: 3, number: 1, at: japan(2027, 1, 1, 9)),
        AiringEpisode(anime: 4, number: 30, at: japan(2027, 1, 1, 10)),
      ],
    );
    expect(
      {for (final each in found) each.key: (each.isPremiere, each.isFinale)},
      {
        '1/1': (true, false),
        '1/12': (false, true),
        '2/1': (false, false),
        '3/1': (false, false),
        '4/30': (false, false),
      },
    );
    expect(found.firstWhere((each) => each.anime.isMovie).hasHour, isFalse);
  });

  test('an anime from AniList is the same after it was kept', () {
    final read = CalendarAnime.fromAniList({
      'id': 21,
      'idMal': 21,
      'format': 'TV',
      'status': 'RELEASING',
      'episodes': null,
      'popularity': 7,
      'title': {'english': 'ONE PIECE', 'romaji': 'ONE PIECE', 'native': 'ワンピース'},
      'startDate': {'year': 1999, 'month': 10, 'day': 20},
      'coverImage': {'extraLarge': 'https://a/b.jpg', 'color': '#e49335'},
      'bannerImage': null,
      'nextAiringEpisode': {'airingAt': 1775375100, 'episode': 1181},
      'relations': {
        'edges': [
          {
            'relationType': 'SEQUEL',
            'node': {'id': 5, 'type': 'ANIME'},
          },
          {
            'relationType': 'SOURCE',
            'node': {'id': 6, 'type': 'MANGA'},
          },
        ],
      },
    })!;
    final kept = CalendarAnime.fromJson(jsonDecode(jsonEncode(read)) as Map<String, dynamic>)!;
    for (final each in [read, kept]) {
      expect(each.title, 'ONE PIECE');
      expect(each.state, AnimeState.airing);
      expect(each.color, 0xe49335);
      expect(each.sequels, [5]);
      expect(each.next!.number, 1181);
      expect(each.next!.at.millisecondsSinceEpoch, 1775375100000);
      expect(each.start!.toJson(), [1999, 10, 20]);
      expect(each.toEntry().ids.anilist, 21);
      expect(each.toEntry().anime, isTrue);
    }
    expect(
      CalendarAnime.fromAniList({
        'id': 1,
        'format': 'MUSIC',
        'title': {'romaji': 'Song'},
      }),
      isNull,
    );
  });
}
