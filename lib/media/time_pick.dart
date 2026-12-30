import 'dart:math' as math;

import '../i18n/server_names.dart';
import 'media_item.dart';
import 'media_item_types.dart';
import 'media_kind.dart';
import 'title_copies.dart';

/// What someone is in the mood for, told from the genres of a title.
enum Mood {
  anything(),
  laugh(wants: {'comedy', 'parody', 'stand-up'}, avoids: {'horror', 'thriller', 'war', 'suspense'}),
  cry(
    wants: {'drama'},
    avoids: {'comedy', 'horror', 'thriller', 'suspense', 'mystery', 'crime', 'action', 'action & adventure'},
  ),
  suspense(wants: {'thriller', 'suspense', 'mystery', 'crime', 'psychological'}, avoids: {'comedy', 'family', 'kids'}),
  action(wants: {'action', 'action & adventure', 'martial arts', 'war', 'western'}, avoids: {'kids'}),
  scare(wants: {'horror'}, avoids: {'comedy', 'family', 'kids'}),
  romance(wants: {'romance'}, avoids: {'horror'}),
  otherWorld(wants: {'science fiction', 'fantasy', 'sci-fi & fantasy'}, avoids: {'horror'}),
  family(wants: {'family', 'kids'}, avoids: {'horror', 'thriller', 'suspense', 'crime', 'war', 'war & politics'}),
  trueStory(
    wants: {'documentary', 'biography', 'history'},
    avoids: {'action', 'comedy', 'romance', 'horror', 'fantasy', 'science fiction'},
  );

  const Mood({this.wants = const {}, this.avoids = const {}});

  /// Genres by their common English name, in lower case.
  final Set<String> wants;
  final Set<String> avoids;

  /// How well a title with [genres] suits the mood, its main genre counting
  /// the most; null when it does not.
  double? suits(List<String> genres) {
    if (this == anything) return 0;
    if (genres.any(avoids.contains)) return null;
    final place = genres.indexWhere(wants.contains);
    return place < 0 ? null : math.max(0, 1.2 - place * 0.4);
  }
}

/// A film, or a series standing for its next episode, with what it takes to
/// tell whether it fits an evening.
class TimedTitle {
  TimedTitle({
    required this.id,
    required this.name,
    required this.kind,
    this.length = Duration.zero,
    this.position = Duration.zero,
    this.watched = false,
    this.rating,
    this.year,
    List<String> genres = const [],
  }) : genres = [for (final genre in genres) commonServerName(genre)];

  factory TimedTitle.of(MediaItem item) => TimedTitle(
    id: item.id,
    name: item.title ?? '',
    kind: item.kind,
    length: Duration(milliseconds: item.durationMs ?? 0),
    position: Duration(milliseconds: item.viewOffsetMs ?? 0),
    watched: item.isWatched,
    rating: item.rating,
    year: item.year,
    genres: item.genres ?? const [],
  );

  final String id;
  final String name;
  final MediaKind kind;

  /// Of the film, or of an episode of the series; zero when not known.
  final Duration length;

  /// Where a film that was started was left.
  final Duration position;
  final bool watched;
  final double? rating;
  final int? year;
  final List<String> genres;

  Duration get left => length > position ? length - position : length;
  bool get started => position > Duration.zero;
}

/// A server that can say how long everything it holds takes.
abstract interface class TimedTitlesSource {
  Future<List<TimedTitle>> fetchTimedTitles(List<String> libraryIds);

  /// The titles themselves, in the order of [ids].
  Future<List<MediaItem>> fetchTitlesById(List<String> ids);

  /// What playing a series starts: the episode under way, the next one, or
  /// the first.
  Future<MediaItem?> fetchEpisodeToPlay(String seriesId);
}

/// Something to watch that ends on time.
class TimePick {
  const TimePick({required this.item, required this.left, this.episodes = 1});

  /// [item] in [available], or null when it does not fit or its length is not
  /// known.
  static TimePick? of(MediaItem item, Duration available) {
    final length = Duration(milliseconds: item.durationMs ?? 0);
    if (length <= Duration.zero) return null;
    final position = Duration(milliseconds: item.viewOffsetMs ?? 0);
    final left = position > Duration.zero && position < length ? length - position : length;
    if (left > available) return null;
    // Further episodes are taken to be as long as this one.
    final more = item.isEpisode ? (available - left).inMilliseconds ~/ length.inMilliseconds : 0;
    return TimePick(item: item, left: left + length * more, episodes: 1 + more);
  }

  final MediaItem item;

  /// From pressing play to the end of the last of [episodes].
  final Duration left;
  final int episodes;

  bool get started => (item.viewOffsetMs ?? 0) > 0;
}

/// Films that end within [available] and suit [mood], best first.
///
/// A film that fills the time comes before one that leaves most of it over,
/// one that was started before a new one about as good, and one already seen
/// last of all.
/// [seed] decides among films about as good, so that asking again does not
/// give the same answer.
List<TimedTitle> filmsInTime(
  Iterable<TimedTitle> titles, {
  required Duration available,
  Mood mood = Mood.anything,
  int seed = 0,
}) {
  final scores = <TimedTitle, double>{};
  final names = <(String, int?)>{};
  for (final title in titles) {
    if (title.kind != MediaKind.movie || title.left <= Duration.zero || title.left > available) continue;
    final suits = mood.suits(title.genres);
    // The same film can be in two libraries.
    if (suits == null || !names.add((foldTitle(title.name), title.year))) continue;
    final filled = title.left.inSeconds / available.inSeconds;
    scores[title] =
        _worth(title, suits, seed) -
        math.max(0, 0.75 - filled) * 9 +
        (title.started
            ? 1.5
            : title.watched
            ? -9
            : 0);
  }
  return _bestFirst(scores);
}

/// Series to look for an episode in, best first. Those whose episodes are
/// known to be too long are left out.
List<TimedTitle> seriesInTime(
  Iterable<TimedTitle> titles, {
  required Duration available,
  Mood mood = Mood.anything,
  int seed = 0,
}) => _bestFirst({
  for (final title in titles)
    if (title.kind == MediaKind.show && !title.watched && title.length <= available)
      if (mood.suits(title.genres) case final suits?) title: _worth(title, suits, seed),
});

double _worth(TimedTitle title, double suits, int seed) {
  // Not Object.hash, which differs from one run of the app to the next.
  final own = title.id.codeUnits.fold<int>(seed, (value, unit) => (value * 31 + unit) & 0x3fffffff);
  return math.min(title.rating ?? 5.5, 8.5) + suits + math.Random(own).nextDouble() * 2.6;
}

List<TimedTitle> _bestFirst(Map<TimedTitle, double> scores) =>
    scores.keys.toList()..sort((a, b) => scores[b]!.compareTo(scores[a]!));

/// The least time that [mood] has a film for, or null when it has none.
Duration? shortestFilm(Iterable<TimedTitle> titles, Mood mood) {
  Duration? shortest;
  for (final title in titles) {
    if (title.kind != MediaKind.movie || title.left <= Duration.zero || mood.suits(title.genres) == null) continue;
    if (shortest == null || title.left < shortest) shortest = title.left;
  }
  return shortest;
}

/// Titles to stand along an evening, each at the time it ends, in that order
/// and at least [apart] from one another.
///
/// The first one chosen is the best that ends close to [around]; the others
/// follow from there to both sides.
List<TimePick> titlesAlong(
  Iterable<MediaItem> titles, {
  required Duration around,
  required Duration apart,
  required Duration most,
  int seed = 0,
}) {
  final scores = <TimePick, double>{};
  final names = <(String, int?)>{};
  for (final item in titles) {
    if (!item.isMovie && !item.isEpisode) continue;
    final title = TimedTitle.of(item);
    // The same film can be in two libraries, and a series is there once.
    if (title.left > most || !names.add((foldTitle(item.grandparentTitle ?? title.name), title.year))) continue;
    // One episode of it, not as many as there is time for.
    if (TimePick.of(item, title.left) case final pick?) {
      scores[pick] = _worth(title, 0, seed) - (title.watched ? 9 : 0);
    }
  }

  TimePick? best(Duration from, Duration to) {
    TimePick? found;
    for (final MapEntry(key: pick, value: score) in scores.entries) {
      if (pick.left < from || pick.left > to) continue;
      if (found == null || score > scores[found]!) found = pick;
    }
    return found;
  }

  const reach = Duration(minutes: 15);
  final first =
      best(around - reach * 0.5, around) ??
      best(around - reach, around) ??
      best(Duration.zero, around) ??
      best(around, most);
  if (first == null) return const [];
  final along = [first];
  while (true) {
    final from = along.last.left + apart;
    final next = best(from, from + reach) ?? best(from, most);
    if (next == null) break;
    along.add(next);
  }
  while (true) {
    final to = along.first.left - apart;
    final next = best(to - reach, to) ?? best(Duration.zero, to);
    if (next == null) break;
    along.insert(0, next);
  }
  return along;
}

/// Finds what to watch in the time there is: films, and episodes where there
/// are hardly any films that short.
class TimePicker {
  TimePicker({required this.source, required this.titles, this.underWay = const []});

  static const _most = 18;
  static const _enoughFilms = 5;
  static const _mostSeries = 6;

  final TimedTitlesSource source;
  final List<TimedTitle> titles;

  /// Episodes to go on with, as on the home page.
  final List<MediaItem> underWay;

  final Map<String, MediaItem> _films = {};
  final Map<String, Future<MediaItem?>> _episodes = {};

  /// Moods there is something for.
  late final List<Mood> moods = [
    for (final mood in Mood.values)
      if (titles.any((title) => mood.suits(title.genres) != null)) mood,
  ];

  Future<List<TimePick>> pick({required Duration available, Mood mood = Mood.anything, int seed = 0}) async {
    final films = filmsInTime(titles, available: available, mood: mood, seed: seed).take(_most).toList();
    final unknown = [
      for (final film in films)
        if (!_films.containsKey(film.id)) film.id,
    ];
    if (unknown.isNotEmpty) {
      for (final item in await source.fetchTitlesById(unknown)) {
        _films[item.id] = item;
      }
    }
    final found = [
      for (final film in films)
        if (_films[film.id] case final item?) ?TimePick.of(item, available),
    ];
    if (films.isNotEmpty && found.isEmpty) throw StateError('The server did not send the films it listed');
    if (found.length >= _enoughFilms) return found;

    final episodes = await _episodesInTime(available, mood, seed);
    bool fills(TimePick pick) => pick.left >= available * 0.6;
    return [...found.where(fills), ...episodes.underWay, ...found.where((pick) => !fills(pick)), ...episodes.others];
  }

  Future<({List<TimePick> underWay, List<TimePick> others})> _episodesInTime(
    Duration available,
    Mood mood,
    int seed,
  ) async {
    final genresOf = {for (final title in titles) title.id: title.genres};
    final goingOn = [
      for (final episode in underWay)
        if (episode.isEpisode && mood.suits(genresOf[episode.grandparentId] ?? const []) != null)
          ?TimePick.of(episode, available),
    ];
    final taken = {for (final pick in goingOn) pick.item.grandparentId};
    final series = seriesInTime(
      titles,
      available: available,
      mood: mood,
      seed: seed,
    ).where((series) => !taken.contains(series.id)).take(_mostSeries);
    final next = await Future.wait([for (final one in series) _episodes[one.id] ??= source.fetchEpisodeToPlay(one.id)]);
    return (
      underWay: goingOn,
      others: [
        for (final episode in next)
          if (episode != null) ?TimePick.of(episode, available),
      ],
    );
  }
}
