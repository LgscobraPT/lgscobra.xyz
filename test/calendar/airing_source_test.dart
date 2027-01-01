import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/calendar/airing_source.dart';

import '../test_helpers/http_fixtures.dart';
import 'calendar_fakes.dart';

Map<String, Object?> media(int id, {String country = 'JP', bool adult = false, String format = 'TV'}) => {
  'id': id,
  'format': format,
  'status': 'RELEASING',
  'isAdult': adult,
  'countryOfOrigin': country,
  'title': {'romaji': 'Anime $id'},
  'startDate': {'year': 2027, 'month': 1, 'day': null},
};

void main() {
  late List<Map<String, dynamic>> questions;
  late List<Duration> waits;

  AniListAiring source(http.Response Function(Map<String, dynamic> variables) answer) => AniListAiring(
    client: MockClient((request) async {
      final variables = (jsonDecode(request.body) as Map<String, dynamic>)['variables'] as Map<String, dynamic>;
      questions.add(variables);
      return answer(variables);
    }),
    wait: (time) async => waits.add(time),
  );

  setUp(() {
    questions = [];
    waits = [];
  });

  test('goes through every page of the schedule, and keeps what Japan shows', () async {
    final at = japan(2027, 1, 2, 18);
    Map<String, Object?> row(Map<String, Object?> media, int episode) => {
      'airingAt': at.millisecondsSinceEpoch ~/ 1000,
      'episode': episode,
      'media': media,
    };
    final airing = source(
      (variables) => jsonResponse({
        'data': {
          'Page': {
            'pageInfo': {'hasNextPage': variables['page'] == 1},
            'airingSchedules': variables['page'] == 1
                ? [row(media(1), 3), row(media(2, country: 'CN'), 9)]
                : [row(media(3, adult: true), 1), row(media(1), 4)],
          },
        },
      }),
    );
    final all = await airing.between(japan(2027, 1, 1), japan(2027, 1, 8));
    expect([for (final episode in all.episodes) (episode.anime, episode.number, episode.at)], [(1, 3, at), (1, 4, at)]);
    expect(all.anime.single.title, 'Anime 1');
    expect(questions, hasLength(2));
    expect(questions.first.containsKey('ids'), isFalse);

    // What someone follows is shown wherever it was made.
    final some = await airing.between(japan(2027, 1, 1), japan(2027, 1, 8), ids: [1, 2, 3]);
    expect(some.episodes, hasLength(4));
  });

  test('waits when AniList has had enough, and then goes on', () async {
    var busy = true;
    final airing = source((variables) {
      if (busy) {
        busy = false;
        return http.Response('{}', 429, headers: const {'retry-after': '7'});
      }
      return jsonResponse({
        'data': {
          'Page': {
            'pageInfo': {'hasNextPage': false},
            'media': [media(1)],
          },
        },
      });
    });
    expect((await airing.about(ids: [1])).single.id, 1);
    expect(waits, [const Duration(seconds: 7)]);
  });

  test('a name counts only when it is the same and about as old', () async {
    final airing = source(
      (variables) => jsonResponse({
        'data': {
          'Page': {
            'media': [media(8, format: 'MOVIE'), media(9)],
          },
        },
      }),
    );
    expect((await airing.named('anime 9', movie: false))?.id, 9);
    expect((await airing.named('Anime 8', movie: true))?.id, 8);
    expect(await airing.named('Anime', movie: false), isNull);
    expect(await airing.named('Anime 9', year: 1998, movie: false), isNull);
  });
}
