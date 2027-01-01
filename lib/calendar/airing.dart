import 'package:flutter/foundation.dart';

import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../watchlist/watchlist_entry.dart';

/// Japan keeps one time all year, without summer time.
const _japan = Duration(hours: 9);

/// Whose clock the days and hours of the calendar are read from.
enum CalendarClock {
  japan,
  own;

  /// What this clock shows at [moment]. Comes as UTC so that no rule of a time
  /// zone touches it again: only its date and hour mean something.
  DateTime read(DateTime moment) => switch (this) {
    CalendarClock.japan => moment.toUtc().add(_japan),
    CalendarClock.own => _asUtc(moment.toLocal()),
  };

  static DateTime _asUtc(DateTime time) => DateTime.utc(time.year, time.month, time.day, time.hour, time.minute);

  /// The day this clock shows at [moment].
  DateTime dayOf(DateTime moment) => dateOnly(read(moment));
}

/// The day of [time], as midnight UTC, which is how the calendar counts days.
DateTime dateOnly(DateTime time) => DateTime.utc(time.year, time.month, time.day);

/// The Monday of the week [day] is in.
DateTime weekOf(DateTime day) => DateTime.utc(day.year, day.month, day.day - (day.weekday - DateTime.monday));

DateTime monthOf(DateTime day) => DateTime.utc(day.year, day.month);

/// The first moment of [day] in Japan.
DateTime startInJapan(DateTime day) => day.subtract(_japan);

/// A date that may be known only to the month or the year.
@immutable
class RoughDate implements Comparable<RoughDate> {
  const RoughDate(this.year, [this.month, this.day]);

  final int year;
  final int? month;
  final int? day;

  /// Null unless the day itself is known.
  DateTime? get exact => switch ((month, day)) {
    (final month?, final day?) => DateTime.utc(year, month, day),
    _ => null,
  };

  /// What is known less well comes after what is known better.
  int get _order => year * 10000 + (month ?? 99) * 100 + (day ?? 99);

  @override
  int compareTo(RoughDate other) => _order.compareTo(other._order);

  static RoughDate? fromAniList(Object? json) => switch (json) {
    {'year': final int year} => RoughDate(
      year,
      json['month'] as int?,
      json['month'] == null ? null : json['day'] as int?,
    ),
    _ => null,
  };

  List<int> toJson() => [year, ?month, ?day];

  static RoughDate? fromJson(Object? json) => switch (json) {
    [final int year] => RoughDate(year),
    [final int year, final int month] => RoughDate(year, month),
    [final int year, final int month, final int day] => RoughDate(year, month, day),
    _ => null,
  };
}

enum AnimeState { upcoming, airing, paused, over }

/// One anime, or one season of it, as it is released in Japan.
@immutable
class CalendarAnime {
  const CalendarAnime({
    required this.id,
    required this.title,
    required this.state,
    this.mal,
    this.names = const [],
    this.isMovie = false,
    this.isSpecial = false,
    this.cover,
    this.banner,
    this.color,
    this.start,
    this.episodes,
    this.popularity = 0,
    this.next,
    this.sequels,
  });

  /// Its number at AniList.
  final int id;
  final int? mal;
  final String title;

  /// Every name it goes by.
  final List<String> names;
  final AnimeState state;
  final bool isMovie;
  final bool isSpecial;
  final String? cover;

  /// A wide strip, 1900 by 400.
  final String? banner;

  /// The main colour of the cover, as 0xRRGGBB.
  final int? color;
  final RoughDate? start;

  /// How many there will be, once that is known.
  final int? episodes;
  final int popularity;
  final ({int number, DateTime at})? next;

  /// What continues the story; null while nobody asked.
  final List<int>? sequels;

  bool get isOver => state == AnimeState.over;

  /// This one with what [other] knows and it does not.
  CalendarAnime filledFrom(CalendarAnime? other) => other == null || sequels != null
      ? this
      : CalendarAnime(
          id: id,
          mal: mal ?? other.mal,
          title: title,
          names: names.isEmpty ? other.names : names,
          state: state,
          isMovie: isMovie,
          isSpecial: isSpecial,
          cover: cover ?? other.cover,
          banner: banner ?? other.banner,
          color: color ?? other.color,
          start: start ?? other.start,
          episodes: episodes ?? other.episodes,
          popularity: popularity,
          next: next ?? other.next,
          sequels: other.sequels,
        );

  /// The same title as an entry of the watchlist.
  WatchlistEntry toEntry() => WatchlistEntry(
    kind: isMovie ? MediaKind.movie : MediaKind.show,
    title: title,
    year: start?.year,
    ids: CatalogItemIds(anilist: id, mal: mal),
    posterUrl: cover,
    anime: true,
  );

  static CalendarAnime? fromAniList(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    final titles = json['title'];
    if (id is! int || titles is! Map) return null;
    final names = [
      for (final key in const ['english', 'romaji', 'native'])
        if (titles[key] case final String name when name.trim().isNotEmpty) name.trim(),
    ];
    final format = json['format'];
    if (names.isEmpty || format == 'MUSIC') return null;
    final images = json['coverImage'] as Map?;
    final edges = (json['relations'] as Map?)?['edges'];
    return CalendarAnime(
      id: id,
      mal: json['idMal'] as int?,
      title: names.first,
      names: names,
      state: switch (json['status']) {
        'RELEASING' => AnimeState.airing,
        'NOT_YET_RELEASED' => AnimeState.upcoming,
        'HIATUS' => AnimeState.paused,
        _ => AnimeState.over,
      },
      isMovie: format == 'MOVIE',
      isSpecial: format == 'SPECIAL' || format == 'OVA',
      cover: images?['extraLarge'] as String? ?? images?['large'] as String?,
      banner: json['bannerImage'] as String?,
      color: switch (images?['color']) {
        final String color when color.length == 7 => int.tryParse(color.substring(1), radix: 16),
        _ => null,
      },
      start: RoughDate.fromAniList(json['startDate']),
      episodes: json['episodes'] as int?,
      popularity: json['popularity'] as int? ?? 0,
      next: switch (json['nextAiringEpisode']) {
        {'airingAt': final int at, 'episode': final int number} => (number: number, at: _moment(at)),
        _ => null,
      },
      sequels: edges is! List
          ? null
          : [
              for (final edge in edges)
                if (edge case {'relationType': 'SEQUEL', 'node': {'id': final int sequel, 'type': 'ANIME'}}) sequel,
            ],
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'mal': ?mal,
    'n': names,
    's': state.name,
    if (isMovie) 'mv': 1,
    if (isSpecial) 'sp': 1,
    'c': ?cover,
    'b': ?banner,
    'cl': ?color,
    'd': ?start,
    'e': ?episodes,
    'p': popularity,
    if (next case final next?) 'x': [next.number, next.at.millisecondsSinceEpoch ~/ 1000],
    'q': ?sequels,
  };

  static CalendarAnime? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final names = (json['n'] as List?)?.whereType<String>().toList() ?? const [];
    if (json['id'] is! int || names.isEmpty) return null;
    return CalendarAnime(
      id: json['id'] as int,
      mal: json['mal'] as int?,
      title: names.first,
      names: names,
      state: AnimeState.values.asNameMap()[json['s']] ?? AnimeState.over,
      isMovie: json['mv'] == 1,
      isSpecial: json['sp'] == 1,
      cover: json['c'] as String?,
      banner: json['b'] as String?,
      color: json['cl'] as int?,
      start: RoughDate.fromJson(json['d']),
      episodes: json['e'] as int?,
      popularity: json['p'] as int? ?? 0,
      next: switch (json['x']) {
        [final int number, final int at] => (number: number, at: _moment(at)),
        _ => null,
      },
      sequels: (json['q'] as List?)?.whereType<int>().toList(),
    );
  }
}

DateTime _moment(int seconds) => DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

/// One episode and the moment it is first shown.
@immutable
class AiringEpisode {
  const AiringEpisode({required this.anime, required this.number, required this.at});

  /// The number of the anime at AniList.
  final int anime;
  final int number;
  final DateTime at;

  List<int> toJson() => [anime, number, at.millisecondsSinceEpoch ~/ 1000];

  static AiringEpisode? fromJson(Object? json) => switch (json) {
    [final int anime, final int number, final int at] => AiringEpisode(anime: anime, number: number, at: _moment(at)),
    _ => null,
  };
}

/// What one anime brings on one day: an episode, several shown together, or
/// the first day of a film.
@immutable
class Airing {
  const Airing({required this.anime, required this.numbers, required this.at, required this.day});

  final CalendarAnime anime;
  final List<int> numbers;

  /// When the first of them starts.
  final DateTime at;
  final DateTime day;

  /// A film opens on a day, not at an hour.
  bool get hasHour => !anime.isMovie;

  bool get isPremiere => numbers.first == 1 && !anime.isMovie && anime.episodes != 1;
  bool get isFinale => anime.episodes != null && anime.episodes! > 1 && numbers.last >= anime.episodes!;

  /// The day in Japan, which is the one databases file an episode under.
  DateTime get dayInJapan => CalendarClock.japan.dayOf(at);

  bool isOut(DateTime now) => !at.isAfter(now);

  String get key => '${anime.id}/${numbers.first}';
}

/// [episodes] as they fall on the days of [clock], the earliest first.
List<Airing> airingsOf(
  Iterable<AiringEpisode> episodes, {
  required CalendarAnime? Function(int id) animeOf,
  required CalendarClock clock,
}) {
  final grouped = <(int, DateTime), List<AiringEpisode>>{};
  for (final episode in episodes) {
    final anime = animeOf(episode.anime);
    if (anime == null) continue;
    // A film opens on its day in Japan, whatever the hour is elsewhere.
    final day = (anime.isMovie ? CalendarClock.japan : clock).dayOf(episode.at);
    final sameDay = grouped[(episode.anime, day)] ??= [];
    if (!sameDay.any((other) => other.number == episode.number)) sameDay.add(episode);
  }
  return [
    for (final MapEntry(key: (id, day), value: episodes) in grouped.entries)
      Airing(
        anime: animeOf(id)!,
        numbers: [for (final episode in episodes) episode.number]..sort(),
        at: episodes.map((episode) => episode.at).reduce((a, b) => a.isBefore(b) ? a : b),
        day: day,
      ),
  ]..sort((a, b) {
    final byDay = a.day.compareTo(b.day);
    if (byDay != 0) return byDay;
    if (a.hasHour != b.hasHour) return a.hasHour ? 1 : -1;
    final byHour = a.at.compareTo(b.at);
    return byHour != 0 ? byHour : b.anime.popularity.compareTo(a.anime.popularity);
  });
}
