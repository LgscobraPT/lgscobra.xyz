import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../media/media_source_info.dart';
import '../utils/app_logger.dart';
import '../utils/isolate_helper.dart';
import 'intro_habits.dart';
import 'opening_print.dart';

/// Hands out the sound of a title, one channel of µ-law at
/// [OpeningPrint.sampleRate]. Null when the server has none to give.
abstract interface class IntroSound {
  Future<Uint8List?> soundOf(String itemId, {required Duration from, required Duration length});
}

enum IntroVerdict {
  /// The profile decides, as with every intro it does not always skip.
  ask,

  /// Always skipped, and heard before.
  skip,

  /// Always skipped, but this one is new, so it plays.
  playNew,
}

/// Follows the intro of the episode that plays: says whether to skip it, and
/// learns from what the viewer does with it.
class IntroGuide {
  IntroGuide({required this._habits, required this._sound});

  final IntroHabits _habits;

  /// Where the sound of the title that plays comes from.
  final IntroSound? Function() _sound;

  /// The sound is asked for once the jump has had the line to itself.
  static const _listenAfterSkip = Duration(seconds: 12);

  /// A step this long is a jump. At three times the speed a tick is shorter.
  static const _jump = Duration(seconds: 4);

  /// A jump to further behind the intro was after something else.
  static const _farBehind = Duration(seconds: 45);

  static const _mostWaitForSync = Duration(seconds: 3);

  String? _itemId;
  String? _seriesId;
  int? _season;
  MediaMarker? _intro;

  var _verdict = IntroVerdict.ask;
  OpeningPrint? _print;
  Timer? _listenLater;

  /// Nothing more to learn from this intro.
  bool _settled = false;

  /// The app skipped it, or the viewer wants to see it.
  bool _leaveAlone = false;
  Duration? _last;
  int _seenMs = 0;
  int _jumpedMs = 0;

  /// What to do with [marker], if it is the intro this is about. Someone who
  /// rewinds to one they dealt with decides again.
  IntroVerdict verdictOn(MediaMarker? marker) =>
      _intro == null || !identical(marker, _intro) || _leaveAlone || _settled ? IntroVerdict.ask : _verdict;

  /// An episode opened, or its markers came in again.
  void open({required String itemId, required String? seriesId, required int? season, required MediaMarker? intro}) {
    if (seriesId == null || intro == null) return close();
    if (_itemId == itemId && _intro?.startTimeOffset == intro.startTimeOffset) {
      _intro = intro;
      return;
    }
    close();
    _itemId = itemId;
    _seriesId = seriesId;
    _season = season;
    _intro = intro;
    unawaited(_decide(seriesId, intro));
  }

  void close() {
    _listenLater?.cancel();
    _listenLater = null;
    _itemId = _seriesId = _season = _intro = _print = _last = null;
    _verdict = IntroVerdict.ask;
    _settled = _leaveAlone = false;
    _seenMs = _jumpedMs = 0;
  }

  Future<void> _decide(String seriesId, MediaMarker intro) async {
    bool isOver() => !identical(_intro, intro) && _intro?.startTimeOffset != intro.startTimeOffset;
    // What is known here usually holds, so the sound need not wait.
    var listening = _habits[seriesId].alwaysSkipped ? _listen(intro) : null;
    await _habits.sync().timeout(_mostWaitForSync, onTimeout: () {});
    if (_seriesId != seriesId || isOver() || !_habits[seriesId].alwaysSkipped) return;
    final itemId = _itemId;
    final print = await (listening ??= _listen(intro));
    if (_itemId != itemId || isOver()) return;
    _print = print;
    final intros = _habits[seriesId];
    if (!intros.alwaysSkipped) return;
    _verdict = intros.knows(print: print, season: _season) ? IntroVerdict.skip : IntroVerdict.playNew;
    appLogger.d('Intro always skipped here: ${_verdict.name}${print == null ? ', by season' : ''}');
  }

  Future<OpeningPrint?> _listen(MediaMarker intro) async {
    final sound = _sound(), itemId = _itemId;
    if (sound == null || itemId == null) return null;
    final (:offset, :length) = OpeningPrint.windowOf(intro.endTime - intro.startTime);
    try {
      final bytes = await sound.soundOf(itemId, from: intro.startTime + offset, length: length);
      return bytes == null ? null : await tryIsolateRun(() => OpeningPrint.of(bytes));
    } catch (error) {
      appLogger.d('Could not listen to the intro', error: error);
      return null;
    }
  }

  /// The film moved on to [position].
  void moved(Duration position) {
    final intro = _intro, last = _last;
    _last = position;
    if (intro == null || last == null || _settled) return;
    final start = intro.startTimeOffset, end = intro.endTimeOffset;
    final from = last.inMilliseconds, to = position.inMilliseconds;
    if (to < from) {
      // Back into the intro, or to before it: it starts over.
      if (from - to > 1000 && to < end) _seenMs = _jumpedMs = 0;
      return;
    }
    if (to <= start || from >= end) return;
    final int passed = math.min(to, end) - math.max(from, start);
    if (to - from < _jump.inMilliseconds) {
      _seenMs += passed;
    } else if (from >= start && to - end < _farBehind.inMilliseconds) {
      _jumpedMs += passed;
    }
    if (to < end) return;
    if (_jumpedMs * 2 >= end - start) {
      skipped();
    } else if (_seenMs * 10 >= (end - start) * 6) {
      _settle((seriesId) {
        final byChoice = _leaveAlone || _verdict != IntroVerdict.playNew;
        _habits.watched(seriesId, season: _season, print: _print, byChoice: byChoice);
      });
    }
  }

  /// The viewer skipped the intro.
  void skipped() => _settle((seriesId) {
    _habits.skipped(seriesId, season: _season, print: _print);
    final intro = _intro;
    if (_print != null || intro == null) return;
    _listenLater = Timer(_listenAfterSkip, () async {
      final print = await _listen(intro);
      if (print != null) _habits.heard(seriesId, print);
    });
  });

  /// The app skipped the intro itself, which teaches nothing new.
  void skippedByItself() {
    _settled = true;
    _leaveAlone = true;
  }

  /// The viewer goes back to see what the app skipped.
  void wantsIt() {
    _leaveAlone = true;
    _settled = false;
    _last = null;
    _seenMs = _jumpedMs = 0;
  }

  void _settle(void Function(String seriesId) learn) {
    final seriesId = _seriesId;
    if (_settled || seriesId == null) return;
    _settled = true;
    learn(seriesId);
  }

  void dispose() => close();
}
