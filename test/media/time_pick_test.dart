import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/time_pick.dart';

import '../test_helpers/media_items.dart';

TimedTitle _film(
  String id,
  int minutes, {
  List<String> genres = const ['Drama'],
  double rating = 7,
  int position = 0,
  bool watched = false,
}) => TimedTitle(
  id: id,
  name: 'Film $id',
  kind: MediaKind.movie,
  length: Duration(minutes: minutes),
  position: Duration(minutes: position),
  watched: watched,
  rating: rating,
  genres: genres,
);

TimedTitle _series(String id, {List<String> genres = const ['Drama'], int minutes = 0}) => TimedTitle(
  id: id,
  name: 'Series $id',
  kind: MediaKind.show,
  length: Duration(minutes: minutes),
  genres: genres,
);

MediaItem _episode(String series, int minutes, {int position = 0}) => testMediaItem(
  id: 'next-$series',
  kind: MediaKind.episode,
  grandparentId: series,
  grandparentTitle: 'Series $series',
  durationMs: Duration(minutes: minutes).inMilliseconds,
  viewOffsetMs: position == 0 ? null : Duration(minutes: position).inMilliseconds,
);

class _Server implements TimedTitlesSource {
  _Server(this.titles, {this.episodeMinutes = const {}, this.answers = true});

  final List<TimedTitle> titles;
  final Map<String, int> episodeMinutes;
  final bool answers;
  final List<String> asked = [];

  @override
  Future<List<TimedTitle>> fetchTimedTitles(List<String> libraryIds) async => titles;

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async {
    asked.addAll(ids);
    return [
      if (answers)
        for (final title in titles)
          if (ids.contains(title.id))
            testMediaItem(
              id: title.id,
              durationMs: title.length.inMilliseconds,
              viewOffsetMs: title.position.inMilliseconds,
            ),
    ];
  }

  @override
  Future<MediaItem?> fetchEpisodeToPlay(String seriesId) async {
    asked.add(seriesId);
    final minutes = episodeMinutes[seriesId];
    return minutes == null ? null : _episode(seriesId, minutes);
  }
}

void main() {
  const evening = Duration(minutes: 90);
  List<String> ids(List<TimedTitle> titles) => [for (final title in titles) title.id];
  List<String> picked(List<TimePick> picks) => [for (final pick in picks) pick.item.id];

  group('films', () {
    test('never run past the time there is', () {
      final films = [for (var minutes = 20; minutes < 240; minutes += 7) _film('$minutes', minutes)];
      for (final available in const [Duration(minutes: 30), evening, Duration(hours: 3)]) {
        for (var seed = 0; seed < 20; seed++) {
          final found = filmsInTime(films, available: available, seed: seed);
          expect(found, isNotEmpty);
          expect(found.every((film) => film.left <= available), isTrue);
        }
      }
      // To the minute still counts as on time, unknown lengths do not.
      expect(ids(filmsInTime([_film('exact', 90), _film('unknown', 0)], available: evening)), ['exact']);
    });

    test('one that fills the time comes before one that leaves most of it over', () {
      for (var seed = 0; seed < 20; seed++) {
        final found = filmsInTime([_film('short', 25), _film('full', 85)], available: evening, seed: seed);
        expect(ids(found), ['full', 'short']);
      }
    });

    test('one that was started counts only what is left of it, and goes first', () {
      for (var seed = 0; seed < 20; seed++) {
        final found = filmsInTime(
          [_film('new', 44), _film('started', 150, position: 110)],
          available: const Duration(minutes: 45),
          seed: seed,
        );
        expect(ids(found), ['started', 'new']);
        expect(found.first.left, const Duration(minutes: 40));
      }
    });

    test('one already seen waits until the others have had their turn', () {
      for (var seed = 0; seed < 20; seed++) {
        final found = filmsInTime(
          [_film('seen', 88, rating: 9, watched: true), _film('new', 60, rating: 5)],
          available: evening,
          seed: seed,
        );
        expect(ids(found), ['new', 'seen']);
      }
    });

    test('asking again brings another order, the same seed the same one', () {
      final films = [for (var i = 0; i < 12; i++) _film('$i', 80 + i % 3)];
      final first = ids(filmsInTime(films, available: evening, seed: 1));
      expect(ids(filmsInTime(films, available: evening, seed: 1)), first);
      expect(
        {for (var seed = 0; seed < 12; seed++) ids(filmsInTime(films, available: evening, seed: seed)).first}.length,
        greaterThan(2),
      );
    });

    test('the same film in two libraries is one answer', () {
      final twice = [
        for (final id in ['a', 'b'])
          TimedTitle(id: id, name: 'Twice', kind: MediaKind.movie, length: const Duration(minutes: 80), year: 2020),
      ];
      expect(filmsInTime(twice, available: evening), hasLength(1));
    });
  });

  group('moods', () {
    bool suits(Mood mood, List<String> genres) => mood.suits(_film('x', 90, genres: genres).genres) != null;

    test('go by the genres, in whichever language the server has them', () {
      expect(suits(Mood.laugh, ['Comedy', 'Drama']), isTrue);
      expect(suits(Mood.laugh, ['Comédia']), isTrue);
      expect(suits(Mood.laugh, ['Comedy', 'Horror']), isFalse);
      expect(suits(Mood.cry, ['Drama']), isTrue);
      expect(suits(Mood.cry, ['Drama', 'Comedy']), isFalse);
      expect(suits(Mood.otherWorld, ['Sci-Fi']), isTrue);
      expect(suits(Mood.otherWorld, ['Ficção científica']), isTrue);
      expect(suits(Mood.trueStory, ['Documentário']), isTrue);
    });

    test('a family film is not one that frightens', () {
      expect(suits(Mood.family, ['Animation', 'Family']), isTrue);
      expect(suits(Mood.family, ['Família', 'Terror']), isFalse);
      // Drawn does not mean meant for children.
      expect(suits(Mood.family, ['Animation', 'Action']), isFalse);
    });

    test('anything takes everything, a title without genres too', () {
      expect(suits(Mood.anything, const []), isTrue);
      expect(
        [
          for (final mood in Mood.values)
            if (suits(mood, const [])) mood,
        ],
        [Mood.anything],
      );
    });

    test('the shortest film of a mood says how much time it takes', () {
      final films = [
        _film('a', 100, genres: ['Romance']),
        _film('b', 95, genres: ['Romance']),
        _film('c', 60),
      ];
      expect(shortestFilm(films, Mood.romance), const Duration(minutes: 95));
      expect(shortestFilm(films, Mood.scare), isNull);
    });
  });

  group('a pick', () {
    test('of an episode says how many of them fit', () {
      final two = TimePick.of(_episode('s', 40), evening)!;
      expect((two.episodes, two.left), (2, const Duration(minutes: 80)));
      final rest = TimePick.of(_episode('s', 40, position: 30), evening)!;
      expect((rest.episodes, rest.left, rest.started), (3, evening, true));
      expect(TimePick.of(_episode('s', 91), evening), isNull);
    });

    test('is a film while there are enough of them', () async {
      final server = _Server([for (var i = 0; i < 6; i++) _film('$i', 85), _series('s')], episodeMinutes: {'s': 20});
      final picks = await TimePicker(source: server, titles: server.titles).pick(available: evening);
      expect(picks.every((pick) => pick.item.kind == MediaKind.movie), isTrue);
      expect(server.asked, isNot(contains('s')));
    });

    test('is an episode where hardly any film is that short, the series under way first', () async {
      final server = _Server(
        [_film('short', 12), _series('new'), _series('long'), _series('mine'), _series('done')],
        episodeMinutes: {'new': 25, 'long': 55, 'mine': 24},
      );
      final picker = TimePicker(source: server, titles: server.titles, underWay: [_episode('mine', 24)]);
      expect(picked(await picker.pick(available: const Duration(minutes: 30))), ['next-mine', 'short', 'next-new']);
      expect(server.asked, isNot(contains('mine')));
      // Nothing is asked for twice.
      server.asked.clear();
      await picker.pick(available: const Duration(minutes: 30), seed: 4);
      expect(server.asked, isEmpty);
    });

    test('keeps to the mood for episodes as well', () async {
      final server = _Server(
        [
          _series('funny', genres: ['Comedy']),
          _series('sad'),
          _series('mine'),
        ],
        episodeMinutes: {'funny': 22, 'sad': 22},
      );
      final picker = TimePicker(source: server, titles: server.titles, underWay: [_episode('mine', 24)]);
      expect(picked(await picker.pick(available: evening, mood: Mood.laugh)), ['next-funny']);
      expect(picker.moods, [Mood.anything, Mood.laugh, Mood.cry]);
    });

    test('a server that lists films and does not send them is a failure, not an empty evening', () {
      final server = _Server([_film('a', 80)], answers: false);
      expect(TimePicker(source: server, titles: server.titles).pick(available: evening), throwsStateError);
    });
  });
}
