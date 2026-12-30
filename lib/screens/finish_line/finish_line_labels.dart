import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../../i18n/app_locale_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/finish_line.dart';
import '../../media/viewing_pace.dart';
import '../../utils/formatters.dart';

/// Further away than this, a date needs its year.
const _sameYear = Duration(days: 300);

String get _locale => LocaleSettings.currentLocale.intlLocaleName;

/// [day] in words, such as 14 January.
String longDay(DateTime day, DateTime today) =>
    (day.difference(today).abs() > _sameYear ? DateFormat.yMMMMd(_locale) : DateFormat.MMMMd(_locale)).format(day);

/// [day] as short as it goes.
String shortDay(DateTime day, DateTime today) =>
    (day.difference(today).abs() > _sameYear ? DateFormat.yMMM(_locale) : DateFormat.MMMd(_locale)).format(day);

String _when(DateTime day, DateTime today) => switch (day.difference(today).inDays) {
  0 => t.finishLine.when.today,
  1 => t.finishLine.when.tomorrow,
  _ => t.finishLine.when.on(date: longDay(day, today)),
};

/// Hours once there are many: nobody plans a series to the minute.
String roughly(Duration time) {
  final minutes = time.inMinutes;
  if (minutes >= 180) return formatHours(time);
  return formatDurationTextual(Duration(minutes: math.max(1, (minutes / 5).round()) * 5).inMilliseconds);
}

extension FinishLineLabels on FinishLine {
  /// When the end is reached, or what is left when no pace tells.
  String headline(DateTime now) {
    final today = viewingDay(now);
    if (isFinished) {
      if (progress.isAiring) return t.finishLine.caughtUp;
      final day = finishedOn;
      if (day == null) return '';
      // The day before today is no "tomorrow" the other way round.
      return t.finishLine.finished(
        when: day == today ? t.finishLine.when.today : t.finishLine.when.on(date: longDay(day, today)),
      );
    }
    final day = endsOn;
    if (day == null) return left;
    final when = _when(day, today);
    final ifStarted = pace == null && !progress.isStarted;
    return switch ((progress.isAiring, ifStarted, isPutDown)) {
      (false, true, _) => t.finishLine.finishIfStarted(when: when),
      (false, _, true) => t.finishLine.finishIfResumed(when: when),
      (false, _, _) => t.finishLine.finish(when: when),
      (true, true, _) => t.finishLine.catchUpIfStarted(when: when),
      (true, _, true) => t.finishLine.catchUpIfResumed(when: when),
      (true, _, _) => t.finishLine.catchUp(when: when),
    };
  }

  /// How many episodes and how long they take.
  String get left {
    final count = isFinished ? t.explore.episodeCount(n: progress.episodes.length) : t.finishLine.left(n: episodesLeft);
    final time = isFinished
        ? progress.episodes.fold(Duration.zero, (sum, episode) => sum + progress.lengthOf(episode))
        : timeLeft;
    return time > Duration.zero ? t.finishLine.about(episodes: count, time: roughly(time)) : count;
  }

  /// The pace the date comes from; with a chosen one, what it asks today.
  String? paceNote(DateTime now) {
    if (isFinished) return null;
    if (pace != null) {
      if (tonight.isNotEmpty) {
        final episodes = t.explore.episodeCount(n: tonight.length);
        final time = timeTonight;
        return time > Duration.zero ? t.finishLine.tonight(episodes: episodes, time: roughly(time)) : episodes;
      }
      final next = nextEvening;
      if (next == null) return null;
      final today = viewingDay(now);
      if (pace!.includes(today)) return t.finishLine.doneToday;
      return t.finishLine.next(
        day: next.difference(today).inDays == 1 ? t.finishLine.when.tomorrow : DateFormat.EEEE(_locale).format(next),
      );
    }
    final perDay = this.perDay;
    if (perDay == null) return t.finishLine.noPace;
    // By the day where that is a whole number, more or less, else by the week.
    final daily = perDay >= 2.5 || (perDay - perDay.round()).abs() <= 0.2 && perDay.round() > 0;
    final count = daily ? perDay.round() : (perDay * DateTime.daysPerWeek).round().clamp(1, 99);
    final speed = daily ? t.finishLine.perDay(n: count) : t.finishLine.perWeek(n: count);
    return origin == PaceOrigin.otherSeries
        ? t.finishLine.habitOthers(pace: speed)
        : isPutDown
        ? t.finishLine.habitBefore(pace: speed)
        : t.finishLine.habit(pace: speed);
  }
}

String paceLabel(ViewingPace pace) => [
  t.finishLine.perDay(n: pace.episodes),
  if (!pace.isEveryDay) t.finishLine.daysPerWeek(n: pace.weekdays.length),
].join(', ');

/// The days of the week as the language starts it, with their letter and name.
List<({int weekday, String letter, String name})> weekdaysInOrder() {
  final symbols = DateFormat.E(_locale).dateSymbols;
  // Calendars in Portugal begin on Monday, whatever the locale data says.
  final first = LocaleSettings.currentLocale == AppLocale.ptPt ? 0 : symbols.FIRSTDAYOFWEEK;
  return [
    for (var i = 0; i < DateTime.daysPerWeek; i++)
      if ((first + i) % 7 + 1 case final weekday)
        (
          weekday: weekday,
          // Sunday comes first in these.
          letter: symbols.STANDALONENARROWWEEKDAYS[weekday % 7],
          name: symbols.STANDALONEWEEKDAYS[weekday % 7],
        ),
  ];
}
