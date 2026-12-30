import '../i18n/server_names.dart';
import '../media/finish_line.dart';
import '../media/media_kind.dart';
import '../media/viewing_pace.dart';
import '../media/year_review.dart';
import 'badge_case.dart';
import 'badge_kind.dart';

/// Tells which badges someone has earned from what they have watched.
///
/// The server knows one date for each title, the last. So an evening can get
/// lost when a title is seen again, but none is made up. Titles marked as
/// watched in one go carry no date in a [WatchDiary] and earn nothing that
/// depends on one.
class BadgeFinder {
  BadgeFinder(this._diary, {required this._progressOf, Set<String>? ruledOut}) : _ruledOut = ruledOut ?? {};

  final WatchDiary _diary;

  /// All episodes there are of a series, and which of them were watched.
  final Future<SeriesProgress> Function(String seriesId) _progressOf;

  /// What was asked about before and is no badge. It is not asked again until
  /// more of it was watched.
  final Set<String> _ruledOut;

  static const _day = Duration(hours: 24);
  static const _longFilm = Duration(hours: 3);
  static const _longSeries = 40;
  static const _firstModernYear = 1970;

  /// Below this it was opened, not watched.
  static const _aWhile = Duration(minutes: 10);

  /// Shorter ones are no feat. While a series is still being made, its latest
  /// season has to be longer still: it may not be all there.
  static const _shortestSeason = 3;
  static const _shortestOpenSeason = 6;

  /// A history can hold many beginnings of a season; the rest waits for the
  /// next time.
  static const _mostQuestions = 6;

  late final List<WatchedTitle> _dated = [
    for (final title in _diary.titles)
      if (title.at != null) title,
  ]..sort((a, b) => a.at!.compareTo(b.at!));

  /// How far the counted ones are.
  late final Map<BadgeKind, int> counts = {
    BadgeKind.popcornForDinner: _diary.titles.where(_isSeenFilm).length,
    BadgeKind.eatsAnything: {
      for (final title in _diary.titles)
        if (title.finished) ...title.genres.map(commonServerName),
    }.length,
    BadgeKind.finishItTomorrow: _diary.titles.where((title) => !title.finished).length,
    BadgeKind.theUsual: _mostPlayed?.plays ?? 0,
  };

  late final WatchedTitle? _mostPlayed = _diary.titles.fold(
    null,
    (most, title) => most == null || title.plays > most.plays ? title : most,
  );

  static bool _isSeenFilm(WatchedTitle title) => title.kind == MediaKind.movie && title.finished;

  /// Those of [wanted] that were earned.
  Future<List<BadgeFind>> find(Set<BadgeKind> wanted) async => [
    for (final kind in wanted)
      ?switch (kind) {
        BadgeKind.seasonInADay => await _seasonInADay(),
        BadgeKind.nowWhat => await _longSeriesDone(),
        BadgeKind.tripleBill => _tripleBill(),
        BadgeKind.nightOwl => _first(kind, (title) => _between(title, 2, 5)),
        BadgeKind.earlyBird => _first(kind, (title) => _between(title, 5, 8)),
        BadgeKind.lightsOn => _first(kind, (title) => _between(title, 0, 5) && _isHorror(title)),
        BadgeKind.ironBladder => _first(kind, (title) => _isSeenFilm(title) && title.runtime >= _longFilm),
        BadgeKind.olderThanTv => _anyFilm(kind, (film) => film.year != null && film.year! < _firstModernYear),
        BadgeKind.hidingFromTheFamily => _first(kind, _atChristmas),
        BadgeKind.theUsual when counts[kind]! >= kind.goal! => (
          kind: kind,
          at: _mostPlayed!.at,
          title: _nameOf(_mostPlayed),
        ),
        BadgeKind.popcornForDinner || BadgeKind.eatsAnything || BadgeKind.finishItTomorrow
            when counts[kind]! >= kind.goal! =>
          (kind: kind, at: _dated.lastOrNull?.at, title: null),
        _ => null,
      },
  ];

  /// An episode by itself says little.
  static String _nameOf(WatchedTitle title) => title.seriesName ?? title.name;

  BadgeFind? _first(BadgeKind kind, bool Function(WatchedTitle title) test) {
    final title = _dated.where((title) => title.watched >= _aWhile && test(title)).firstOrNull;
    return title == null ? null : (kind: kind, at: title.at, title: _nameOf(title));
  }

  /// Also one nobody knows the date of.
  BadgeFind? _anyFilm(BadgeKind kind, bool Function(WatchedTitle film) test) {
    final film = _dated.followedBy(_diary.titles).where((title) => _isSeenFilm(title) && test(title)).firstOrNull;
    return film == null ? null : (kind: kind, at: film.at, title: film.name);
  }

  static bool _between(WatchedTitle title, int from, int to) => title.at!.hour >= from && title.at!.hour < to;

  static bool _isHorror(WatchedTitle title) => title.genres.any((genre) => commonServerName(genre) == 'horror');

  static bool _atChristmas(WatchedTitle title) {
    final day = viewingDay(title.at!);
    return day.month == DateTime.december && day.day == 25;
  }

  BadgeFind? _tripleBill() {
    const films = 3;
    final seen = _dated.where(_isSeenFilm).toList();
    for (var end = films; end <= seen.length; end++) {
      final run = seen.sublist(end - films, end);
      if (_withinADay(run)) return (kind: BadgeKind.tripleBill, at: run.last.at, title: run.last.name);
    }
    return null;
  }

  /// Whether [run], in order, fits into a day and was sat through rather than
  /// ticked off: the times are those of the start or of the end, so what lies
  /// between them is at least all but the longest. Some of it may have been
  /// skipped or played faster.
  static bool _withinADay(List<WatchedTitle> run) {
    final took = run.last.at!.difference(run.first.at!);
    if (took > _day) return false;
    var length = Duration.zero;
    var longest = Duration.zero;
    for (final title in run) {
      length += title.runtime;
      if (title.runtime > longest) longest = title.runtime;
    }
    return took >= (length - longest) * 0.4;
  }

  Future<BadgeFind?> _seasonInADay() async {
    final seasons = <(String, int), List<WatchedTitle>>{};
    for (final title in _dated) {
      if (title case WatchedTitle(finished: true, :final seriesId?, :final season?, number: _?) when season > 0) {
        (seasons[(seriesId, season)] ??= []).add(title);
      }
    }
    final candidates = [
      for (final MapEntry(key: (series, season), :value) in seasons.entries)
        if (value.length >= _shortestSeason && _isFromTheStart(value) && _withinADay(value))
          (series: series, season: season, episodes: value),
    ]..sort((a, b) => b.episodes.last.at!.compareTo(a.episodes.last.at!));
    var questions = 0;
    for (final (:series, :season, :episodes) in candidates) {
      final question = 'season/$series/$season/${episodes.length}';
      if (_ruledOut.contains(question)) continue;
      if (questions++ == _mostQuestions) break;
      final progress = await _progressOf(series);
      final whole = progress.episodes.where((episode) => episode.season == season).length;
      final isLatest = !progress.episodes.any((episode) => (episode.season ?? 0) > season);
      final least = progress.isAiring && isLatest ? _shortestOpenSeason : _shortestSeason;
      if (whole >= least && episodes.length >= whole) {
        return (kind: BadgeKind.seasonInADay, at: episodes.last.at, title: episodes.last.seriesName);
      }
      _ruledOut.add(question);
    }
    return null;
  }

  /// Without a hole: the first, the second and so on.
  static bool _isFromTheStart(List<WatchedTitle> episodes) {
    final numbers = {for (final episode in episodes) episode.number!};
    return numbers.length == episodes.length && numbers.every((number) => number >= 1 && number <= episodes.length);
  }

  Future<BadgeFind?> _longSeriesDone() async {
    final series = <String, List<WatchedTitle>>{};
    for (final title in _diary.titles) {
      if (title case WatchedTitle(finished: true, :final seriesId?)) (series[seriesId] ??= []).add(title);
    }
    var questions = 0;
    for (final MapEntry(key: id, value: seen) in series.entries) {
      if (seen.length < _longSeries) continue;
      final dates = [for (final title in seen) ?title.at]..sort();
      // Most of it has to have been watched, not marked in one go.
      if (dates.length * 2 < seen.length) continue;
      final question = 'series/$id/${seen.length}';
      if (_ruledOut.contains(question)) continue;
      if (questions++ == _mostQuestions) break;
      final progress = await _progressOf(id);
      if (!progress.isAiring &&
          progress.episodes.length >= _longSeries &&
          progress.episodes.every((episode) => episode.played)) {
        return (kind: BadgeKind.nowWhat, at: dates.last, title: seen.first.seriesName);
      }
      _ruledOut.add(question);
    }
    return null;
  }
}
