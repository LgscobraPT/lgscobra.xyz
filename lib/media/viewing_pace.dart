import 'package:flutter/foundation.dart';

/// The evening [time] belongs to: what is watched past midnight still counts
/// for the day before. In UTC, so that days can be counted across a change of
/// the clocks.
DateTime viewingDay(DateTime time) {
  final evening = time.subtract(const Duration(hours: 4));
  return DateTime.utc(evening.year, evening.month, evening.day);
}

/// How fast someone wants to get through a series.
@immutable
class ViewingPace {
  ViewingPace({required int episodes, Set<int> weekdays = everyDay})
    : episodes = episodes.clamp(1, mostEpisodes),
      weekdays = weekdays.isEmpty ? everyDay : Set.unmodifiable(weekdays);

  static const mostEpisodes = 12;
  static const everyDay = {1, 2, 3, 4, 5, 6, 7};

  /// On each of the [weekdays].
  final int episodes;

  /// [DateTime.monday] to [DateTime.sunday], never empty.
  final Set<int> weekdays;

  bool get isEveryDay => weekdays.length == 7;

  bool includes(DateTime day) => weekdays.contains(day.weekday);

  @override
  bool operator ==(Object other) =>
      other is ViewingPace && other.episodes == episodes && setEquals(other.weekdays, weekdays);

  @override
  int get hashCode => Object.hash(episodes, Object.hashAllUnordered(weekdays));
}

/// How fast someone does get through a series, going by when they watched it.
@immutable
class ViewingHabit {
  const ViewingHabit._(this.episodes, this.days);

  /// Longer without the series and it was put down, not watched slowly.
  static const putDownAfter = 10;

  /// Older evenings say little about the pace of today.
  static const _lookBack = 42;

  /// Null when there are not two evenings to tell a pace from. Of a series
  /// still being watched [now], a break makes the pace a slower one.
  static ViewingHabit? of(Iterable<DateTime> watchedAt, {DateTime? now}) {
    final evenings = [for (final time in watchedAt) viewingDay(time)]..sort();
    if (evenings.isEmpty) return null;
    final last = evenings.last;
    var first = last;
    var longestGap = 1;
    for (final evening in evenings.reversed) {
      final gap = first.difference(evening).inDays;
      if (gap > putDownAfter || last.difference(evening).inDays > _lookBack) break;
      if (gap > longestGap) longestGap = gap;
      first = evening;
    }
    if (first == last) return null;
    // From one evening to another: counting both ends would make whoever
    // watches on Saturdays twice as fast after two of them.
    final episodes = evenings.where((evening) => evening.isAfter(first)).length;
    var days = last.difference(first).inDays;
    if (now != null) {
      final away = viewingDay(now).difference(last).inDays;
      if (away > longestGap && away <= putDownAfter) days += away - longestGap;
    }
    return ViewingHabit._(episodes, days);
  }

  /// The pace over several series, each measured by itself.
  static ViewingHabit? across(Iterable<Iterable<DateTime>> series) {
    var episodes = 0;
    var days = 0;
    for (final watchedAt in series) {
      final habit = of(watchedAt);
      if (habit == null) continue;
      episodes += habit.episodes;
      days += habit.days;
    }
    return days == 0 ? null : ViewingHabit._(episodes, days);
  }

  final int episodes;

  /// How many days [episodes] took.
  final int days;

  double get perDay => episodes / days;
}

/// [times] without those of episodes marked as watched in one go: they carry
/// the moment of the marking, and nobody finishes three within seconds of
/// each other.
List<DateTime> withoutMarkedTogether(Iterable<DateTime> times) {
  final sorted = times.toList()..sort();
  return [
    for (final (:start, :end, :marked) in markedTogether(sorted))
      if (!marked) ...sorted.getRange(start, end),
  ];
}

/// [sorted] in stretches of times that follow each other within seconds.
Iterable<({int start, int end, bool marked})> markedTogether(List<DateTime> sorted) sync* {
  const together = Duration(seconds: 10);
  const fewest = 3;
  for (var start = 0; start < sorted.length;) {
    var end = start + 1;
    while (end < sorted.length && sorted[end].difference(sorted[end - 1]) < together) {
      end++;
    }
    yield (start: start, end: end, marked: end - start >= fewest);
    start = end;
  }
}
