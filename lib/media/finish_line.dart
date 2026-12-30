import 'dart:math' as math;

import 'viewing_pace.dart';

/// An episode as far as getting to the end of its series is concerned.
class SeriesEpisode {
  const SeriesEpisode({
    required this.id,
    this.season,
    this.number,
    this.length = Duration.zero,
    this.position = Duration.zero,
    this.played = false,
    this.at,
  });

  final String id;
  final int? season;
  final int? number;

  /// Zero when not known.
  final Duration length;

  /// Where one that was started was left.
  final Duration position;
  final bool played;

  /// When it was last watched, in local time.
  final DateTime? at;
}

/// A server that knows where someone stands in a series.
abstract interface class SeriesProgressSource {
  Future<SeriesProgress> fetchSeriesProgress(String seriesId);

  /// When the latest episodes were watched, by series.
  Future<Map<String, List<DateTime>>> fetchEpisodeTimes();
}

/// The episodes of a series in order, and which of them are still to come.
class SeriesProgress {
  SeriesProgress._(this.episodes, this._next, {required this.isAiring});

  factory SeriesProgress(Iterable<SeriesEpisode> all, {bool isAiring = false}) {
    final episodes = _inOrder(all);
    // Like the server's Next Up: on from the last one watched, past any that
    // was skipped before it.
    var next = episodes.lastIndexWhere((episode) => episode.played) + 1;
    if (next == episodes.length) next = math.max(0, episodes.indexWhere((episode) => !episode.played));
    if (episodes.every((episode) => episode.played)) next = episodes.length;
    return SeriesProgress._(episodes, next, isAiring: isAiring);
  }

  final List<SeriesEpisode> episodes;
  final int _next;

  /// More episodes are still being made.
  final bool isAiring;

  late final List<SeriesEpisode> ahead = [
    for (final episode in episodes.skip(_next))
      if (!episode.played) episode,
  ];

  bool get isStarted => episodes.any((episode) => episode.played || episode.position > Duration.zero);

  /// When its episodes were watched, as far as that is known.
  late final List<DateTime> watchedAt = withoutMarkedTogether([
    for (final episode in episodes)
      if (episode.played) ?episode.at,
  ]);

  /// Of an episode whose length is not known: that of the others.
  late final Duration _usualLength = () {
    final known = [
      for (final episode in episodes)
        if (episode.length > Duration.zero) episode.length,
    ];
    return known.isEmpty ? Duration.zero : known.reduce((a, b) => a + b) ~/ known.length;
  }();

  Duration lengthOf(SeriesEpisode episode) => episode.length > Duration.zero ? episode.length : _usualLength;

  Duration leftOf(SeriesEpisode episode) {
    final length = lengthOf(episode);
    return episode.position < length ? length - episode.position : length;
  }

  static List<SeriesEpisode> _inOrder(Iterable<SeriesEpisode> all) {
    // Specials are no part of getting to the end, unless they are all there is.
    final regular = all.where((episode) => episode.season != 0);
    final copies = <Object, SeriesEpisode>{};
    for (final episode in regular.isEmpty ? all : regular) {
      final key = episode.season == null || episode.number == null ? episode.id : (episode.season, episode.number);
      final known = copies[key];
      // Two files of one episode: whichever was watched counts.
      if (known == null || (episode.played && !known.played)) copies[key] = episode;
    }
    const last = 1 << 30;
    int compare(int? a, int? b) => (a ?? last).compareTo(b ?? last);
    final positions = {for (final (index, episode) in copies.values.indexed) episode.id: index};
    return copies.values.toList()..sort((a, b) {
      final season = compare(a.season, b.season);
      if (season != 0) return season;
      final number = compare(a.number, b.number);
      return number != 0 ? number : positions[a.id]!.compareTo(positions[b.id]!);
    });
  }
}

/// A season on the way to the end.
class SeasonStretch {
  const SeasonStretch({required this.season, required this.episodes, required this.done, this.endsOn});

  final int? season;
  final int episodes;

  /// How many of [episodes] are behind.
  final int done;

  /// When its last episode is due; null when it is behind, or there is no
  /// pace to tell from.
  final DateTime? endsOn;

  bool get isDone => done >= episodes;
}

/// Where the pace of a [FinishLine] comes from.
enum PaceOrigin { chosen, thisSeries, otherSeries, unknown }

/// When someone gets to the end of a series, and what is left until then.
class FinishLine {
  FinishLine._({
    required this.progress,
    required this.origin,
    required this.perDay,
    required this.pace,
    required this.isPutDown,
    required this.endsOn,
    required this.timeLeft,
    required this.tonight,
    required this.nextEvening,
    required this.seasons,
  });

  /// [pace] is the one they chose for the series, if any. Without one the
  /// date follows how they watch it, or else [otherSeries].
  factory FinishLine.of(
    SeriesProgress progress, {
    required DateTime now,
    ViewingPace? pace,
    ViewingHabit? otherSeries,
  }) {
    final today = viewingDay(now);
    final ownHabit = ViewingHabit.of(progress.watchedAt, now: now);
    final habit = ownHabit ?? otherSeries;
    final origin = pace != null
        ? PaceOrigin.chosen
        : ownHabit != null
        ? PaceOrigin.thisSeries
        : otherSeries != null
        ? PaceOrigin.otherSeries
        : PaceOrigin.unknown;

    final watchedToday = progress.watchedAt.where((time) => viewingDay(time) == today).length;
    final ahead = progress.ahead;
    final days = pace != null
        ? _daysAt(pace, ahead.length, today, watchedToday)
        : habit != null
        ? _daysOf(habit, ahead.length, today, watchedToday)
        : const <DateTime>[];

    final last = progress.watchedAt.lastOrNull;
    final tonight = pace == null ? const <SeriesEpisode>[] : ahead.take(days.where((day) => day == today).length);
    return FinishLine._(
      progress: progress,
      origin: origin,
      perDay: pace == null ? habit?.perDay : null,
      pace: pace,
      isPutDown:
          pace == null &&
          progress.isStarted &&
          last != null &&
          today.difference(viewingDay(last)).inDays > ViewingHabit.putDownAfter,
      endsOn: days.lastOrNull,
      timeLeft: ahead.fold(Duration.zero, (sum, episode) => sum + progress.leftOf(episode)),
      tonight: tonight.toList(),
      nextEvening: days.where((day) => day.isAfter(today)).firstOrNull,
      seasons: _stretches(progress, days),
    );
  }

  final SeriesProgress progress;
  final PaceOrigin origin;

  /// Episodes a day, unless they chose a [pace].
  final double? perDay;
  final ViewingPace? pace;

  /// Not watched for a while: the date holds if they go on today.
  final bool isPutDown;

  /// The evening of the last episode, as a [viewingDay]. Null when nothing is
  /// left or no pace is known.
  final DateTime? endsOn;
  final Duration timeLeft;

  /// What the chosen [pace] still asks for today.
  final List<SeriesEpisode> tonight;

  /// The first evening after today with an episode on it.
  final DateTime? nextEvening;
  final List<SeasonStretch> seasons;

  int get episodesLeft => progress.ahead.length;
  bool get isFinished => episodesLeft == 0;

  Duration get timeTonight => tonight.fold(Duration.zero, (sum, episode) => sum + progress.leftOf(episode));

  /// When the last episode was watched, if that is known.
  DateTime? get finishedOn {
    final at = isFinished ? progress.episodes.lastOrNull?.at : null;
    return at != null && progress.watchedAt.contains(at) ? viewingDay(at) : null;
  }

  /// The evening of each of [count] episodes at a chosen pace.
  static List<DateTime> _daysAt(ViewingPace pace, int count, DateTime today, int watchedToday) {
    final days = <DateTime>[];
    var room = pace.includes(today) ? math.max(0, pace.episodes - watchedToday) : 0;
    for (var day = today; days.length < count; day = day.add(const Duration(days: 1))) {
      if (day != today) room = pace.includes(day) ? pace.episodes : 0;
      for (; room > 0 && days.length < count; room--) {
        days.add(day);
      }
    }
    return days;
  }

  static List<DateTime> _daysOf(ViewingHabit habit, int count, DateTime today, int watchedToday) {
    final room = math.max(0.0, habit.perDay - watchedToday);
    return [
      for (var episode = 1; episode <= count; episode++)
        // Exactly on the edge of a day is still that day.
        today.add(Duration(days: math.max(0, ((episode - room) / habit.perDay - 1e-9).ceil()))),
    ];
  }

  static List<SeasonStretch> _stretches(SeriesProgress progress, List<DateTime> days) {
    final due = {for (final (index, day) in days.indexed) progress.ahead[index].id: day};
    final ahead = {for (final episode in progress.ahead) episode.id};
    final seasons = <int?, List<SeriesEpisode>>{};
    for (final episode in progress.episodes) {
      seasons.putIfAbsent(episode.season, () => []).add(episode);
    }
    return [
      for (final MapEntry(key: season, value: episodes) in seasons.entries)
        SeasonStretch(
          season: season,
          episodes: episodes.length,
          done: episodes.where((episode) => !ahead.contains(episode.id)).length,
          endsOn: [for (final episode in episodes) ?due[episode.id]].lastOrNull,
        ),
    ];
  }
}
