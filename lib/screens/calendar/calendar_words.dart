import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../calendar/airing.dart';
import '../../i18n/app_locale_utils.dart';
import '../../i18n/strings.g.dart';
import '../../utils/formatters.dart';

String get _locale => LocaleSettings.currentLocale.intlLocaleName;

final _letters = RegExp(r'\p{L}', unicode: true);

String _noStop(String text) => text.replaceFirst(RegExp(r'\.$'), '');

/// Such as Thu, without the full stop some languages put there.
String shortWeekday(DateTime day) {
  final name = _noStop(DateFormat.E(_locale).format(day));
  // Portugal has the whole word here, and everyone there writes three letters.
  return LocaleSettings.currentLocale.languageCode == 'pt' && name.length > 3 ? name.substring(0, 3) : name;
}

/// Such as Thursday 1 January.
String longDay(DateTime day) => DateFormat.MMMMEEEEd(_locale).format(day);

String monthName(DateTime day) => capital(DateFormat.yMMMM(_locale).format(day));

/// Such as Jan 5.
String shortDate(DateTime day) {
  final text = DateFormat.MMMd(_locale).format(day);
  // Numbers alone read as a fraction.
  return _letters.hasMatch(text) ? text : _noStop(DateFormat('d MMM', _locale).format(day));
}

/// The days of a week, such as Dec 29 – Jan 4.
String weekName(DateTime monday) =>
    '${shortDate(monday)} – ${shortDate(DateTime.utc(monday.year, monday.month, monday.day + 6))}';

String capital(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// As much of a date as is known.
String roughDay(RoughDate date, DateTime today) {
  final month = date.month;
  if (date.exact case final day?) {
    return (day.difference(today).inDays.abs() > 300 ? DateFormat.yMMMd(_locale) : DateFormat.MMMMd(_locale)).format(
      day,
    );
  }
  return month == null ? '${date.year}' : capital(DateFormat.yMMMM(_locale).format(DateTime.utc(date.year, month)));
}

/// Which episodes these are, in words.
String episodesOf(Airing airing) => airing.anime.isMovie
    ? t.calendar.film
    : airing.numbers.length > 1
    ? t.calendar.episodes(a: airing.numbers.first, b: airing.numbers.last)
    : t.calendar.episode(n: airing.numbers.single);

/// The same for the little room under a cover.
String episodesInShort(Airing airing) => airing.anime.isMovie
    ? t.calendar.film
    : t.calendar.episodeShort(n: {airing.numbers.first, airing.numbers.last}.join('–'));

/// Hours and minutes until [moment]; whole days are in the calendar itself.
String untilThen(DateTime moment, DateTime now) {
  final left = moment.difference(now);
  if (left.inMinutes < 1) return t.calendar.now;
  return t.calendar.isIn(time: formatDurationTextual(Duration(minutes: left.inMinutes).inMilliseconds));
}

extension CalendarClockWords on CalendarClock {
  String get label => switch (this) {
    CalendarClock.japan => t.calendar.japanTime,
    CalendarClock.own => t.calendar.myTime,
  };

  /// The same where there is little room.
  String get shortLabel => this == CalendarClock.japan ? t.calendar.japan : label;

  CalendarClock get other => this == CalendarClock.japan ? CalendarClock.own : CalendarClock.japan;

  /// The hour this clock shows at [moment].
  String hour(BuildContext context, DateTime moment) =>
      formatClockTime(read(moment), is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));

  /// The same with the day where that is another one than [day].
  String _hourOn(BuildContext context, DateTime moment, DateTime day) {
    final own = dayOf(moment);
    return own == day ? hour(context, moment) : '${shortWeekday(own)} ${hour(context, moment)}';
  }

  /// What the other clock shows, in words; null when both show the same.
  String? elsewhere(BuildContext context, Airing airing) {
    if (!airing.hasHour || read(airing.at) == other.read(airing.at)) return null;
    final when = other._hourOn(context, airing.at, airing.day);
    return this == CalendarClock.japan ? t.calendar.forYou(when: when) : t.calendar.inJapan(when: when);
  }
}
