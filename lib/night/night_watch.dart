import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../media/media_item.dart';
import '../media/media_source_info.dart';

/// Late enough for somebody to be in bed.
bool isNight(DateTime time) => time.hour >= 23 || time.hour < 6;

/// When something of [length] that starts [now] is over, if that is late.
DateTime? lateFinish(DateTime now, Duration length) {
  if (length <= Duration.zero) return null;
  final finish = now.add(length);
  return isNight(now) || isNight(finish) ? finish : null;
}

/// A title that played while nobody touched anything.
@immutable
class NightTitle {
  const NightTitle(this.item, {this.source});

  /// As it was before it played, so [MediaItem.isWatched] tells about earlier
  /// times.
  final MediaItem item;

  /// What played of it, which is where its pictures come from.
  final MediaSourceInfo? source;
}

/// What was on the screen at one moment of the night.
@immutable
class NightMark {
  const NightMark({required this.title, required this.position, required this.at});

  /// Its place in [Night.titles].
  final int title;
  final Duration position;
  final DateTime at;
}

/// Everything that played since somebody was last there.
@immutable
class Night {
  const Night({required this.titles, required this.marks, required this.lastSign, required this.stoppedAt})
    : assert(titles.length > 0 && marks.length > 0);

  final List<NightTitle> titles;

  /// From the last sign of life on, about one for each minute.
  final List<NightMark> marks;

  /// When somebody last touched anything.
  final DateTime lastSign;
  final DateTime stoppedAt;

  /// Most people need ten to twenty minutes to fall asleep.
  static const Duration _toFallAsleep = Duration(minutes: 15);

  /// More scenes than this are no longer a choice.
  static const int _mostScenes = 24;

  /// Where in [marks] they probably fell asleep.
  int get guess {
    final asleep = lastSign.add(_toFallAsleep);
    final after = marks.indexWhere((mark) => mark.at.isAfter(asleep));
    return after < 0 ? marks.length - 1 : (after - 1).clamp(0, marks.length - 1);
  }

  /// The places in [marks] to choose from: the first and the last one, the
  /// [guess], and others at an even distance from it.
  List<int> get scenes {
    final step = (marks.length / _mostScenes).ceil();
    return {0, for (var index = guess % step; index < marks.length; index += step) index, marks.length - 1}.toList()
      ..sort();
  }
}

/// Remembers what plays while nobody touches anything.
class NightWatch {
  NightWatch({DateTime Function()? now}) : _now = now ?? (() => clock.now()) {
    _lastSign = _now();
  }

  final DateTime Function() _now;
  late DateTime _lastSign;
  final List<NightTitle> _titles = [];
  final List<NightMark> _marks = [];

  /// How far apart two marks are.
  static const Duration _between = Duration(minutes: 1);

  /// Whoever watches one long episode, or two short ones, without touching
  /// anything is simply watching.
  static const Duration _longGone = Duration(hours: 1);
  static const int _fewEpisodes = 2;

  /// Somebody who set a sleep timer and did not answer it.
  static const Duration _goneWithTimer = Duration(minutes: 10);

  Duration get sinceLastSign => _now().difference(_lastSign);

  /// Somebody is there, or was at [time].
  void sign([DateTime? time]) {
    final at = time ?? _now();
    if (at.isBefore(_lastSign)) return;
    _lastSign = at;
    if (time == null) {
      _marks.clear();
      _titles.clear();
      return;
    }
    // The last mark before it is what they were looking at.
    final seen = _marks.lastIndexWhere((mark) => !mark.at.isAfter(at));
    if (seen > 0) _marks.removeRange(0, seen);
  }

  /// Follows the player while it plays.
  void follow(MediaItem item, Duration position, {MediaSourceInfo? source}) {
    final now = _now();
    final same = _titles.isNotEmpty && _titles.last.item.globalKey == item.globalKey;
    if (same && now.difference(_marks.last.at) < _between) return;
    if (!same) _titles.add(NightTitle(item, source: source));
    _marks.add(NightMark(title: _titles.length - 1, position: position, at: now));
  }

  bool get _atNight => isNight(_lastSign) || isNight(_now());

  /// An episode has just ended, and it was not the first one that nobody
  /// touched anything during.
  bool get looksAsleep => _atNight && _episodes >= _fewEpisodes && sinceLastSign >= _longGone;

  /// Nobody answered the sleep timer.
  bool get sleptThroughTimer => _marks.isNotEmpty && sinceLastSign >= _goneWithTimer;

  int get _episodes => _marks.isEmpty ? 0 : _marks.last.title - _marks.first.title + 1;

  Night? get night {
    if (_marks.isEmpty) return null;
    final first = _marks.first.title;
    return Night(
      titles: List.unmodifiable(_titles.skip(first)),
      marks: List.unmodifiable([
        for (final mark in _marks) NightMark(title: mark.title - first, position: mark.position, at: mark.at),
      ]),
      lastSign: _lastSign,
      stoppedAt: _now(),
    );
  }
}
