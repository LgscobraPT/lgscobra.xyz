import 'media_kind.dart';
import 'title_copies.dart';
import 'viewing_pace.dart';

/// One film or episode as a profile's history has it.
class WatchedTitle {
  const WatchedTitle({
    required this.id,
    required this.name,
    required this.kind,
    required this.runtime,
    required this.finished,
    this.position = Duration.zero,
    this.at,
    this.year,
    this.plays = 1,
    this.favorite = false,
    this.rating,
    this.genres = const [],
    this.seriesId,
    this.seriesName,
    this.season,
    this.number,
  });

  final String id;
  final String name;
  final MediaKind kind;
  final Duration runtime;
  final bool finished;

  /// Where an unfinished one was left.
  final Duration position;

  /// When it was last watched, in local time; null when nobody knows.
  final DateTime? at;
  final int? year;
  final int plays;
  final bool favorite;
  final double? rating;

  /// Of an episode: its series' genres.
  final List<String> genres;
  final String? seriesId;
  final String? seriesName;
  final int? season;
  final int? number;

  Duration get watched => finished ? runtime : position;

  /// What has to be watched for a title to count: opened by mistake it does
  /// not. The server's add-on goes by the same rule (Glances.cs).
  static const _enough = Duration(minutes: 5);
  static const _enoughShare = 0.1;

  bool get counts {
    if (finished) return true;
    final share = runtime * _enoughShare;
    return watched > Duration.zero && watched >= (runtime > Duration.zero && share < _enough ? share : _enough);
  }

  WatchedTitle withoutDate() => WatchedTitle(
    id: id,
    name: name,
    kind: kind,
    runtime: runtime,
    finished: finished,
    position: position,
    year: year,
    plays: plays,
    favorite: favorite,
    rating: rating,
    genres: genres,
    seriesId: seriesId,
    seriesName: seriesName,
    season: season,
    number: number,
  );

  /// The same for two copies of one title, which a server files as two items
  /// with one watch state.
  Object get _copyKey => kind == MediaKind.episode
      ? (seriesName == null || season == null || number == null)
            ? id
            : (foldTitle(seriesName!), season, number, foldTitle(name))
      : (foldTitle(name), year);
}

class ReviewedSeries {
  ReviewedSeries._(this.id, this.name);

  final String id;
  final String name;
  int episodes = 0;
  Duration watched = Duration.zero;
}

/// Everything a profile has watched, to be looked at a year at a time.
class WatchDiary {
  WatchDiary(Iterable<WatchedTitle> titles) : titles = _tidy(titles);

  final List<WatchedTitle> titles;

  /// Years with something in them, latest first.
  late final List<int> years = {for (final title in titles) ?title.at?.year}.toList()..sort((a, b) => b.compareTo(a));

  /// The year to open with: the one just ended through January, else the
  /// current one, else the latest there is. Null when no date is known.
  int? yearToShow(DateTime now) {
    final wanted = now.month == 1 ? now.year - 1 : now.year;
    return years.contains(wanted) ? wanted : years.firstOrNull;
  }

  static List<WatchedTitle> _tidy(Iterable<WatchedTitle> titles) {
    final copies = <Object, WatchedTitle>{};
    for (final title in titles) {
      if (!title.counts) continue;
      final known = copies[title._copyKey];
      if (known == null || _isBetter(title, known)) copies[title._copyKey] = title;
    }
    final dated = [
      for (final title in copies.values)
        if (title.at != null) title,
    ]..sort((a, b) => a.at!.compareTo(b.at!));
    final tidy = [
      for (final title in copies.values)
        if (title.at == null) title,
    ];
    // The date of titles marked in one go is that of the marking.
    for (final (:start, :end, :marked) in markedTogether([for (final title in dated) title.at!])) {
      for (final title in dated.getRange(start, end)) {
        tidy.add(marked ? title.withoutDate() : title);
      }
    }
    return tidy;
  }

  static bool _isBetter(WatchedTitle a, WatchedTitle b) {
    if (a.finished != b.finished) return a.finished;
    return b.at == null ? a.at != null : a.at != null && a.at!.isAfter(b.at!);
  }
}

/// What a year of a [WatchDiary] adds up to; all of it when [year] is null.
class YearReview {
  YearReview._({
    required this.year,
    required this.watched,
    required this.films,
    required this.episodes,
    required this.months,
    required this.topFilms,
    required this.topSeries,
    required this.genres,
  });

  factory YearReview.of(WatchDiary diary, {int? year}) {
    final titles = [
      for (final title in diary.titles)
        if (year == null || title.at?.year == year) title,
    ];
    var watched = Duration.zero;
    final months = List.filled(12, Duration.zero);
    final films = <WatchedTitle>[];
    final series = <String, ReviewedSeries>{};
    final genres = <String, Duration>{};
    var episodes = 0;
    for (final title in titles) {
      watched += title.watched;
      if (title.at case final at?) months[at.month - 1] += title.watched;
      for (final genre in title.genres) {
        genres[genre] = (genres[genre] ?? Duration.zero) + title.watched;
      }
      if (title.kind == MediaKind.movie) {
        if (title.finished) films.add(title);
        continue;
      }
      if (title.finished) episodes++;
      if (title case WatchedTitle(:final seriesId?, :final seriesName?)) {
        final entry = series.putIfAbsent(foldTitle(seriesName), () => ReviewedSeries._(seriesId, seriesName));
        entry.watched += title.watched;
        if (title.finished) entry.episodes++;
      }
    }
    films.sort(_byLiking);
    final ranked = genres.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return YearReview._(
      year: year,
      watched: watched,
      films: films.length,
      episodes: episodes,
      months: months,
      topFilms: films.take(shown).toList(),
      topSeries: (series.values.toList()..sort((a, b) => b.watched.compareTo(a.watched))).take(shown).toList(),
      genres: [
        for (final MapEntry(:key, :value) in ranked.take(shown))
          if (value > Duration.zero) (name: key, watched: value),
      ],
    );
  }

  /// How many films, series and genres make the list.
  static const shown = 5;

  final int? year;
  final Duration watched;

  /// Films finished; an episode counts under [episodes].
  final int films;
  final int episodes;

  /// Watched in each month, January first.
  final List<Duration> months;
  final List<WatchedTitle> topFilms;
  final List<ReviewedSeries> topSeries;
  final List<({String name, Duration watched})> genres;

  bool get isEmpty => films == 0 && episodes == 0 && watched < const Duration(minutes: 1);

  /// January is 0. Null without a dated title.
  int? get busiestMonth {
    var best = 0;
    for (var month = 1; month < months.length; month++) {
      if (months[month] > months[best]) best = month;
    }
    return months[best] > Duration.zero ? best : null;
  }

  /// A film is seen once or twice, so how often says little: what the viewer
  /// marked as a favourite leads, then what they came back to.
  static int _byLiking(WatchedTitle a, WatchedTitle b) {
    if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
    if (a.plays != b.plays) return b.plays.compareTo(a.plays);
    final rating = (b.rating ?? 0).compareTo(a.rating ?? 0);
    return rating != 0 ? rating : a.name.compareTo(b.name);
  }
}
