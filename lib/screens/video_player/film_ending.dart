import 'dart:async';

import '../../media/media_item.dart';
import '../../media/media_source_info.dart';
import '../../utils/app_logger.dart';
import '../../what_next/what_next.dart';

/// Looks up what goes well after a film while it nears its end, so that it is
/// there once the film is over.
class FilmEnding {
  FilmEnding({required this._findNext, required this._findMarkers});

  final Future<WhatNext?> Function(MediaItem film) _findNext;
  final Future<List<MediaMarker>> Function(MediaItem film) _findMarkers;

  /// How far into a film its next one is looked up, and how early its credits
  /// can start: anything sooner is a scene.
  static const _nearEnd = 0.8;

  /// Where the credits start in a film whose server does not say.
  static const _usualCredits = 0.95;

  /// How long the last picture may stand still for an answer.
  static const patience = Duration(milliseconds: 2500);

  String? _film;
  Future<WhatNext?>? _looking;
  WhatNext? _next;
  Duration? _credits;

  void onPosition(MediaItem film, Duration position, Duration length) {
    if (length > Duration.zero && position >= length * _nearEnd) unawaited(_look(film));
  }

  /// What to offer to a viewer who leaves [film] at [position]: nothing
  /// before its credits roll.
  WhatNext? leftAt(MediaItem film, Duration position, Duration length) {
    if (film.globalKey != _film || length <= Duration.zero) return null;
    final credits = _credits;
    final start = credits != null && credits >= length * _nearEnd ? credits : length * _usualCredits;
    return position >= start ? _next : null;
  }

  /// What to offer now that [film] has ended.
  Future<WhatNext?> ended(MediaItem film) => _look(film).timeout(patience, onTimeout: () => null);

  Future<WhatNext?> _look(MediaItem film) {
    final key = film.globalKey;
    if (key == _film) return _looking!;
    _film = key;
    _next = null;
    _credits = null;
    unawaited(_lookForCredits(film));
    return _looking = _lookForNext(film);
  }

  Future<WhatNext?> _lookForNext(MediaItem film) async {
    try {
      final next = await _findNext(film);
      if (film.globalKey == _film) _next = next;
      return next;
    } catch (error, stackTrace) {
      appLogger.w('Nothing found to watch after this film', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  Future<void> _lookForCredits(MediaItem film) async {
    try {
      final credits = (await _findMarkers(film)).where((marker) => marker.isCredits).lastOrNull;
      if (film.globalKey == _film) _credits = credits?.startTime;
    } catch (error) {
      appLogger.d('No credits known for this film', error: error);
    }
  }
}
