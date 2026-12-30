import 'package:flutter/foundation.dart';

/// How the evening goes on from a pause: when this title ends, and each
/// episode after it, against the hour to stop.
@immutable
class PauseEvening {
  PauseEvening({required this.now, required Duration left, List<Duration> following = const [], this.stop})
    : ends = _endsOf(now.add(left), following);

  final DateTime now;

  /// The end of this title, then of every episode that follows.
  final List<DateTime> ends;

  /// Null while there is no hour to stop, or none that matters tonight.
  final DateTime? stop;

  static const Duration _inTime = Duration(minutes: 1);
  static const Duration _ahead = Duration(hours: 6);
  static const Duration _gone = Duration(hours: 2);

  static List<DateTime> _endsOf(DateTime end, List<Duration> following) {
    final ends = [end];
    for (final episode in following) {
      ends.add(ends.last.add(episode));
    }
    return ends;
  }

  /// The hour to stop, [minutes] after midnight, on the day it is meant for.
  /// One that has just gone by still counts. Null when it is too far away.
  static DateTime? hourNear(DateTime now, int minutes) {
    if (minutes < 0) return null;
    for (final day in const [-1, 0, 1]) {
      final hour = DateTime(now.year, now.month, now.day + day, minutes ~/ 60, minutes % 60);
      final away = hour.difference(now);
      if (away >= -_gone && away <= _ahead) return hour;
    }
    return null;
  }

  bool _isInTime(DateTime end) => stop == null || !end.isAfter(stop!.add(_inTime));

  /// How many more episodes end before the hour to stop.
  int get more => stop == null ? 0 : ends.skip(1).takeWhile(_isInTime).length;

  /// From the end of this title to the hour to stop, below zero past it.
  Duration? get spare => stop?.difference(ends.first);

  static const int _most = 9;

  /// The ends to draw: those in time and the first one that isn't. Without an
  /// hour, this title and two more.
  List<DateTime> get shown => ends.sublist(0, (stop == null ? 3 : more + 2).clamp(1, ends.length.clamp(1, _most)));

  /// An hour to begin with: the first half hour after one more episode, or
  /// after a film.
  DateTime get suggestion {
    final after = ends.length > 1 ? ends[1] : ends.first;
    final half = after.minute == 0
        ? 0
        : after.minute <= 30
        ? 30
        : 60;
    return DateTime(after.year, after.month, after.day, after.hour, half);
  }
}
