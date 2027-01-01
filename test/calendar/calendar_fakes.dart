import 'package:plezy/alerts/episode_alerts.dart';
import 'package:plezy/alerts/episode_numbers.dart';
import 'package:plezy/calendar/airing.dart';
import 'package:plezy/calendar/airing_source.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/models/trackers/fribb_mapping_row.dart';
import 'package:plezy/services/trackers/fribb_index.dart';
import 'package:plezy/watchlist/library_titles.dart';

/// A moment on the clock of Japan.
DateTime japan(int year, int month, int day, [int hour = 0, int minute = 0]) =>
    DateTime.utc(year, month, day, hour, minute).subtract(const Duration(hours: 9));

/// A schedule made up by the test.
class FakeAiring implements AiringSource {
  final Map<int, CalendarAnime> anime = {};
  final List<AiringEpisode> episodes = [];
  final List<String> asked = [];
  bool offline = false;

  /// Runs while an answer is on its way.
  void Function()? meanwhile;

  CalendarAnime add(
    int id,
    String title, {
    AnimeState state = AnimeState.airing,
    bool movie = false,
    int? mal,
    List<int> sequels = const [],
    RoughDate? start,
    int? count,
    int popularity = 0,
    Map<int, DateTime> shown = const {},
    ({int number, DateTime at})? next,
  }) {
    for (final MapEntry(key: number, value: at) in shown.entries) {
      episodes.add(AiringEpisode(anime: id, number: number, at: at));
    }
    return anime[id] = CalendarAnime(
      id: id,
      title: title,
      names: [title],
      state: state,
      isMovie: movie,
      mal: mal,
      sequels: sequels,
      start: start,
      episodes: count,
      popularity: popularity,
      next: next,
    );
  }

  Future<void> _answer(String question) async {
    asked.add(question);
    await Future<void>.delayed(Duration.zero);
    meanwhile?.call();
    meanwhile = null;
    if (offline) throw StateError('AniList is not there');
  }

  @override
  Future<List<CalendarAnime>> about({
    List<int> ids = const [],
    List<int> malIds = const [],
    bool runningOnly = false,
  }) async {
    await _answer('about');
    return [
      for (final each in anime.values)
        if (ids.contains(each.id) || each.mal != null && malIds.contains(each.mal))
          if (!runningOnly || !each.isOver) each,
    ];
  }

  @override
  Future<AiringPage> between(DateTime from, DateTime to, {List<int>? ids}) async {
    await _answer(ids == null ? 'all' : 'some');
    final found = [
      for (final each in episodes)
        if (each.at.isAfter(from) && each.at.isBefore(to) && (ids == null || ids.contains(each.anime))) each,
    ];
    return (
      // The schedule says nothing of sequels.
      anime: [
        for (final id in {for (final each in found) each.anime}) _plain(anime[id]!),
      ],
      episodes: found,
    );
  }

  static CalendarAnime _plain(CalendarAnime anime) => CalendarAnime(
    id: anime.id,
    title: anime.title,
    names: anime.names,
    state: anime.state,
    isMovie: anime.isMovie,
    mal: anime.mal,
    start: anime.start,
    episodes: anime.episodes,
    popularity: anime.popularity,
  );

  @override
  Future<CalendarAnime?> named(String name, {int? year, required bool movie}) async {
    await _answer('named');
    return anime.values.where((each) => each.title == name && each.isMovie == movie).firstOrNull;
  }
}

/// The list that says which number belongs to which.
class FakeMappings implements FribbMappingLookup {
  final List<FribbMappingRow> rows = [];

  @override
  Future<List<FribbMappingRow>> lookup({
    required bool movie,
    int? anidbId,
    int? tvdbId,
    int? tmdbId,
    String? imdbId,
  }) async => [
    for (final row in rows)
      if (tvdbId != null && row.tvdbId == tvdbId || tmdbId != null && row.tmdbIdFor(movie: movie) == tmdbId) row,
  ];

  @override
  Future<FribbMappingRow?> lookupByMal(int malId) async => rows.where((row) => row.malId == malId).firstOrNull;
}

class FakeServer implements LibraryTitlesSource, EpisodeSource {
  final List<LibraryTitle> titles = [];
  final Map<String, List<DateTime?>> aired = {};

  void has(String name, {CatalogItemIds ids = const CatalogItemIds(), List<DateTime?> episodes = const []}) {
    titles.add(LibraryTitle(id: name, kind: MediaKind.show, names: [name], ids: ids));
    aired[name] = episodes;
  }

  @override
  Future<List<LibraryTitle>> fetchLibraryTitles() async => titles;

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => const [];

  @override
  Future<Map<String, String>> fetchSeriesMarks(List<String> seriesIds) async => const {};

  @override
  Future<List<ServerEpisode>> fetchEpisodesOf(String seriesId) async => [
    for (final (index, day) in (aired[seriesId] ?? const []).indexed)
      ServerEpisode(id: '$seriesId ${index + 1}', season: 1, number: index + 1, aired: day),
  ];
}
